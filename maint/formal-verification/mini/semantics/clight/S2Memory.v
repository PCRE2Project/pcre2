(* A pass changes only the two cells, scratch, and (in writing mode)
   the indicated consecutive destination cells. *)
Inductive internal a : memory_chunk -> loc -> Prop :=
| count_cell : internal a sizeChunk (used a)
| pos_cell : internal a sizeChunk (offset a)
| temp_cell j : 0 <= j < 5 -> internal a unitChunk (at_unit (text a) j).
Inductive allowed a : memory_chunk -> loc -> Prop :=
| private ch p : internal a ch p -> allowed a ch p
| public d j : dest a = Some d -> 0 <= j < limit a ->
    allowed a unitChunk (at_unit d j).
Definition safe_read a m i c :=
  exists p, input a = Some p /\ valid c /\
    load unitChunk m (at_unit p i) (num c) /\
    0 <= off (at_unit p i) /\ off (at_unit p i) + stride <= Ptrofs.modulus /\
    forall ch q, allowed a ch q -> apart ch q unitChunk (at_unit p i).
Fixpoint source a m i xs :=
  match xs with
  | [] => True
  | c::cs => safe_read a m i c /\ source a m (i+1) cs
  end.
Record safe a m := Safe {
  cell_space : forall ch p, allowed a ch p -> writable ch m p;
  distinct : apart sizeChunk (offset a) sizeChunk (used a);
  separate_text : forall j, 0 <= j < 5 ->
    apart unitChunk (at_unit (text a) j) sizeChunk (used a) /\
    apart unitChunk (at_unit (text a) j) sizeChunk (offset a);
  separate_dest : forall d i, dest a = Some d -> 0 <= i < limit a ->
    forall ch p, internal a ch p -> apart unitChunk (at_unit d i) ch p;
  live_dest : forall d, dest a = Some d -> live m d;
  can_free : Mem.range_perm m (scratch a) 0 (5*stride) Cur Freeable
}.
Arguments cell_space {a m} _ {ch p}.
Arguments distinct {a m}.
Arguments separate_text {a m}.
Arguments separate_dest {a m}.
Arguments live_dest {a m}.
Arguments can_free {a m}.

Lemma symmetry_apart ch p ch' q : apart ch p ch' q -> apart ch' q ch p.
Proof. unfold apart. intuition congruence. Qed.
Lemma safe_store a m m' ch p v : safe a m -> store ch m p v m' -> safe a m'.
Proof.
  intros S W. pose proof (Mem.storev_store _ _ _ _ _ _ W) as G.
  constructor.
  - intros k q A. eapply store_keeps; [exact W|exact (cell_space S A)].
  - exact (distinct S).
  - exact (separate_text S).
  - exact (separate_dest S).
  - intros d D. specialize (live_dest S d D) as L.
    unfold live in *. rewrite Mem.weak_valid_pointer_spec in *.
    rewrite !Mem.valid_pointer_nonempty_perm in L |- *.
    destruct L as [L|L]; [left|right]; eapply Mem.perm_store_1; eauto.
  - intros i J. eapply Mem.perm_store_1; [exact G|apply (can_free S); exact J].
Qed.
Lemma source_store a m m' ch p v i xs :
  safe a m -> allowed a ch p -> store ch m p v m' -> source a m i xs -> source a m' i xs.
Proof.
  intros S A W. revert i. induction xs as [|c cs IH]; [easy|].
  intros i ((q&E&C&L&B&H&D)&X). split; [|apply IH; exact X].
  exists q. split; [exact E|]. split; [exact C|]. split; [|auto].
  destruct (cell_space S A) as (F&J&_).
  specialize (D ch p A).
  unfold load, store, pointer, ptr, Mem.loadv, Mem.storev in L,W |- *.
  pose proof (size_chunk_pos ch). change (off (at_unit q i) + size_chunk unitChunk
    <= Ptrofs.modulus) in H. pose proof (size_chunk_pos unitChunk).
  rewrite Ptrofs.unsigned_repr in W,L |- * by (unfold Ptrofs.max_unsigned; lia).
  destruct (zle _ _) in W; [|discriminate]. destruct (zle _ _) in L |- *; [|discriminate].
  erewrite Mem.load_store_other; [exact L|exact W|apply symmetry_apart; exact D].
Qed.

Inductive effect a : mem -> Z -> list Z -> mem -> Prop :=
| unchanged m i : effect a m i [] m
| auxiliary m m' i ch p v :
    internal a ch p -> store ch m p v m' -> effect a m i [] m'
| transfer m m' i cs :
    0 <= i -> i+len cs <= limit a -> copied (dest a) m i cs m' -> effect a m i cs m'
| combine m mt m' i xs ys :
    effect a m i xs mt -> effect a mt (i+len xs) ys m' -> effect a m i (xs++ys) m'.

Lemma writes_stable a p m m' i xs j ys :
  safe a m -> source a m j ys ->
  (forall k, i <= k < i+len xs -> allowed a unitChunk (at_unit p k)) ->
  writes (blk p) (off p) m i xs m' -> safe a m' /\ source a m' j ys.
Proof.
  revert m i. induction xs as [|c cs IH]; intros m i S X D W.
  - inversion W; subst; auto.
  - inversion W as [|? ? ? mt ? ? G T]; subst.
    change (store unitChunk m (at_unit p i) (num c) mt) in G.
    rewrite len_cons in D. pose proof (len_pos cs).
    eapply IH; [eapply safe_store; eauto|eapply source_store;
      [exact S|apply (D i); lia|exact G|exact X]| |exact T].
    intros k K. apply D. lia.
Qed.
Lemma stable a m m' i xs j ys :
  safe a m -> source a m j ys -> effect a m i xs m' -> safe a m' /\ source a m' j ys.
Proof.
  intros S X E. induction E; [auto| | |].
  - split; [eapply safe_store; eauto|eapply source_store; [exact S|apply private; exact H|exact H0|auto]].
  - destruct (dest a) as [d|] eqn:D; cbn [copied] in H1; [|subst; auto].
    eapply writes_stable; [exact S|exact X| |exact H1].
    intros k K. apply public; [exact D|lia].
  - destruct (IHE1 S X). apply IHE2; auto.
Qed.
Lemma scratch_effect a m m' i j cs :
  0 <= j -> j+len cs <= 5 -> writes (scratch a) 0 m j cs m' -> effect a m i [] m'.
Proof.
  revert m j. induction cs as [|c cs IH]; intros m j B H W.
  - inversion W; subst. constructor.
  - inversion W as [|? ? ? mt ? ? G T]; subst. rewrite len_cons in H.
    pose proof (len_pos cs).
    eapply combine with (xs:=[]) (ys:=[]) (mt:=mt).
    + eapply auxiliary with (p:=at_unit (text a) j) (v:=num c); [apply temp_cell; lia|exact G].
    + change (effect a mt (i+0) [] m'). rewrite Z.add_0_r. eapply IH; [| |exact T]; lia.
Qed.
Lemma prefix_aux a m mt m' i cs :
  effect a m i [] mt -> effect a mt i cs m' -> effect a m i cs m'.
Proof.
  intros H G. eapply combine with (xs:=[]) (ys:=cs); [exact H|].
  change (effect a mt (i+0) cs m'). rewrite Z.add_0_r. exact G.
Qed.
Lemma suffix_aux a m mt m' i cs :
  effect a m i cs mt -> effect a mt (i+len cs) [] m' -> effect a m i cs m'.
Proof. intros H G. rewrite <- (app_nil_r cs). eapply combine; eauto. Qed.

Definition count m a z := load sizeChunk m (used a) (sz z).
Definition position m a z := load sizeChunk m (offset a) (sz z).
Lemma mark a m u i : safe a m -> count m a u ->
  exists m', store sizeChunk m (offset a) (sz i) m' /\ safe a m' /\
    count m' a u /\ position m' a i /\ effect a m u [] m'.
Proof.
  intros S U. pose proof (cell_space S (private _ _ _ (pos_cell a))) as O.
  destruct (store_exists _ _ _ (sz i) O) as [m' G].
  exists m'. split; [exact G|]. split; [eapply safe_store; eauto|].
  split.
  - eapply store_other; [exact O|exact (cell_space S (private _ _ _ (count_cell a)))
      |exact (distinct S)|exact G|exact U].
  - split; [eapply store_same; [exact G|reflexivity]|].
    eapply auxiliary; [apply pos_cell|exact G].
Qed.
