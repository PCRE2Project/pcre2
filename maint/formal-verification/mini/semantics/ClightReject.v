(* Appended to clightgen -normalize's actual translation unit. *)
From Stdlib Require Import Lia.
From compcert Require Import Maps Memory Values Events ClightBigstep.

Theorem append_reject ge e le m b ofs u lim n :
  PTree.get _used le = Some (Vptr b ofs) ->
  PTree.get _limit le = Some (sizeVal lim) ->
  PTree.get _n le = Some (sizeVal n) ->
  Mem.loadv sizeChunk m (Vptr b ofs) = Some (sizeVal u) ->
  Word.unsigned u <= Word.unsigned lim ->
  Word.unsigned lim < Word.unsigned u + Word.unsigned n ->
  exec_stmt function_entry2 ge e le m (fn_body f_append)
    E0 (PTree.set _t'4 (sizeVal u) le) m
    (Out_return (Some (Vint Int.zero, tint))).
Proof.
  intros Hu Hl Hn Hload Hvalid Hfull.
  assert (Hcmp : Word.ltu (Word.sub lim u) n = true).
  { unfold Word.ltu, Word.sub.
    rewrite Word.unsigned_repr; [destruct (zlt _ _); lia |].
    pose proof (Word.unsigned_range_2 lim).
    pose proof (Word.unsigned_range_2 u). lia. }
  cbn [f_append fn_body].
  apply exec_Sseq_2; [|discriminate].
  eapply exec_Sseq_1 with (t1 := E0) (t2 := E0).
  - apply exec_Sset with (v := sizeVal u).
    eapply eval_Elvalue.
    + apply eval_Ederef. apply eval_Etempvar. exact Hu.
    + eapply deref_loc_value; [reflexivity | exact Hload].
  - eapply exec_Sifthenelse with (v1 := Vint Int.one) (b := true).
    + eapply eval_Ebinop with (v1 := sizeVal n) (v2 := sizeVal (Word.sub lim u)).
      * apply eval_Etempvar. rewrite PTree.gso; [exact Hn | discriminate].
      * eapply eval_Ebinop with (v1 := sizeVal lim) (v2 := sizeVal u).
        -- apply eval_Etempvar. rewrite PTree.gso; [exact Hl | discriminate].
        -- apply eval_Etempvar. apply PTree.gss.
        -- reflexivity.
      * change (Some (Val.of_bool (Word.ltu (Word.sub lim u) n)) =
                Some (Vint Int.one)).
        rewrite Hcmp. reflexivity.
    + reflexivity.
    + apply exec_Sreturn_some. constructor.
Qed.
