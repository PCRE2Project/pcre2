Inductive kind := Start | Stop | One | Many | Lit.
Definition tag k :=
  match k with Start => 0 | Stop => 1 | One => 2 | Many => 3 | Lit => 4 end.
Definition special c :=
  (c =? 92) || (c =? 63) || (c =? 42) || (c =? 43) || (c =? 124) ||
  (c =? 46) || (c =? 94) || (c =? 36) || (c =? 123) || (c =? 125) ||
  (c =? 91) || (c =? 93) || (c =? 40) || (c =? 41).
Definition spelling k c :=
  match k with
  | Start => [92;65] | Stop => [92;122]
  | One => [91;94;47;93] | Many => [91;94;47;93;42]
  | Lit => if special c then [92;c] else [c]
  end.
Definition lhs s := match s with Ssequence l _ => l | _ => Sskip end.
Definition rhs s := match s with Ssequence _ r => r | _ => Sskip end.

Lemma eval_eq_char le e m c d :
  PTree.get _c le = Some (num c) -> valid c -> valid d ->
  eval_expr ge e le m (Ebinop Oeq (Etempvar _c unitType)
    (Econst_int (Int.repr d) tint) tint) (Val.of_bool (c =? d)).
Proof.
  intros H C D. eapply eval_Ebinop with (v1:=num c) (v2:=num d);
    [temp|const|apply char_eq; assumption].
Qed.

Lemma or_step e le m a b dest c d :
  eval_expr ge e le m a (Val.of_bool b) -> typeof a = tint ->
  PTree.get _c le = Some (num c) -> valid c -> valid d ->
  run e le m (Sifthenelse a (Sset dest (Econst_int (Int.repr 1) tint))
    (Sset dest (Ecast (Ebinop Oeq (Etempvar _c unitType)
      (Econst_int (Int.repr d) tint) tint) type_bool)))
    E0 (PTree.set dest (Val.of_bool (b || (c =? d))) le) m Out_normal.
Proof.
  intros A T H C D. eapply exec_Sifthenelse with (v1:=Val.of_bool b) (b:=b).
  - exact A.
  - rewrite T. destruct b; reflexivity.
  - destruct b; apply exec_Sset; [const|].
    eapply eval_Ecast; [exact (eval_eq_char _ _ _ _ _ H C D)|].
    destruct (c =? d); reflexivity.
Qed.
Definition test_special := lhs (lhs (rhs (rhs (rhs (rhs (fn_body f_fragment)))))).
Ltac small := solve [assumption | compute; split; discriminate || reflexivity].
Ltac apply_or ch :=
  lazymatch goal with
  | |- run _ _ _ (Sifthenelse _ _ (Sset _ (Ecast (Ebinop _ _ (Econst_int ?v _) _) _))) _ _ _ _ =>
      let lit := eval cbv in (Int.unsigned v) in eapply or_step with (c:=ch) (d:=lit)
  end.
Lemma special_correct le m c :
  PTree.get _c le = Some (num c) -> valid c ->
  exists le', run empty_env le m test_special E0 le' m Out_normal /\
    PTree.get _c le' = Some (num c) /\
    PTree.get _out le' = PTree.get _out le /\
    PTree.get _t'13 le' = Some (Val.of_bool (special c)).
Proof.
  intros H C. eexists. split.
  - cbn [test_special lhs rhs f_fragment fn_body].
    let rec chain dummy :=
      lazymatch goal with
      | |- run _ _ _ (Ssequence _ _) _ _ _ _ =>
         seq; [chain dummy | apply_or c;
             [apply eval_Etempvar; apply PTree.gss|reflexivity|lookup|exact C|small]]
      | _ => apply_or c;
          [eapply eval_eq_char with (c:=c) (d:=92); [exact H|exact C|small]
          |reflexivity|exact H|exact C|small]
      end in chain tt.
  - split; [lookup|]. split; [lookup|apply PTree.gss].
Qed.

Ltac frag_test flag :=
  branch flag; [ eapply eval_Ebinop; [temp|const|reflexivity] | ].
Ltac frag_take := early; frag_test true.
Ltac frag_skip := seq; [frag_test false; apply exec_Sskip|].
Ltac pop_store :=
  match goal with
  | W : writes _ _ _ _ (_ :: _) _ |- _ =>
    inversion W; subst; clear W
  end.
Ltac frag_write :=
  pop_store;
  lazymatch goal with H : wr ?m ?b 0 ?i ?d ?next |- _ =>
    seq; [eapply exec_Sassign with (loc:=b) (ofs:=Ptrofs.repr (0 + stride*i))
      (v:=num d) (v2:=num d) (m':=next);
      [apply eval_Ederef; eapply eval_Ebinop; [temp|const|reflexivity]
      |first [const|temp]
      |first [reflexivity | apply (proj1 (char_cast d m ltac:(assumption)))]
      |eapply assign_loc_value; [reflexivity|exact H]] | ]; clear H
  end.
Ltac frag_end :=
  repeat frag_write;
  match goal with W : writes _ _ _ _ [] _ |- _ => inversion W; subst end;
  apply exec_Sreturn_some; const.

Lemma fragment_body b m m' k c le :
  PTree.get _k le = Some (num (tag k)) ->
  PTree.get _c le = Some (num c) ->
  PTree.get _out le = Some (ptr b 0) ->
  valid c -> writes b 0 m 0 (spelling k c) m' ->
  exists le', run empty_env le m (fn_body f_fragment) E0 le' m' (ret (len (spelling k c))).
Proof.
  intros K A B C W. cbn [f_fragment fn_body]. destruct k; cbn [spelling] in W |- *.
  - eexists. frag_take. frag_write. frag_end.
  - eexists. frag_skip. frag_take. frag_end.
  - eexists. frag_skip. frag_skip. frag_take. frag_end.
  - eexists. frag_skip. frag_skip. frag_skip. frag_take. frag_end.
  - destruct (special_correct le m c A C) as (le' & R & K' & O & T).
    rewrite B in O. destruct (special c) eqn:S; exists le';
      frag_skip; frag_skip; frag_skip; frag_skip.
    + early. seq; [exact R|]. branch true; [temp|frag_end].
    + seq; [seq; [exact R|]; branch false; [temp|constructor]|]. frag_end.
Qed.
Theorem fragment_correct b m m' k c :
  valid c -> writes b 0 m 0 (spelling k c) m' ->
  call m (Internal Pipeline.f_fragment) [num (tag k); num c; ptr b 0]
       E0 m' (sz (len (spelling k c))).
Proof.
  intros C W.
  set (le := PTree.set _out (ptr b 0) (PTree.set _c (num c)
    (PTree.set _k (num (tag k)) (create_undef_temps (fn_temps f_fragment))))).
  destruct (fragment_body b m m' k c le eq_refl eq_refl eq_refl C W) as [le' E].
  eapply eval_funcall_internal with (m2:=m') (e:=empty_env) (m1:=m) (le1:=le).
  - entry.
  - apply restore. rewrite body_fragment. exact E.
  - destruct k; cbn [spelling]; try (split; [discriminate|reflexivity]).
    all: destruct (special c); split; [discriminate|reflexivity|discriminate|reflexivity].
  - reflexivity.
Qed.
