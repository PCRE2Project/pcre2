(* A silent terminating Clight2 execution is the only maximal execution.
   This argument is independent of the converter and the target widths. *)
From compcert Require Import Coqlib Integers AST Values Events Memory Smallstep
  Ctypes Cop Clight ClightBigstep.

Section Unique.
Variable g : genv.

Lemma read_unique ty m b o bf v w :
  deref_loc ty m b o bf v -> deref_loc ty m b o bf w -> v = w.
Proof.
  intros A B. inv A; inv B; try congruence.
  match goal with X : load_bitfield _ _ _ _ _ _ _ _,
                  Y : load_bitfield _ _ _ _ _ _ _ _ |- _ =>
    inv X; inv Y; congruence end.
Qed.

Lemma write_unique ty m b o bf v m1 m2 :
  assign_loc g ty m b o bf v m1 -> assign_loc g ty m b o bf v m2 -> m1 = m2.
Proof.
  intros A B. inv A; inv B; try congruence.
  match goal with X : store_bitfield _ _ _ _ _ _ _ _ _ _,
                  Y : store_bitfield _ _ _ _ _ _ _ _ _ _ |- _ =>
    inv X; inv Y; congruence end.
Qed.

Lemma expr_unique e le m :
  (forall a v, eval_expr g e le m a v ->
     forall w, eval_expr g e le m a w -> v = w) /\
  (forall a b o bf, eval_lvalue g e le m a b o bf ->
     forall c p cf, eval_lvalue g e le m a c p cf -> (b,o,bf) = (c,p,cf)).
Proof.
  apply eval_expr_lvalue_ind; intros; match goal with
  | H : eval_expr _ _ _ _ _ ?w |- _ = ?w => inv H
  | H : eval_lvalue _ _ _ _ _ ?c ?p ?cf |- _ = (?c,?p,?cf) => inv H
  end; try congruence;
  try solve [match goal with H : eval_lvalue _ _ _ _ _ _ _ _ |- _ =>
    solve [inversion H] end].
  all: repeat match goal with
    | IH : forall w, eval_expr _ _ _ _ ?a w -> ?v = w,
      H : eval_expr _ _ _ _ ?a ?w |- _ =>
      let E := fresh in pose proof (IH w H) as E; clear H
    | IH : forall c p cf, eval_lvalue _ _ _ _ ?a c p cf -> _,
      H : eval_lvalue _ _ _ _ ?a ?c ?p ?cf |- _ =>
      let E := fresh in pose proof (IH c p cf H) as E; clear H; inv E
    end; try congruence; try solve [eapply read_unique; eassumption].
Qed.

Lemma args_unique e le m al tys vs :
  eval_exprlist g e le m al tys vs ->
  forall ws, eval_exprlist g e le m al tys ws -> vs = ws.
Proof.
  induction 1; intros ws B; inv B; auto.
  f_equal; auto. match goal with
  | X : eval_expr _ _ _ _ ?a _, Y : eval_expr _ _ _ _ ?a _ |- _ =>
    pose proof (proj1 (expr_unique e le m) _ _ X _ Y); congruence end.
Qed.

Lemma alloc_unique e m vars f u :
  alloc_variables g e m vars f u ->
  forall h v, alloc_variables g e m vars h v -> (f,u) = (h,v).
Proof.
  induction 1; intros h v B; inv B; auto.
  match goal with X : Mem.alloc ?m ?i ?n = _, Y : Mem.alloc ?m ?i ?n = _ |- _ =>
    rewrite X in Y; inv Y; auto end.
Qed.

Lemma silent_unique s x t y :
  step2 g s E0 x -> step2 g s t y -> t = E0 /\ x = y.
Proof.
  intros A B. inv A; inv B; try solve [split; reflexivity];
    try contradiction; try congruence.
  all: try solve [match goal with H : _ \/ _ |- _ => destruct H; congruence end].
  all: repeat match goal with
    | X : eval_expr _ ?e ?le ?m ?a _, Y : eval_expr _ ?e ?le ?m ?a _ |- _ =>
      pose proof (proj1 (expr_unique e le m) _ _ X _ Y); clear X Y; subst
    | X : eval_lvalue _ ?e ?le ?m ?a _ _ _, Y : eval_lvalue _ ?e ?le ?m ?a _ _ _ |- _ =>
      let E := fresh in pose proof (proj2 (expr_unique e le m) _ _ _ _ X _ _ _ Y)
        as E; clear X Y; inv E
    | X : eval_exprlist _ _ _ _ ?al ?tys _, Y : eval_exprlist _ _ _ _ ?al ?tys _ |- _ =>
      pose proof (args_unique _ _ _ _ _ _ X _ Y); clear X Y; subst
    | X : ?f = Some _, Y : ?f = Some _ |- _ => rewrite X in Y; inv Y
    | X : ?f = fun_case_f _ _ _, Y : ?f = fun_case_f _ _ _ |- _ =>
      rewrite X in Y; inv Y
    end; try solve [split; congruence].
  all: try solve [match goal with
    | X : external_call _ _ _ _ E0 _ _, Y : external_call _ _ _ _ _ _ _ |- _ =>
      destruct (external_call_determ _ _ _ _ _ _ _ _ _ _ X Y) as [M D];
      inv M; destruct (D eq_refl); subst; split; reflexivity end].
  - split; [easy|]. f_equal. eapply write_unique; eassumption.
  - match goal with
    | X : function_entry2 _ _ _ _ _ _ _, Y : function_entry2 _ _ _ _ _ _ _ |- _ =>
      inv X; inv Y end.
    match goal with
    | X : alloc_variables _ _ _ _ _ _, Y : alloc_variables _ _ _ _ _ _ |- _ =>
      pose proof (alloc_unique _ _ _ _ _ X _ _ Y); split; congruence end.
Qed.

(* Inductive, not coinductive: no infinite descent and no stuck leaf. *)
Inductive must_return (last : Clight.state) : Clight.state -> Prop :=
| arrived : nostep step2 g last -> must_return last last
| advance : forall s x, step2 g s E0 x ->
    (forall t y, step2 g s t y -> t = E0 /\ x = y) ->
    must_return last x -> must_return last s.

Lemma silent_total s t last :
  star step2 g s t last -> t = E0 -> nostep step2 g last -> must_return last s.
Proof.
  induction 1; intros T N; [constructor; auto|].
  subst. destruct (Eapp_E0_inv _ _ T); subst.
  econstructor 2; eauto using silent_unique.
Qed.
End Unique.

Theorem call_total prog m fd args m' v :
  eval_funcall function_entry2 (globalenv prog) m fd args E0 m' v ->
  must_return (globalenv prog) (Returnstate v Kstop m') (Callstate fd args Kstop m).
Proof.
  intro H. eapply silent_total.
  - exact (eval_funcall_steps _ prog _ _ _ _ _ _ H Kstop I).
  - reflexivity.
  - intros t y S. inv S.
Qed.
