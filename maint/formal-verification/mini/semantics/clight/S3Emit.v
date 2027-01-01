Definition accepts a u w := u+len w <=? limit a.
Definition added (b : bool) (w : list Z) := if b then w else [].
Definition appended a m w ok m' :=
  call m (Internal Pipeline.f_append)
    (app_args (dest a) (limit a) (used a) (text a) (len w)) E0 m' (success ok).
Lemma text_room a m n : safe a m -> n <= 5 -> room m (text a) 0 n.
Proof.
  intros S H i I. apply (cell_space S), private, temp_cell. lia.
Qed.
Lemma dest_ready a m u n :
  safe a m -> 0 <= u -> u+n <= limit a -> n <= 5 ->
  destination m (dest a) u n (used a) (text a).
Proof.
  intros S U H F. destruct (dest a) as [d|] eqn:D; [|easy].
  split; [exact (live_dest S d D)|]. split.
  - intros i I. apply (cell_space S), public; auto; lia.
  - intros i I. specialize (separate_dest S d i D ltac:(lia)) as K.
    split; [apply K,count_cell|]. intros j J. apply K,temp_cell. lia.
Qed.
Lemma push a m u i w :
  safe a m -> count m a u -> position m a i -> 0 <= u <= limit a -> fits (limit a) ->
  Forall valid w -> len w <= 5 -> reads m (text a) 0 w ->
  exists m', appended a m w (accepts a u w) m' /\
    effect a m u (added (accepts a u w) w) m' /\
    count m' a (u + len (added (accepts a u w) w)) /\ position m' a i.
Proof.
  intros S L P U F V N R. unfold accepts, fits in *. pose proof (len_pos w).
  destruct (u+len w <=? limit a) eqn:Hok.
  - apply Z.leb_le in Hok.
    pose proof (cell_space S (private _ _ _ (count_cell a))) as A.
    pose proof (cell_space S (private _ _ _ (pos_cell a))) as B.
    destruct (append_success w m (dest a) (text a) (used a) u (limit a)
      ltac:(lia) Hok ltac:(lia) A L (text_room _ _ _ S N) R V
      (dest_ready a m u (len w) S ltac:(lia) Hok N))
      as (mt & m' & E & W & G & K).
    assert (Y : effect a m u w mt) by (apply transfer; auto; lia).
    assert (T : safe a mt).
    { exact (proj1 (stable a m mt u w 0 [] S I Y)). }
    exists m'. split; [exact E|]. split.
    + eapply suffix_aux; [exact Y|]. eapply auxiliary; [apply count_cell|exact G].
    + split; [exact K|]. eapply store_other;
        [exact (cell_space T (private _ _ _ (count_cell a)))
        |exact (cell_space T (private _ _ _ (pos_cell a)))
        |apply symmetry_apart; exact (distinct T)|exact G|].
      destruct (dest a) as [d|] eqn:D; cbn [copied] in W; [|subst; auto].
      eapply writes_other with (p:=d) (i:=u) (cs:=w).
      * intros j J. eapply (cell_space S),public; [exact D|lia].
      * exact B.
      * intros j J. apply (separate_dest S d j D ltac:(lia)),pos_cell.
      * exact W.
      * exact P.
  - apply Z.leb_gt in Hok. exists m. split.
    + assert (5 <= Word.max_unsigned) by (compute; discriminate).
      apply append_failure with (used:=u); unfold fits; auto; lia.
    + split; [constructor|]. change (count m a (u+0) /\ position m a i).
      rewrite Z.add_0_r. auto.
Qed.
Lemma prepare a m k c u i :
  safe a m -> count m a u -> position m a i -> valid c ->
  exists mt, writes (scratch a) 0 m 0 (spelling k c) mt /\
    safe a mt /\ count mt a u /\ position mt a i /\ reads mt (text a) 0 (spelling k c).
Proof.
  intros S U P C. destruct (fragment_total (scratch a) m k c C
    (text_room a m 5 S ltac:(lia))) as (mt & E & W & R).
  pose proof (spelling_length k c).
  pose proof (text_room a m (0+len (spelling k c)) S ltac:(lia)) as A.
  pose proof (scratch_effect a m mt u 0 (spelling k c) ltac:(lia) ltac:(lia) W) as Y.
  exists mt. split; [exact W|]. split; [exact (proj1 (stable _ _ _ _ _ 0 [] S I Y))|].
  split.
  - eapply writes_other; [exact A|exact (cell_space S (private _ _ _ (count_cell a)))
      |intros j J; exact (proj1 (separate_text S j ltac:(lia)))|exact W|exact U].
  - split; [|exact R]. eapply writes_other;
      [exact A|exact (cell_space S (private _ _ _ (pos_cell a)))
      |intros j J; exact (proj2 (separate_text S j ltac:(lia)))|exact W|exact P].
Qed.
Lemma emit a m le k c u i id id' ke ce :
  params a le -> safe a m -> count m a u -> position m a i ->
  0 <= u <= limit a -> fits (limit a) -> valid c ->
  eval_expr ge (locals a) le m ke (num (tag k)) -> typeof ke = tint ->
  eval_expr ge (locals a) le m ce (num c) -> (typeof ce = unitType \/ typeof ce = tint) ->
  (id = _t'5 \/ id = _t'7) -> (id' = _t'6 \/ id' = _t'8) ->
  let w := spelling k c in let ok := accepts a u w in
  exists le' m' lt mt,
    run (locals a) le m (frag_stmt id ke ce) E0 lt mt Out_normal /\
    run (locals a) lt mt (append_stmt id') E0 le' m' (app_out ok) /\
    params a le' /\ PTree.get _i le' = PTree.get _i le /\
    effect a m u (added ok w) m' /\ count m' a (u+len (added ok w)) /\ position m' a i.
Proof.
  intros P S U O B F C K T X Y J J' w ok.
  destruct (prepare a m k c u i S U O C) as (mt&W&S'&U'&O'&R).
  pose proof (spelling_length k c).
  destruct (push a mt u i w S' U' O' B F (spelling_valid k c C) (proj2 H) R)
    as (m'&A&E&Z&G).
  assert (P' : params a (set_n id (len w) le)).
  { fields P. destruct J; subst id; unfold params,set_n; repeat split; lookup. }
  exists (PTree.set id' (success ok) (set_n id (len w) le)), m',
    (set_n id (len w) le), mt. split; [exact (frag_run a le m mt id k c ke ce C W K T X Y)|].
  split.
  - eapply app_run; [exact P'|apply PTree.gss|exact A].
  - split.
    + fields P'. destruct J'; subst id'; unfold params; repeat split; lookup.
    + split.
      * destruct J,J'; subst id id'; unfold set_n; lookup.
      * split; [|auto]. eapply prefix_aux; [|exact E].
        eapply scratch_effect with (cs:=spelling k c) (j:=0); [lia|lia|exact W].
Qed.
