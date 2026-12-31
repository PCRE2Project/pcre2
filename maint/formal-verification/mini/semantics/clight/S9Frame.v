Definition excludes (P : block -> Z -> Prop) ch p :=
  forall z, off p <= z < off p + size_chunk ch -> ~ P (blk p) z.
Lemma framed_store P m m' ch p v :
  writable ch m p -> excludes P ch p -> store ch m p v m' -> Mem.unchanged_on P m m'.
Proof.
  intros (B&E&_) X W. eapply Mem.storev_unchanged_on; [exact W|].
  rewrite Ptrofs.unsigned_repr by
    (pose proof (size_chunk_pos ch); unfold Ptrofs.max_unsigned; lia).
  exact X.
Qed.
Lemma framed_writes P p m i cs m' :
  room m p i (i+len cs) ->
  (forall j, i <= j < i+len cs -> excludes P unitChunk (at_unit p j)) ->
  writes (blk p) (off p) m i cs m' -> Mem.unchanged_on P m m'.
Proof.
  revert m i. induction cs as [|c cs IH]; intros m i R D W.
  - inversion W; subst. apply Mem.unchanged_on_refl.
  - inversion W as [|? ? ? mt ? ? G T]; subst.
    change (store unitChunk m (at_unit p i) (num c) mt) in G.
    rewrite len_cons in R,D. pose proof (len_pos cs).
    eapply Mem.unchanged_on_trans with (m2:=mt).
    + eapply framed_store; [apply (R i); lia|apply D; lia|exact G].
    + eapply IH with (i:=i+1); [| |exact T].
      * intros j J. eapply store_keeps; [exact G|apply R; lia].
      * intros j J. apply D; lia.
Qed.
Lemma framed_effect P a m i cs m' :
  safe a m -> effect a m i cs m' ->
  (forall ch p, internal a ch p -> excludes P ch p) ->
  (forall d j, dest a = Some d -> i <= j < i + len cs -> excludes P unitChunk (at_unit d j)) ->
  Mem.unchanged_on P m m'.
Proof.
  intros S E A B. induction E.
  - apply Mem.unchanged_on_refl.
  - eapply framed_store; [exact (cell_space S (private _ _ _ H))|apply A; exact H|exact H0].
  - destruct (dest a) as [d|] eqn:D; cbn [copied] in H1.
    + eapply framed_writes with (p:=d) (i:=i) (cs:=cs); [| |exact H1].
      * intros j J. apply (cell_space S),public; [exact D|lia].
      * intros j J. apply B; auto.
    + subst. apply Mem.unchanged_on_refl.
  - rewrite len_cat in B. pose proof (len_pos xs). pose proof (len_pos ys).
    eapply Mem.unchanged_on_trans with (m2:=mt).
    + apply IHE1; [exact S|]. intros d j D J. apply B; auto; lia.
    + apply IHE2; [exact (proj1 (stable _ _ _ _ _ 0 [] S I E1))|].
      intros d j D J. apply B; auto; lia.
Qed.
(* Scratch is fresh in m, so excluding it while proving the body frame
   does not restrict the bytes protected in the caller's memory. *)
Lemma framed_pass P m pat xs d cap u o r m' :
  legal m pat xs d cap u o -> pass_effect m pat xs d cap u o r m' ->
  excludes P sizeChunk u -> excludes P sizeChunk o ->
  (forall b j, d = Some b -> 0 <= j < len (output r) -> excludes P unitChunk (at_unit b j)) ->
  Mem.unchanged_on P m m'.
Proof.
  intros H (mm&t&mt&A&Y&G) U O D.
  eapply Mem.unchanged_on_implies with (P:=fun b z => P b z /\ b <> t).
  - eapply Mem.unchanged_on_trans; [eapply Mem.alloc_unchanged_on; exact A|].
    eapply Mem.unchanged_on_trans with (m2:=mt).
    + eapply framed_effect; [exact (allocated_safe _ _ _ _ _ _ _ _ _ H A)|exact Y| |].
      * intros ch p K. destruct K; intros z Z [Q T].
        -- exact (U z Z Q).
        -- exact (O z Z Q).
        -- exact (T eq_refl).
      * intros b j B J z Z [Q T]. exact (D b j B J z Z Q).
    + eapply Mem.free_unchanged_on; [exact G|]. intros i J [_ T]. contradiction.
  - intros b z Q V. split; [exact Q|].
    eapply Mem.valid_not_valid_diff; [exact V|eapply Mem.fresh_block_alloc; exact A].
Qed.

Definition outside ch p b z :=
  b <> blk p \/ z < off p \/ off p + size_chunk ch <= z.
Definition frame d n u o b z :=
  outside sizeChunk u b z /\ outside sizeChunk o b z /\
  forall p i, d = Some p -> 0 <= i < n -> outside unitChunk (at_unit p i) b z.
Definition stored r (d : option loc) cap :=
  match d with
  | None => []
  | Some _ => if rc r =? 0 then
                if cap <=? len (output r) then [] else output r ++ [0]
              else []
  end.
Lemma frame_u d n u o : excludes (frame d n u o) sizeChunk u.
Proof. intros z Z [[B|B] _]; [contradiction|lia]. Qed.
Lemma frame_o d n u o : excludes (frame d n u o) sizeChunk o.
Proof. intros z Z [_ [[B|B] _]]; [contradiction|lia]. Qed.
Lemma frame_d b n u o i :
  0 <= i < n -> excludes (frame (Some b) n u o) unitChunk (at_unit b i).
Proof.
  intros I z Z [_ [_ D]]. destruct (D b i eq_refl I) as [B|B]; [contradiction|lia].
Qed.
Lemma final_frame m pat xs d cap u o r m' :
  legal m pat xs d cap u o -> final_effect m pat xs d cap u o r m' ->
  Mem.unchanged_on (frame d (len (stored r d cap)) u o) m m'.
Proof.
  intros H (mq&E&Y).
  pose proof (after_query _ _ _ _ _ _ _ _ _ _ H max_fits E) as T.
  eapply Mem.unchanged_on_trans with (m2:=mq).
  - eapply framed_pass;
      [exact (legal_weaken _ _ _ _ _ _ _ None _ H max_fits (or_introl eq_refl))
      |exact E|apply frame_u|apply frame_o|intros; discriminate].
  - unfold stored. destruct (rc r =? 0) eqn:B.
    + destruct d as [b|]; [|subst; apply Mem.unchanged_on_refl].
      destruct (cap <=? len (output r)) eqn:C; [subst; apply Mem.unchanged_on_refl|].
      apply Z.leb_gt in C. pose proof (len_pos (output r)).
      pose proof (capacity_fits T) as F. unfold fits in F.
      destruct Y as (mt&A&G). eapply Mem.unchanged_on_trans with (m2:=mt).
      * eapply framed_pass; [|exact A|apply frame_u|apply frame_o|].
        -- eapply legal_weaken; [exact T|unfold fits; lia|right; split; [reflexivity|lia]].
        -- intros p j D J. injection D as D; subst p. apply frame_d.
           rewrite len_cat. change (0<= j < len (output r)+1). lia.
      * eapply framed_store; [| |exact G].
        -- apply (grows_keeps _ _ (grows_pass _ _ _ _ _ _ _ _ _ A)).
           apply (proj1 (proj2 (buffer_space T))). lia.
        -- apply frame_d. rewrite len_cat. change (0 <= len (output r) < len (output r)+1). lia.
    + eapply framed_store; [exact (count_space T)|apply frame_u|exact Y].
Qed.
