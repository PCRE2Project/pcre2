Record loc := Loc { blk : block; off : Z }.
Definition pointer p := ptr (blk p) (off p).
Definition at_unit p i := Loc (blk p) (off p + stride*i).
Definition writable ch m p :=
  0 <= off p /\ off p + size_chunk ch <= Ptrofs.modulus /\
  Mem.valid_access m ch (blk p) (off p) Writable.
Definition room m p lo hi :=
  forall i, lo <= i < hi -> writable unitChunk m (at_unit p i).
Definition store ch m p v m' := Mem.storev ch m (pointer p) v = Some m'.
Definition load ch m p v := Mem.loadv ch m (pointer p) = Some v.
Definition apart ch p ch' q :=
  blk p <> blk q \/ off p + size_chunk ch <= off q \/ off q + size_chunk ch' <= off p.
Definition keeps m m' := forall ch p, writable ch m p -> writable ch m' p.
Fixpoint reads m p i (xs : list Z) :=
  match xs with
  | [] => True
  | c::cs => load unitChunk m (at_unit p i) (num c) /\ reads m p (i+1) cs
  end.
Lemma store_exists ch m p v : writable ch m p -> exists m', store ch m p v m'.
Proof.
  intros (A&B&C). unfold store, pointer, ptr, Mem.storev.
  rewrite Ptrofs.unsigned_repr by
    (pose proof (size_chunk_pos ch); unfold Ptrofs.max_unsigned; lia).
  rewrite zle_true by auto.
  destruct (Mem.valid_access_store _ _ _ _ v C) as [m' H]. eauto.
Qed.
Lemma store_keeps ch m p v m' : store ch m p v m' -> keeps m m'.
Proof.
  intros H ch' q (A&B&C). split; [exact A|]. split; [exact B|].
  eapply Mem.store_valid_access_1; [eapply Mem.storev_store; exact H|exact C].
Qed.
Lemma store_same ch m p v m' :
  store ch m p v m' -> Val.load_result ch v = v -> load ch m' p v.
Proof.
  intros H V. unfold store, pointer, ptr, Mem.storev in H.
  unfold load, pointer, ptr, Mem.loadv.
  destruct (zle _ _); [|discriminate].
  rewrite (Mem.load_store_same _ _ _ _ _ _ H), V. reflexivity.
Qed.
Lemma store_other ch m p v m' ch' q v' :
  writable ch m p -> writable ch' m q -> apart ch p ch' q ->
  store ch m p v m' -> load ch' m q v' -> load ch' m' q v'.
Proof.
  intros (A&B&_) (C&D&_) E H L.
  unfold load, pointer, ptr, Mem.loadv in L |- *.
  unfold store, pointer, ptr, Mem.storev in H.
  pose proof (size_chunk_pos ch). pose proof (size_chunk_pos ch').
  rewrite Ptrofs.unsigned_repr in H, L |- * by (unfold Ptrofs.max_unsigned; lia).
  destruct (zle _ _) in H; [|discriminate]. destruct (zle _ _) in L |- *; [|discriminate].
  erewrite Mem.load_store_other; [exact L|exact H|unfold apart in E; intuition congruence].
Qed.
Lemma keep_room m m' p lo hi :
  keeps m m' -> room m p lo hi -> room m' p lo hi.
Proof. unfold keeps, room. auto. Qed.
Lemma store_reads ch m p v m' q i xs :
  writable ch m p -> room m q i (i+len xs) ->
  (forall j, i <= j < i + len xs -> apart ch p unitChunk (at_unit q j)) ->
  store ch m p v m' -> reads m q i xs -> reads m' q i xs.
Proof.
  intros A. revert i. induction xs as [|c cs IH]; [easy|].
  intros i R S W [L T]. rewrite len_cons in R,S.
  pose proof (len_pos cs). split.
  - eapply store_other; [exact A|apply R; lia|apply S; lia|exact W|exact L].
  - apply IH; [intros j J; apply R; lia|intros j J; apply S; lia|exact W|exact T].
Qed.
Lemma writes_keeps m m' b x i cs : writes b x m i cs m' -> keeps m m'.
Proof.
  induction 1; [unfold keeps; auto|].
  intros ch p W. apply IHwrites.
  eapply (store_keeps unitChunk m (at_unit (Loc b x) i) (num c) m'); eauto.
Qed.
Lemma writes_exists m p i cs :
  room m p i (i + len cs) -> exists m', writes (blk p) (off p) m i cs m'.
Proof.
  revert m i. induction cs as [|c cs IH]; intros m i R; [eexists; constructor|].
  rewrite len_cons in R. pose proof (len_pos cs).
  destruct (store_exists _ _ _ (num c) (R i ltac:(lia))) as [m' W].
  destruct (IH m' (i+1)) as [m'' T].
  { intros j J. eapply store_keeps; [exact W|apply R; lia]. }
  exists m''. econstructor; [exact W|exact T].
Qed.
Lemma writes_other m m' p i cs ch q v :
  room m p i (i+len cs) -> writable ch m q ->
  (forall j, i <= j < i+len cs -> apart unitChunk (at_unit p j) ch q) ->
  writes (blk p) (off p) m i cs m' -> load ch m q v -> load ch m' q v.
Proof.
  revert m i. induction cs as [|c cs IH]; intros m i R Q S W L.
  - inversion W; subst; auto.
  - inversion W as [| ? ? ? mt ? ? H T]; subst.
    change (store unitChunk m (at_unit p i) (num c) mt) in H.
    rewrite len_cons in R,S. pose proof (len_pos cs).
    eapply IH with (i:=i+1) (m:=mt).
    + intros j J. eapply store_keeps; [exact H|apply R; lia].
    + eapply store_keeps; eauto.
    + intros j J. apply S; lia.
    + exact T.
    + eapply store_other with (p:=at_unit p i); [apply R; lia|exact Q|apply S; lia|exact H|exact L].
Qed.
Lemma writes_read m m' p i cs :
  room m p i (i+len cs) -> Forall valid cs ->
  writes (blk p) (off p) m i cs m' -> reads m' p i cs.
Proof.
  revert m i. induction cs as [|c cs IH]; [easy|].
  intros m i R V W. inversion V; subst.
  inversion W as [| ? ? ? mt ? ? H T]; subst.
  change (store unitChunk m (at_unit p i) (num c) mt) in H.
  rewrite len_cons in R. pose proof (len_pos cs).
  assert (A : room mt p (i+1) (i+1+len cs)).
  { intros j J. eapply store_keeps; [exact H|apply R; lia]. }
  split; [|eapply IH; eauto].
  eapply writes_other; [exact A|eapply store_keeps; [exact H|apply R; lia]| |exact T|].
  - intros j J. right. right. cbn [at_unit off].
    change (off p + stride * i + stride <= off p + stride * j). unfold stride. lia.
  - eapply store_same; [exact H|apply (proj2 (char_cast c m ltac:(assumption)))].
Qed.
Lemma spelling_valid k c : valid c -> Forall valid (spelling k c).
Proof.
  intro H. destruct k; cbn [spelling]; try destruct (special c);
    repeat (apply Forall_cons; [small|]); apply Forall_nil.
Qed.
Lemma spelling_length k c : 1 <= len (spelling k c) <= 5.
Proof. destruct k; cbn [spelling]; destruct (special c); compute; split; discriminate. Qed.
Theorem fragment_total b m k c :
  valid c -> room m (Loc b 0) 0 5 ->
  exists m',
    call m (Internal Pipeline.f_fragment) [num (tag k);num c;ptr b 0]
      E0 m' (sz (len (spelling k c))) /\
    writes b 0 m 0 (spelling k c) m' /\
    reads m' (Loc b 0) 0 (spelling k c).
Proof.
  intros C R. pose proof (spelling_length k c).
  assert (A : room m (Loc b 0) 0 (0+len (spelling k c))) by
    (intros j J; apply R; lia).
  destruct (writes_exists _ _ _ _ A) as [m' W].
  exists m'. split; [apply fragment_correct; auto|].
  split; [exact W|]. eapply writes_read; [exact A|apply spelling_valid; auto|exact W].
Qed.
