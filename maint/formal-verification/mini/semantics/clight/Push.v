Definition app_loop :=
  match lhs (rhs (fn_body f_append)) with
  | Sifthenelse _ s _ => rhs s
  | _ => Sskip
  end.
Definition app_temps le d n u t i :=
  PTree.get _buffer le = Some (pointer d) /\
  PTree.get _n le = Some (sz n) /\
  PTree.get _used le = Some (pointer u) /\
  PTree.get _text le = Some (pointer t) /\
  PTree.get _i le = Some (sz i).
Definition separated d lo hi u t n :=
  forall i, lo <= i < hi ->
    apart unitChunk (at_unit d i) sizeChunk u /\
    forall j, 0 <= j < n -> apart unitChunk (at_unit d i) unitChunk (at_unit t j).

Ltac load_size p a :=
  eapply eval_Elvalue with (loc:=blk p) (ofs:=Ptrofs.repr (off p)) (bf:=Full);
  [apply eval_Ederef; temp|eapply deref_loc_value; [reflexivity|exact a]].
Ltac load_unit p j a :=
  eapply eval_Elvalue with (loc:=blk p) (ofs:=Ptrofs.repr (off p + stride*j)) (bf:=Full);
  [apply eval_Ederef; eapply eval_Ebinop with (v1:=pointer p) (v2:=sz j);
    [temp|temp|apply index_op; unfold fits in *; lia]
  |eapply deref_loc_value; [reflexivity|exact a]].
Ltac store_size p v0 a :=
  eapply exec_Sassign with (loc:=blk p) (ofs:=Ptrofs.repr (off p))
    (v2:=sz v0) (v:=sz v0) (bf:=Full);
  [apply eval_Ederef; temp| | reflexivity | eapply assign_loc_value; [reflexivity|exact a]].
Ltac compare_lt a n flag :=
  branch flag;
  [eapply eval_Ebinop with (v1:=sz a) (v2:=sz n);
    [temp|temp|rewrite lt_op by (unfold fits in *; lia);
      f_equal; f_equal; first [apply Z.ltb_lt; lia | apply Z.ltb_ge; lia]]
  | ].
Lemma copy_loop cs m le d t u used n i :
  app_temps le d n u t i ->
  0 <= i -> i+len cs = n -> 0 <= used -> used+n <= Word.max_unsigned ->
  writable sizeChunk m u -> load sizeChunk m u (sz used) ->
  room m t i n -> reads m t i cs -> Forall valid cs ->
  room m d (used+i) (used+n) -> separated d (used+i) (used+n) u t n ->
  exists le' m',
    run empty_env le m app_loop E0 le' m' Out_normal /\
    writes (blk d) (off d) m (used+i) cs m' /\
    PTree.get _used le' = Some (pointer u) /\ PTree.get _n le' = Some (sz n) /\
    load sizeChunk m' u (sz used).
Proof.
  revert m le i. induction cs as [|c cs IH]; intros m le i (D&N&U&T&I) A B C F Q L R X V Y S.
  - change (i+0=n) in B. exists le,m. split.
    + cbn [app_loop lhs rhs fn_body f_append].
      eapply exec_Sloop_stop1 with (out':=Out_break); [|constructor].
      early. compare_lt i n false. constructor.
    + split; [constructor|]. auto.
  - rewrite len_cons in B. pose proof (len_pos cs). destruct X as [X Zs].
    apply Forall_cons_iff in V. destruct V as [Vc Vs].
    destruct (store_exists _ _ _ (num c) (Y (used+i) ltac:(lia))) as [mt W].
    pose proof (store_keeps _ _ _ _ _ W) as K.
    destruct (S (used+i) ltac:(lia)) as [SU ST].
    set (lt := PTree.set _i (sz (i+1)) le).
    destruct (IH mt lt (i+1)) as (le' & m' & E & Ws & U' & N' & L').
    + unfold app_temps, lt. repeat split; lookup.
    + lia.
    + lia.
    + exact C.
    + exact F.
    + apply K; exact Q.
    + eapply store_other; [apply (Y (used+i)); lia|exact Q|exact SU|exact W|exact L].
    + intros j J. apply K,R. lia.
    + eapply store_reads with (m:=m) (p:=at_unit d (used+i));
        [apply Y; lia|intros j J; apply R; lia|intros j J; apply ST; lia|exact W|exact Zs].
    + assumption.
    + intros j J. apply K,Y. lia.
    + intros j J. apply S. lia.
    + exists le',m'. split.
      * cbn [app_loop lhs rhs fn_body f_append].
        eapply exec_Sloop_loop with (t1:=E0) (t2:=E0) (t3:=E0)
          (out1:=Out_normal) (le2:=lt) (m1:=mt) (m2:=mt).
        -- seq; [compare_lt i n true; constructor|].
           eapply exec_Sassign with (loc:=blk d) (ofs:=Ptrofs.repr (off d + stride*(used+i)))
             (v:=num c) (v2:=num c) (bf:=Full).
           ++ apply eval_Ederef. eapply eval_Ebinop with (v1:=pointer d) (v2:=sz (used+i)).
              ** temp.
              ** eapply eval_Ebinop with (v1:=sz used) (v2:=sz i);
                  [load_size u L|temp|apply add_op; unfold fits; lia].
              ** apply index_op. unfold fits. lia.
           ++ load_unit t i X.
           ++ exact (proj1 (char_cast c m ltac:(assumption))).
           ++ eapply assign_loc_value; [reflexivity|exact W].
        -- constructor.
        -- unfold lt. apply exec_Sset. eapply eval_Ebinop with (v1:=sz i) (v2:=num 1);
             [temp|const|apply inc_op; unfold fits; lia].
        -- exact E.
      * split; [|auto]. econstructor; [exact W|]. rewrite Z.add_assoc in Ws. exact Ws.
Qed.

Definition initial f args :=
  match bind_parameter_temps (fn_params f) args (create_undef_temps (fn_temps f)) with
  | Some le => le
  | None => PTree.empty val
  end.
Definition optptr d := match d with Some p => pointer p | None => null end.
Definition live m d :=
  Mem.weak_valid_pointer m (blk d) (Ptrofs.unsigned (Ptrofs.repr (off d))) = true.
Definition destination m d used n u t :=
  match d with
  | None => True
  | Some p => live m p /\ room m p used (used+n) /\ separated p used (used+n) u t n
  end.
Definition copied d m i cs m' :=
  match d with
  | None => m' = m
  | Some p => writes (blk p) (off p) m i cs m'
  end.
Lemma neq_null m p : live m p ->
  sem_binary_operation ge Cop.One (pointer p) (tptr unitType) null (tptr tvoid) m =
    Some (Val.of_bool true).
Proof.
  intros H. change (option_map Val.of_bool
    (if Mem.weak_valid_pointer m (blk p) (Ptrofs.unsigned (Ptrofs.repr (off p)))
     then Some true else None) = Some (Val.of_bool true)).
  unfold live in H. rewrite H. reflexivity.
Qed.
Ltac null_test flag v :=
  branch flag; [eapply eval_Ebinop with (v1:=v) (v2:=null);
    [temp|eapply eval_Ecast; [const|reflexivity]|first [reflexivity|apply neq_null; assumption]] |].
Ltac set_zero :=
  apply exec_Sset with (v:=sz 0); first [const|eapply eval_Ecast; [const|reflexivity]].
Lemma app_copy cs m le d t u used :
  PTree.get _buffer le = Some (optptr d) ->
  PTree.get _n le = Some (sz (len cs)) ->
  PTree.get _used le = Some (pointer u) ->
  PTree.get _text le = Some (pointer t) ->
  0 <= used -> used+len cs <= Word.max_unsigned ->
  writable sizeChunk m u -> load sizeChunk m u (sz used) ->
  room m t 0 (len cs) -> reads m t 0 cs -> Forall valid cs ->
  destination m d used (len cs) u t ->
  exists le' m',
    run empty_env le m (lhs (rhs (fn_body f_append))) E0 le' m' Out_normal /\
    copied d m used cs m' /\
    PTree.get _used le' = Some (pointer u) /\ PTree.get _n le' = Some (sz (len cs)) /\
    load sizeChunk m' u (sz used).
Proof.
  intros D N U T C F Q L R X V Y.
  destruct d as [p|]; cbn [optptr destination copied] in D,Y |- *.
  - destruct Y as (P&A&B).
    destruct (copy_loop cs m (PTree.set _i (sz 0) le) p t u used (len cs) 0)
      as (le' & m' & E & W & H).
    + unfold app_temps. repeat split; lookup.
    + lia.
    + lia.
    + exact C.
    + exact F.
    + exact Q.
    + exact L.
    + exact R.
    + exact X.
    + exact V.
    + rewrite Z.add_0_r. exact A.
    + rewrite Z.add_0_r. exact B.
    + rewrite Z.add_0_r in W. exists le',m'. split; [|auto].
      cbn [lhs rhs fn_body f_append]. null_test true (pointer p).
      seq; [set_zero|exact E].
  - exists le,m. split; [|auto].
    cbn [lhs rhs fn_body f_append]. null_test false null. constructor.
Qed.
Definition app_args d lim u t n := [optptr d;sz lim;pointer u;pointer t;sz n].
Lemma append_guard m le u used n lim :
  PTree.get _used le = Some (pointer u) ->
  PTree.get _n le = Some (sz n) -> PTree.get _limit le = Some (sz lim) ->
  load sizeChunk m u (sz used) ->
  0 <= used -> 0 <= n -> used+n <= lim -> lim <= Word.max_unsigned ->
  run empty_env le m (lhs (fn_body f_append)) E0 le m Out_normal.
Proof.
  intros U N L H A B C F.
  assert (E : Word.ltu (Word.sub (Word.repr lim) (Word.repr used)) (Word.repr n) = false).
  { unfold Word.ltu, Word.sub. rewrite (Word.unsigned_repr lim), (Word.unsigned_repr used),
      !Word.unsigned_repr by lia.
    destruct (zlt _ _); [lia|reflexivity]. }
  cbn [lhs fn_body f_append].
  branch false; [|constructor].
  eapply eval_Ebinop with (v1:=sz n) (v2:=sizeVal (Word.sub (Word.repr lim) (Word.repr used))).
  - temp.
  - eapply eval_Ebinop with (v1:=sz lim) (v2:=sz used); [temp|load_size u H|reflexivity].
  - change (Some (Val.of_bool (Word.ltu (Word.sub (Word.repr lim) (Word.repr used))
      (Word.repr n))) = Some (Val.of_bool false)). rewrite E. reflexivity.
Qed.
Theorem append_success cs m d t u used lim :
  0 <= used -> used+len cs <= lim -> lim <= Word.max_unsigned ->
  writable sizeChunk m u -> load sizeChunk m u (sz used) ->
  room m t 0 (len cs) -> reads m t 0 cs -> Forall valid cs ->
  destination m d used (len cs) u t ->
  exists mt m',
    call m (Internal Pipeline.f_append) (app_args d lim u t (len cs)) E0 m' (num 1) /\
    copied d m used cs mt /\ store sizeChunk mt u (sz (used+len cs)) m' /\
    load sizeChunk m' u (sz (used+len cs)).
Proof.
  intros A B C Q L R X V Y. pose proof (len_pos cs).
  set (le := initial f_append (app_args d lim u t (len cs))).
  destruct (app_copy cs m le d t u used
    eq_refl eq_refl eq_refl eq_refl A ltac:(lia) Q L R X V Y)
    as (lt & mt & E & W & U & N & Load).
  assert (Q' : writable sizeChunk mt u).
  { destruct d; cbn [copied] in W; [eapply writes_keeps; eauto|subst; auto]. }
  destruct (store_exists _ _ _ (sz (used+len cs)) Q') as [m' G].
  exists mt,m'. split.
  - eapply eval_funcall_internal with (le1:=le) (m1:=m) (e:=empty_env) (m2:=m').
    + entry.
    + apply restore. rewrite body_append. cbn [fn_body f_append]. seq.
      * exact (append_guard m le u used (len cs) lim eq_refl eq_refl eq_refl L A H B C).
      * seq; [exact E|]. seq.
        -- store_size u (used+len cs) G.
           eapply eval_Ebinop with (v1:=sz used) (v2:=sz (len cs));
             [load_size u Load|temp|apply add_op; unfold fits; lia].
        -- apply exec_Sreturn_some. const.
    + split; [discriminate|reflexivity].
    + reflexivity.
  - split; [exact W|]. split; [exact G|]. eapply store_same; [exact G|reflexivity].
Qed.
Theorem append_failure m d t u used n lim :
  0 <= used -> used <= lim -> fits lim -> fits n -> lim < used+n ->
  load sizeChunk m u (sz used) ->
  call m (Internal Pipeline.f_append) (app_args d lim u t n) E0 m (num 0).
Proof.
  intros A B C D E L. unfold fits in *.
  set (le := initial f_append (app_args d lim u t n)).
  eapply eval_funcall_internal with (le1:=le) (m1:=m) (e:=empty_env) (m2:=m)
    (le2:=le) (out:=ret 0).
  - entry.
  - apply restore. rewrite body_append. cbn [fn_body f_append]. early.
    branch true; [|apply exec_Sreturn_some; const].
    eapply eval_Ebinop with (v1:=sz n) (v2:=sz (lim-used)).
    + apply eval_Etempvar. reflexivity.
    + eapply eval_Ebinop with (v1:=sz lim) (v2:=sz used).
      * apply eval_Etempvar. reflexivity.
      * unfold le. load_size u L.
      * change (Some (sizeVal (Word.sub (Word.repr lim) (Word.repr used))) = Some (sz (lim-used))).
        unfold Word.sub. rewrite !Word.unsigned_repr by lia. reflexivity.
    + change (Some (Val.of_bool (Word.ltu (Word.repr (lim-used)) (Word.repr n))) =
        Some (Val.of_bool true)).
      unfold Word.ltu. rewrite !Word.unsigned_repr by lia. destruct (zlt _ _); [reflexivity|lia].
  - split; [discriminate|reflexivity].
  - reflexivity.
Qed.
