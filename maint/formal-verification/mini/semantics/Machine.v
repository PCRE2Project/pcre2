From Stdlib Require Import List NArith PeanoNat Bool Lia.
Import ListNotations.
Open Scope N_scope.

Inductive block := src | dst | count | offset | temp | null.
Scheme Equality for block.
Inductive value := num (n : N) | ptr (b : block) | unset.
Scheme Equality for value.
Definition heap := block -> list (option N).

Fixpoint replaceAt {A} (i : nat) (x : A) (xs : list A) : list A :=
  match i, xs with
  | _, [] => []
  | O, _ :: ys => x :: ys
  | S j, y :: ys => y :: replaceAt j x ys
  end.

Definition readCell (h : heap) (b : block) (i : N) :=
  if block_eq_dec b null then None else
  match nth_error (h b) (N.to_nat i) with Some x => x | None => None end.

Definition writeCell (h : heap) (b : block) (i x : N) : option heap :=
  if block_eq_dec b src then None else
  if block_eq_dec b null then None else
  if i <? N.of_nat (length (h b)) then
    let xs := replaceAt (N.to_nat i) (Some x) (h b) in
    Some (fun a => if block_eq_dec a b then xs else h a)
  else None.

Lemma replace_law {A} (xs : list A) (x : A) (i j : nat) :
  (i < length xs)%nat ->
  nth_error (replaceAt i x xs) j =
    if Nat.eq_dec i j then Some x else nth_error xs j.
Proof.
  revert i j. induction xs; intros [|i] [|j] H; simpl in *; try lia; auto.
  rewrite IHxs by lia. destruct (Nat.eq_dec i j); congruence.
Qed.

Theorem write_law h h' b i x :
  writeCell h b i x = Some h' ->
  b <> src /\ b <> null /\ i < N.of_nat (length (h b)) /\
  readCell h' b i = Some x /\
  forall a j, a <> b \/ j <> i -> readCell h' a j = readCell h a j.
Proof.
  unfold writeCell. destruct (block_eq_dec b src), (block_eq_dec b null),
    (i <? N.of_nat (length (h b))) eqn:E; try discriminate.
  apply N.ltb_lt in E. intros [= <-]. repeat split; auto.
  - unfold readCell. destruct (block_eq_dec b null), (block_eq_dec b b); try congruence.
    rewrite replace_law by lia. destruct (Nat.eq_dec _ _); congruence.
  - intros a j H. unfold readCell. destruct (block_eq_dec a null), (block_eq_dec a b);
      try reflexivity.
    subst a. rewrite replace_law by lia. destruct (Nat.eq_dec _ _); auto.
    destruct H; [congruence | lia].
Qed.

Inductive op :=
  | push (n : N) | fetch (i : nat) | put (i : nat) | post (i : nat) | fits (n : N)
  | load | store | nilPtr | scratch | discard | negate
  | plus | minus | divide | same | different | less | greater | atMost
  | jz (pc : nat) | jump (pc : nat) | invoke (pc arity slots : nat) | ret | trap.

Record frame := Frame { pc : nat; locals : list value; stack : list value }.
Record state := State { current : frame; calls : list frame; mem : heap }.
Definition flag (b : bool) := num (if b then 1 else 0).

Definition binary (mx : N) (o : op) (a b : value) : option value :=
  match o, a, b with
  | same, x, y => Some (flag (value_beq x y))
  | different, x, y => Some (flag (negb (value_beq x y)))
  | less, num x, num y => Some (flag (x <? y))
  | greater, num x, num y => Some (flag (y <? x))
  | atMost, num x, num y => Some (flag (x <=? y))
  | plus, num x, num y => if x+y <=? mx then Some (num (x+y)) else None
  | minus, num x, num y => if y <=? x then Some (num (x-y)) else None
  | divide, num x, num y => if y =? 0 then None else Some (num (x/y))
  | _, _, _ => None
  end.

Notation "'let!' x ':=' e 'in' body" :=
  (match e with Some x => body | None => None end)
  (at level 10, x binder, e at level 100, body at level 200).

(* Dispatch has already advanced the program counter. *)
Definition step (mx : N) (o : op) (s : state) : option state :=
  let '(State (Frame next env vs) cs h) := s in
  let cont := fun st => Some (State (Frame next env st) cs h) in
  match o, vs with
  | push n, _ => cont (num n :: vs)
  | nilPtr, _ => cont (ptr null :: vs)
  | scratch, _ =>
      Some (State (Frame next env (ptr temp :: vs)) cs
        (fun b => if block_eq_dec b temp then repeat None 5 else h b))
  | fetch i, _ =>
      match nth_error env i with Some unset | None => None | Some x => cont (x :: vs) end
  | put i, x :: tail =>
      if Nat.ltb i (length env) then
        Some (State (Frame next (replaceAt i x env) tail) cs h) else None
  | post i, _ =>
      match nth_error env i with
      | Some (num x) => if x <? mx then
          Some (State (Frame next (replaceAt i (num (x+1)) env) (num x :: vs)) cs h)
          else None
      | _ => None
      end
  | fits n, num x :: _ => if x <=? n then Some s else None
  | load, num i :: ptr b :: tail =>
      let! x := readCell h b i in cont (num x :: tail)
  | store, num x :: num i :: ptr b :: tail =>
      let! m := writeCell h b i x in Some (State (Frame next env tail) cs m)
  | discard, _ :: tail => cont tail
  | negate, num x :: tail => cont (flag (x =? 0) :: tail)
  | jz target, num x :: tail =>
      Some (State (Frame (if x =? 0 then target else next) env tail) cs h)
  | jump target, _ => Some (State (Frame target env vs) cs h)
  | invoke target n slots, _ =>
      if Nat.leb n (length vs) && Nat.leb n slots then
        let args := rev (firstn n vs) ++ repeat unset (slots-n) in
        Some (State (Frame target args []) (Frame next env (skipn n vs) :: cs) h)
      else None
  | ret, [x] =>
      match cs with
      | Frame addr saved st :: rest => Some (State (Frame addr saved (x :: st)) rest h)
      | [] => None
      end
  | _, b :: a :: tail => let! x := binary mx o a b in cont (x :: tail)
  | _, _ => None
  end.

Fixpoint run (p : list op) (mx : N) (fuel : nat) (s : state) : option (N * heap) :=
  match fuel with
  | O => None
  | S n =>
      let '(State (Frame addr env vs) cs h) := s in
      let! o := nth_error p addr in
      match o, cs, vs with
      | ret, [], [num rc] => Some (rc, h)
      | _, _, _ =>
          let! t := step mx o (State (Frame (S addr) env vs) cs h) in run p mx n t
      end
  end.

Fixpoint cellsEqual (xs : list (option N)) (ys : list N) : bool :=
  match xs, ys with
  | [], [] => true
  | Some x :: xs', y :: ys' => (x =? y) && cellsEqual xs' ys'
  | _, _ => false
  end.

Definition checkRun (p : list op) (entry slots : nat) (mx : N) (g : list N)
    (cap : option nat) (rc len off : N) (out : list N) : bool :=
  let n := match cap with None => O | Some k => k end in
  let h : heap := fun b =>
    match b with
    | src => map (@Some N) g
    | dst => repeat (Some 99) n
    | count | offset => [None]
    | _ => []
    end in
  let args := [ptr src; num (N.of_nat (length g));
               ptr (match cap with Some _ => dst | None => null end);
               num (N.of_nat n); ptr count; ptr offset] in
  let env := args ++ repeat unset (slots - length args) in
  match run p mx (100*100)%nat (State (Frame entry env []) [] h) with
  | None => false
  | Some (status, m) => (status =? rc) && cellsEqual (m count) [len] &&
      cellsEqual (m offset) [off] && cellsEqual (m dst) out && cellsEqual (m src) g
  end.
