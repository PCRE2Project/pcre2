(* ExportClight prints Ssequence Sskip s as s. The pretty-printed body is
   a proof hint only: restore the skips in the actual computed tree. *)
From compcert Require Import Coqlib Ctypes Events Clight ClightBigstep.

Fixpoint compact (s : statement) : statement :=
  match s with
  | Ssequence Sskip b => compact b
  | Ssequence a Sskip => compact a
  | Ssequence a b => Ssequence (compact a) (compact b)
  | Sifthenelse c a b => Sifthenelse c (compact a) (compact b)
  | Sloop a b => Sloop (compact a) (compact b)
  | _ => s
  end.

Section Restore.
Variable g : genv.
Local Abbreviation run := (exec_stmt function_entry2 g).
Definition expands a b :=
  forall e le m t le' m' out, run e le m a t le' m' out -> run e le m b t le' m' out.

Lemma expand_loop a b x y :
  expands a x -> expands b y -> expands (Sloop a b) (Sloop x y).
Proof.
  intros A B e le m t le' m' out H. unfold expands in A,B.
  remember (Sloop a b) as s. induction H; inversion Heqs; subst.
  - eapply exec_Sloop_stop1; eauto.
  - eapply exec_Sloop_stop2; eauto.
  - eapply exec_Sloop_loop; eauto.
Qed.

Lemma expand_seq a b :
  expands (compact a) a -> expands (compact b) b ->
  expands (Ssequence (compact a) (compact b)) (Ssequence a b).
Proof.
  unfold expands. intros A B e le m t le' m' out H. inv H.
  - eapply exec_Sseq_1; eauto.
  - eapply exec_Sseq_2; eauto.
Qed.

Lemma skip_right a b : expands a b -> expands a (Ssequence b Sskip).
Proof.
  intros A e le m t le' m' out H. apply A in H.
  destruct out; try solve [eapply exec_Sseq_2; [exact H|discriminate]].
  rewrite <- (E0_right t). eapply exec_Sseq_1; [exact H|constructor].
Qed.

Theorem restore s : expands (compact s) s.
Proof.
  induction s; try solve [red; auto].
  - destruct s1.
    { intros e le m t le' m' out H. eapply exec_Sseq_1 with (t1:=E0) (t2:=t);
        [constructor|apply IHs2; exact H]. }
    all: destruct s2; first [apply skip_right; exact IHs1|apply expand_seq; auto].
  - intros env le m t le' m' out H. cbn [compact] in H. inv H.
    eapply exec_Sifthenelse; [eassumption|eassumption|].
    match goal with H : run _ _ _ (if ?b then _ else _) _ _ _ _ |- _ =>
      destruct b; [apply IHs1|apply IHs2]; exact H end.
  - apply expand_loop; assumption.
Qed.
End Restore.

Definition concise (f : function) :=
  mkfunction (fn_return f) (fn_callconv f) (fn_params f) (fn_vars f)
    (fn_temps f) (compact (fn_body f)).
