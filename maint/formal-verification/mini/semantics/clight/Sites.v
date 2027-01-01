(* An arithmetic invariant of ALL reachable Csem expression states. *)
From Stdlib Require Import List Bool.
From compcert Require Import Coqlib AST Integers Values Globalenvs Ctypes Cop
  Smallstep Csyntax Csem.
From compcert Require Cstrategy.
Require Source.
Local Abbreviation g := (globalenv Source.prog).

Definition nonzero v :=
  match v with
  | Vint i => negb (Int.eq i Int.zero)
  | Vlong i => negb (Int64.eq i Int64.zero)
  | _ => false
  end.
Definition divisor a :=
  match a with
  | Esizeof t _ => nonzero (Vptrofs (Ptrofs.repr (sizeof g t)))
  | Eval v _ => nonzero v
  | _ => false
  end.
Definition unsigned_pair a b :=
  match classify_binarith a b with
  | bin_case_i Unsigned | bin_case_l Unsigned => true
  | _ => false
  end.
Definition operator op a b :=
  match op with
  | Oadd => match classify_add a b with
            | add_default => unsigned_pair a b
            | _ => true (* separate pointer obligations *)
            end
  | Osub | Omul | Odiv => unsigned_pair a b
  | Oeq | One | Olt | Ole | Ogt | Oge => true
  | _ => false
  end.
Definition denominator op b :=
  match op with Odiv => divisor b | _ => true end.

Fixpoint checked a :=
  match a with
  | Eval _ _ | Eloc _ _ _ _ | Evar _ _ | Esizeof _ _ => true
  | Evalof x _ | Ederef x _ | Eaddrof x _ | Ecast x _ | Eparen x _ _
  | Eunop Onotbool x _ => checked x
  | Ebinop op x y _ => checked x && checked y &&
      operator op (typeof x) (typeof y) && denominator op y
  | Eassignop Oadd x y _ _ => checked x && checked y &&
      operator Oadd (typeof x) (typeof y)
  | Epostincr Incr x _ => checked x && operator Oadd (typeof x) type_int32s
  | Eseqor x y _ | Eseqand x y _ | Eassign x y _ | Ecomma x y _ =>
      checked x && checked y
  | Ecall x ys _ => checked x && arguments ys
  | _ => false
  end
with arguments xs :=
  match xs with Enil => true | Econs x ys => checked x && arguments ys end.

Fixpoint stmt s :=
  match s with
  | Sskip => true
  | Sdo a | Sreturn (Some a) => checked a
  | Ssequence x y => stmt x && stmt y
  | Sifthenelse a x y => checked a && stmt x && stmt y
  | Swhile a x => checked a && stmt x
  | Sfor x a y z => stmt x && checked a && stmt y && stmt z
  | _ => false
  end.
Definition body (fd : fundef) :=
  match fd with Internal f => stmt (fn_body f) | External _ _ _ _ => true end.
Lemma inventory :
  forallb (fun pair => match snd pair with
    | Gfun fd => body fd | Gvar _ => false end) (prog_defs Source.prog) = true.
Proof. vm_compute. reflexivity. Qed.

(* Replacing a subexpression must not change its type, or lose a known
   nonzero divisor. In particular sizeof reduces to the actual machine word. *)
Definition replaces a b :=
  typeof a = typeof b /\ (divisor a = true -> divisor b = true) /\
  (checked a = true -> checked b = true).
Scheme ctx_ind := Induction for context Sort Prop
  with args_ind := Induction for contextlist Sort Prop.
Combined Scheme contexts from ctx_ind, args_ind.

Lemma plug a b : replaces a b ->
  (forall k k' C, context k k' C -> replaces (C a) (C b)) /\
  (forall k C, contextlist k C -> arguments (C a) = true -> arguments (C b) = true).
Proof.
  intro R. apply contexts; intros; try exact R;
    unfold replaces in *; cbn [typeof divisor checked arguments] in *;
    repeat match goal with H : _ /\ _ |- _ => destruct H end;
    repeat match goal with H : typeof _ = _ |- _ => rewrite H end;
    try destruct op; try destruct id; cbn [denominator checked];
    repeat rewrite andb_true_iff in *; intuition congruence.
Qed.

Lemma inside a :
  (forall k k' C, context k k' C -> checked (C a) = true -> checked a = true) /\
  (forall k C, contextlist k C -> arguments (C a) = true -> checked a = true).
Proof.
  apply contexts; intros; try destruct op; try destruct id;
    cbn [checked arguments] in *; repeat rewrite andb_true_iff in *; intuition congruence.
Qed.

Lemma right a m t b m' : rred g a m t b m' -> replaces a b.
Proof.
  intro E. inv E; unfold replaces; cbn [typeof divisor checked arguments];
    try destruct op; try destruct id; cbn [checked denominator typeof];
    repeat rewrite andb_true_iff; intuition congruence.
Qed.

Fixpoint rest k : Prop :=
  match k with
  | Kstop => True
  | Kdo k | Kreturn k => rest k
  | Kseq s k => stmt s = true /\ rest k
  | Kifthenelse x y k => stmt x = true /\ stmt y = true /\ rest k
  | Kwhile1 a s k | Kwhile2 a s k => checked a = true /\ stmt s = true /\ rest k
  | Kfor2 a x y k | Kfor3 a x y k | Kfor4 a x y k =>
      checked a = true /\ stmt x = true /\ stmt y = true /\ rest k
  | Kcall _ _ C ty k => (forall v, checked (C (Eval v ty)) = true) /\ rest k
  | _ => False
  end.
Definition invariant s :=
  match s with
  | State _ x k _ _ => stmt x = true /\ rest k
  | ExprState _ a k _ _ => checked a = true /\ rest k
  | Callstate fd _ k _ => body fd = true /\ rest k
  | Returnstate _ k _ => rest k
  | Stuckstate => True
  end.
Lemma pop k : rest k -> rest (call_cont k).
Proof. induction k; cbn; intuition. Qed.
Lemma called_in (p : Csyntax.program) v fd :
  forallb (fun pair => match snd pair with
    | Gfun f => body f | Gvar _ => false end) (prog_defs p) = true ->
  Genv.find_funct (globalenv p) v = Some fd -> body fd = true.
Proof.
  intros T L. destruct (Genv.find_funct_inversion p v L) as [i F].
  rewrite forallb_forall in T. exact (T _ F).
Qed.
Lemma preserved s t s' : step g s t s' -> invariant s -> invariant s'.
Proof.
  intros [E|E].
  - inv E; cbn [invariant rest]; intros [A R]; auto.
    + split; [|exact R].
      assert (P : replaces a a') by (inv H; unfold replaces; cbn; auto).
      exact (proj2 (proj2 (proj1 (plug _ _ P) _ _ _ H0)) A).
    + split; [|exact R]. exact (proj2 (proj2 (proj1 (plug _ _ (right _ _ _ _ _ H))
        _ _ _ H0)) A).
    + inv H. split.
      * eapply (called_in Source.prog); [exact inventory|eassumption].
      * split; [|exact R]. intro v.
        refine (proj2 (proj2 (proj1 (plug _ _ _) _ _ _ H0)) A).
        unfold replaces; cbn; intuition congruence.
  - inv E; cbn [invariant rest stmt body]; try destruct b;
      repeat rewrite andb_true_iff; intuition eauto using pop; discriminate.
Qed.

Theorem reachable args m s t :
  star step g (Callstate (Internal Source.f_pcre2_mini_convert) args Kstop m) t s ->
  invariant s.
Proof.
  intro S. remember (Callstate (Internal Source.f_pcre2_mini_convert) args Kstop m) as x.
  assert (H : invariant x) by (subst; split; [vm_compute; reflexivity|exact I]).
  clear Heqx. induction S; eauto using preserved.
Qed.

Theorem arithmetic_site args m t f k e m' K C op x y ty :
  star step g (Callstate (Internal Source.f_pcre2_mini_convert) args Kstop m) t
    (ExprState f (C (Ebinop op x y ty)) k e m') ->
  context K RV C ->
  operator op (typeof x) (typeof y) = true /\ denominator op y = true.
Proof.
  intros P H. pose proof (proj1 (inside _) _ _ _ H (proj1 (reachable _ _ _ _ P))) as A.
  cbn [checked] in A. repeat rewrite andb_true_iff in A. tauto.
Qed.
Print Assumptions arithmetic_site.

(* A flat memory injection also relates Vundef to a defined integer. Exclude
   that loophole for this API: the outer frame cannot fall off the end. *)
Fixpoint ending s : Prop :=
  match s with
  | Ssequence _ y => ending y
  | Sreturn (Some _) => True
  | _ => False
  end.
Definition status_type f := fn_return f = type_int32s.
Fixpoint pending f k (tail : Prop) : Prop :=
  match k with
  | Kstop => status_type f /\ tail
  | Kseq s k => pending f k (ending s \/ tail)
  | Kreturn k => pending f k True
  | Kcall caller _ _ _ k => pending caller k False
  | Kdo k | Kifthenelse _ _ k | Kwhile1 _ _ k | Kwhile2 _ _ k
  | Kdowhile1 _ _ k | Kdowhile2 _ _ k | Kfor2 _ _ _ k | Kfor3 _ _ _ k
  | Kfor4 _ _ _ k | Kswitch1 _ k | Kswitch2 k => pending f k tail
  end.
Definition boundary k (answer other : Prop) :=
  match k with
  | Kstop => answer
  | Kcall f _ _ _ k => pending f k False
  | _ => other
  end.
Definition control s :=
  match s with
  | State f s k _ _ => pending f k (ending s)
  | ExprState f _ k _ _ => pending f k False
  | Callstate fd _ k _ => boundary k (fd = Internal Source.f_pcre2_mini_convert) False
  | Returnstate v k _ => boundary k (v <> Vundef) True
  | Stuckstate => True
  end.
Lemma weaken f k : forall a b : Prop, (a -> b) -> pending f k a -> pending f k b.
Proof.
  induction k; cbn; intros; auto; try tauto.
  all: eapply IHk; [|eassumption]; tauto.
Qed.
Lemma cast_defined v ty m :
  sem_cast v ty type_int32s m <> Some Vundef.
Proof.
  destruct ty; try destruct f; destruct v; unfold sem_cast; simpl; try discriminate.
  all: destruct (intsize_eq I32 IBool); [discriminate|].
  all: first [destruct (cast_float_int Signed f) | destruct (cast_single_int Signed f)];
    discriminate.
Qed.
Lemma finish f k v ty m r :
  sem_cast v ty (fn_return f) m = Some r ->
  forall tail, pending f k tail -> boundary (call_cont k) (r <> Vundef) True.
Proof.
  intro C. assert (D : status_type f -> r <> Vundef).
  { unfold status_type. intros F E. rewrite F,E in C. exact (cast_defined _ _ _ C). }
  induction k; cbn; intros; eauto; try tauto.
  destruct k; cbn in *; tauto.
Qed.
Lemma control_step s t s' : step g s t s' -> invariant s -> control s -> control s'.
Proof.
  intros [E|E].
  - inv E; cbn [control pending boundary]; auto.
  - inv E; cbn [invariant stmt rest control pending ending]; intros A P;
      try solve [exact P | exact I | intuition discriminate].
    all: try solve [match goal with H : _ \/ _ |- _ =>
      destruct H; subst; cbn [ending] in P; (eapply weaken; [|exact P]; tauto) end].
    all: try solve [eapply weaken; [|exact P]; tauto].
    all: try solve [eapply finish; eassumption].
    all: try solve [destruct k; cbn [boundary pending is_call_cont] in *;
      intuition discriminate].
    all: destruct k; cbn [boundary pending] in *; try contradiction; try exact P.
    injection P as P. subst. split; [reflexivity|exact I].
Qed.
Theorem return_defined args m t v mf :
  star Cstrategy.step g (Callstate (Internal Source.f_pcre2_mini_convert) args Kstop m) t
    (Returnstate v Kstop mf) -> v <> Vundef.
Proof.
  assert (R : forall s t s', star step g s t s' ->
    invariant s -> control s -> invariant s' /\ control s').
  { induction 1; eauto using preserved, control_step. }
  intro P. change (control (Returnstate v Kstop mf)).
  refine (proj2 (R (Callstate (Internal Source.f_pcre2_mini_convert) args Kstop m)
    t _ _ _ _)).
  - clear R. induction P; [constructor|].
    apply plus_star. eapply plus_star_trans;
      [eapply Cstrategy.step_simulation; exact H|exact IHP|exact H0].
  - split; [vm_compute; reflexivity|exact I].
  - reflexivity.
Qed.
