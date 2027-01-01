Record config := Cfg {
  input : option loc; total : Z; dest : option loc; limit : Z;
  used : loc; offset : loc; scratch : block
}.
Definition text a := Loc (scratch a) 0.
Definition locals a :=
  PTree.set _text (scratch a, tarray unitType 5) empty_env.
Definition params a le :=
  PTree.get _pattern le = Some (optptr (input a)) /\
  PTree.get _length le = Some (sz (total a)) /\
  PTree.get _buffer le = Some (optptr (dest a)) /\
  PTree.get _limit le = Some (sz (limit a)) /\
  PTree.get _used le = Some (pointer (used a)) /\
  PTree.get _offset le = Some (pointer (offset a)).
Definition scan_args a :=
  [optptr (input a); sz (total a); optptr (dest a); sz (limit a);
   pointer (used a); pointer (offset a)].

(* The helper names are resolved by the actual generated global environment. *)
Definition symbol id := match Genv.find_symbol ge id with
  | Some b => b | None => 1%positive end.
Ltac symbol_proof name :=
  let b := eval vm_compute in (symbol name) in exists b; split; vm_compute; reflexivity.
Lemma fragment_symbol :
  exists b, Genv.find_symbol ge _fragment = Some b /\
    Genv.find_funct ge (Vptr b Ptrofs.zero) = Some (Internal Pipeline.f_fragment).
Proof. symbol_proof _fragment. Qed.
Lemma append_symbol :
  exists b, Genv.find_symbol ge _append = Some b /\
    Genv.find_funct ge (Vptr b Ptrofs.zero) = Some (Internal Pipeline.f_append).
Proof. symbol_proof _append. Qed.
Lemma scan_symbol :
  exists b, Genv.find_symbol ge _scan = Some b /\
    Genv.find_funct ge (Vptr b Ptrofs.zero) = Some (Internal Pipeline.f_scan).
Proof. symbol_proof _scan. Qed.
Local Opaque ge.

Ltac invoke sy args result ev :=
  let b := fresh in let A := fresh in let F := fresh in
  destruct sy as (b&A&F);
  eapply exec_Scall with (vargs:=args) (vres:=result) (vf:=Vptr b Ptrofs.zero);
  [reflexivity
  |eapply eval_Elvalue; [eapply eval_Evar_global; [reflexivity|exact A]
     |apply deref_loc_reference; reflexivity]
  | |exact F|reflexivity|exact ev].
Ltac arg value :=
  eapply eval_Econs with (v1:=value);
  [first [temp|const|eapply eval_Elvalue; [apply eval_Evar_local; reflexivity
                                      |apply deref_loc_reference; reflexivity]]
  |reflexivity|].
Ltac fields P :=
  let X:= fresh "Pat" in let N:=fresh "Length" in let D:=fresh "Dest" in
  let L:=fresh "Lim" in let U:=fresh "Used" in let O:=fresh "Off" in
  destruct P as (X&N&D&L&U&O).

Definition frag_stmt id k c :=
  Ssequence (Scall (Some id)
    (Evar _fragment (Tfunction [tint;unitType;tptr unitType] sizeType cc_default))
    [k;c;Evar _text (tarray unitType 5)])
    (Sset _n (Etempvar id sizeType)).
Definition append_stmt id :=
  Ssequence (Scall (Some id)
    (Evar _append (Tfunction
      [tptr unitType; sizeType; tptr sizeType; tptr unitType; sizeType] tint cc_default))
    [Etempvar _buffer (tptr unitType); Etempvar _limit sizeType;
     Etempvar _used (tptr sizeType); Evar _text (tarray unitType 5); Etempvar _n sizeType])
    (Sifthenelse (Eunop Onotbool (Etempvar id tint) tint)
      (Sreturn (Some (Econst_int (Int.repr 2) tint))) Sskip).
Definition set_n id n le := PTree.set _n (sz n) (PTree.set id (sz n) le).
Lemma frag_run a le m m' id k c ke ce :
  valid c -> writes (scratch a) 0 m 0 (spelling k c) m' ->
  eval_expr ge (locals a) le m ke (num (tag k)) -> typeof ke = tint ->
  eval_expr ge (locals a) le m ce (num c) -> (typeof ce = unitType \/ typeof ce = tint) ->
  run (locals a) le m (frag_stmt id ke ce) E0 (set_n id (len (spelling k c)) le) m' Out_normal.
Proof.
  intros C W K T X Y. unfold frag_stmt, set_n. seq.
  - invoke fragment_symbol [num (tag k);num c;pointer (text a)] (sz (len (spelling k c)))
      (fragment_correct _ _ _ _ _ C W).
    eapply eval_Econs with (v1:=num (tag k)); [exact K|rewrite T; reflexivity|].
    eapply eval_Econs with (v1:=num c); [exact X| |].
    + destruct Y as [Y|Y]; rewrite Y; exact (proj1 (char_cast c m C)).
    + arg (pointer (text a)). constructor.
  - apply exec_Sset. apply eval_Etempvar. apply PTree.gss.
Qed.
Definition app_out (ok : bool) := if ok then Out_normal else ret 2.
Definition success (ok : bool) := num (if ok then 1 else 0).
Lemma app_run a le m m' id n ok :
  params a le -> PTree.get _n le = Some (sz n) ->
  call m (Internal Pipeline.f_append) (app_args (dest a) (limit a) (used a) (text a) n)
    E0 m' (success ok) ->
  run (locals a) le m (append_stmt id) E0 (PTree.set id (success ok) le) m' (app_out ok).
Proof.
  intros P N E. fields P. unfold append_stmt. seq.
  - invoke append_symbol (app_args (dest a) (limit a) (used a) (text a) n) (success ok) E.
    unfold app_args.
    eapply eval_Econs with (v1:=optptr (dest a)); [temp|destruct (dest a); reflexivity|].
    arg (sz (limit a)). arg (pointer (used a)). arg (pointer (text a)).
    arg (sz n). constructor.
  - eapply exec_Sifthenelse with (v1:=Val.of_bool (negb ok)) (b:=negb ok).
    + eapply eval_Eunop with (v1:=success ok);
        [apply eval_Etempvar; apply PTree.gss|destruct ok; reflexivity].
    + destruct ok; reflexivity.
    + destruct ok; [constructor|apply exec_Sreturn_some; const].
Qed.
