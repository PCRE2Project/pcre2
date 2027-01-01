From Stdlib Require Import List ZArith Lia.
From compcert Require Import Coqlib Integers Values AST Maps Memory Events
  Ctypes Cop Csyntax Csyntaxdefs Csem Cstrategy.
Require Import Scopes.
Import ListNotations.
Local Open Scope Z_scope.

(* Not an equivalence of C programs! By the time we receive the terms,
   the difference in the lifetime of local has disappeared. *)
Example indistinguishable : f_live = f_expired.
Proof. reflexivity. Qed.

Local Abbreviation g := (globalenv prog).
Local Abbreviation bytes := (size_chunk Mptr).
Local Abbreviation three := (Vint (Int.repr 3)).

Theorem both_calls (m : mem) :
  exists m', eval_funcall g m (Internal f_live) [] E0 m' three /\
             eval_funcall g m (Internal f_expired) [] E0 m' three.
Proof.
  destruct (Mem.alloc m 0 bytes) as [m1 p] eqn:P.
  destruct (Mem.alloc m1 0 4) as [m2 b] eqn:B.
  assert (D : b <> p).
  { intro E. subst. eapply Mem.fresh_block_alloc; [exact B|].
    eapply Mem.valid_new_block; exact P. }
  assert (W : Mem.valid_access m2 Mint32 b 0 Freeable).
  { eapply Mem.valid_access_alloc_same; [exact B | lia | simpl; lia | exists 0; reflexivity]. }
  destruct (Mem.valid_access_store _ _ _ _ three
    (Mem.valid_access_freeable_any _ _ _ _ Writable W)) as [m3 S].
  assert (V : Mem.valid_access m3 Mptr p 0 Freeable).
  { eapply Mem.store_valid_access_1; [exact S|].
    eapply Mem.valid_access_alloc_other; [exact B|].
    eapply Mem.valid_access_alloc_same; [exact P|lia|lia|exists 0; reflexivity]. }
  destruct (Mem.valid_access_store _ _ _ _ (Vptr b Ptrofs.zero)
    (Mem.valid_access_freeable_any _ _ _ _ Writable V)) as [m4 T].
  pose proof (Mem.store_valid_access_1 _ _ _ _ _ _ T _ _ _ _ V) as [F _].
  destruct (Mem.range_perm_free m4 p 0 bytes F) as [m5 X].
  assert (L : Mem.valid_access m5 Mint32 b 0 Freeable).
  { eapply Mem.valid_access_free_1; [exact X| |left; exact D].
    eapply Mem.store_valid_access_1; [exact T|].
    eapply Mem.store_valid_access_1; eauto. }
  destruct (Mem.range_perm_free m5 b 0 4 (proj1 L)) as [m6 Y].
  set (e := PTree.set _local (b,tint) (PTree.set _p (p,tptr tint) empty_env)).
  exists m6. rewrite <- indistinguishable.
  enough (eval_funcall g m (Internal f_live) [] E0 m6 three) by auto.
  eapply eval_funcall_internal with (e:=e) (m1:=m2) (m2:=m2) (m3:=m4)
    (out:=Out_return (Some (three,tint))).
  - constructor; [simpl; intuition discriminate|]. constructor; [easy|constructor].
  - econstructor; [exact P|]. econstructor; [exact B|constructor].
  - constructor.
  - eapply exec_Sseq_1 with (t1:=E0) (t2:=E0) (m1:=m4).
    + eapply exec_Sseq_1 with (t1:=E0) (t2:=E0) (m1:=m3).
      * econstructor. econstructor.
        -- eapply eval_assign with (t1:=E0) (t2:=E0) (t3:=E0) (b:=b) (ofs:=Ptrofs.zero)
             (bf:=Full) (v:=three) (v1:=three);
             [constructor|constructor|apply esl_var_local; reflexivity|constructor|reflexivity|
              eapply assign_loc_value; [reflexivity|reflexivity|exact S]|reflexivity].
        -- constructor.
      * econstructor. econstructor.
        -- eapply eval_assign with (t1:=E0) (t2:=E0) (t3:=E0) (b:=p) (ofs:=Ptrofs.zero)
             (bf:=Full) (v:=Vptr b Ptrofs.zero) (v1:=Vptr b Ptrofs.zero);
             [constructor|constructor; constructor|apply esl_var_local; reflexivity|
              constructor; apply esl_var_local; reflexivity|reflexivity|
              eapply assign_loc_value; [reflexivity|reflexivity|exact T]|reflexivity].
        -- constructor.
    + apply exec_Sreturn_some. econstructor.
      * apply eval_valof; [reflexivity|]. apply eval_deref.
        apply eval_valof; [reflexivity|constructor].
      * eapply esr_rvalof with (b:=b) (ofs:=Ptrofs.zero) (bf:=Full);
          [|reflexivity|reflexivity|].
        -- apply esl_deref. eapply esr_rvalof with (b:=p) (ofs:=Ptrofs.zero) (bf:=Full);
             [apply esl_var_local; reflexivity|reflexivity|reflexivity|].
           eapply deref_loc_value; [reflexivity|reflexivity|].
           exact (Mem.load_store_same _ _ _ _ _ _ T).
        -- eapply deref_loc_value; [reflexivity|reflexivity|].
           change (Mem.load Mint32 m4 b 0 = Some three).
           rewrite (Mem.load_store_other _ _ _ _ _ _ T) by (left; exact D).
           exact (Mem.load_store_same _ _ _ _ _ _ S).
  - split; [discriminate|reflexivity].
  - change (Mem.free_list m4 [(p,0,bytes);(b,0,4)] = Some m6).
    cbn [Mem.free_list]. rewrite X,Y. reflexivity.
Qed.
