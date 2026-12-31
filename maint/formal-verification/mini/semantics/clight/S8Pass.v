Definition grows m m' := forall b i k r, Mem.perm m b i k r -> Mem.perm m' b i k r.
Lemma grows_write m m' ch p v : store ch m p v m' -> grows m m'.
Proof.
  intros G b i k r H. eapply Mem.perm_store_1; [eapply Mem.storev_store; exact G|exact H].
Qed.
Lemma grows_effect a m i w m' : effect a m i w m' -> grows m m'.
Proof.
  induction 1.
  - unfold grows; auto.
  - eapply grows_write; eauto.
  - destruct (dest a) as [p|]; cbn [copied] in H1; [|subst; unfold grows; auto].
    clear H H0. induction H1; [unfold grows; auto|].
    intros b' j k r P. apply IHwrites. eapply Mem.perm_store_1;
      [eapply Mem.storev_store; exact H|exact P].
  - intros b j k r P. auto.
Qed.
Lemma grows_pass m pat xs d lim u o r m' :
  pass_effect m pat xs d lim u o r m' -> grows m m'.
Proof.
  intros (mm&t&mt&A&E&G) b i k p H.
  eapply Mem.perm_free_1; [exact G| |].
  - left. eapply Mem.valid_not_valid_diff;
      [eapply Mem.perm_valid_block; exact H|eapply Mem.fresh_block_alloc; exact A].
  - apply (grows_effect _ _ _ _ _ E). eapply Mem.perm_alloc_1; eauto.
Qed.
Lemma grows_keeps m m' : grows m m' -> keeps m m'.
Proof.
  intros K ch p (B&E&R&Y). split; [exact B|]. split; [exact E|]. split; [|exact Y].
  intros i I. apply K,R,I.
Qed.
Lemma initialized_weaken m pat d cap u o i xs d' n :
  initialized m pat d cap u o i xs ->
  (d' = None \/ (d' = d /\ n <= cap)) -> initialized m pat d' n u o i xs.
Proof.
  intros X Y. revert i X. induction xs; [easy|].
  intros i ((p&D&C&L&B&E&U&O&Z)&X). split; [|apply IHxs; auto].
  exists p. split; [exact D|]. split; [exact C|]. split; [exact L|].
  split; [exact B|]. split; [exact E|]. split; [exact U|]. split; [exact O|].
  intros q j Q J. destruct Y as [Y|[Y G]]; [congruence|]. subst. apply Z; auto; lia.
Qed.
Lemma legal_weaken m pat xs d cap u o d' n :
  legal m pat xs d cap u o -> fits n -> (d' = None \/ (d' = d /\ n <= cap)) ->
  legal m pat xs d' n u o.
Proof.
  intros H N Y. destruct H. constructor; auto.
  - destruct Y as [Y|[Y G]]; subst; [exact I|].
    destruct d as [b|]; [|exact I]. destruct buffer_space0 as (L&R&S).
    split; [exact L|]. split; intros i J; [apply R|apply S]; lia.
  - eapply initialized_weaken; eauto.
Qed.
Lemma restored m mt mm t pat xs d cap u o i n lim :
  initialized m pat d cap u o i xs ->
  source (Cfg pat n None lim u o t) mt i xs ->
  Mem.free mt t 0 (5*stride) = Some mm -> ~Mem.valid_block m t ->
  initialized mm pat d cap u o i xs.
Proof.
  intros X Y G T. revert i X Y. induction xs; [easy|].
  intros i ((p&D&C&L&B&E&U&O&Z)&X) ((q&D'&C'&L'&_)&Y).
  cbn [input] in D'. assert (q = p) by congruence. subst q.
  split; [|eapply IHxs; eauto]. exists p. split; [exact D|]. split; [exact C|].
  split; [|auto]. eapply free_load; [exact G| |exact L'].
  eapply Mem.valid_not_valid_diff; [exact (load_block _ _ _ _ L)|exact T].
Qed.
Lemma after_query m pat xs d cap u o lim r m' :
  legal m pat xs d cap u o -> fits lim -> pass_effect m pat xs None lim u o r m' ->
  legal m' pat xs d cap u o.
Proof.
  intros H F E. pose proof (grows_pass _ _ _ _ _ _ _ _ _ E) as K.
  pose proof (grows_keeps _ _ K) as W. constructor.
  - exact (size_fits H).
  - exact (capacity_fits H).
  - apply W. exact (count_space H).
  - apply W. exact (offset_space H).
  - exact (cells_apart H).
  - pose proof (buffer_space H) as R. destruct d; [|exact I]. destruct R as (L&R&D).
    split; [exact (live_grows m m' _ K L)|]. split; [eapply keep_room; eauto|exact D].
  - pose proof (legal_weaken _ _ _ _ _ _ _ None _ H F (or_introl eq_refl)) as H'.
    destruct E as (mm&t&mt&A&Y&G).
    pose proof (allocated_source _ _ _ _ _ _ _ _ (len xs) _ _ (pattern_data H') A) as X.
    eapply restored; [exact (pattern_data H)| |exact G|eapply Mem.fresh_block_alloc; exact A].
    exact (proj2 (stable _ _ _ _ _ _ _ (allocated_safe _ _ _ _ _ _ _ _ _ H' A) X Y)).
Qed.

(* A successful first pass determines all requests of the second pass,
   even when its limit is smaller than that of the first pass. *)
Definition sound_result lim i u xs r :=
  (rc r = 0 \/ rc r = 1 \/ rc r = 2) /\
  (rc r = 0 -> pos r = i+len xs /\ u + len (output r) <= lim /\ Forall valid (output r)).
Lemma walk_sound lim : forall xs i u,
  Forall valid xs -> sound_result lim i u xs (walk lim i u xs).
Proof.
  fix IH 1. intros xs i u V. destruct xs as [|c cs].
  - cbn [walk]. unfold request,sound_result. destruct (u + len [92;122] <=? lim) eqn:D.
    + apply Z.leb_le in D. split; [left; reflexivity|]. intros _.
      split; [cbn [prepend pos]; change (i=i+0); lia|].
      split; [exact D|exact (spelling_valid Stop 0 ltac:(small))].
    + split; [right;right;reflexivity|discriminate].
  - apply Forall_cons_iff in V. destruct V as [C V]. cbn [walk].
    destruct (c =? 92) eqn:D.
    + destruct cs as [|x ys]; [split; [right;left;reflexivity|discriminate]|].
      apply Forall_cons_iff in V. destruct V as [X V].
      specialize (IH ys (i+1+1) (u+len (spelling Lit x)) V).
      unfold request. destruct (u+len (spelling Lit x) <=? lim);
        [|split; [right;right;reflexivity|discriminate]].
      destruct IH as [R K]. split; [exact R|]. intro Z. destruct (K Z) as (P&B&Q).
      cbn [prepend pos output]. rewrite P, !len_cons, len_cat, Z.add_assoc.
      split; [lia|]. split; [lia|]. apply Forall_app. split; [apply spelling_valid;auto|auto].
    + specialize (IH cs (i+1) (u+len (spelling (classify c) c)) V).
      unfold request. destruct (u+len (spelling (classify c) c) <=? lim);
        [|split; [right;right;reflexivity|discriminate]].
      destruct IH as [R K]. split; [exact R|]. intro Z. destruct (K Z) as (P&B&Q).
      cbn [prepend pos output]. rewrite P, len_cons, len_cat, Z.add_assoc.
      split; [lia|]. split; [lia|]. apply Forall_app. split; [apply spelling_valid;auto|auto].
Qed.
Lemma walk_replay lim lim' : forall xs i u,
  rc (walk lim i u xs) = 0 -> u + len (output (walk lim i u xs)) <= lim' ->
  walk lim' i u xs = walk lim i u xs.
Proof.
  fix IH 1. intros xs i u. destruct xs as [|c cs]; cbn [walk]; unfold request.
  - destruct (u+len [92;122] <=? lim); [|discriminate].
    intros _ B. change (u+len [92;122] <= lim') in B.
    rewrite (proj2 (Z.leb_le _ _) B). reflexivity.
  - destruct (c =? 92).
    + destruct cs as [|x ys]; [discriminate|].
      destruct (u+len (spelling Lit x) <=? lim); [|discriminate].
      cbn [prepend rc output]. intros H B. rewrite len_cat in B.
      pose proof (len_pos (output (walk lim (i+1+1) (u+len (spelling Lit x)) ys))).
      rewrite (proj2 (Z.leb_le (u+len (spelling Lit x)) lim') ltac:(lia)),
        (IH ys _ _ H ltac:(lia)). reflexivity.
    + destruct (u+len (spelling (classify c) c) <=? lim); [|discriminate].
      cbn [prepend rc output]. intros H B. rewrite len_cat in B.
      pose proof (len_pos (output (walk lim (i+1) (u+len (spelling (classify c) c)) cs))).
      rewrite (proj2 (Z.leb_le (u+len (spelling (classify c) c)) lim') ltac:(lia)),
        (IH cs _ _ H ltac:(lia)). reflexivity.
Qed.
Definition maximum := Word.max_unsigned / stride - 1.
Definition first_pass := translate maximum.
Lemma max_fits : fits maximum.
Proof. vm_compute. split; discriminate. Qed.
Lemma first_eq xs : first_pass xs = prepend [92;65] (walk maximum 0 2 xs).
Proof. reflexivity. Qed.
Lemma data_valid m pat d cap u o i xs :
  initialized m pat d cap u o i xs -> Forall valid xs.
Proof.
  revert i. induction xs; intros i X; [constructor|].
  destruct X as ((p&D&C&_)&T). constructor; [exact C|eapply IHxs; eauto].
Qed.
Lemma first_sound xs : Forall valid xs -> sound_result maximum 0 0 xs (first_pass xs).
Proof.
  intro V. rewrite first_eq. destruct (walk_sound maximum xs 0 2 V) as [R K].
  split; [exact R|]. intro H. destruct (K H) as (P&B&Q).
  split; [exact P|]. cbn [prepend output]. split.
  - rewrite len_cat. change (0+(2+len (output (walk maximum 0 2 xs))) <= maximum). lia.
  - apply Forall_app. split; [exact (spelling_valid Start 0 ltac:(small))|auto].
Qed.
Lemma replay xs lim : rc (first_pass xs) = 0 -> len (output (first_pass xs)) <= lim ->
  translate lim xs = first_pass xs.
Proof.
  rewrite first_eq. cbn [prepend rc output]. rewrite len_cat.
  intros H B. pose proof (len_pos (output (walk maximum 0 2 xs))).
  unfold translate,request. rewrite (proj2 (Z.leb_le (0+len [92;65]) lim) ltac:(lia)).
  rewrite (walk_replay maximum lim xs 0 2 H B). reflexivity.
Qed.
