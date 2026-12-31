Definition opening := [92;65].
Lemma initialize a m :
  safe a m ->
  exists mf mc mo,
    writes (scratch a) 0 m 0 opening mf /\
    store sizeChunk mf (used a) (sz 0) mc /\
    store sizeChunk mc (offset a) (sz 0) mo /\
    effect a m 0 [] mo /\ safe a mo /\ count mo a 0 /\ position mo a 0 /\
    reads mo (text a) 0 opening.
Proof.
  intros S. destruct (fragment_total (scratch a) m Start 0 ltac:(small)
    (text_room a m 5 S ltac:(lia))) as (mf&E&W&R).
  pose proof (scratch_effect a m mf 0 0 opening ltac:(lia) ltac:(compute; discriminate) W)
    as Y.
  pose proof (proj1 (stable _ _ _ _ _ 0 [] S I Y)) as T.
  pose proof (cell_space T (private _ _ _ (count_cell a))) as Q.
  destruct (store_exists _ _ _ (sz 0) Q) as (mc&G).
  pose proof (safe_store _ _ _ _ _ _ T G) as T'.
  destruct (mark a mc 0 0 T' (store_same _ _ _ _ _ G eq_refl)) as (mo&K&S'&L&O&A).
  exists mf,mc,mo. split; [exact W|]. split; [exact G|]. split; [exact K|]. split.
  - eapply prefix_aux; [exact Y|]. eapply prefix_aux; [|exact A].
    eapply auxiliary; [apply count_cell|exact G].
  - split; [exact S'|]. split; [exact L|]. split; [exact O|].
    assert (B : 0 + len opening <= 5) by (compute; discriminate).
    eapply store_reads; [exact (cell_space T' (private _ _ _ (pos_cell a)))
      |apply text_room; auto| |exact K|].
    + intros j J. apply symmetry_apart. exact (proj2 (separate_text T' j ltac:(lia))).
    + eapply store_reads; [exact Q|apply text_room; auto| |exact G|exact R].
      intros j J. apply symmetry_apart. exact (proj1 (separate_text T j ltac:(lia))).
Qed.
Ltac store_zero p w :=
  eapply exec_Sassign with (loc:=blk p) (ofs:=Ptrofs.repr (off p))
    (v2:=num 0) (v:=sz 0) (bf:=Full);
  [apply eval_Ederef; temp|const|reflexivity|eapply assign_loc_value; [reflexivity|exact w]].
Theorem scan_body a le m xs :
  params a le -> safe a m -> source a m 0 xs -> len xs = total a ->
  fits (total a) -> fits (limit a) ->
  let r := translate (limit a) xs in
  exists le' m', run (locals a) le m (fn_body f_scan) E0 le' m' (ret (rc r)) /\
    post a m 0 r m'.
Proof.
  intros P S X N B F.
  destruct (initialize a m S) as (mf&mc&mo&W&G&K&Y&T&L&O&R).
  pose proof (frag_run a le m mf _t'1 Start 0
    (Econst_int (Int.repr 0) tint) (Econst_int (Int.repr 0) tint)
    ltac:(small) W ltac:(const) eq_refl ltac:(const) (or_intror eq_refl)) as Fr.
  destruct (push a mo 0 0 opening T L O ltac:(unfold fits in *; lia) F
    (spelling_valid Start 0 ltac:(small)) ltac:(compute; discriminate) R)
    as (mt&A&E&Z&J).
  set (lf := set_n _t'1 (len opening) le).
  assert (P' : params a lf) by (fields P; unfold params,lf,set_n; repeat split; lookup).
  pose proof (app_run a lf mo mt _t'2 (len opening) (accepts a 0 opening)
    P' (PTree.gss _ _ _) A) as Ap.
  assert (Y' : effect a m 0 (added (accepts a 0 opening) opening) mt)
    by (eapply prefix_aux; eauto).
  change (run (locals a) le m (lhs (fn_body f_scan)) E0 lf mf Out_normal) in Fr.
  fields P'. unfold translate,request. fold opening. fold (accepts a 0 opening).
  destruct (accepts a 0 opening) eqn:D.
  - set (l := PTree.set _i (sz 0) (PTree.set _t'2 (success true) lf)).
    assert (Cur : current a l 0).
    { unfold current,params,l. repeat split; lookup. }
    destruct (stable _ _ _ _ _ _ _ S X Y') as [T' X'].
    assert (Range : 0 <= 2 <= limit a).
    { unfold accepts in D. apply Z.leb_le in D. change (2 <= limit a) in D. lia. }
    destruct (loop_correct a B F xs 0 ltac:(lia) ltac:(lia) l mt 2 Cur T' Z Range X')
      as (le'&m'&Tail&Ef&Cnt&Pos).
    exists le',m'. split.
    + cbn [fn_body f_scan]. seq; [exact Fr|].
      seq; [store_zero (used a) G|]. seq; [store_zero (offset a) K|].
      seq; [exact Ap|]. seq; [set_zero|exact (tail_exec _ _ _ _ _ _ Tail)].
    + unfold post. cbn [prepend output pos]. split.
      * eapply combine; [exact Y'|exact Ef].
      * rewrite len_cat, Z.add_assoc. split; [exact Cnt|exact Pos].
  - exists (PTree.set _t'2 (success false) lf),mt. split.
    + cbn [fn_body f_scan]. seq; [exact Fr|].
      seq; [store_zero (used a) G|]. seq; [store_zero (offset a) K|].
      early. exact Ap.
    + split; [exact Y'|]. split; [exact Z|exact J].
Qed.
