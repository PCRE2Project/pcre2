From Stdlib Require Import List ZArith Lia.
From compcert Require Import Coqlib Integers Values AST Maps Memory Events
  Ctypes Cop Csyntax Csyntaxdefs Csem Cstrategy.
Require Import Source Checks Arithmetic.
Import ListNotations.
Local Open Scope Z_scope.

Section Canaries.
Variable ge : genv.
Variable m : mem.

Definition code (f : function) := body ge m closed (fn_return f) (fn_body f).

Definition verified (f : function) cert z :=
  let v := Vint (Int.repr z) in
  validate (code f) cert = Some v /\
  run (code f) = Some v /\
  returns ge m closed (fn_return f) (fn_body f) v /\
  eval_funcall ge m (Internal f) [] E0 m v.

Lemma verify f cert z (P : fn_params f = []) (L : fn_vars f = [])
    (W : match validate (code f) cert with
         | Some (Vint w) => Int.eq w (Int.repr z)
         | _ => false
         end = true) :
    verified f cert z.
Proof.
  assert (C : validate (code f) cert = Some (Vint (Int.repr z))).
  { destruct (validate (code f) cert) as [[]|]; try discriminate.
    apply Int.same_if_eq in W. rewrite W. reflexivity. }
  pose proof (proj1 (validator_correct _ _) (ex_intro _ _ C)) as A.
  pose proof (proj1 (body_correct _ _ _ _ _ _) A) as B.
  split; [exact C | split; [exact A | split; [exact B |]]].
  apply closed_call; assumption.
Qed.

Definition rejected (f : function) :=
  run (code f) = None /\
  (forall cert, validate (code f) cert = None) /\
  (forall v, ~returns ge m closed (fn_return f) (fn_body f) v).

Lemma reject f (N : run (code f) = None) : rejected f.
Proof.
  split; [exact N | split].
  - intro cert. destruct (validate (code f) cert) as [v|] eqn:C; [|reflexivity].
    pose proof (proj1 (validator_correct _ _) (ex_intro _ _ C)). congruence.
  - intros v A. apply body_correct in A. unfold code in N. congruence.
Qed.

Example at_limit : verified f_boundary [Int.repr 2147483647] 2147483647.
Proof. apply verify; reflexivity. Qed.
Example discarded : verified f_discarded [Int.repr 2147483647] 7.
Proof. apply verify; reflexivity. Qed.
Example overflow : rejected f_overflow.
Proof. apply reject. reflexivity. Qed.
Example divide_zero : rejected f_divide.
Proof. apply reject. reflexivity. Qed.
Example divide_min : rejected f_quotient.
Proof. apply reject. reflexivity. Qed.
Example unsigned_wrap : verified f_wrap [] 0.
Proof. apply verify; reflexivity. Qed.
Example guard : verified f_guarded [] 0.
Proof. apply verify; reflexivity. Qed.
Example changed_guard : rejected f_eager.
Proof. apply reject. reflexivity. Qed.
Example selected : verified f_selected [] 4.
Proof. apply verify; reflexivity. Qed.
Example chain : verified f_chain [Int.repr 6; Int.repr 18] 18.
Proof. apply verify; reflexivity. Qed.
Example hidden : rejected f_hidden.
Proof. apply reject. reflexivity. Qed.
Example sign_extension : verified f_sign_extend [Int.repr (-3); Int.one] 1.
Proof. apply verify; reflexivity. Qed.
Example promoted : verified f_promoted [Int.repr 2147450880] 2147450880.
Proof. apply verify; reflexivity. Qed.
Example unsafe_promotion : rejected f_too_large.
Proof. apply reject. reflexivity. Qed.
Example explicit_unsigned : verified f_widened [] 2147516415.
Proof. apply verify; reflexivity. Qed.

Example bad_certificates :
    validate (code f_chain) [Int.repr 18; Int.repr 6] = None /\
    validate (code f_overflow) (suggest (code f_overflow)) = None /\
    validate (code f_discarded) [] = None /\
    validate (code f_guarded) [Int.zero] = None.
Proof. repeat split; reflexivity. Qed.

(* In the unstrengthened semantics, the very same overflow returns 7. *)
Example raw_overflow :
    eval_funcall ge m (Internal f_overflow) [] E0 m (Vint (Int.repr 7)).
Proof.
  eapply eval_funcall_internal with (e := empty_env) (m1 := m) (m2 := m) (m3 := m).
  - constructor.
  - constructor.
  - constructor.
  - eapply exec_Sseq_1 with (t1 := E0) (t2 := E0).
    + eapply exec_Sdo with (v := Vint (Int.add (Int.repr 2147483647) Int.one)).
      econstructor.
      * eapply eval_binop with (t1 := E0) (t2 := E0); constructor.
      * eapply esr_binop; [apply esr_val | apply esr_val | reflexivity].
    + apply exec_Sreturn_some. econstructor; constructor.
  - split; [discriminate | reflexivity].
  - reflexivity.
Qed.

(* Even without our extra checks there is no big-step call derivation
   through the discarded division: sem_binary_operation returns None. *)
Example raw_division t m' v : ~eval_funcall ge m (Internal f_divide) [] t m' v.
Proof.
  intro C. inversion C; subst; clear C.
  match goal with H : exec_stmt _ _ _ _ _ _ _ |- _ =>
    cbn [f_divide fn_body] in H; inversion H; subst; clear H
  end.
  all: repeat match goal with
    | H : exec_stmt _ _ _ (Sdo _) _ _ _ |- _ => inversion H; subst; clear H
    | H : eval_expression _ _ _ _ _ _ _ |- _ => inversion H; subst; clear H
    | H : eval_expr _ _ _ _ _ _ _ _ |- _ => inversion H; subst; clear H
    | H : eval_simple_rvalue _ _ _ _ _ |- _ => inversion H; subst; clear H
    end; discriminate.
Qed.
End Canaries.

(* Two functions with a real parameter, not a substitution into a
   hand-written tree. Its stack slot is allocated, written and freed. *)
Definition argument (x : int) : locals :=
  fun id => if peq id _x then Some x else None.

Lemma one_argument ge m f x v
    (P : fn_params f = [(_x, tint)]) (L : fn_vars f = [])
    (A : forall m', returns ge m' (argument x) (fn_return f) (fn_body f) v) :
    exists m', eval_funcall ge m (Internal f) [Vint x] E0 m' v.
Proof.
  destruct (Mem.alloc m 0 4) as [m1 b] eqn:B.
  assert (W : Mem.valid_access m1 Mint32 b 0 Freeable).
  { eapply Mem.valid_access_alloc_same; [exact B | lia | simpl; lia | exists 0; reflexivity]. }
  destruct (Mem.valid_access_store _ _ _ _ (Vint x)
    (Mem.valid_access_freeable_any _ _ _ _ Writable W)) as [m2 S].
  pose proof (Mem.store_valid_access_1 _ _ _ _ _ _ S _ _ _ _ W) as [F _].
  destruct (Mem.range_perm_free m2 b 0 4 F) as [m3 D].
  set (e := PTree.set _x (b, tint) empty_env).
  assert (R : realized m2 (argument x) e).
  { intros id i H. unfold argument in H.
    destruct (peq id _x); [subst id | discriminate]. injection H as <-.
    exists b. split; [apply PTree.gss | exact (Mem.load_store_same _ _ _ _ _ _ S)]. }
  destruct (returns_execution _ _ _ _ R _ _ _ (A m2)) as [out [E O]].
  exists m3. eapply eval_funcall_internal with (e := e) (m1 := m1) (m2 := m2) (m3 := m2).
  - rewrite P, L. constructor; [intro H; inversion H | constructor].
  - rewrite P, L. econstructor; [exact B | constructor].
  - rewrite P. econstructor.
    + apply PTree.gss.
    + eapply assign_loc_value; [reflexivity | reflexivity | exact S].
    + constructor.
  - exact E.
  - exact O.
  - change (Mem.free_list m2 [(b, 0, 4)] = Some m3).
    cbn [Mem.free_list]. rewrite D. reflexivity.
Qed.

Definition increment_plan ge m x :=
  body ge m (argument x) (fn_return f_increment) (fn_body f_increment).

Theorem increment_exact ge m x v :
    run (increment_plan ge m x) = Some v <->
    Int.signed x < Int.max_signed /\ v = Vint (Int.add x Int.one).
Proof.
  change (increment_plan ge m x) with
    (CheckSigned (Int.signed x + 1) (Give (Vint (Int.add x Int.one)))).
  rewrite run_check. unfold fits. cbn [run].
  pose proof (Int.signed_range x). split.
  - intros [F E]. split; [lia | congruence].
  - intros [F ->]. split; [lia | reflexivity].
Qed.

Theorem increment_correct ge m x (H : Int.signed x < Int.max_signed) :
    exists m' y, eval_funcall ge m (Internal f_increment) [Vint x] E0 m' (Vint y)
              /\ Int.signed y = Int.signed x + 1.
Proof.
  assert (A : forall m', returns ge m' (argument x) (fn_return f_increment)
    (fn_body f_increment) (Vint (Int.add x Int.one))).
  { intro m'. apply body_correct. apply increment_exact. auto. }
  destruct (one_argument ge m f_increment x _ eq_refl eq_refl A) as [m' E].
  exists m', (Int.add x Int.one). split; [exact E |].
  rewrite Int.add_signed. change (Int.signed Int.one) with 1.
  apply Int.signed_repr. pose proof (Int.signed_range x). lia.
Qed.

Definition guarded_result x :=
  if Int.eq x Int.zero then Int.zero else Int.divs (Int.repr 12) x.

Theorem guarded_correct ge m x :
    exists m', eval_funcall ge m (Internal f_gated) [Vint x] E0 m' (Vint (guarded_result x)).
Proof.
  apply one_argument; try reflexivity. intro m'.
  eapply returns_value with (x := Vint (guarded_result x)); try reflexivity.
  assert (X : safe ge m' (argument x) (Evalof (Evar _x tint) tint) (Vint x)).
  { apply safe_local. reflexivity. }
  unfold guarded_result. destruct (Int.eq x Int.zero) eqn:Z.
  - eapply safe_select with (d := false) (x := Vint x) (y := Vint Int.zero).
    + exact X.
    + change (Some (negb (Int.eq x Int.zero)) = Some false). rewrite Z. reflexivity.
    + constructor. reflexivity.
    + reflexivity.
  - eapply safe_select with (d := true) (x := Vint x) (y := Vint (Int.divs (Int.repr 12) x)).
    + exact X.
    + change (Some (negb (Int.eq x Int.zero)) = Some true). rewrite Z. reflexivity.
    + eapply safe_binary; [constructor; reflexivity | exact X | exact I |].
      change ((if (Int.eq x Int.zero || false)%bool then None
               else Some (Vint (Int.divs (Int.repr 12) x))) =
              Some (Vint (Int.divs (Int.repr 12) x))).
      rewrite Z. reflexivity.
    + reflexivity.
Qed.
