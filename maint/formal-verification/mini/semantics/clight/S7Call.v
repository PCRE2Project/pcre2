(* Caller obligations. Location offsets are bytes; all scalar arguments and
   array indices are in code units. Empty ranges require no access. *)
Definition available m d cap u o :=
  match d with
  | None => True
  | Some b => live m b /\ room m b 0 cap /\
      forall j, 0 <= j < cap ->
        apart unitChunk (at_unit b j) sizeChunk u /\
        apart unitChunk (at_unit b j) sizeChunk o
  end.
Definition readable m pat d cap u o i c :=
  exists p, pat = Some p /\ valid c /\
    load unitChunk m (at_unit p i) (num c) /\
    0 <= off (at_unit p i) /\ off (at_unit p i) + stride <= Ptrofs.modulus /\
    apart sizeChunk u unitChunk (at_unit p i) /\
    apart sizeChunk o unitChunk (at_unit p i) /\
    forall b j, d = Some b -> 0 <= j < cap ->
      apart unitChunk (at_unit b j) unitChunk (at_unit p i).
Fixpoint initialized m pat d cap u o i xs :=
  match xs with
  | [] => True
  | c::cs => readable m pat d cap u o i c /\ initialized m pat d cap u o (i+1) cs
  end.
Record legal m pat xs d cap u o := Legal {
  size_fits : fits (len xs);
  capacity_fits : fits cap;
  count_space : writable sizeChunk m u;
  offset_space : writable sizeChunk m o;
  cells_apart : apart sizeChunk o sizeChunk u;
  buffer_space : available m d cap u o;
  pattern_data : initialized m pat d cap u o 0 xs
}.
Arguments size_fits {m pat xs d cap u o}.
Arguments capacity_fits {m pat xs d cap u o}.
Arguments count_space {m pat xs d cap u o}.
Arguments offset_space {m pat xs d cap u o}.
Arguments cells_apart {m pat xs d cap u o}.
Arguments buffer_space {m pat xs d cap u o}.
Arguments pattern_data {m pat xs d cap u o}.

Lemma writable_block ch m p : writable ch m p -> Mem.valid_block m (blk p).
Proof.
  intros (_&_&A). eapply Mem.valid_access_valid_block, Mem.valid_access_implies;
    [exact A|constructor].
Qed.
Lemma load_block ch m p v : load ch m p v -> Mem.valid_block m (blk p).
Proof.
  unfold load,pointer,ptr,Mem.loadv. destruct (zle _ _); [|discriminate].
  intro H. eapply Mem.valid_access_valid_block, Mem.valid_access_implies;
    [eapply Mem.load_valid_access; exact H|constructor].
Qed.
Lemma alloc_load m mm t ch p v :
  Mem.alloc m 0 (5*stride) = (mm,t) -> load ch m p v -> load ch mm p v.
Proof.
  unfold load,pointer,ptr,Mem.loadv. destruct (zle _ _); [|discriminate].
  intros A L. eapply Mem.load_alloc_other; eauto.
Qed.
Lemma free_load m mm t ch p v :
  Mem.free m t 0 (5*stride) = Some mm -> blk p <> t -> load ch m p v -> load ch mm p v.
Proof.
  unfold load,pointer,ptr,Mem.loadv. destruct (zle _ _); [|discriminate].
  intros A N L. erewrite Mem.load_free; [exact L|exact A|auto].
Qed.
Lemma alloc_writable m mm t ch p :
  Mem.alloc m 0 (5*stride) = (mm,t) -> writable ch m p -> writable ch mm p.
Proof.
  intros A (B&C&D). split; [exact B|]. split; [exact C|].
  eapply Mem.valid_access_alloc_other; eauto.
Qed.
Lemma live_grows m mm p :
  (forall b i k r, Mem.perm m b i k r -> Mem.perm mm b i k r) ->
  live m p -> live mm p.
Proof.
  unfold live. rewrite !Mem.weak_valid_pointer_spec, !Mem.valid_pointer_nonempty_perm.
  intros K [H|H]; [left|right]; apply K; exact H.
Qed.
Lemma scratch_space m mm t j :
  Mem.alloc m 0 (5*stride) = (mm,t) -> 0 <= j < 5 ->
  writable unitChunk mm (at_unit (Loc t 0) j).
Proof.
  intros A J. unfold writable. cbn [at_unit off blk].
  change (0 <= 0+stride*j /\ 0+stride*j+stride <= Ptrofs.modulus /\
    Mem.valid_access mm unitChunk t (0+stride*j) Writable).
  assert (5*stride <= Ptrofs.modulus) by (compute; discriminate).
  split; [unfold stride; lia|]. split; [unfold stride in *; lia|].
  apply Mem.valid_access_freeable_any.
  eapply Mem.valid_access_alloc_same; [exact A|unfold stride; lia| |].
  - change (0+stride*j+stride <= 5*stride). unfold stride. lia.
  - change (stride | 0+stride*j). exists j. ring.
Qed.
Lemma scratch_fresh m mm t ch p :
  Mem.alloc m 0 (5*stride) = (mm,t) -> writable ch m p -> blk p <> t.
Proof.
  intros A W. apply Mem.valid_not_valid_diff with (m:=m);
    [exact (writable_block _ _ _ W)|eapply Mem.fresh_block_alloc; exact A].
Qed.
Lemma allocated_safe m mm t pat xs d cap u o :
  legal m pat xs d cap u o -> Mem.alloc m 0 (5*stride) = (mm,t) ->
  safe (Cfg pat (len xs) d cap u o t) mm.
Proof.
  intros H A. pose proof (buffer_space H) as R.
  pose proof (scratch_fresh _ _ _ _ _ A (count_space H)).
  pose proof (scratch_fresh _ _ _ _ _ A (offset_space H)).
  constructor; cbn [text used offset scratch dest limit].
  - intros ch p [ch' p' K|b j D J].
    + destruct K; [eapply alloc_writable; [exact A|exact (count_space H)]
      |eapply alloc_writable; [exact A|exact (offset_space H)]
      |eapply scratch_space; eauto].
    + cbn [dest] in D. subst d. eapply alloc_writable; [exact A|apply R; exact J].
  - exact (cells_apart H).
  - intros j J. split; left; apply not_eq_sym; assumption.
  - intros b i D J ch p K. subst d. destruct R as (L&Y&Z).
    destruct K; [apply Z; exact J|apply Z; exact J|].
    left. exact (scratch_fresh _ _ _ _ _ A (Y i J)).
  - intros b D. subst d. eapply live_grows; [|exact (proj1 R)].
    intros. eapply Mem.perm_alloc_1; eauto.
  - intros i J. eapply Mem.perm_alloc_2; eauto.
Qed.
Lemma allocated_source m mm t pat d cap u o n i xs :
  initialized m pat d cap u o i xs -> Mem.alloc m 0 (5*stride) = (mm,t) ->
  source (Cfg pat n d cap u o t) mm i xs.
Proof.
  intros X A. revert i X. induction xs as [|c xs IH]; [easy|].
  intros i ((p&D&C&L&B&E&U&O&Y)&X). split; [|apply IH; exact X].
  exists p. split; [exact D|]. split; [exact C|]. split; [eapply alloc_load; eauto|].
  split; [exact B|]. split; [exact E|].
  intros ch q [ch' q' K|b j G J]; [|exact (Y b j G J)].
  destruct K; [exact U|exact O|]. left.
  apply not_eq_sym. apply Mem.valid_not_valid_diff with (m:=m);
    [exact (load_block _ _ _ _ L)|eapply Mem.fresh_block_alloc; exact A].
Qed.

Definition pass_effect m pat xs d lim u o r m' :=
  exists mm t mt, Mem.alloc m 0 (5*stride) = (mm,t) /\
    effect (Cfg pat (len xs) d lim u o t) mm 0 (output r) mt /\
    Mem.free mt t 0 (5*stride) = Some m'.
Definition scan_values pat xs d lim u o :=
  [optptr pat; sz (len xs); optptr d; sz lim; pointer u; pointer o].
Theorem scan_correct m pat xs d lim u o :
  legal m pat xs d lim u o ->
  let r := translate lim xs in
  exists m', call m (Internal Pipeline.f_scan) (scan_values pat xs d lim u o) E0 m' (num (rc r)) /\
    pass_effect m pat xs d lim u o r m' /\
    load sizeChunk m' u (sz (len (output r))) /\ load sizeChunk m' o (sz (pos r)).
Proof.
  intros H r. destruct (Mem.alloc m 0 (5*stride)) as [mm t] eqn:A.
  set (a := Cfg pat (len xs) d lim u o t).
  set (le := initial f_scan (scan_args a)).
  assert (P : params a le) by (unfold params; repeat split; reflexivity).
  pose proof (allocated_safe _ _ _ _ _ _ _ _ _ H A) as S.
  destruct (scan_body a le mm xs P S
    (allocated_source _ _ _ _ _ _ _ _ (len xs) _ _ (pattern_data H) A)
    eq_refl (size_fits H) (capacity_fits H)) as (lt&mt&E&Y&U&O).
  destruct (Mem.range_perm_free _ _ _ _ (can_free (proj1 (stable _ _ _ _ _ 0 [] S I Y))))
    as (m'&G).
  exists m'. split.
  - eapply eval_funcall_internal with (e:=locals a) (le1:=le) (m1:=mm) (m2:=mt).
    + eapply function_entry2_intro; [norep|norep| | |reflexivity].
      * repeat (apply list_disjoint_cons_l; [|simpl; intuition discriminate]).
        intros x y g. inversion g.
      * eapply alloc_variables_cons with (m1:=mm) (b1:=t); [exact A|constructor].
    + apply restore. rewrite body_scan. exact E.
    + split; [discriminate|reflexivity].
    + change (match Mem.free mt t 0 (5*stride) with Some m0 => Some m0 | None => None end
        = Some m'). change (Mem.free mt t 0 (5*stride) = Some m') in G. rewrite G. reflexivity.
  - split; [exists mm,t,mt; auto|]. split.
    + eapply free_load; [exact G|exact (scratch_fresh _ _ _ _ _ A (count_space H))|exact U].
    + eapply free_load; [exact G|exact (scratch_fresh _ _ _ _ _ A (offset_space H))|exact O].
Qed.
