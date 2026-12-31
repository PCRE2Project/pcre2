Definition tail_scan := rhs (rhs (rhs (rhs (rhs (fn_body f_scan))))).
Definition loop_test := Ebinop Olt (Etempvar _i sizeType) (Etempvar _length sizeType) tint.
Definition body := match lhs tail_scan with
  | Sloop (Ssequence _ s) _ => s | _ => Sskip end.
Definition first_read := lhs (rhs body).
Definition dispatch := lhs (rhs (rhs (rhs body))).
Definition second_read := match dispatch with
  | Sifthenelse _ yes _ => rhs yes | _ => Sskip end.
Definition current a le i := params a le /\ PTree.get _i le = Some (sz i).
Definition char_at a le i c :=
  current a le i /\ PTree.get _c le = Some (num c).
Definition choice a le i k c :=
  char_at a le i c /\ PTree.get _k le = Some (num (tag k)).
(* For narrow units normalization introduces an additional temporary and
   an explicit narrowing cast after loading the pattern element. *)
Definition after_read idx tmp le i c :=
  let le' := PTree.set _i (sz (i+1)) (PTree.set idx (sz i) le) in
  PTree.set _c (num c) (if width =? 32 then le' else PTree.set tmp (num c) le').
Ltac read_step p i c X C :=
  seq; [seq; [apply exec_Sset with (v:=sz i); temp
       |apply exec_Sset with (v:=sz (i+1)); eapply eval_Ebinop with (v1:=sz i) (v2:=num 1);
         [temp|const|apply inc_op; assumption]]|];
  first [apply exec_Sset with (v:=num c); load_unit p i X
        |seq; [apply exec_Sset with (v:=num c); load_unit p i X
        |apply exec_Sset; eapply eval_Ecast with (v1:=num c);
          [temp|apply (proj1 (char_cast c _ C))]]].
Ltac unfold_read := unfold after_read; cbn [width Z.eqb Pos.eqb].
Lemma reading a le m i c :
  current a le i -> fits i -> safe_read a m i c ->
  exists lt, run (locals a) le m first_read E0 lt m Out_normal /\ char_at a lt (i+1) c.
Proof.
  intros [[P Q] I] H (p&D&C&L&_). rewrite D in P. cbn [optptr] in P.
  exists (after_read _t'3 _t'10 le i c). split.
  - cbn [first_read body tail_scan lhs rhs fn_body f_scan Swhile]. unfold_read.
    read_step p i c L C.
  - unfold char_at, current, params. unfold_read. destruct Q as (N&B&F&U&O).
    repeat split; first [lookup|rewrite D; lookup].
Qed.
Lemma quoted_read a le m i c :
  current a le i -> PTree.get _k le = Some (num 4) -> fits i -> safe_read a m i c ->
  exists lt, run (locals a) le m second_read E0 lt m Out_normal /\ choice a lt (i+1) Lit c.
Proof.
  intros [[P Q] I] K H (p&D&C&L&_). rewrite D in P. cbn [optptr] in P.
  exists (after_read _t'4 _t'9 le i c). split.
  - cbn [second_read dispatch body tail_scan lhs rhs fn_body f_scan Swhile]. unfold_read.
    read_step p i c L C.
  - unfold choice,char_at,current,params. unfold_read. destruct Q as (N&B&F&U&O).
    repeat split; first [lookup|rewrite D; lookup].
Qed.
Definition classify c := if c =? 63 then One else if c =? 42 then Many else Lit.
Ltac eq_char c d flag H :=
  branch flag; [rewrite <- H; apply eval_eq_char; [lookup|assumption|small]|].
Ltac reveal_dispatch := cbn [dispatch body tail_scan lhs rhs fn_body f_scan Swhile].
Lemma unquoted a le m i c :
  choice a le i Lit c -> valid c -> (c =? 92) = false ->
  exists lt, run (locals a) le m dispatch E0 lt m Out_normal /\
    choice a lt i (classify c) c.
Proof.
  intros [[[P I] C] K] H D. fields P. unfold classify.
  destruct (c =? 63) eqn:J.
  - exists (PTree.set _k (num 2) le). split.
    + reveal_dispatch. eq_char c 92 false D. eq_char c 63 true J. apply exec_Sset; const.
    + unfold choice,char_at,current,params. repeat split; lookup.
  - destruct (c =? 42) eqn:M.
    + exists (PTree.set _k (num 3) le). split.
      * reveal_dispatch. eq_char c 92 false D. eq_char c 63 false J. eq_char c 42 true M.
        apply exec_Sset; const.
      * unfold choice,char_at,current,params. repeat split; lookup.
    + exists le. split.
      * reveal_dispatch. eq_char c 92 false D. eq_char c 63 false J. eq_char c 42 false M.
        constructor.
      * unfold choice,char_at,current,params. repeat split; lookup.
Qed.
Lemma eq_size a b m : fits a -> fits b ->
  sem_binary_operation ge Oeq (sz a) sizeType (sz b) sizeType m =
    Some (Val.of_bool (a =? b)).
Proof.
  intros A B. change (Some (Val.of_bool (Word.eq (Word.repr a) (Word.repr b))) =
    Some (Val.of_bool (a =? b))).
  unfold Word.eq. rewrite !Word.unsigned_repr by assumption.
  destruct (zeq a b); [subst; rewrite Z.eqb_refl|rewrite (proj2 (Z.eqb_neq _ _) n)]; auto.
Qed.
Ltac eq_end i n flag :=
  branch flag; [eapply eval_Ebinop with (v1:=sz i) (v2:=sz n);
    [temp|temp|rewrite eq_size by (unfold fits in *; lia);
      f_equal; f_equal; first [apply Z.eqb_eq; lia|apply Z.eqb_neq; lia]]|].
Lemma quoted a le m i c x :
  choice a le i Lit c -> valid c -> (c =? 92) = true ->
  0 <= i < total a -> fits (total a) -> safe_read a m i x ->
  exists lt, run (locals a) le m dispatch E0 lt m Out_normal /\ choice a lt (i+1) Lit x.
Proof.
  intros [[PI C] K] H D B N X.
  destruct (quoted_read a le m i x PI K ltac:(unfold fits in *; lia) X) as (lt&R&Y).
  destruct PI as [P I]. fields P. exists lt. split; [|exact Y].
  reveal_dispatch. eq_char c 92 true D. seq; [eq_end i (total a) false; constructor|exact R].
Qed.
Lemma dangling a le m i c :
  choice a le i Lit c -> valid c -> (c =? 92) = true ->
  i = total a -> fits (total a) -> run (locals a) le m dispatch E0 le m (ret 1).
Proof.
  intros [[[P I] C] K] H D B N. fields P. reveal_dispatch.
  eq_char c 92 true D. early. eq_end i (total a) true. apply exec_Sreturn_some; const.
Qed.
