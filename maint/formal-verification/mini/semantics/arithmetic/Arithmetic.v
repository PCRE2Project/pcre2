From Stdlib Require Import ZArith List Lia.
From compcert Require Import Coqlib Integers Values AST Maps Memory Events
  Ctypes Cop Csyntax Csyntaxdefs Csem Cstrategy.
Require Import Checks.
Import ListNotations.
Local Open Scope Z_scope.

Definition integer_type (t : type) :=
  match t with Tint _ _ _ => true | _ => false end.

(* 1B: side conditions on the original tree. CompCert already rejects
   division by zero and INT_MIN / -1 in sem_binary_operation. *)
Definition side (op : binary_operation) (a b : expr) (x y : val) : Prop :=
  match classify_binarith (typeof a) (typeof b), x, y with
  | bin_case_i sg, Vint i, Vint j =>
      match op with
      | Oadd => sg = Unsigned \/ fits (Int.signed i + Int.signed j)
      | Osub => sg = Unsigned \/ fits (Int.signed i - Int.signed j)
      | Omul => sg = Unsigned \/ fits (Int.signed i * Int.signed j)
      | Odiv => True
      | _ => False
      end
  | _, _, _ => False
  end.

(* Why the side conditions suffice. In particular the division case uses
   CompCert's own exceptional-pair test, not an extra range check. *)
Lemma quotient_range i j
    (D : (Int.eq j Int.zero ||
          Int.eq i (Int.repr Int.min_signed) && Int.eq j Int.mone)%bool = false) :
    Int.signed j <> 0 /\ fits (Int.signed i ÷ Int.signed j).
Proof.
  assert (N : Int.signed j <> 0).
  { intro H. apply (f_equal Int.repr) in H. rewrite Int.repr_signed in H.
    change (j = Int.zero) in H. rewrite H, Int.eq_true in D. discriminate. }
  split; [exact N |]. pose proof (Int.signed_range i) as R.
  change (-2147483648 <= Int.signed i <= 2147483647) in R.
  change (-2147483648 <= Int.signed i ÷ Int.signed j <= 2147483647).
  destruct (zeq (Int.signed j) 1) as [P|P].
  { rewrite P, Z.quot_1_r. exact R. }
  destruct (zeq (Int.signed j) (-1)) as [M|M].
  { assert (I : Int.signed i <> Int.min_signed).
    { intro H. apply (f_equal Int.repr) in H, M.
      rewrite Int.repr_signed in H, M. change (j = Int.mone) in M.
      rewrite H, M, !Int.eq_true in D. destruct (Int.eq _ Int.zero); discriminate. }
    change (Int.signed i <> -2147483648) in I.
    rewrite M, (Z.quot_opp_r _ 1) by lia. rewrite Z.quot_1_r. lia. }
  assert (Q : Z.abs (Int.signed i ÷ Int.signed j) <= 2147483647).
  { rewrite <- Z.quot_abs by exact N. apply Z.quot_le_upper_bound; lia. }
  lia.
Qed.

Definition number sg := match sg with Signed => Int.signed | Unsigned => Int.unsigned end.
Definition interpret sg z := match sg with Signed => z | Unsigned => z mod Int.modulus end.

Definition arithmetic_result op sg i j v :=
    exists k, v = Vint k /\
      let x := number sg i in let y := number sg j in
      match op with
      | Oadd => number sg k = interpret sg (x + y)
      | Osub => number sg k = interpret sg (x - y)
      | Omul => number sg k = interpret sg (x * y)
      | Odiv => y <> 0 /\ number sg k = interpret sg
                  (match sg with Signed => x ÷ y | Unsigned => x / y end)
      | _ => False
      end.

Theorem exact_result ce m op a b i j sg v
    (C : classify_binarith (typeof a) (typeof b) = bin_case_i sg)
    (S : side op a b (Vint i) (Vint j))
    (B : sem_binary_operation ce op (Vint i) (typeof a) (Vint j) (typeof b) m = Some v) :
    arithmetic_result op sg i j v.
Proof.
  unfold arithmetic_result.
  unfold side in S. rewrite C in S.
  assert (T : classify_add (typeof a) (typeof b) = add_default /\
              classify_sub (typeof a) (typeof b) = sub_default /\
              sem_cast (Vint i) (typeof a) (Tint I32 sg noattr) m = Some (Vint i) /\
              sem_cast (Vint j) (typeof b) (Tint I32 sg noattr) m = Some (Vint j)).
  { clear S B. destruct (typeof a) as [|[] []|[]|[]| | | | |],
                        (typeof b) as [|[] []|[]|[]| | | | |]; try discriminate;
      repeat split; reflexivity. }
  destruct T as [A [U [L R]]].
  destruct op; try contradiction; cbn [sem_binary_operation] in B;
    unfold sem_add, sem_sub, sem_mul, sem_div in B; rewrite ?A, ?U in B;
    unfold sem_binarith in B; rewrite C in B; cbn [binarith_type] in B;
    rewrite L, R in B.
  all: try solve [
    injection B as <-; eexists; split; [reflexivity |];
    destruct sg; cbn [number interpret];
    [destruct S as [F|F]; [discriminate |];
     rewrite ?Int.add_signed, ?Int.sub_signed, ?Int.mul_signed; apply Int.signed_repr; exact F
    | apply Int.unsigned_repr_eq]].
  destruct sg; [destruct (_ || _)%bool eqn:D in B | destruct (Int.eq j Int.zero) eqn:D in B];
    try discriminate.
  all: injection B as <-; eexists; split; [reflexivity |].
  - destruct (quotient_range _ _ D) as [N F]. split; [exact N | apply Int.signed_repr; exact F].
  - split; [|apply Int.unsigned_repr_eq]. intro H.
    apply (f_equal Int.repr) in H. rewrite Int.repr_unsigned in H.
    change (j = Int.zero) in H. rewrite H, Int.eq_true in D. discriminate.
Qed.

Definition locals := ident -> option int.
Definition closed : locals := fun _ => None.

Section Analysis.
Variable ge : genv.
Variable m : mem.
Variable rho : locals.

Inductive safe : expr -> val -> Prop :=
| safe_const i t :
    integer_type t = true ->
    safe (Eval (Vint i) t) (Vint i)
| safe_local id i :
    rho id = Some i ->
    safe (Evalof (Evar id tint) tint) (Vint i)
| safe_cast a t x v :
    safe a x -> integer_type t = true ->
    sem_cast x (typeof a) t m = Some v ->
    safe (Ecast a t) v
| safe_binary op a b t x y v :
    safe a x -> safe b y -> side op a b x y ->
    sem_binary_operation ge op x (typeof a) y (typeof b) m = Some v ->
    safe (Ebinop op a b t) v
| safe_skip a b t x :
    safe a x -> bool_val x (typeof a) m = Some false ->
    safe (Eseqand a b t) (Vint Int.zero)
| safe_take a b t x y v :
    safe a x -> bool_val x (typeof a) m = Some true ->
    safe b y -> sem_cast y (typeof b) type_bool m = Some v ->
    safe (Eseqand a b t) v
| safe_select a b c t x (d : bool) y v :
    safe a x -> bool_val x (typeof a) m = Some d ->
    safe (if d then b else c) y ->
    sem_cast y (typeof (if d then b else c)) t m = Some v ->
    safe (Econdition a b c t) v.

(* 1A: emit checks before a result can be consumed or discarded. *)
Definition instrument op a b x y (q : plan) :=
  match classify_binarith (typeof a) (typeof b), x, y with
  | bin_case_i Signed, Vint i, Vint j =>
      match op with
      | Oadd => CheckSigned (Int.signed i + Int.signed j) q
      | Osub => CheckSigned (Int.signed i - Int.signed j) q
      | Omul => CheckSigned (Int.signed i * Int.signed j) q
      | Odiv => q
      | _ => Stop
      end
  | bin_case_i Unsigned, Vint _, Vint _ =>
      match op with Oadd | Osub | Omul | Odiv => q | _ => Stop end
  | _, _, _ => Stop
  end.

Lemma instrument_correct op a b x y q v :
    run (instrument op a b x y q) = Some v <->
    side op a b x y /\ run q = Some v.
Proof.
  unfold instrument, side.
  destruct (classify_binarith _ _) as [[]| | | |], x, y;
    try solve [split; [discriminate | intros [H _]; contradiction]].
  all: destruct op; try rewrite run_check; cbn [run]; intuition congruence.
Qed.

Fixpoint translate (a : expr) : plan :=
  match a with
  | Eval (Vint i) t => if integer_type t then Give (Vint i) else Stop
  | Evalof (Evar id u) t =>
      if type_eq u tint then
        if type_eq t tint then
          match rho id with Some i => Give (Vint i) | None => Stop end
        else Stop
      else Stop
  | Ecast b t =>
      if integer_type t then
        bind (translate b) (fun x => lift (sem_cast x (typeof b) t m))
      else Stop
  | Ebinop op b c _ =>
      bind (translate b) (fun x => bind (translate c) (fun y =>
        instrument op b c x y
          (lift (sem_binary_operation ge op x (typeof b) y (typeof c) m))))
  | Eseqand b c _ =>
      bind (translate b) (fun x =>
        match bool_val x (typeof b) m with
        | Some true => bind (translate c) (fun y => lift (sem_cast y (typeof c) type_bool m))
        | Some false => Give (Vint Int.zero)
        | None => Stop
        end)
  | Econdition b c d t =>
      bind (translate b) (fun x =>
        match bool_val x (typeof b) m with
        | Some true => bind (translate c) (fun y => lift (sem_cast y (typeof c) t m))
        | Some false => bind (translate d) (fun y => lift (sem_cast y (typeof d) t m))
        | None => Stop
        end)
  | _ => Stop
  end.

Theorem translate_correct a v : run (translate a) = Some v <-> safe a v.
Proof.
  split.
  - revert v. induction a; intros w H; cbn [translate] in H; try discriminate.
    + destruct v; try discriminate. destruct (integer_type ty) eqn:T; try discriminate.
      injection H as <-. constructor; exact T.
    + destruct a; try discriminate.
      repeat match type of H with
      | context [type_eq ?a ?b] => destruct (type_eq a b); [subst | discriminate]
      end.
      destruct (rho _) eqn:R; [|discriminate]. injection H as <-. constructor; exact R.
    + apply run_bind in H as [x [A H]]. apply run_bind in H as [y [B H]].
      apply instrument_correct in H as [S H]. rewrite run_lift in H.
      eapply safe_binary; eauto.
    + destruct (integer_type ty) eqn:T; [|discriminate].
      apply run_bind in H as [x [A H]]. rewrite run_lift in H. eapply safe_cast; eauto.
    + apply run_bind in H as [x [A H]].
      destruct (bool_val _ _ _) as [[]|] eqn:B; try discriminate.
      * apply run_bind in H as [y [C H]]. rewrite run_lift in H. eapply safe_take; eauto.
      * injection H as <-. eapply safe_skip; eauto.
    + apply run_bind in H as [x [A H]].
      destruct (bool_val _ _ _) as [[]|] eqn:B; try discriminate;
        apply run_bind in H as [y [C H]]; rewrite run_lift in H.
      all: eapply safe_select; [eauto | exact B | eauto | exact H].
  - intro H. induction H; cbn [translate].
    + rewrite H. reflexivity.
    + destruct (type_eq tint tint); [rewrite H; reflexivity | contradiction].
    + rewrite H0. apply run_bind. exists x. rewrite run_lift. auto.
    + apply run_bind. exists x. split; [assumption | apply run_bind].
      exists y. rewrite instrument_correct, run_lift. auto.
    + apply run_bind. exists x. rewrite H0. auto.
    + apply run_bind. exists x. rewrite H0. split; [assumption | apply run_bind].
      exists y. rewrite run_lift. auto.
    + apply run_bind. exists x. rewrite H0. split; [assumption |].
      destruct d; apply run_bind; exists y; rewrite run_lift; auto.
Qed.

Corollary checked_binary op a b t v
    (H : run (translate (Ebinop op a b t)) = Some v) :
    exists i j sg, safe a (Vint i) /\ safe b (Vint j) /\
      classify_binarith (typeof a) (typeof b) = bin_case_i sg /\
      arithmetic_result op sg i j v.
Proof.
  cbn [translate] in H. apply run_bind in H as [x [A H]].
  apply run_bind in H as [y [B H]]. apply instrument_correct in H as [S H].
  rewrite run_lift in H. pose proof S as T. unfold side in T.
  destruct (classify_binarith _ _) eqn:C; try contradiction.
  destruct x, y; try contradiction.
  do 3 eexists. split; [apply translate_correct; exact A |].
  split; [apply translate_correct; exact B |].
  split; [reflexivity | exact (exact_result _ _ _ _ _ _ _ _ _ C S H)].
Qed.

(* Sequence expression statements before a single value return. *)
Inductive returns (t : type) : statement -> val -> Prop :=
| returns_value a x v :
    integer_type t = true -> safe a x -> sem_cast x (typeof a) t m = Some v ->
    returns t (Sreturn (Some a)) v
| returns_after a s x v :
    safe a x -> returns t s v -> returns t (Ssequence (Sdo a) s) v.

Fixpoint body (t : type) (s : statement) : plan :=
  match s with
  | Sreturn (Some a) =>
      if integer_type t then
        bind (translate a) (fun x => lift (sem_cast x (typeof a) t m))
      else Stop
  | Ssequence (Sdo a) rest => bind (translate a) (fun _ => body t rest)
  | _ => Stop
  end.

Theorem body_correct t s v : run (body t s) = Some v <-> returns t s v.
Proof.
  split.
  - induction s; cbn [body]; intro H; try discriminate.
    + destruct s1; try discriminate.
      apply run_bind in H as [x [A S]]. apply translate_correct in A.
      eapply returns_after; eauto.
    + destruct o; try discriminate. destruct (integer_type t) eqn:T; try discriminate.
      apply run_bind in H as [x [A S]]. apply translate_correct in A.
      rewrite run_lift in S. eapply returns_value; eauto.
  - intro H. induction H; cbn [body].
    + rewrite H. apply run_bind. exists x. rewrite translate_correct, run_lift. auto.
    + apply run_bind. exists x. rewrite translate_correct. auto.
Qed.

Theorem certificate_correct t s v :
    (exists cert, validate (body t s) cert = Some v) <-> returns t s v.
Proof. rewrite validator_correct, body_correct. reflexivity. Qed.

Variable e : env.
Definition realized :=
  forall id i, rho id = Some i ->
  exists b, PTree.get id e = Some (b, tint) /\
            Mem.loadv Mint32 m (Vptr b Ptrofs.zero) = Some (Vint i).
Hypothesis R : realized.

(* The residual expression can change under && and ?: . Preserve its
   type for the operator or cast at the next level of the derivation. *)
Lemma residual a v (A : safe a v) :
    exists r, typeof r = typeof a /\ eval_expr ge e m RV a E0 m r /\
              eval_simple_rvalue ge e m r v.
Proof.
  induction A.
  - eexists. split; [reflexivity | split; constructor].
  - destruct (R _ _ H) as [b [B L]].
    exists (Evalof (Evar id tint) tint). split; [reflexivity | split].
    + apply eval_valof; [reflexivity | constructor].
    + eapply esr_rvalof; [apply esl_var_local; exact B | reflexivity | reflexivity |].
      eapply deref_loc_value; [reflexivity | reflexivity | exact L].
  - destruct IHA as [r [T [E V]]].
    exists (Ecast r t). split; [reflexivity | split].
    + apply eval_cast. exact E.
    + eapply esr_cast; [exact V | rewrite T; assumption].
  - destruct IHA1 as [r [T [E V]]], IHA2 as [s [U [F W]]].
    exists (Ebinop op r s t). split; [reflexivity | split].
    + eapply eval_binop with (t1 := E0) (t2 := E0); eauto.
    + eapply esr_binop; [exact V | exact W | rewrite T, U; assumption].
  - destruct IHA as [r [_ [E V]]].
    exists (Eval (Vint Int.zero) t). split; [reflexivity | split; [|constructor]].
    eapply eval_seqand_false; eauto.
  - destruct IHA1 as [r [_ [E V]]], IHA2 as [s [_ [F W]]].
    exists (Eval v t). split; [reflexivity | split; [|constructor]].
    eapply eval_seqand_true with (t1 := E0) (t2 := E0); eauto.
  - destruct IHA1 as [r [_ [E V]]], IHA2 as [s [_ [F W]]].
    exists (Eval v t). split; [reflexivity | split; [|constructor]].
    eapply eval_condition with (t1 := E0) (t2 := E0) (b := d); eauto.
Qed.

Theorem safe_execution a v (A : safe a v) : eval_expression ge e m a E0 m v.
Proof.
  destruct (residual _ _ A) as [r [_ [E V]]]. econstructor; eauto.
Qed.

Theorem returns_execution t s v (A : returns t s v) :
    exists out, exec_stmt ge e m s E0 m out /\ outcome_result_value out t v m.
Proof.
  induction A.
  - exists (Out_return (Some (x, typeof a))). split.
    + apply exec_Sreturn_some. apply safe_execution. assumption.
    + destruct t; try discriminate; cbn; split; [discriminate | assumption].
  - destruct IHA as [out [S O]]. exists out. split; [|exact O].
    eapply exec_Sseq_1 with (t1 := E0) (t2 := E0); [|exact S].
    eapply exec_Sdo. apply safe_execution. exact H.
Qed.
End Analysis.

Theorem closed_call ge m f v
    (P : fn_params f = []) (L : fn_vars f = [])
    (A : returns ge m closed (fn_return f) (fn_body f) v) :
    eval_funcall ge m (Internal f) [] E0 m v.
Proof.
  assert (R : realized m closed empty_env) by (intros id i H; discriminate).
  destruct (returns_execution _ _ _ _ R _ _ _ A) as [out [S O]].
  eapply eval_funcall_internal with (e := empty_env) (m1 := m) (m2 := m) (m3 := m).
  - rewrite P, L. constructor.
  - rewrite P, L. constructor.
  - rewrite P. constructor.
  - exact S.
  - exact O.
  - reflexivity.
Qed.
