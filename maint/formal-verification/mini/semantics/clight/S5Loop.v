Record answer := Answer { rc : Z; pos : Z; output : list Z }.
(* output is just the suffix appended by this recursive call. On failure,
   prepend retains the fragments accepted before the failing token. *)
Definition overflow i := Answer 2 i [].
Definition prepend w r := Answer (rc r) (pos r) (w ++ output r).
Definition request lim i u w r :=
  if u + len w <=? lim then prepend w r else overflow i.
Fixpoint walk lim i u xs :=
  match xs with
  | [] => request lim i u [92;122] (Answer 0 i [])
  | c::cs =>
    if c =? 92 then
      match cs with
      | [] => Answer 1 i []
      | x::rest =>
        let w := spelling Lit x in
        request lim i u w (walk lim (i+1+1) (u+len w) rest)
      end
    else let w := spelling (classify c) c in
         request lim i u w (walk lim (i+1) (u+len w) cs)
  end.
Definition translate lim xs := request lim 0 0 [92;65] (walk lim 0 2 xs).

Definition post a m u r m' :=
  effect a m u (output r) m' /\ count m' a (u+len (output r)) /\ position m' a (pos r).
Definition loop := Swhile loop_test body.
Definition ending := rhs tail_scan.
Inductive tail_run a le m le' m' z : Prop :=
| exited lt mt :
    run (locals a) le m loop E0 lt mt Out_normal ->
    run (locals a) lt mt ending E0 le' m' (ret z) -> tail_run a le m le' m' z
| interrupted :
    run (locals a) le m loop E0 le' m' (ret z) -> tail_run a le m le' m' z.
Lemma tail_exec a le m le' m' z :
  tail_run a le m le' m' z -> run (locals a) le m tail_scan E0 le' m' (ret z).
Proof.
  destruct 1.
  - change (run (locals a) le m (Ssequence loop ending) E0 le' m' (ret z)).
    seq; eassumption.
  - change (run (locals a) le m (Ssequence loop ending) E0 le' m' (ret z)).
    early. assumption.
Qed.
Definition done a le m u r :=
  exists le' m', tail_run a le m le' m' (rc r) /\ post a m u r m'.
Lemma loop_continue a le m i lt mt le' m' z :
  current a le i -> 0 <= i < total a -> fits (total a) ->
  run (locals a) le m body E0 lt mt Out_normal ->
  tail_run a lt mt le' m' z -> tail_run a le m le' m' z.
Proof.
  intros [[X [N P]] I] B F E T. destruct T as [l mm R G|R].
  - eapply exited; [|exact G]. unfold loop, Swhile.
    eapply exec_Sloop_loop with (t1:=E0) (t2:=E0) (t3:=E0) (out1:=Out_normal);
      [seq; [unfold loop_test; compare_lt i (total a) true; constructor|exact E]
      |constructor|constructor|exact R].
  - apply interrupted. unfold loop, Swhile.
    eapply exec_Sloop_loop with (t1:=E0) (t2:=E0) (t3:=E0) (out1:=Out_normal);
      [seq; [unfold loop_test; compare_lt i (total a) true; constructor|exact E]
      |constructor|constructor|exact R].
Qed.
Lemma loop_return a le m i lt mt z :
  current a le i -> 0 <= i < total a -> fits (total a) ->
  run (locals a) le m body E0 lt mt (ret z) -> tail_run a le m lt mt z.
Proof.
  intros [[X [N P]] I] B F E. apply interrupted. unfold loop, Swhile.
  eapply exec_Sloop_stop1 with (out':=ret z); [|constructor].
  seq; [unfold loop_test; compare_lt i (total a) true; constructor|exact E].
Qed.
Lemma end_case a le m u :
  current a le (total a) -> fits (total a) ->
  safe a m -> count m a u -> 0 <= u <= limit a -> fits (limit a) ->
  done a le m u (walk (limit a) (total a) u []).
Proof.
  intros [P I] N S U B F.
  destruct (mark a m u (total a) S U) as (mm&W&T&L&O&H).
  destruct (emit a mm le Stop 0 u (total a) _t'7 _t'8
    (Econst_int (Int.repr 1) tint) (Econst_int (Int.repr 0) tint)
    P T L O B F ltac:(small) ltac:(const) eq_refl ltac:(const) (or_intror eq_refl)
    (or_intror eq_refl) (or_intror eq_refl))
    as (le'&m'&lt&mt&E&A&Q&J&Y&K&G).
  fields P. exists le',m'. cbn [walk]. unfold request.
  cbn [spelling] in A,Y,K. unfold accepts in A,Y,K.
  destruct (u + len [92;122] <=? limit a) eqn:D; split.
  all: try (unfold post; split; [eapply prefix_aux; [exact H|exact Y]|split; [exact K|exact G]]).
  all: eapply exited with (lt:=le) (mt:=m);
    [unfold loop,Swhile; eapply exec_Sloop_stop1 with (out':=Out_break);
      [early; unfold loop_test; compare_lt (total a) (total a) false; constructor|constructor]
    |cbn [ending tail_scan rhs fn_body f_scan]; seq;
      [store_size (offset a) (total a) W; temp|seq; [exact E|]]].
  - seq; [exact A|apply exec_Sreturn_some; const].
  - early. exact A.
Qed.
Definition hypothesis a xs i :=
  forall le m u, current a le i -> safe a m -> count m a u ->
    0 <= u <= limit a -> source a m i xs ->
    done a le m u (walk (limit a) i u xs).
Definition before_emit a le m lt mt i u :=
  current a le i /\ 0 <= i < total a /\ fits (total a) /\
  0 <= u <= limit a /\ fits (limit a) /\
  safe a mt /\ count mt a u /\ position mt a i /\ effect a m u [] mt /\
  store sizeChunk m (offset a) (sz i) mt /\
  exists lr, run (locals a) le mt first_read E0 lr mt Out_normal /\
    lt = PTree.set _k (num 4) lr.
Ltac body_prefix a i W R :=
  cbn [body tail_scan lhs rhs fn_body f_scan Swhile];
  seq; [store_size (offset a) i W; temp|];
  seq; [exact R|]; seq; [apply exec_Sset with (v:=num 4); const|].
Lemma advance a le m ld md i u lt j k c xs :
  before_emit a le m ld md i u ->
  run (locals a) ld md dispatch E0 lt md Out_normal ->
  choice a lt j k c -> valid c -> source a md j xs ->
  hypothesis a xs j ->
  let w := spelling k c in
  done a le m u (request (limit a) i u w (walk (limit a) j (u+len w) xs)).
Proof.
  intros (Cur&B&N&U&F&S&L&O&H&W&lr&R&Eq) D [[[P J] C] K] V X IH w.
  destruct (emit a md lt k c u i _t'5 _t'6 (Etempvar _k tint) (Etempvar _c unitType)
    P S L O U F V ltac:(temp) eq_refl ltac:(temp) (or_introl eq_refl)
    (or_introl eq_refl) (or_introl eq_refl))
    as (l'&m'&lf&mf&E&A&Q&I'&Y&Z&G).
  assert (T : run (locals a) le m body E0 l' m' (app_out (accepts a u w))).
  { destruct Cur as [PP I]. fields PP. subst ld. body_prefix a i W R.
    seq; [exact D|]. seq; [exact E|exact A]. }
  unfold request. fold (accepts a u w). fold w in Y,Z.
  destruct (accepts a u w) eqn:Ok.
  - destruct (stable _ _ _ _ _ _ _ S X Y) as [S' X'].
    assert (Range : 0 <= u+len w <= limit a).
    { unfold accepts in Ok. apply Z.leb_le in Ok. pose proof (len_pos w). lia. }
    destruct (IH l' m' (u+len w) (conj Q (eq_trans I' J)) S' Z Range X')
      as (l''&m''&Tail&Tf&Cnt&Pos).
    exists l'',m''. split.
    + eapply loop_continue; [exact Cur|exact B|exact N|exact T|exact Tail].
    + unfold post. cbn [prepend output pos]. split.
      * eapply prefix_aux; [exact H|]. eapply combine; [exact Y|exact Tf].
      * rewrite len_cat,Z.add_assoc. auto.
  - exists l',m'. split.
    + eapply loop_return; [exact Cur|exact B|exact N|exact T].
    + unfold post. split; [eapply prefix_aux; [exact H|exact Y]|split; [exact Z|exact G]].
Qed.

Theorem loop_correct a :
  fits (total a) -> fits (limit a) ->
  forall xs i, 0 <= i -> i+len xs = total a -> hypothesis a xs i.
Proof.
  intros N F. fix IH 1. intros xs i B E le m u Cur S U Range X.
  destruct xs as [|c cs].
  - change (i+0 = total a) in E. rewrite Z.add_0_r in E. subst. apply end_case; auto.
  - rewrite len_cons in E. pose proof (len_pos cs).
    destruct (mark a m u i S U) as (md&W&T&L&O&Y).
    destruct (proj2 (stable _ _ _ _ _ _ _ S X Y)) as [Rd Rest].
    destruct (reading a le md i c Cur ltac:(unfold fits in *; lia) Rd) as (lr&R&Z).
    destruct Rd as (p&D&V&_).
    set (ld := PTree.set _k (num 4) lr).
    assert (K : choice a ld (i+1) Lit c).
    { destruct Z as [[P I] C]. fields P. unfold choice,char_at,current,params,ld.
      repeat split; lookup. }
    assert (G : before_emit a le m ld md i u).
    { unfold before_emit. split; [exact Cur|]. split; [lia|].
      split; [exact N|]. split; [exact Range|]. split; [exact F|].
      split; [exact T|]. split; [exact L|]. split; [exact O|].
      split; [exact Y|]. split; [exact W|]. exists lr. auto. }
    cbn [walk]. destruct (c =? 92) eqn:J.
    + destruct cs as [|x rest].
      * change (i+(1+0)=total a) in E.
        exists ld,md. split.
        -- eapply loop_return; [exact Cur|lia|exact N|].
           destruct Cur as [P I]. fields P. body_prefix a i W R. early.
           exact (dangling a ld md (i+1) c K V J ltac:(lia) N).
        -- unfold post. split; [exact Y|].
           change (count md a (u+0) /\ position md a i). rewrite Z.add_0_r. auto.
      * rewrite len_cons in E. pose proof (len_pos rest). destruct Rest as [Rd Rest].
        destruct (quoted a ld md (i+1) c x K V J ltac:(lia) N Rd) as (lt&Q&Y').
        destruct Rd as (q&D'&V'&_).
        eapply advance with (k:=Lit) (c:=x) (lt:=lt); [exact G|exact Q|exact Y'|exact V'|exact Rest|].
        apply (IH rest); lia.
    + destruct (unquoted a ld md (i+1) c K V J) as (lt&Q&Y').
      eapply advance with (k:=classify c) (c:=c) (lt:=lt); [exact G|exact Q|exact Y'|exact V|exact Rest|].
      apply (IH cs); lia.
Qed.
