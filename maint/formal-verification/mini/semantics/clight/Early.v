(* The rejection path before SimplLocals. Parameters still occupy slots.
   Compare with append_failure, which proves an entire Clight2 call. *)
Module Early.
Definition append1 := Eval vm_compute in
  Pipeline.checked (Pipeline.lower (prog_comp_env Source.prog) Source.f_append) I.
Example found :
  exists b, Genv.find_symbol (globalenv Pipeline.one) _append = Some b /\
    Genv.find_funct_ptr (globalenv Pipeline.one) b = Some (Internal append1).
Proof. eexists; split; vm_compute; reflexivity. Qed.

Section Reject.
Variable e : env.
Variable m : mem.
Variables bn bl bu : block.
Variable u : loc.
Variables n lim used : Z.
Hypotheses
  (N : PTree.get _n e = Some (bn,sizeType))
  (L : PTree.get _limit e = Some (bl,sizeType))
  (U : PTree.get _used e = Some (bu,tptr sizeType))
  (Rn : Mem.loadv sizeChunk m (Vptr bn Ptrofs.zero) = Some (sz n))
  (Rl : Mem.loadv sizeChunk m (Vptr bl Ptrofs.zero) = Some (sz lim))
  (Ru : Mem.loadv Mptr m (Vptr bu Ptrofs.zero) = Some (pointer u))
  (R : load sizeChunk m u (sz used))
  (A : 0 <= used <= lim) (B : fits lim) (D : fits n) (E : lim < used+n).

Lemma difference (ce : composite_env) :
  sem_binary_operation ce Osub (sz lim) sizeType (sz used) sizeType m =
    Some (sz (lim-used)).
Proof.
  change (Some (sizeVal (Word.sub (Word.repr lim) (Word.repr used))) = Some (sz (lim-used))).
  unfold fits in *. unfold Word.sub. rewrite !Word.unsigned_repr by lia. reflexivity.
Qed.
Lemma too_big (ce : composite_env) :
  sem_binary_operation ce Ogt (sz n) sizeType (sz (lim-used)) sizeType m =
    Some (Val.of_bool true).
Proof.
  change (Some (Val.of_bool (Word.ltu (Word.repr (lim-used)) (Word.repr n))) =
      Some (Val.of_bool true)).
  unfold fits in *. unfold Word.ltu. rewrite !Word.unsigned_repr by lia.
  destruct (zlt _ _); [reflexivity|lia].
Qed.

Ltac slot b H read :=
  eapply eval_Elvalue with (loc:=b) (ofs:=Ptrofs.zero) (bf:=Full);
  [apply eval_Evar_local; exact H|eapply deref_loc_value; [reflexivity|exact read]].

Theorem before_locals le :
  exec_stmt function_entry1 (globalenv Pipeline.one) e le m
    (fn_body append1) E0 le m (ret 0).
Proof.
  cbn [fn_body append1]. early. seq; [constructor|]. branch true.
  - eapply eval_Ebinop with (v1:=sz n) (v2:=sz (lim-used)); [slot bn N Rn| |apply too_big].
    eapply eval_Ebinop with (v1:=sz lim) (v2:=sz used); [slot bl L Rl| |apply difference].
    eapply eval_Elvalue with (loc:=blk u) (ofs:=Ptrofs.repr (off u)) (bf:=Full);
      [apply eval_Ederef; slot bu U Ru|eapply deref_loc_value; [reflexivity|exact R]].
  - seq; [constructor|apply exec_Sreturn_some; const].
Qed.

Ltac source_slot block_id H read :=
  eapply Cstrategy.esr_rvalof with (b:=block_id) (ofs:=Ptrofs.zero) (bf:=Full);
  [apply Cstrategy.esl_var_local; exact H|reflexivity|reflexivity|
   eapply Csem.deref_loc_value; [reflexivity|reflexivity|exact read]].
Theorem before_expressions :
  Cstrategy.exec_stmt (Csem.globalenv Source.prog) e m
    (Csyntax.fn_body Source.f_append) E0 m
    (Cstrategy.Out_return (Some (num 0,tint))).
Proof.
  eapply Cstrategy.exec_Sseq_2; [|discriminate].
  eapply Cstrategy.exec_Sifthenelse with (v1:=Val.of_bool true) (b:=true)
    (t1:=E0) (t2:=E0) (m1:=m); [|reflexivity|].
  - econstructor.
    + repeat first [eapply Cstrategy.eval_binop with (t1:=E0) (t2:=E0) (m':=m)
                   |apply Cstrategy.eval_valof; [reflexivity|]
                   |apply Cstrategy.eval_deref|apply Cstrategy.eval_var].
    + eapply Cstrategy.esr_binop with (v1:=sz n) (v2:=sz (lim-used));
        [source_slot bn N Rn| |apply too_big].
      eapply Cstrategy.esr_binop with (v1:=sz lim) (v2:=sz used);
        [source_slot bl L Rl| |apply difference].
      eapply Cstrategy.esr_rvalof with (b:=blk u) (ofs:=Ptrofs.repr (off u)) (bf:=Full);
        [apply Cstrategy.esl_deref; source_slot bu U Ru|reflexivity|reflexivity|
         eapply Csem.deref_loc_value; [reflexivity|reflexivity|exact R]].
  - apply Cstrategy.exec_Sreturn_some. econstructor; [constructor|constructor].
Qed.
End Reject.
End Early.
