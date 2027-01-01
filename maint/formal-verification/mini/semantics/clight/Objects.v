(* Two refinements of the caller contract. Keep the subobject witness:
   erasing it to a block and offset forgets which end is one-past. *)
Module Objects.

Record region := Region { base : loc; extent : Z }.
Definition erase := @option_map region loc base.
Definition space m r perm :=
  0 < extent r /\ 0 <= off (base r) /\
  off (base r) + stride * extent r < Ptrofs.modulus /\
  forall i, 0 <= i < extent r ->
    Mem.valid_access m unitChunk (blk (base r)) (off (at_unit (base r) i)) perm.
Definition forms m r i := space m r Nonempty /\ 0 <= i <= extent r.
Definition access m r perm i := space m r perm /\ 0 <= i < extent r.

Lemma weaken_space m r p : space m r p -> space m r Nonempty.
Proof.
  intros (N&B&E&A). split; [exact N|]. split; [exact B|]. split; [exact E|].
  intros i I. eapply Mem.valid_access_implies; [apply A; exact I|constructor].
Qed.
Lemma space_grows m m' r p : grows m m' -> space m r p -> space m' r p.
Proof.
  intros G (N&B&E&A). split; [exact N|]. split; [exact B|]. split; [exact E|].
  intros i I. destruct (A i I) as [P D]. split; [intros z Z; apply G,P,Z|exact D].
Qed.
Lemma in_bounds m r p i : access m r p i ->
  forms m r i /\ 0 <= off (at_unit (base r) i) /\
  off (at_unit (base r) i) + stride <= Ptrofs.modulus /\
  Mem.valid_access m unitChunk (blk (base r)) (off (at_unit (base r) i)) p.
Proof.
  intros [S I]. split; [split; [eapply weaken_space; eauto|lia]|].
  destruct S as (_&B&E&A). split; [|split; [|apply A; exact I]].
  all: cbn [off at_unit]; unfold stride in *; lia.
Qed.
Lemma formation m r i : forms m r i ->
  sem_binary_operation ge Oadd (pointer (base r)) (tptr unitType) (sz i) sizeType m =
    Some (pointer (at_unit (base r) i)) /\
  Ptrofs.unsigned (Ptrofs.repr (off (at_unit (base r) i))) = off (at_unit (base r) i).
Proof.
  intros [(_&B&E&_) I]. cbn [off at_unit].
  split.
  - apply index_op. unfold fits. change (0 <= i <= Ptrofs.modulus - 1).
    unfold stride in *; lia.
  - apply Ptrofs.unsigned_repr. unfold Ptrofs.max_unsigned. unfold stride in *; lia.
Qed.
Lemma space_live m r p : space m r p -> live m (base r).
Proof.
  intro S. destruct (weaken_space _ _ _ S) as (N&B&E&A).
  unfold live. rewrite Ptrofs.unsigned_repr by
    (unfold Ptrofs.max_unsigned; unfold stride in *; lia).
  apply Mem.valid_pointer_implies, Mem.valid_pointer_nonempty_perm.
  specialize (A 0 ltac:(lia)). cbn [off at_unit] in A.
  rewrite Z.mul_0_r,Z.add_0_r in A. eapply Mem.valid_access_perm; exact A.
Qed.

(* A prefix is evidence for concrete values, not a promise that the rest
   has never been written. Scratch is reused after longer fragments. *)
Definition prefix m r xs :=
  len xs <= extent r /\ Forall valid xs /\ reads m (base r) 0 xs.
Lemma reads_index m b i xs j :
  reads m b i xs -> Forall valid xs -> i <= j < i+len xs ->
  exists c, valid c /\ load unitChunk m (at_unit b j) (num c).
Proof.
  revert i. induction xs as [|c xs IH]; intros i R V J.
  - change (i <= j < i+0) in J. lia.
  - destruct R as [L R]. apply Forall_cons_iff in V. destruct V as [C V].
    destruct (Z.eq_dec j i); [subst; eauto|].
    rewrite len_cons in J. apply (IH (i+1)); auto; lia.
Qed.
Definition initialized_read m r xs i :=
  prefix m r xs /\ access m r Readable i /\ i < len xs /\
  exists c, valid c /\ load unitChunk m (at_unit (base r) i) (num c).
Lemma read_prefix m r xs i :
  space m r Readable -> prefix m r xs -> 0 <= i < len xs ->
  initialized_read m r xs i.
Proof.
  intros S P I. split; [exact P|]. destruct P as (B&V&R).
  split; [split; [exact S|lia]|].
  split; [lia|]. eapply reads_index; [exact R|exact V|lia].
Qed.

Definition disjoint_cells r u o := forall i, 0 <= i < extent r ->
  apart unitChunk (at_unit (base r) i) sizeChunk u /\
  apart unitChunk (at_unit (base r) i) sizeChunk o.
Definition apart_arrays r s := forall i j, 0 <= i < extent r -> 0 <= j < extent s ->
  apart unitChunk (at_unit (base r) i) unitChunk (at_unit (base s) j).
Record regions m pat xs dst cap u o := Regions {
  lengths : fits (len xs) /\ fits cap;
  cells : writable sizeChunk m u /\ writable sizeChunk m o /\ apart sizeChunk o sizeChunk u;
  pattern_region : match pat with
    | None => xs = []
    | Some r => space m r Readable /\ prefix m r xs /\ disjoint_cells r u o
    end;
  buffer_region : match dst with
    | None => True
    | Some s => space m s Writable /\ cap <= extent s /\ disjoint_cells s u o
    end;
  different : forall r s, pat = Some r -> dst = Some s -> apart_arrays s r
}.

Lemma input_bridge m r xs dst cap u o i :
  space m r Readable -> disjoint_cells r u o ->
  (forall b j k, erase dst = Some b -> 0 <= j < cap -> 0 <= k < extent r ->
    apart unitChunk (at_unit b j) unitChunk (at_unit (base r) k)) ->
  0 <= i -> i+len xs <= extent r -> Forall valid xs -> reads m (base r) i xs ->
  initialized m (Some (base r)) (erase dst) cap u o i xs.
Proof.
  intros S D A. revert i. induction xs as [|c xs IH]; [easy|].
  intros i I B V [L R]. rewrite len_cons in B. pose proof (len_pos xs).
  apply Forall_cons_iff in V. destruct V as [C V].
  split; [|apply IH; auto; lia].
  destruct (in_bounds m r Readable i ltac:(split; [exact S|lia])) as (_&Lo&Hi&_).
  destruct (D i ltac:(lia)) as [U O]. exists (base r). split; [reflexivity|].
  split; [exact C|]. split; [exact L|]. split; [exact Lo|]. split; [exact Hi|].
  split; [apply symmetry_apart; exact U|]. split; [apply symmetry_apart; exact O|].
  intros b j Eq J. apply A; auto; lia.
Qed.
Theorem erase_regions m pat xs dst cap u o :
  regions m pat xs dst cap u o -> legal m (erase pat) xs (erase dst) cap u o.
Proof.
  intros [[N C] [U [O D]] P B A]. constructor; auto.
  - destruct dst as [s|]; [|exact I]. destruct B as (S&E&K).
    split; [eapply space_live; eauto|]. split.
    + intros i J. exact (proj2 (in_bounds m s Writable i ltac:(split; [exact S|lia]))).
    + intros i J. apply K; lia.
  - destruct pat as [r|]; [|rewrite P; exact I]. destruct P as (S&(E&V&R)&K).
    apply input_bridge; auto; try lia.
    intros b j k Eq J H. destruct dst as [s|]; [|discriminate].
    inversion Eq; subst. destruct B as (_&Y&_). apply (A r s); auto; lia.
Qed.

(* Use permissions, not valid_block, for the end of a lifetime. *)
Definition local_array t := Region (Loc t 0) 5.
Lemma allocated_array m mm t :
  Mem.alloc m 0 (5*stride) = (mm,t) -> space mm (local_array t) Writable.
Proof.
  intro A. split; [vm_compute; reflexivity|]. split; [reflexivity|].
  split; [vm_compute; reflexivity|].
  intros i I. exact (proj2 (proj2 (scratch_space _ _ _ i A I))).
Qed.
Lemma released_array mt m' t :
  Mem.free mt t 0 (5*stride) = Some m' -> forall i, ~ forms m' (local_array t) i.
Proof.
  intros G i [(_&_&_&A) _]. specialize (A 0 ltac:(vm_compute; split; discriminate || reflexivity)).
  eapply (Mem.perm_free_2 _ _ _ _ _ G 0 Cur Nonempty).
  - unfold stride; lia.
  - eapply Mem.valid_access_perm; exact A.
Qed.
Definition lifetime m pat xs dst lim u o r m' :=
  exists mm t mt,
    Mem.alloc m 0 (5*stride) = (mm,t) /\
    effect (Cfg pat (len xs) dst lim u o t) mm 0 (output r) mt /\
    Mem.free mt t 0 (5*stride) = Some m' /\
    space mm (local_array t) Writable /\ space mt (local_array t) Writable /\
    (forall i, ~ forms m' (local_array t) i).
Lemma pass_lifetime m pat xs dst lim u o r m' :
  pass_effect m pat xs dst lim u o r m' -> lifetime m pat xs dst lim u o r m'.
Proof.
  intros (mm&t&mt&A&E&G). pose proof (allocated_array _ _ _ A) as S.
  exists mm,t,mt. split; [exact A|]. split; [exact E|]. split; [exact G|].
  split; [exact S|]. split; [eapply space_grows; [eapply grows_effect; exact E|exact S]
    |eapply released_array; exact G].
Qed.

(* Preserve the old prefix, initialize just the newly copied cells, and
   keep the length unchanged when append rejects the fragment. *)
Lemma scratch_prefix a m k c u i :
  safe a m -> count m a u -> position m a i -> valid c ->
  let w := spelling k c in
  exists mt, call m (Internal Pipeline.f_fragment)
    [num (tag k);num c;pointer (text a)] E0 mt (sz (len w)) /\
    effect a m u [] mt /\ safe a mt /\ count mt a u /\ position mt a i /\
    prefix mt (local_array (scratch a)) w.
Proof.
  intros S U P C w. destruct (prepare a m k c u i S U P C) as (mt&W&T&L&Q&R).
  pose proof (spelling_length k c) as B. exists mt.
  split; [apply fragment_correct; auto|].
  split.
  - eapply scratch_effect with (j:=0) (cs:=spelling k c); [lia|lia|exact W].
  - split; [exact T|]. split; [exact L|]. split; [exact Q|].
    split; [exact (proj2 B)|]. split; [apply spelling_valid; auto|exact R].
Qed.
Definition extends a m r xs :=
  dest a = Some (base r) /\ limit a <= extent r /\ space m r Writable /\ prefix m r xs.
Theorem append_prefix a m r xs w i :
  safe a m -> count m a (len xs) -> position m a i -> fits (limit a) ->
  len xs <= limit a -> extends a m r xs ->
  prefix m (local_array (scratch a)) w ->
  let ok := accepts a (len xs) w in
  exists m', appended a m w ok m' /\ effect a m (len xs) (added ok w) m' /\
    extends a m' r (xs ++ added ok w) /\ count m' a (len (xs ++ added ok w)) /\
    position m' a i.
Proof.
  intros S U P F B (D&N&H&X&V&R) (L&Y&A) ok. pose proof (len_pos xs).
  destruct (push a m (len xs) i w S U P ltac:(lia) F Y L A) as (m'&Call&E&K&O).
  fold ok in Call,E,K.
  pose proof (effect_limit _ _ _ _ _ E B) as J.
  assert (Z : Forall valid (added ok w)) by (destruct ok; [exact Y|constructor]).
  exists m'. split; [exact Call|]. split; [exact E|]. rewrite len_cat.
  split; [|auto]. split; [exact D|]. split; [exact N|]. split.
  - eapply space_grows; [eapply grows_effect; exact E|exact H].
  - split; [rewrite len_cat; lia|]. split; [apply Forall_app; auto|].
    apply reads_app.
    + eapply keep_prefix; [exact S|exact D|lia| |exact B|exact R|exact E]. lia.
    + rewrite Z.add_0_l. eapply effect_reads; [exact S|exact D|lia|exact E|exact Z].
Qed.

(* The two pattern reads, including the second unit of a quoted token,
   use the same indexed range obligation. *)
Lemma scanner_reads a le m r xs i :
  current a le i -> total a = len xs -> fits (total a) ->
  input a = Some (base r) -> space m r Readable -> prefix m r xs ->
  0 <= i < total a ->
  (forall ch q, allowed a ch q -> apart ch q unitChunk (at_unit (base r) i)) ->
  initialized_read m r xs i /\ exists c, safe_read a m i c /\
  (exists lt, run (locals a) le m first_read E0 lt m Out_normal /\ char_at a lt (i+1) c) /\
  (PTree.get _k le = Some (num 4) ->
    exists lt, run (locals a) le m second_read E0 lt m Out_normal /\ choice a lt (i+1) Lit c).
Proof.
  intros X N F D S P I A. assert (B : fits i) by (unfold fits in *; lia).
  pose proof (read_prefix _ _ _ i S P ltac:(lia)) as R.
  split; [exact R|]. destruct R as (_&R&_&c&V&L).
  destruct (in_bounds _ _ _ _ R) as (_&Lo&Hi&_).
  assert (Y : safe_read a m i c).
  { exists (base r). split; [exact D|]. split; [exact V|]. split; [exact L|].
    split; [exact Lo|]. split; assumption. }
  exists c. split; [exact Y|]. split.
  - exact (reading a le m i c X B Y).
  - intro K. exact (quoted_read a le m i c X K B Y).
Qed.

Lemma grows_final m pat xs dst cap u o r m' :
  final_effect m pat xs dst cap u o r m' -> grows m m'.
Proof.
  intros (mq&E&Y) b i k p H.
  pose proof (grows_pass _ _ _ _ _ _ _ _ _ E b i k p H) as K.
  destruct (rc r =? 0); [|eapply grows_write; eauto].
  destruct dst; [|subst; exact K]. destruct (cap <=? len (output r)); [subst; exact K|].
  destruct Y as (mt&A&G). eapply grows_write; [exact G|].
  exact (grows_pass _ _ _ _ _ _ _ _ _ A b i k p K).
Qed.
Lemma stored_bound r dst cap : fits cap -> len (stored r dst cap) <= cap.
Proof.
  intros [C _]. unfold stored. destruct dst; [|exact C].
  destruct (rc r =? 0); [|exact C]. destruct (cap <=? len (output r)) eqn:E; [exact C|].
  apply Z.leb_gt in E. rewrite len_cat. change (len (output r)+1 <= cap). lia.
Qed.
Lemma stored_valid xs r dst cap :
  sound_result maximum 0 0 xs r -> Forall valid (stored r dst cap).
Proof.
  intros [_ V]. unfold stored. destruct dst; [|constructor].
  destruct (rc r =? 0) eqn:E; [|constructor]. destruct (cap <=? len (output r)); [constructor|].
  apply Z.eqb_eq in E. apply Forall_app. split; [exact (proj2 (proj2 (V E)))|].
  constructor; [small|constructor].
Qed.

Definition within r lo hi b z :=
  exists i, lo <= i < hi /\ b = blk (base r) /\
    off (at_unit (base r) i) <= z < off (at_unit (base r) i) + stride.
Lemma disjoint_outside r i ch p z :
  apart unitChunk (at_unit (base r) i) ch p ->
  off (at_unit (base r) i) <= z < off (at_unit (base r) i) + stride ->
  outside ch p (blk (base r)) z.
Proof.
  unfold apart, outside. change (size_chunk unitChunk) with stride.
  intros [B|B] H; [left; exact B|right; lia].
Qed.
Lemma output_tail m m' r n u o :
  disjoint_cells r u o -> 0 <= n ->
  Mem.unchanged_on (frame (Some (base r)) n u o) m m' ->
  Mem.unchanged_on (within r n (extent r)) m m'.
Proof.
  intros D B F. eapply Mem.unchanged_on_implies; [exact F|].
  intros b z (i&I&Eq&Z) _. subst b.
  destruct (D i ltac:(lia)) as [U O]. split; [eapply disjoint_outside; eauto|].
  split; [eapply disjoint_outside; eauto|].
  intros p j E J. injection E as E. subst p. right. right.
  change (off (base r) + stride*j + stride <= z).
  cbn [off at_unit] in Z. unfold stride in *; lia.
Qed.
Lemma preserve_reads m m' r i xs :
  space m r Readable -> 0 <= i -> i+len xs <= extent r ->
  Mem.unchanged_on (within r 0 (extent r)) m m' ->
  reads m (base r) i xs -> reads m' (base r) i xs.
Proof.
  intro S. revert i. induction xs as [|c xs IH]; [easy|].
  intros i I B F [L R]. rewrite len_cons in B. pose proof (len_pos xs).
  split; [|apply IH; auto; lia].
  destruct (in_bounds m r Readable i ltac:(split; [exact S|lia])) as (P&_).
  unfold load,pointer,ptr,Mem.loadv in L |- *.
  destruct (zle _ _) in L |- *; [|discriminate].
  eapply Mem.load_unchanged_on; [exact F| |exact L].
  rewrite (proj2 (formation _ _ _ P)).
  intros z Z. exists i. split; [lia|]. split; [reflexivity|exact Z].
Qed.
Lemma preserve_regions m pat xs dst cap u o m' n :
  regions m pat xs dst cap u o -> n <= cap -> grows m m' ->
  Mem.unchanged_on (frame (erase dst) n u o) m m' ->
  regions m' pat xs dst cap u o.
Proof.
  intros [L [U [O D]] P B A] N G F. constructor; [exact L| | | |exact A].
  - split; [apply (grows_keeps _ _ G); exact U|].
    split; [apply (grows_keeps _ _ G); exact O|exact D].
  - destruct pat as [r|]; [|exact P]. destruct P as (S&(E&V&R)&K).
    split; [eapply space_grows; eauto|]. split; [|exact K].
    split; [exact E|]. split; [exact V|].
    eapply preserve_reads; [exact S|lia|lia| |exact R].
    eapply Mem.unchanged_on_implies; [exact F|].
    intros b z (i&I&Eq&Z) _. subst b. destruct (K i I) as [X Y].
    split; [eapply disjoint_outside; eauto|]. split; [eapply disjoint_outside; eauto|].
    intros p j Eq J. destruct dst as [s|]; [|discriminate].
    inversion Eq; subst. destruct B as (_&H&_).
    eapply (disjoint_outside r i); [apply symmetry_apart; apply (A r s); auto; lia|exact Z].
  - destruct dst as [r|]; [|exact I]. destruct B as (S&Y&Z).
    split; [eapply space_grows; eauto|auto].
Qed.

Definition scoped_passes m pat xs dst cap u o r m' :=
  exists mq,
    lifetime m pat xs None maximum u o r mq /\
    if rc r =? 0 then
      match dst with
      | None => m' = mq
      | Some b => if cap <=? len (output r) then m' = mq else
        exists mt, lifetime mq pat xs (Some b) (cap-1) u o r mt /\
          store unitChunk mt (at_unit b (len (output r))) (num 0) m'
      end
    else store sizeChunk mq u (sz 0) m'.
Lemma scopes m pat xs dst cap u o r m' :
  final_effect m pat xs dst cap u o r m' -> scoped_passes m pat xs dst cap u o r m'.
Proof.
  intros (mq&E&Y). exists mq. split; [apply pass_lifetime; exact E|].
  destruct (rc r =? 0); [|exact Y]. destruct dst; [|exact Y].
  destruct (cap <=? len (output r)); [exact Y|].
  destruct Y as (mt&A&G). exists mt. split; [apply pass_lifetime; exact A|exact G].
Qed.
Definition region_result m pat xs dst cap u o m' :=
  let p := erase pat in let d := erase dst in
  let r := first_pass xs in let w := stored r d cap in
  let args := api_args p xs d cap u o in let result := num (status r d cap) in
  call m (Internal Pipeline.f_pcre2_mini_convert) args E0 m' result /\
  must_return ge (Returnstate result Kstop m')
    (Callstate (Internal Pipeline.f_pcre2_mini_convert) args Kstop m) /\
  load sizeChunk m' u (sz (reported r)) /\ load sizeChunk m' o (sz (pos r)) /\
  sound_result maximum 0 0 xs r /\
  Mem.unchanged_on (frame d (len w) u o) m m' /\
  scoped_passes m p xs d cap u o r m' /\
  regions m' pat xs dst cap u o /\
  forall s, dst = Some s -> len w <= cap /\ prefix m' s w /\
    Mem.unchanged_on (within s (len w) (extent s)) m m'.

Theorem convert_regions m pat xs dst cap u o :
  regions m pat xs dst cap u o -> exists m', region_result m pat xs dst cap u o m'.
Proof.
  intro R. pose proof (erase_regions _ _ _ _ _ _ _ R) as H.
  destruct (convert_correct _ _ _ _ _ _ _ H) as (m'&Call&Total&U&O&W&F&E&V).
  set (r := first_pass xs) in *.
  pose proof (stored_bound r (erase dst) cap (capacity_fits H)) as B.
  pose proof (preserve_regions _ _ _ _ _ _ _ _ _ R B
    (grows_final _ _ _ _ _ _ _ _ _ E) F) as T.
  exists m'. split; [exact Call|]. split; [exact Total|].
  split; [exact U|]. split; [exact O|]. split; [exact V|]. split; [exact F|].
  split; [apply scopes; exact E|]. split; [exact T|]. intros s D. subst dst.
  destruct T as [_ _ _ [_ [C A]] _]. split; [exact B|]. split.
  - split; [exact (Z.le_trans _ _ _ B C)|].
    split; [eapply stored_valid; exact V|apply W; reflexivity].
  - eapply output_tail; [exact A|apply len_pos|exact F].
Qed.

(* 3B: one external declaration per subobject base, including its extent.
   This is evidence from the caller, not a type inferred from bytes. *)
Definition schema := loc -> option (type * Z).
Definition representation ty ch :=
  access_mode ty = By_value ch /\ sizeof ge ty = size_chunk ch /\
  alignof ge ty = align_chunk ch.
Definition declared (env : schema) p n ty ch :=
  env p = Some (ty,n) /\ representation ty ch.
Definition array_of env r := declared env (base r) (extent r) unitType unitChunk.
Definition scalar_of env p := declared env p 1 sizeType sizeChunk.
Definition types_of env pat dst u o :=
  (forall r, pat = Some r -> array_of env r) /\
  (forall s, dst = Some s -> array_of env s) /\ scalar_of env u /\ scalar_of env o.
Definition objects env m pat xs dst cap u o :=
  types_of env pat dst u o /\ regions m pat xs dst cap u o.

Lemma unit_rep : representation unitType unitChunk.
Proof. repeat split; reflexivity. Qed.
Lemma size_rep : representation sizeType sizeChunk.
Proof. repeat split; reflexivity. Qed.
Lemma type_unique env p n ty ch n' ty' ch' :
  declared env p n ty ch -> declared env p n' ty' ch' ->
  ty = ty' /\ n = n' /\ ch = ch'.
Proof.
  intros [A [B _]] [C [D _]]. split; [congruence|]. split; congruence.
Qed.

(* Shadow only the freshly allocated block during a pass. *)
Definition local_schema (env : schema) t : schema := fun p =>
  if peq (blk p) t then
    if zeq (off p) 0 then Some (unitType,5) else None
  else env p.
Lemma older_array m r perm mm t :
  space m r perm -> Mem.alloc m 0 (5*stride) = (mm,t) -> blk (base r) <> t.
Proof.
  intros S A. destruct (weaken_space _ _ _ S) as (N&_&_&P).
  eapply Mem.valid_not_valid_diff; [|eapply Mem.fresh_block_alloc; exact A].
  eapply Mem.valid_access_valid_block. apply (P 0); lia.
Qed.
Lemma allocated_types env m pat xs dst cap u o mm t :
  objects env m pat xs dst cap u o -> Mem.alloc m 0 (5*stride) = (mm,t) ->
  types_of (local_schema env t) pat dst u o /\
  array_of (local_schema env t) (local_array t).
Proof.
  intros [[X [Y [U O]]] [_ [W [Z _]] P D _]] A.
  unfold types_of, array_of, scalar_of, declared, local_schema.
  split; [|split; [cbn [base local_array blk]; rewrite peq_true; reflexivity|apply unit_rep]].
  split.
  - intros r E. subst pat. destruct P as [S _].
    rewrite peq_false by exact (older_array _ _ _ _ _ S A). apply X; reflexivity.
  - split.
    + intros r E. subst dst. destruct D as [S _].
      rewrite peq_false by exact (older_array _ _ _ _ _ S A). apply Y; reflexivity.
    + split; [rewrite peq_false by exact (scratch_fresh _ _ _ _ _ A W); exact U
      |rewrite peq_false by exact (scratch_fresh _ _ _ _ _ A Z); exact O].
Qed.

Definition observation env m p n ty ch v :=
  declared env p n ty ch /\ deref_loc ty m (blk p) (Ptrofs.repr (off p)) Full v.
Lemma observe_cell env m p v :
  scalar_of env p -> load sizeChunk m p v -> observation env m p 1 sizeType sizeChunk v.
Proof.
  intros T L. split; [exact T|].
  eapply deref_loc_value; [exact (proj1 (proj2 T))|exact L].
Qed.
Definition typed_read env m r xs i :=
  array_of env r /\ prefix m r xs /\ forms m r i /\ i < extent r /\ i < len xs /\
  exists c, valid c /\
    deref_loc unitType m (blk (base r)) (Ptrofs.repr (off (at_unit (base r) i))) Full (num c).
Lemma typed_prefix env m r xs i :
  array_of env r -> space m r Readable -> prefix m r xs -> 0 <= i < len xs ->
  typed_read env m r xs i.
Proof.
  intros T S P I. destruct (read_prefix _ _ _ _ S P I) as (_&A&J&c&V&L).
  split; [exact T|]. split; [exact P|]. split; [exact (proj1 (in_bounds _ _ _ _ A))|].
  split; [exact (proj2 (proj2 A))|]. split; [exact J|].
  exists c. split; [exact V|]. eapply deref_loc_value; [exact (proj1 (proj2 T))|exact L].
Qed.
Lemma typed_store env m r i c :
  array_of env r -> access m r Writable i -> valid c ->
  exists m', assign_loc ge unitType m (blk (base r))
    (Ptrofs.repr (off (at_unit (base r) i))) Full (num c) m' /\
    deref_loc unitType m' (blk (base r))
      (Ptrofs.repr (off (at_unit (base r) i))) Full (num c).
Proof.
  intros T A V. pose proof (proj1 (proj2 T)) as M.
  destruct (store_exists unitChunk m (at_unit (base r) i) (num c)
    (proj2 (in_bounds _ _ _ _ A))) as [m' G].
  exists m'. split; [eapply assign_loc_value; [exact M|exact G]|].
  eapply deref_loc_value; [exact M|].
  exact (store_same _ _ _ _ _ G (proj2 (char_cast c m V))).
Qed.
Lemma readable_space m r : space m r Writable -> space m r Readable.
Proof.
  intros (N&B&E&A). split; [exact N|]. split; [exact B|]. split; [exact E|].
  intros i I. eapply Mem.valid_access_implies; [apply A; exact I|constructor].
Qed.
Definition object_result env m pat xs dst cap u o m' :=
  let r := first_pass xs in
  region_result m pat xs dst cap u o m' /\
  objects env m' pat xs dst cap u o /\
  observation env m' u 1 sizeType sizeChunk (sz (reported r)) /\
  observation env m' o 1 sizeType sizeChunk (sz (pos r)) /\
  (forall s i, pat = Some s -> 0 <= i < len xs -> typed_read env m' s xs i) /\
  (forall s i, dst = Some s ->
    let w := stored r (erase dst) cap in 0 <= i < len w -> typed_read env m' s w i).
Theorem convert_objects env m pat xs dst cap u o :
  objects env m pat xs dst cap u o -> exists m', object_result env m pat xs dst cap u o m'.
Proof.
  intros [T R]. destruct (convert_regions _ _ _ _ _ _ _ R) as [m' Y].
  exists m'. split; [exact Y|].
  destruct Y as (_&_&L&P&_&_&_&H&W).
  split; [split; [exact T|exact H]|]. destruct T as (A&B&U&O).
  split; [apply observe_cell; assumption|]. split; [apply observe_cell; assumption|].
  destruct H as [_ _ X D _]. split.
  - intros s i E I. subst pat. destruct X as (S&Q&_).
    apply typed_prefix; [apply A; reflexivity|exact S|exact Q|exact I].
  - intros s i E w I. subst dst. destruct D as (S&_).
    apply typed_prefix; [apply B; reflexivity|apply readable_space; exact S
      |exact (proj1 (proj2 (W s eq_refl)))|exact I].
Qed.

Lemma terminator_assignment env m pat xs s cap u o m' :
  let r := first_pass xs in let n := len (output r) in
  object_result env m pat xs (Some s) cap u o m' ->
  rc r = 0 -> n < cap ->
  exists mq mt, lifetime m (erase pat) xs None maximum u o r mq /\
    lifetime mq (erase pat) xs (Some (base s)) (cap-1) u o r mt /\
    access mt s Writable n /\
    assign_loc ge unitType mt (blk (base s)) (Ptrofs.repr (off (at_unit (base s) n)))
      Full (num 0) m'.
Proof.
  intros r n [(_&_&_&_&_&_&[mq [Q Y]]&H&_) [[T _] _]] Z B.
  cbn [erase option_map] in Y. fold r in Y. fold n in Y. rewrite Z,Z.eqb_refl in Y.
  rewrite (proj2 (Z.leb_gt _ _) B) in Y. destruct Y as (mt&L&G).
  exists mq,mt. split; [exact Q|]. split; [exact L|]. split.
  - destruct H as [_ _ _ [S [N _]] _].
    split; [|pose proof (len_pos (output r)); unfold n in *; lia].
    (* Permissions are unchanged by the final store. *)
    destruct S as (P&D&E&A). split; [exact P|]. split; [exact D|]. split; [exact E|].
    intros i I. eapply Mem.store_valid_access_2; [eapply Mem.storev_store; exact G|apply A; exact I].
  - destruct T as [_ [D _]]. eapply assign_loc_value; [exact (proj1 (proj2 (D s eq_refl)))|exact G].
Qed.

(* scan itself can write a partial prefix before an error. In contrast to
   the public API, validity of its accumulated output must not assume OK. *)
Lemma request_units lim i u w r :
  Forall valid w -> Forall valid (output r) ->
  Forall valid (output (request lim i u w r)).
Proof.
  intros W V. unfold request. destruct (u + len w <=? lim); [|constructor].
  apply Forall_app. auto.
Qed.
Lemma walk_units lim : forall xs i u,
  Forall valid xs -> Forall valid (output (walk lim i u xs)).
Proof.
  fix IH 1. intros xs i u X. destruct xs as [|c cs]; cbn [walk].
  - apply request_units; [exact (spelling_valid Stop 0 ltac:(small))|constructor].
  - apply Forall_cons_iff in X. destruct X as [C X]. destruct (c =? 92).
    + destruct cs as [|x ys]; [constructor|].
      apply Forall_cons_iff in X. destruct X as [V Y].
      apply request_units; [apply spelling_valid; exact V|apply IH; exact Y].
    + apply request_units; [apply spelling_valid; exact C|apply IH; exact X].
Qed.
Theorem scan_objects env m pat xs dst lim u o :
  objects env m pat xs dst lim u o ->
  let p := erase pat in let d := erase dst in let r := translate lim xs in
  exists m', call m (Internal Pipeline.f_scan) (scan_values p xs d lim u o)
      E0 m' (num (rc r)) /\
    lifetime m p xs d lim u o r m' /\
    observation env m' u 1 sizeType sizeChunk (sz (len (output r))) /\
    observation env m' o 1 sizeType sizeChunk (sz (pos r)) /\
    objects env m' pat xs dst lim u o /\
    forall s, dst = Some s ->
      prefix m' s (output r) /\
      Mem.unchanged_on (within s (len (output r)) (extent s)) m m' /\
      forall j, 0 <= j < len (output r) -> typed_read env m' s (output r) j.
Proof.
  intros [T R] p d r. pose proof (erase_regions _ _ _ _ _ _ _ R) as H.
  destruct (scan_correct _ _ _ _ _ _ _ H) as (m'&Call&E&U&O).
  assert (V : Forall valid (output r)).
  { apply request_units; [exact (spelling_valid Start 0 ltac:(small))|].
    apply walk_units. exact (data_valid _ _ _ _ _ _ _ _ (pattern_data H)). }
  assert (F : Mem.unchanged_on (frame d (len (output r)) u o) m m').
  { eapply framed_pass; [exact H|exact E|apply frame_u|apply frame_o|].
    intros b j D J. unfold d. rewrite D. apply frame_d; exact J. }
  exists m'. split; [exact Call|]. split; [apply pass_lifetime; exact E|].
  split; [apply observe_cell; [exact (proj1 (proj2 (proj2 T)))|exact U]|].
  split; [apply observe_cell; [exact (proj2 (proj2 (proj2 T)))|exact O]|].
  pose proof (grows_pass _ _ _ _ _ _ _ _ _ E) as G.
  destruct E as (mm&t&mt&A&Y&Free).
  pose proof (allocated_safe _ _ _ _ _ _ _ _ _ H A) as S.
  destruct (capacity_fits H) as [L _].
  assert (B : 0 <= 0 <= limit (Cfg p (len xs) d lim u o t)) by (cbn [limit]; lia).
  pose proof (effect_limit _ _ _ _ _ Y (proj2 B)) as Bound.
  change (len (output r) <= lim) in Bound.
  split; [split; [exact T|eapply preserve_regions; eauto]|].
  intros s D. subst dst. destruct R as [_ _ _ [M [N K]] _].
  assert (P : prefix m' s (output r)).
  { split; [lia|]. split; [exact V|]. eapply reads_free; [exact Free| |].
    - pose proof (proj1 M) as J.
      exact (scratch_fresh _ _ _ unitChunk (at_unit (base s) 0) A
        (proj2 (in_bounds m s Writable 0 ltac:(split; [exact M|lia])))).
    - eapply effect_reads; [exact S|reflexivity|exact B|exact Y|exact V]. }
  split; [exact P|]. split; [eapply output_tail; [exact K|apply len_pos|exact F]|].
  intros j J. apply typed_prefix; [apply (proj1 (proj2 T)); reflexivity
    |apply readable_space; eapply space_grows; eauto|exact P|exact J].
Qed.

(* At a scanner emission the old destination survives fragment's writes;
   append may read all n cells even if no other scratch cell is initialized. *)
Theorem emit_objects env a m r xs k c i :
  safe a m -> count m a (len xs) -> position m a i -> fits (limit a) ->
  len xs <= limit a -> extends a m r xs -> valid c ->
  array_of env (local_array (scratch a)) -> array_of env r ->
  let w := spelling k c in let ok := accepts a (len xs) w in
  exists mt m',
    call m (Internal Pipeline.f_fragment) [num (tag k);num c;pointer (text a)]
      E0 mt (sz (len w)) /\
    (forall j, 0 <= j < len w -> typed_read env mt (local_array (scratch a)) w j) /\
    appended a mt w ok m' /\ effect a m (len xs) (added ok w) m' /\
    extends a m' r (xs ++ added ok w) /\
    (forall j, 0 <= j < len (xs ++ added ok w) -> typed_read env m' r (xs ++ added ok w) j).
Proof.
  intros S U P F B (D&N&H&X&V&R) C T A w ok.
  destruct (scratch_prefix _ _ k _ _ _ S U P C) as (mt&Call&E&S'&U'&P'&Q).
  assert (L : extends a mt r xs).
  { split; [exact D|]. split; [exact N|].
    split; [eapply space_grows; [eapply grows_effect; exact E|exact H]|].
    split; [exact X|]. split; [exact V|].
    eapply keep_prefix; [exact S|exact D|lia| |exact B|exact R|exact E]. lia. }
  destruct (append_prefix _ _ _ _ _ _ S' U' P' F B L Q) as (m'&Push&Y&J&_).
  exists mt,m'. split; [exact Call|]. split.
  - intros j I. apply typed_prefix; [exact T| |exact Q|exact I]. apply readable_space.
    split; [vm_compute; reflexivity|]. split; [reflexivity|].
    split; [vm_compute; reflexivity|].
    intros z Z. exact (proj2 (proj2 (cell_space S' (private _ _ _ (temp_cell a z Z))))).
  - split; [exact Push|]. split; [eapply prefix_aux; [exact E|exact Y]|].
    split; [exact J|]. destruct J as (_&_&G&K).
    intros j I. apply typed_prefix; [exact A|apply readable_space; exact G|exact K|exact I].
Qed.

(* One shared allocation, four distinct subobjects. The question mark
   needs eight output units and the terminator. *)
Definition in_one b := Region (Loc b 0) 1.
Definition out_nine b := Region (Loc b 8) 9.
Definition packed_schema b (scalar : type) : schema := fun p =>
  if peq (blk p) b then
    match off p with
    | 0 => Some (unitType,1)
    | 8 => Some (unitType,9)
    | 48 | 56 => Some (scalar,1)
    | _ => None
    end
  else None.
Lemma packed_regions (initial_memory : mem) :
  exists m b, regions m (Some (in_one b)) [63] (Some (out_nine b)) 9 (Loc b 48) (Loc b 56).
Proof.
  destruct (packed_caller initial_memory) as (m&b&H).
  exists m,b. destruct H as [N C U O D [_ [Y A]] [[p [E [V [L [B [F [K [J G]]]]]]]] _]].
  injection E as E. subst p. constructor.
  - split; assumption.
  - split; [exact U|]. split; assumption.
  - split.
    + split; [vm_compute; reflexivity|]. split; [reflexivity|].
      split; [vm_compute; reflexivity|].
      intros i I. change (0 <= i < 1) in I. assert (i=0) by lia. subst i.
      unfold load,pointer,ptr,Mem.loadv in L. destruct (zle _ _) in L; [|discriminate].
      eapply Mem.load_valid_access; exact L.
    + split.
      * split; [reflexivity|]. split; [constructor; [exact V|constructor]|].
        split; [exact L|exact I].
      * intros i I. change (0 <= i < 1) in I. assert (i=0) by lia. subst i.
        split; apply symmetry_apart; assumption.
  - split.
    + split; [vm_compute; reflexivity|]. split; [vm_compute; discriminate|].
      split; [vm_compute; reflexivity|].
      intros i I. exact (proj2 (proj2 (Y i I))).
    + split; [reflexivity|exact A].
  - intros r s R S. injection R as R. injection S as S. subst r s.
    intros i j I Q. change (0 <= j < 1) in Q. assert (j=0) by lia. subst j.
    apply G; [reflexivity|exact I].
Qed.
Lemma packed_types b :
  types_of (packed_schema b sizeType) (Some (in_one b)) (Some (out_nine b)) (Loc b 48) (Loc b 56).
Proof.
  unfold types_of, array_of, scalar_of, declared, packed_schema.
  split; [intros r E; injection E as E; subst r|].
  - split; [cbn [in_one base blk]; rewrite peq_true; reflexivity|apply unit_rep].
  - split; [intros s E; injection E as E; subst s|].
    + split; [cbn [out_nine base blk]; rewrite peq_true; reflexivity|apply unit_rep].
    + cbn [blk]. rewrite !peq_true. split; split; try reflexivity; apply size_rep.
Qed.
Example packed_objects (initial_memory : mem) :
  exists m b m', let env := packed_schema b sizeType in
    objects env m (Some (in_one b)) [63] (Some (out_nine b)) 9 (Loc b 48) (Loc b 56) /\
    object_result env m (Some (in_one b)) [63] (Some (out_nine b)) 9 (Loc b 48) (Loc b 56) m' /\
    prefix m' (out_nine b) [92;65;91;94;47;93;92;122;0].
Proof.
  destruct (packed_regions initial_memory) as (m&b&H).
  pose proof (conj (packed_types b) H) as T.
  destruct (convert_objects _ _ _ _ _ _ _ _ T) as (m'&R).
  exists m,b,m'. split; [exact T|]. split; [exact R|].
  destruct R as [(_&_&_&_&_&_&_&_&W) _].
  exact (proj1 (proj2 (W (out_nine b) eq_refl))).
Qed.

Example packed_tail (initial_memory : mem) :
  exists m b m', object_result (packed_schema b sizeType) m None [] (Some (out_nine b))
    9 (Loc b 48) (Loc b 56) m' /\
    prefix m' (out_nine b) [92;65;92;122;0] /\
    Mem.unchanged_on (within (out_nine b) 5 9) m m'.
Proof.
  destruct (packed_regions initial_memory) as (m&b&[_ C _ D _]).
  destruct (packed_types b) as [_ T].
  assert (H : objects (packed_schema b sizeType) m None [] (Some (out_nine b))
    9 (Loc b 48) (Loc b 56)).
  { split; [split; [intros; discriminate|exact T]|]. constructor.
    - vm_compute; repeat split; discriminate || reflexivity.
    - exact C.
    - reflexivity.
    - exact D.
    - intros; discriminate. }
  destruct (convert_objects _ _ _ _ _ _ _ _ H) as [m' R].
  exists m,b,m'. split; [exact R|].
  destruct R as [(_&_&_&_&_&_&_&_&W) _]. exact (proj2 (W (out_nine b) eq_refl)).
Qed.

(* Same memory and limit: the helper has already copied the start anchor
   on overflow, whereas the public short-buffer path copies nothing. *)
Example packed_short (initial_memory : mem) :
  exists m b ms ma,
    call m (Internal Pipeline.f_scan)
      (scan_values (Some (Loc b 0)) [63] (Some (Loc b 8)) 5 (Loc b 48) (Loc b 56))
      E0 ms (num 2) /\
    prefix ms (out_nine b) [92;65] /\
    call m (Internal Pipeline.f_pcre2_mini_convert)
      (api_args (Some (Loc b 0)) [63] (Some (Loc b 8)) 5 (Loc b 48) (Loc b 56))
      E0 ma (num 3) /\
    Mem.unchanged_on (within (out_nine b) 0 9) m ma.
Proof.
  destruct (packed_regions initial_memory) as (m&b&[[N _] C P [S [_ D]] K]).
  assert (H : objects (packed_schema b sizeType) m (Some (in_one b)) [63]
    (Some (out_nine b)) 5 (Loc b 48) (Loc b 56)).
  { split; [apply packed_types|]. constructor; [|exact C|exact P| |exact K].
    - split; [exact N|vm_compute; split; discriminate].
    - split; [exact S|]. split; [change (5 <= 9); lia|exact D]. }
  destruct (scan_objects _ _ _ _ _ _ _ _ H) as (ms&Scan&_&_&_&_&Y).
  destruct (convert_objects _ _ _ _ _ _ _ _ H) as (ma&(Call&_&_&_&_&_&_&_&W)&_).
  exists m,b,ms,ma. split; [exact Scan|]. split; [exact (proj1 (Y (out_nine b) eq_refl))|].
  split; [exact Call|exact (proj2 (proj2 (W (out_nine b) eq_refl)))].
Qed.

(* Canary: even in a live five-element allocation, use the first element
   as a distinct subobject. Its neighbour is writable through the larger
   array, not through a pointer one past the smaller one. *)
Example subobject_canary (m : mem) :
  exists mm t, Mem.alloc m 0 (5*stride) = (mm,t) /\
    access mm (local_array t) Writable 1 /\
    array_of (packed_schema t sizeType) (in_one t) /\
    ~ array_of (packed_schema t sizeType) (local_array t) /\
    forms mm (in_one t) 1 /\ ~ access mm (in_one t) Readable 1 /\
    ~ forms mm (in_one t) 2 /\
    sem_binary_operation ge Oadd (ptr t 0) (tptr unitType) (sz 2) sizeType mm =
      Some (addr t 0 2).
Proof.
  destruct (Mem.alloc m 0 (5*stride)) as [mm t] eqn:A.
  pose proof (allocated_array _ _ _ A) as S.
  exists mm,t. split; [reflexivity|].
  split; [split; [exact S|vm_compute; split; discriminate || reflexivity]|].
  pose proof (proj1 (packed_types t) (in_one t) eq_refl) as T.
  split; [exact T|]. split.
  - intro U. pose proof (type_unique _ _ _ _ _ _ _ _ T U) as [_ [E _]]. discriminate.
  - split.
    + destruct (weaken_space _ _ _ S) as (_&B&_&P).
      split; [|change (0 <= 1 <= 1); lia].
      split; [vm_compute; reflexivity|]. split; [exact B|].
      split; [vm_compute; reflexivity|].
      intros i I. change (0 <= i < 1) in I. apply P. change (0 <= i < 5). lia.
    + split; [intros [_ I]; change (0 <= 1 < 1) in I; lia|].
      split; [intros [_ I]; change (0 <= 2 <= 1) in I; lia|].
      apply index_op. vm_compute; split; discriminate.
Qed.
Example lifetime_canary (m : mem) :
  exists mm t m', Mem.alloc m 0 (5*stride) = (mm,t) /\
    forms mm (local_array t) 5 /\ Mem.free mm t 0 (5*stride) = Some m' /\
    Mem.valid_block m' t /\ ~ forms m' (local_array t) 0.
Proof.
  destruct (Mem.alloc m 0 (5*stride)) as [mm t] eqn:A.
  assert (F : Mem.range_perm mm t 0 (5*stride) Cur Freeable).
  { intros i I. eapply Mem.perm_alloc_2; eauto. }
  destruct (Mem.range_perm_free _ _ _ _ F) as [m' G].
  exists mm,t,m'. split; [reflexivity|].
  split; [split; [eapply weaken_space; eapply allocated_array; exact A
    |change (0 <= 5 <= 5); lia]|].
  split; [exact G|]. split; [eapply Mem.valid_block_free_1; [exact G|]
    |exact (released_array _ _ _ G 0)].
  eapply Mem.valid_new_block; exact A.
Qed.

(* Even a successful load of the right chunk need not give a unit. *)
Example prefix_canary (m : mem) :
  exists mm t mt, Mem.alloc m 0 (5*stride) = (mm,t) /\
    call mm (Internal Pipeline.f_fragment) [num (tag One);num 0;ptr t 0] E0 mt (sz 4) /\
    initialized_read mt (local_array t) (spelling One 0) 3 /\
    access mt (local_array t) Readable 4 /\
    load unitChunk mt (at_unit (Loc t 0) 4) Vundef /\
    ~ initialized_read mt (local_array t) (spelling One 0) 4.
Proof.
  destruct (Mem.alloc m 0 (5*stride)) as [mm t] eqn:A.
  assert (R : room mm (Loc t 0) 0 5) by (intros i I; eapply scratch_space; eauto).
  destruct (fragment_total t mm One 0 ltac:(small) R) as (mt&Call&W&X).
  assert (S : space mt (local_array t) Readable).
  { apply readable_space. destruct (allocated_array _ _ _ A) as (N&B&E&_).
    split; [exact N|]. split; [exact B|]. split; [exact E|].
    intros i I. exact (proj2 (proj2 (writes_keeps _ _ _ _ _ _ W _ _ (R i I)))). }
  exists mm,t,mt. split; [reflexivity|]. split; [exact Call|].
  split.
  - apply read_prefix; [exact S| |change (0 <= 3 < 4); lia].
    split; [change (4 <= 5); lia|]. split; [apply spelling_valid; small|exact X].
  - split; [split; [exact S|change (0 <= 4 < 5); lia]|].
    split; [|intros (_&_&J&_); change (4 < 4) in J; lia].
    eapply writes_other with (p:=Loc t 0) (i:=0) (cs:=spelling One 0).
    + intros j J. change (0 <= j < 4) in J. apply R; lia.
    + apply R; lia.
    + intros j J. change (0 <= j < 4) in J. right. left.
      change (0 + stride*j + stride <= 0 + stride*4). unfold stride; lia.
    + exact W.
    + unfold load, pointer, ptr, Mem.loadv.
      rewrite Ptrofs.unsigned_repr by (vm_compute; split; discriminate).
      rewrite zle_true by (vm_compute; discriminate).
      eapply Mem.load_alloc_same'; [exact A|vm_compute; discriminate|vm_compute; discriminate|].
      exists 4. reflexivity.
Qed.

(* Equal chunk, alignment and size, but not this declared unsigned type. *)
Example type_canary (initial_memory : mem) :
  exists m b, representation (tptr tvoid) sizeChunk /\
    regions m (Some (in_one b)) [63] (Some (out_nine b)) 9 (Loc b 48) (Loc b 56) /\
    ~ objects (packed_schema b (tptr tvoid)) m (Some (in_one b)) [63]
        (Some (out_nine b)) 9 (Loc b 48) (Loc b 56).
Proof.
  destruct (packed_regions initial_memory) as (m&b&H).
  exists m,b. split; [repeat split; reflexivity|]. split; [exact H|].
  intros [[_ [_ [[E _] _]]] _]. unfold packed_schema in E.
  cbn [blk] in E. rewrite peq_true in E. discriminate.
Qed.

Print Assumptions convert_regions.
Print Assumptions convert_objects.
End Objects.
