(* Project an elaborated Csyntax program onto the access language. This
   is a Gallina function, not a proved simulation of CompCert Csem. *)
From Stdlib Require Import List ZArith Bool.
From compcert Require Import AST Integers Values Ctypes Cop Csyntax.
Require Import Orders.
Import ListNotations.

Definition quiet := Pure 0.
Definition optional x := Either quiet x.
Definition parallel := Both Other.

Record env := Env {
  frame : positive;
  locals : list ident;
  actual : ident -> option region
}.

Definition variable (e : env) (x : ident) :=
  if in_dec Pos.eq_dec x (locals e) then Slot (frame e) x else Global x.

(* One symbolic region per array, not per index. The supported pointer
   variables are immutable parameters. Array decay and &x pass the local
   object itself. A null argument names a dummy region, not a permission. *)
Fixpoint base (e : env) (p : expr) : option region :=
  match p with
  | Evalof (Evar x (Tpointer _ _)) _ => actual e x
  | Evalof (Evar x (Tarray _ _ _)) _ | Eaddrof (Evar x _) _ =>
      Some (variable e x)
  | Ebinop Oadd p' _ (Tpointer _ _) => base e p'
  | Ecast (Eval (Vint i) _) (Tpointer _ _) =>
      if Int.eq i Int.zero then Some Null else None
  | _ => None
  end.

Definition location e l :=
  match l with
  | Evar x _ => Some (variable e x)
  | Ederef p _ => base e p
  | _ => None
  end.

Fixpoint bind (e : env) (formals : list (ident * type)) (args : exprlist)
    (x : ident) : option region :=
  match formals, args with
  | (id,_)::rest, Econs a more =>
      if Pos.eq_dec x id then base e a else bind e rest more x
  | _, _ => None
  end.

(* A final assignment store follows value computation. Do not silently
   order another pending side effect on its destination, e.g. i = i++. *)
Fixpoint pending k t :=
  match t with
  | Touch a => if same k (place a) then
                 match how a with Read => false | _ => true end
               else false
  | Both _ x y | Then x y | Either x y => pending k x || pending k y
  | Many x => pending k x
  | _ => false
  end.

Definition access_after e l m before :=
  let ty := typeof l in
  if type_is_volatile ty then Invalid else
  match access_mode ty, location e l with
  | By_value ch, Some k =>
      let op := Then before (Touch (Access k ch m)) in
      match m, ty with
      | Read, _ => op
      | _, Tpointer _ _ => Invalid
      | _, _ => if pending k before then Invalid else op
      end
  | By_reference, Some _ => match m with Read => before | _ => Invalid end
  | _, _ => Invalid
  end.

Definition binary op :=
  match op with Oadd => Plus | Osub => Minus | _ => Other end.

Section Project.
Variable e : env.
Variable invoke : positive -> ident -> exprlist -> tree.

(* Binary paths give distinct frames to sibling call sites, including
   two calls of the same function in a single expression. *)
Fixpoint expression (path : positive) (r : expr) : tree :=
  match r with
  | Eval (Vint v) _ => Pure (Int.signed v)
  | Eval (Vlong v) _ => Pure (Int64.signed v)
  | Esizeof _ _ | Ealignof _ _ | Evar _ _ => quiet
  | Ederef p _ | Eaddrof p _ | Ecast p _ | Eunop _ p _ =>
      expression (xO path) p
  | Evalof l _ => access_after e l Read (expression (xO path) l)
  | Ebinop op a b _ =>
      Both (binary op) (expression (xO path) a) (expression (xI path) b)
  | Eseqand a b _ | Eseqor a b _ =>
      Then (expression (xO path) a) (optional (expression (xI path) b))
  | Econdition g a b _ =>
      Then (expression (xO path) g)
           (Either (expression (xO (xI path)) a) (expression (xI (xI path)) b))
  | Ecomma a b _ => Then (expression (xO path) a) (expression (xI path) b)
  | Eassign l b _ =>
      access_after e l Write
        (parallel (expression (xO path) l) (expression (xI path) b))
  | Eassignop _ l b _ _ =>
      access_after e l Write
        (parallel (access_after e l Read (expression (xO path) l))
                  (expression (xI path) b))
  | Epostincr Incr l _ => access_after e l Increment (expression (xO path) l)
  | Ecall (Evalof (Evar id (Tfunction _ _ _)) _) args _ =>
      Then (arguments (xO path) args) (Invoke (invoke (xI path) id args))
  | _ => Invalid
  end
with arguments (path : positive) (args : exprlist) : tree :=
  match args with
  | Enil => quiet
  | Econs a rest =>
      parallel (expression (xO path) a) (arguments (xI path) rest)
  end.

(* Control is an overapproximation: either branch; any finite iteration
   count; an optional suffix to accommodate early returns. *)
Fixpoint statement_tree (path : positive) (s : statement) : tree :=
  match s with
  | Sskip | Sreturn None => quiet
  | Sdo a | Sreturn (Some a) => expression path a
  | Ssequence a b =>
      Then (statement_tree (xO path) a) (optional (statement_tree (xI path) b))
  | Sifthenelse g a b =>
      Then (expression (xO path) g)
           (Either (statement_tree (xO (xI path)) a)
                   (statement_tree (xI (xI path)) b))
  | Swhile g b =>
      let test := expression (xO path) g in
      Then (Many (Then test (statement_tree (xI path) b))) (optional test)
  | Sfor init g next b =>
      let test := expression (xI (xO path)) g in
      let body := statement_tree (xO (xI path)) b in
      let inc := statement_tree (xI (xI path)) next in
      Then (statement_tree (xO (xO path)) init)
        (Then (Many (Then test (Then body (optional inc)))) (optional test))
  | _ => Invalid
  end.
End Project.

Definition functions := list (ident * function).
Fixpoint internals (defs : list (ident * globdef fundef type)) : functions :=
  match defs with
  | [] => []
  | (id, Gfun (Internal f))::rest => (id,f)::internals rest
  | _::rest => internals rest
  end.

Fixpoint find_body (fs : functions) (id : ident) : option function :=
  match fs with
  | [] => None
  | (name,f)::rest => if Pos.eq_dec name id then Some f else find_body rest id
  end.

Definition scope path f ptr :=
  Env path (var_names (fn_params f ++ fn_vars f))
      (fun id => if in_dec Pos.eq_dec id (var_names (fn_params f))
                 then ptr id else None).

Fixpoint project (fs : functions) (fuel : nat) (path : positive)
    (ptr : ident -> option region) (f : function) : tree :=
  match fuel with
  | O => Invalid
  | S rest =>
      let e := scope path f ptr in
      let call := fun site id args =>
        match find_body fs id with
        | None => Invalid
        | Some g => project fs rest site (bind e (fn_params g) args) g
        end in
      statement_tree e call path (fn_body f)
  end.

Definition root (fs : functions) (ptr : ident -> region) :=
  project fs (length fs) xH (fun id => Some (ptr id)).

Definition program_trees (p : Csyntax.program) :=
  let fs := internals (prog_defs p) in
  map (fun entry => root fs Target (snd entry)) fs.
