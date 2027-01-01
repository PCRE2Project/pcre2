Lemma reads_app m b i xs ys :
  reads m b i xs -> reads m b (i+len xs) ys -> reads m b i (xs++ys).
Proof.
  revert i. induction xs as [|c cs IH]; intros i X Y.
  - change (reads m b (i+0) ys) in Y. rewrite Z.add_0_r in Y; exact Y.
  - destruct X as [L R]. split; [exact L|].
    rewrite len_cons,Z.add_assoc in Y. apply IH; auto.
Qed.
Lemma effect_limit a m i xs m' :
  effect a m i xs m' -> i <= limit a -> i+len xs <= limit a.
Proof.
  induction 1; intros Hlim.
  - change (i+0 <= limit a); lia.
  - change (i+0 <= limit a); lia.
  - auto.
  - rewrite len_cat,Z.add_assoc. auto.
Qed.
Lemma keep_prefix a m mt b i xs j ys :
  safe a m -> dest a = Some b -> 0 <= i -> i+len xs <= j -> j <= limit a ->
  reads m b i xs -> effect a m j ys mt -> reads mt b i xs.
Proof.
  intros S D. revert i. induction xs as [|c cs IH]; [easy|].
  intros i B J N [L R] Y. rewrite len_cons in J. pose proof (len_pos cs).
  split; [|eapply IH; [lia|lia|exact N|exact R|exact Y]].
  set (p := at_unit b i).
  set (P := fun q z => q = blk p /\ off p <= z < off p+size_chunk unitChunk).
  assert (X : forall ch q, apart unitChunk p ch q -> excludes P ch q).
  { intros ch q A z Z [E V]. destruct A as [A|A]; [congruence|lia]. }
  assert (U : Mem.unchanged_on P m mt).
  { eapply framed_effect; [exact S|exact Y| |].
    - intros ch q K. apply X. apply (separate_dest S b i D ltac:(lia)); exact K.
    - intros d k Eq K. assert (d=b) by congruence. subst d. apply X.
      right. left. change (off b + stride*i + stride <= off b + stride*k).
      unfold stride. lia. }
  destruct (cell_space S (public a b i D ltac:(lia))) as (Lo&Hi&_).
  fold p in Lo,Hi.
  unfold load, pointer, ptr, Mem.loadv in L |- *.
  destruct (zle _ _) in L |- *; [|discriminate].
  eapply Mem.load_unchanged_on; [exact U| |exact L].
  rewrite Ptrofs.unsigned_repr by
    (pose proof (size_chunk_pos unitChunk); unfold Ptrofs.max_unsigned; lia).
  intros z Z. exact (conj eq_refl Z).
Qed.
Lemma effect_reads a m i xs m' b :
  safe a m -> dest a = Some b -> 0 <= i <= limit a ->
  effect a m i xs m' -> Forall valid xs -> reads m' b i xs.
Proof.
  intros S D B E. induction E; intros V; [exact I|exact I| |].
  - rewrite D in H1. eapply writes_read; [|exact V|exact H1].
    intros j J. apply (cell_space S),public; [exact D|lia].
  - apply Forall_app in V. destruct V as [V W].
    pose proof (effect_limit _ _ _ _ _ E1 ltac:(lia)) as L.
    pose proof (len_pos xs). apply reads_app.
    + eapply keep_prefix; [exact (proj1 (stable _ _ _ _ _ 0 [] S I E1))|exact D
        |lia| | |apply IHE1; auto|exact E2]; lia.
    + apply IHE2; [exact (proj1 (stable _ _ _ _ _ 0 [] S I E1))|lia|exact W].
Qed.
Lemma reads_free m m' t b i xs :
  Mem.free m t 0 (5*stride) = Some m' -> blk b <> t ->
  reads m b i xs -> reads m' b i xs.
Proof.
  intros G D. revert i. induction xs as [|c cs IH]; [easy|].
  intros i [L R]. split; [eapply free_load; [exact G|exact D|exact L]|apply IH; exact R].
Qed.
Lemma final_reads m pat xs d cap u o r m' :
  legal m pat xs d cap u o -> final_effect m pat xs d cap u o r m' ->
  (rc r = 0 -> Forall valid (output r)) ->
  forall b, d = Some b -> reads m' b 0 (stored r d cap).
Proof.
  intros H (mq&E&Y) V b D. subst d. unfold stored.
  destruct (rc r =? 0) eqn:B; [|exact I].
  destruct (cap <=? len (output r)) eqn:C; [exact I|].
  apply Z.eqb_eq in B. apply Z.leb_gt in C. destruct Y as (mt&A&G).
  pose proof (after_query _ _ _ _ _ _ _ _ _ _ H max_fits E) as T.
  pose proof (grows_keeps _ _ (grows_pass _ _ _ _ _ _ _ _ _ A)) as K.
  pose proof (capacity_fits T) as F. pose proof (len_pos (output r)).
  assert (T' : legal mq pat xs (Some b) (cap-1) u o).
  { eapply legal_weaken; [exact T|unfold fits in *; lia|right; split; [reflexivity|lia]]. }
  destruct (buffer_space T) as (_&R&_). destruct A as (ma&t&mf&Al&E'&Fr).
  pose proof (allocated_safe _ _ _ _ _ _ _ _ _ T' Al) as S.
  pose proof (effect_reads _ _ 0 _ _ b S eq_refl ltac:(cbn [limit]; lia) E' (V B)) as W.
  assert (Dif : blk b <> t) by (exact (scratch_fresh _ _ _ _ _ Al (R 0 ltac:(lia)))).
  pose proof (reads_free _ _ _ _ _ _ Fr Dif W) as Data.
  apply reads_app.
  - eapply store_reads with (m:=mt) (p:=at_unit b (len (output r)));
      [apply K,R; lia|intros j J; apply K,R; lia| |exact G|exact Data].
    intros j J. right. right.
    change (off b+stride*j+stride <= off b+stride*len (output r)). unfold stride. lia.
  - rewrite Z.add_0_l. split; [eapply store_same; [exact G|reflexivity]|exact I].
Qed.

Theorem convert_correct m pat xs d cap u o :
  legal m pat xs d cap u o ->
  let r := first_pass xs in
  exists m',
    eval_funcall function_entry2 ge m (Internal Pipeline.f_pcre2_mini_convert)
      (api_args pat xs d cap u o) E0 m' (num (status r d cap)) /\
    must_return ge (Returnstate (num (status r d cap)) Kstop m')
      (Callstate (Internal Pipeline.f_pcre2_mini_convert) (api_args pat xs d cap u o) Kstop m) /\
    load sizeChunk m' u (sz (reported r)) /\
    load sizeChunk m' o (sz (pos r)) /\
    (forall b, d = Some b -> reads m' b 0 (stored r d cap)) /\
    Mem.unchanged_on (frame d (len (stored r d cap)) u o) m m' /\
    final_effect m pat xs d cap u o r m' /\
    sound_result maximum 0 0 xs r.
Proof.
  intros H r. destruct (convert_execution _ _ _ _ _ _ _ H) as (m'&Call&L&O&E).
  pose proof (first_sound xs (data_valid _ _ _ _ _ _ _ _ (pattern_data H))) as R.
  exists m'. split; [exact Call|].
  split; [exact (call_total Pipeline.two _ _ _ _ _ Call)|].
  split; [exact L|]. split; [exact O|].
  split.
  - apply (final_reads _ _ _ _ _ _ _ _ _ H E). intro Z. exact (proj2 (proj2 (proj2 R Z))).
  - split; [exact (final_frame _ _ _ _ _ _ _ _ _ H E)|auto].
Qed.

Print Assumptions convert_correct.

(* Check that the hypotheses admit a real write. Pack all four regions
   into one fresh block; initialize only the question mark. *)
Lemma packed_alloc (initial_memory : mem) :
  exists m b ma, Mem.alloc initial_memory 0 64 = (ma,b) /\
    store unitChunk ma (Loc b 0) (num 63) m /\
    legal m (Some (Loc b 0)) [63] (Some (Loc b 8)) 9 (Loc b 48) (Loc b 56).
Proof.
  destruct (Mem.alloc initial_memory 0 64) as [ma b] eqn:A.
  assert (W : forall ch z, 0 <= z -> z + size_chunk ch <= 64 ->
    (align_chunk ch | z) -> writable ch ma (Loc b z)).
  { intros ch z L U D. split; [exact L|]. split.
    - assert (64 <= Ptrofs.modulus) by (vm_compute; discriminate).
      cbn [off]. lia.
    - apply Mem.valid_access_freeable_any. eapply Mem.valid_access_alloc_same; eauto. }
  assert (P : writable unitChunk ma (Loc b 0)).
  { apply W; [lia|vm_compute; discriminate|exists 0; ring]. }
  destruct (store_exists _ _ _ (num 63) P) as [m G]. exists m,b,ma.
  split; [reflexivity|]. split; [exact G|].
  assert (D : room m (Loc b 8) 0 9).
  { intros i I. eapply store_keeps; [exact G|]. apply (W unitChunk (8 + stride*i)).
    - unfold stride; lia.
    - change (8 + stride*i + stride <= 64). unfold stride; lia.
    - change (stride | 8 + stride*i). apply Z.divide_add_r.
      + exists (8/stride). reflexivity.
      + exists i. ring. }
  assert (L : live m (Loc b 8)).
  { apply Mem.valid_pointer_implies, Mem.valid_pointer_nonempty_perm.
    destruct (D 0 ltac:(lia)) as (_&_&R&_).
    apply Mem.perm_implies with Writable; [apply R; vm_compute; split; discriminate || reflexivity
                                         |constructor]. }
  constructor.
  - vm_compute; split; discriminate.
  - vm_compute; split; discriminate.
  - eapply store_keeps; [exact G|]. apply W; [lia|vm_compute; discriminate|].
    exists (48 / align_chunk sizeChunk); reflexivity.
  - eapply store_keeps; [exact G|]. apply W; [lia|vm_compute; discriminate|].
    exists (56 / align_chunk sizeChunk); reflexivity.
  - right; right; vm_compute; discriminate || reflexivity.
  - split; [exact L|]. split; [exact D|].
    intros j J. split; right; left; cbn [at_unit off size_chunk]; unfold stride; lia.
  - split; [|exact I]. exists (Loc b 0). split; [reflexivity|].
    split; [small|]. split; [eapply store_same; [exact G|reflexivity]|].
    split; [vm_compute; discriminate|]. split; [vm_compute; discriminate|].
    split; [right; right; vm_compute; discriminate|].
    split; [right; right; vm_compute; discriminate|].
    intros d j E J. inversion E; subst. right; right.
    cbn [at_unit off size_chunk]. unfold stride. lia.
Qed.

Example packed_caller (initial_memory : mem) :
  exists m b, legal m (Some (Loc b 0)) [63] (Some (Loc b 8)) 9 (Loc b 48) (Loc b 56).
Proof.
  destruct (packed_alloc initial_memory) as (m&b&ma&A&G&H). exists m,b; exact H.
Qed.
