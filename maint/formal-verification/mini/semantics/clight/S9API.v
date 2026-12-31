Definition api_args := scan_values.
Definition api_params le pat xs d cap u o :=
  PTree.get _pattern le = Some (optptr pat) /\
  PTree.get _length le = Some (sz (len xs)) /\
  PTree.get _buffer le = Some (optptr d) /\
  PTree.get _capacity le = Some (sz cap) /\
  PTree.get _result_length le = Some (pointer u) /\
  PTree.get _error_offset le = Some (pointer o).
Definition api := fn_body f_pcre2_mini_convert.
Definition checks := rhs (rhs api).
Definition if_buffer := rhs checks.
Definition write_call := rhs (rhs if_buffer).
Definition after_first le z :=
  PTree.set _rc (num z) (PTree.set _t'1 (num z) (PTree.set _limit (sz maximum) le)).
Lemma api_start le m pat xs d cap u o m' z :
  api_params le pat xs d cap u o ->
  call m (Internal f_scan) (scan_values pat xs None maximum u o) E0 m' (num z) ->
  run empty_env le m (Ssequence (lhs api) (lhs (rhs api))) E0 (after_first le z) m' Out_normal.
Proof.
  intros P E. fields P. cbn [lhs rhs api fn_body f_pcre2_mini_convert]. seq.
  - apply exec_Sset with (v:=sz maximum).
    eapply eval_Ebinop with (v1:=sz (Word.max_unsigned / stride)) (v2:=num 1).
    + eapply eval_Ebinop with (v1:=sz (-1)) (v2:=sz stride);
        [first [const|apply eval_Econst_long]|apply eval_Esizeof|reflexivity].
    + const.
    + reflexivity.
  - seq.
    + invoke scan_symbol (scan_values pat xs None maximum u o) (num z) E.
      unfold scan_values. eapply eval_Econs with (v1:=optptr pat);
        [temp|destruct pat; reflexivity|].
      arg (sz (len xs)).
      eapply eval_Econs with (v1:=null);
        [eapply eval_Ecast; [const|reflexivity]|reflexivity|].
      arg (sz maximum). arg (pointer u). arg (pointer o). constructor.
    + unfold after_first. apply exec_Sset. apply eval_Etempvar. apply PTree.gss.
Qed.
Lemma eq_null m p : live m p ->
  sem_binary_operation ge Oeq (pointer p) (tptr unitType) null (tptr tvoid) m =
    Some (Val.of_bool false).
Proof.
  intros H. change (option_map Val.of_bool
    (if Mem.weak_valid_pointer m (blk p) (Ptrofs.unsigned (Ptrofs.repr (off p)))
     then Some false else None) = Some (Val.of_bool false)).
  unfold live in H. rewrite H. reflexivity.
Qed.
Lemma cmp_cap cap n m : fits cap -> fits n ->
  sem_binary_operation ge Ole (sz cap) sizeType (sz n) sizeType m =
    Some (Val.of_bool (cap <=? n)).
Proof.
  intros C N. change (Some (Val.of_bool (negb (Word.ltu (Word.repr n) (Word.repr cap)))) =
    Some (Val.of_bool (cap <=? n))).
  unfold Word.ltu. rewrite !Word.unsigned_repr by assumption.
  destruct (zlt n cap); destruct (cap <=? n) eqn:B; try reflexivity;
    [apply Z.leb_le in B|apply Z.leb_gt in B]; lia.
Qed.
Lemma dec_cap cap m : fits cap ->
  sem_binary_operation ge Osub (sz cap) sizeType (num 1) tint m = Some (sz (cap-1)).
Proof.
  intro H. change (Some (sizeVal (Word.sub (Word.repr cap) (Word.repr 1))) = Some (sz (cap-1))).
  unfold Word.sub. rewrite Word.unsigned_repr by assumption. reflexivity.
Qed.
Ltac api_reveal := cbn [checks if_buffer write_call api lhs rhs fn_body f_pcre2_mini_convert].
Ltac rc_test code flag :=
  branch flag; [eapply eval_Ebinop with (v1:=num code) (v2:=num 0); [temp|const|reflexivity]|].
Ltac buffer_test d :=
  branch false; [eapply eval_Ebinop with (v1:=pointer d) (v2:=null);
    [temp|eapply eval_Ecast; [const|reflexivity]|apply eq_null; assumption]|].
Ltac cap_test cap n flag E :=
  branch flag; [eapply eval_Ebinop with (v1:=sz cap) (v2:=sz n);
    [temp|temp|rewrite cmp_cap by assumption; rewrite E; reflexivity]|].
Lemma api_write m le pat xs b cap u o n mt m' :
  api_params le pat xs (Some b) cap u o -> fits cap -> fits n ->
  call m (Internal f_scan) (scan_values pat xs (Some b) (cap-1) u o) E0 mt (num 0) ->
  load sizeChunk mt u (sz n) -> store unitChunk mt (at_unit b n) (num 0) m' ->
  exists le', run empty_env le m write_call E0 le' m' (ret 0).
Proof.
  intros P C N E L G. fields P. eexists. api_reveal. seq.
  - seq.
    + invoke scan_symbol (scan_values pat xs (Some b) (cap-1) u o) (num 0) E.
      unfold scan_values. eapply eval_Econs with (v1:=optptr pat);
        [temp|destruct pat; reflexivity|].
      arg (sz (len xs)). arg (pointer b).
      eapply eval_Econs with (v1:=sz (cap-1)); [|reflexivity|].
      * eapply eval_Ebinop with (v1:=sz cap) (v2:=num 1); [temp|const|apply dec_cap; exact C].
      * arg (pointer u). arg (pointer o). constructor.
    + apply exec_Sset with (v:=num 0). apply eval_Etempvar. apply PTree.gss.
  - cbn [set_opttemp]. seq.
    + rc_test 0 true. seq; [apply exec_Sset with (v:=sz n); load_size u L|].
      eapply exec_Sassign with (loc:=blk b) (ofs:=Ptrofs.repr (off b+stride*n))
        (bf:=Full) (v2:=num 0) (v:=num 0).
      * apply eval_Ederef. eapply eval_Ebinop with (v1:=pointer b) (v2:=sz n);
          [temp|temp|apply index_op; exact N].
      * const.
      * reflexivity.
      * eapply assign_loc_value; [reflexivity|exact G].
    + apply exec_Sreturn_some. temp.
Qed.

Definition status r (d : option loc) cap :=
  if rc r =? 0 then
    match d with
    | None => 0
    | Some _ => if cap <=? len (output r) then 3 else 0
    end
  else rc r.
Definition reported r := if rc r =? 0 then len (output r) else 0.
Definition final_effect m pat xs d cap u o r m' :=
  exists mq,
    pass_effect m pat xs None maximum u o r mq /\
    if rc r =? 0 then
      match d with
      | None => m' = mq
      | Some b => if cap <=? len (output r) then m' = mq else
        exists mt, pass_effect mq pat xs (Some b) (cap-1) u o r mt /\
          store unitChunk mt (at_unit b (len (output r))) (num 0) m'
      end
    else store sizeChunk mq u (sz 0) m'.
Definition ensures m pat xs d cap u o r m' :=
  load sizeChunk m' u (sz (reported r)) /\
  load sizeChunk m' o (sz (pos r)) /\ final_effect m pat xs d cap u o r m'.

Lemma api_error le m pat xs d cap u o mq r :
  api_params le pat xs d cap u o -> legal mq pat xs d cap u o ->
  PTree.get _rc le = Some (num (rc r)) ->
  pass_effect m pat xs None maximum u o r mq -> load sizeChunk mq o (sz (pos r)) ->
  (rc r = 1 \/ rc r = 2) ->
  exists le' m', run empty_env le mq checks E0 le' m' (ret (status r d cap)) /\
    ensures m pat xs d cap u o r m'.
Proof.
  intros P H Z E O Bad. fields P.
  destruct (store_exists _ _ _ (sz 0) (count_space H)) as [m' G].
  assert (D : (rc r =? 0) = false) by (apply Z.eqb_neq; lia).
  exists le,m'. split.
  - unfold status. rewrite D. api_reveal. early.
    destruct Bad as [B|B]; rewrite B in Z |- *;
      [rc_test 1 true|rc_test 2 true]; seq; [store_zero u G|apply exec_Sreturn_some; temp
        |store_zero u G|apply exec_Sreturn_some; temp].
  - unfold ensures,reported,final_effect. rewrite D. split.
    + eapply store_same; [exact G|reflexivity].
    + split; [|exists mq; auto]. eapply store_other;
        [exact (count_space H)|exact (offset_space H)|apply symmetry_apart; exact (cells_apart H)
        |exact G|exact O].
Qed.
Lemma api_buffer le m pat xs b cap u o mq :
  let r := first_pass xs in
  api_params le pat xs (Some b) cap u o -> legal mq pat xs (Some b) cap u o ->
  pass_effect m pat xs None maximum u o r mq ->
  load sizeChunk mq u (sz (len (output r))) -> load sizeChunk mq o (sz (pos r)) ->
  rc r = 0 -> fits (len (output r)) ->
  exists le' m', run empty_env le mq if_buffer E0 le' m' (ret (status r (Some b) cap)) /\
    ensures m pat xs (Some b) cap u o r m'.
Proof.
  intros r P H E L O Z N. pose proof (capacity_fits H) as C.
  destruct (buffer_space H) as (Live&R&S).
  set (n := len (output r)) in *. unfold status,ensures,reported,final_effect.
  rewrite Z,Z.eqb_refl. fold n.
  set (lt := PTree.set _t'4 (sz n) le).
  destruct (cap <=? n) eqn:D.
  - exists lt,mq. split; [|split; [exact L|split; [exact O|exists mq; auto]]].
    fields P. api_reveal. seq; [buffer_test b; constructor|]. early.
    seq; [apply exec_Sset with (v:=sz n); load_size u L|].
    cap_test cap n true D. apply exec_Sreturn_some; const.
  - assert (B : n < cap) by (apply Z.leb_gt; exact D).
    assert (F : fits (cap-1)) by (unfold fits in *; lia).
    pose proof (legal_weaken mq pat xs (Some b) cap u o (Some b) (cap-1) H F
      ltac:(right; split; [reflexivity|lia])) as H'.
    destruct (scan_correct _ _ _ _ _ _ _ H') as (mt&Call&A&U&Q).
    rewrite (replay xs (cap-1) Z ltac:(fold r; fold n; lia)) in Call,A,U,Q.
    fold r in Call,A,U,Q. rewrite Z in Call.
    pose proof (grows_keeps _ _ (grows_pass _ _ _ _ _ _ _ _ _ A)) as K.
    assert (J : 0 <= n < cap) by (unfold fits in N; lia).
    destruct (store_exists _ _ _ (num 0) (K _ _ (R n J))) as (m'&G).
    assert (P' : api_params lt pat xs (Some b) cap u o)
      by (fields P; unfold api_params,lt; repeat split; lookup).
    destruct (api_write _ _ _ _ _ _ _ _ _ _ _ P' C N Call U G) as (le'&W).
    exists le',m'. split.
    + fields P. api_reveal. seq; [buffer_test b; constructor|].
      seq; [|exact W]. seq; [apply exec_Sset with (v:=sz n); load_size u L|].
      cap_test cap n false D. constructor.
    + split.
      * eapply store_other; [exact (K _ _ (R n J))|apply K; exact (count_space H)
          |exact (proj1 (S n J))|exact G|exact U].
      * split; [|exists mq; split; [exact E|exists mt; auto]].
        eapply store_other; [exact (K _ _ (R n J))|apply K; exact (offset_space H)
          |exact (proj2 (S n J))|exact G|exact Q].
Qed.

Lemma api_finish le m pat xs d cap u o mq :
  let r := first_pass xs in
  api_params le pat xs d cap u o -> legal mq pat xs d cap u o ->
  PTree.get _rc le = Some (num (rc r)) ->
  pass_effect m pat xs None maximum u o r mq ->
  load sizeChunk mq u (sz (len (output r))) -> load sizeChunk mq o (sz (pos r)) ->
  exists le' m', run empty_env le mq checks E0 le' m' (ret (status r d cap)) /\
    ensures m pat xs d cap u o r m'.
Proof.
  intros r P H Z E L O.
  destruct (first_sound xs (data_valid _ _ _ _ _ _ _ _ (pattern_data H))) as [R Q].
  fold r in R,Q. destruct R as [Good|Bad].
  - destruct (Q Good) as (Pos&Bound&V).
    assert (N : fits (len (output r))).
    { pose proof (len_pos (output r)). pose proof max_fits. unfold fits in *. lia. }
    rewrite Good in Z. destruct d as [b|].
    + destruct (api_buffer _ _ _ _ _ _ _ _ _ P H E L O Good N) as (le'&m'&W&A).
      exists le',m'. split; [|exact A].
      api_reveal. seq; [rc_test 0 false; constructor|exact W].
    + exists le,mq. unfold ensures,reported,status,final_effect. rewrite Good,Z.eqb_refl.
      split; [|split; [exact L|split; [exact O|exists mq;auto]]].
      fields P. api_reveal. seq; [rc_test 0 false; constructor|].
      early. null_test true null. apply exec_Sreturn_some; const.
  - exact (api_error _ _ _ _ _ _ _ _ _ _ P H Z E O Bad).
Qed.
Lemma regroup e le m s1 s2 s3 lt mt lf mf out :
  run e le m (Ssequence s1 s2) E0 lt mt Out_normal ->
  run e lt mt s3 E0 lf mf out ->
  run e le m (Ssequence s1 (Ssequence s2 s3)) E0 lf mf out.
Proof.
  intros H K. inversion H; subst; [|contradiction].
  match goal with H : ?t1 ** ?t2 = E0 |- _ =>
    destruct t1; [cbn in H; subst|discriminate] end.
  seq; [eassumption|]. seq; eassumption.
Qed.

Theorem convert_execution m pat xs d cap u o :
  legal m pat xs d cap u o ->
  let r := first_pass xs in
  exists m',
    call m (Internal f_pcre2_mini_convert) (api_args pat xs d cap u o)
      E0 m' (num (status r d cap)) /\
    ensures m pat xs d cap u o r m'.
Proof.
  intros H r.
  set (le := initial f_pcre2_mini_convert (api_args pat xs d cap u o)).
  assert (P : api_params le pat xs d cap u o)
    by (unfold api_params; repeat split; reflexivity).
  pose proof (legal_weaken _ _ _ _ _ _ _ None _ H max_fits (or_introl eq_refl)) as Hq.
  destruct (scan_correct _ _ _ _ _ _ _ Hq) as (mq&Scan&E&L&O).
  change (pass_effect m pat xs None maximum u o r mq) in E.
  pose proof (after_query _ _ _ _ _ _ _ _ _ _ H max_fits E) as T.
  pose proof (api_start _ _ _ _ _ _ _ _ _ _ P Scan) as Start.
  assert (P' : api_params (after_first le (rc r)) pat xs d cap u o)
    by (fields P; unfold api_params,after_first; repeat split; lookup).
  destruct (api_finish _ _ _ _ _ _ _ _ _ P' T (PTree.gss _ _ _) E L O)
    as (lt&m'&Finish&A).
  exists m'. split; [|exact A].
  eapply eval_funcall_internal with (e:=empty_env) (m1:=m) (le1:=le) (m2:=m').
  - entry.
  - cbn [fn_body f_pcre2_mini_convert]. eapply regroup; [exact Start|exact Finish].
  - split; [discriminate|reflexivity].
  - reflexivity.
Qed.
