
(* A finite prefix of the actual interpreter. Unlike run it also stops
   successfully between instructions, including at a nested return. *)
Definition dispatch s :=
  let '(State (Frame a l v) cs h) := s in
  let! o := nth_error program a in step mx o (State (Frame (S a) l v) cs h).

Fixpoint walk n s :=
  match n with
  | O => Some s
  | S k => let! t := dispatch s in walk k t
  end.

Definition finishes s r h := exists n, run program mx n s = Some (r,h).
(* Pointwise equality keeps heap normalization constructive. A link
   transports total correctness backwards, including through a call. *)
Definition eqh (h h' : heap) := forall b, h b = h' b.
Definition link s t :=
  forall r h, finishes t r h -> exists m, finishes s r m /\ eqh m h.

Lemma chain s t v : link s t -> link t v -> link s v.
Proof.
  intros A B r h F. destruct (B r h F) as [m [G E]].
  destruct (A r m G) as [z [H U]]. exists z; split; auto.
  intro b. rewrite U, E. reflexivity.
Qed.

Lemma walked n s t : walk n s = Some t -> link s t.
Proof.
  revert s. induction n; intros s E.
  - inversion E; subst. intros r h F. exists h; split; [exact F|intro; reflexivity].
  - cbn [walk] in E. destruct (dispatch s) as [v|] eqn:V; [|discriminate].
    eapply chain; [|exact (IHn v E)]. intros r h [k F]. exists h; split.
    + exists (S k). destruct s as [[a l vs] cs m].
      cbn [run]. unfold dispatch in V.
      destruct (nth_error program a) as [o|]; [|discriminate].
      destruct o; try (rewrite V; exact F).
      destruct cs as [|c cs]; [|rewrite V; exact F].
      destruct vs as [|x [|y ys]]; [discriminate|discriminate|].
      destruct y, x; discriminate.
    + intro; reflexivity.
Qed.

Lemma step_memory o f cs h m t :
  eqh h m -> step mx o (State f cs h) = Some t ->
  exists z, step mx o (State f cs m) = Some (State (current t) (calls t) z)
    /\ eqh (mem t) z.
Proof.
  intros E. destruct f as [a l vs].
  destruct o; cbn [step]; intros H;
  repeat match type of H with
  | context [readCell h ?b ?i] => unfold readCell in H; rewrite E in H
  | context [writeCell h ?b ?i ?x] => unfold writeCell in *; rewrite (E b) in H;
      destruct (block_eq_dec b src), (block_eq_dec b null),
        (i <? N.of_nat (length (m b))) eqn:?
  | context [match ?x with _ => _ end] => destruct x eqn:?
  end; try discriminate; inversion H; subst;
    unfold readCell, writeCell; repeat match goal with
    | H : ?x = _ |- context [?x] => rewrite H
    end; eexists; (split; [reflexivity|]).
  all: intro b'; cbn; repeat rewrite E; reflexivity.
Qed.

Lemma run_memory n f cs h m r z :
  eqh h m -> run program mx n (State f cs h) = Some (r,z) ->
  exists y, run program mx n (State f cs m) = Some (r,y) /\ eqh z y.
Proof.
  revert f cs h m. induction n; intros [a l vs] cs h m E F; [discriminate|].
  cbn [run] in *. destruct (nth_error program a) as [o|] eqn:O; [|discriminate].
  assert (R : (let! t := step mx o (State (Frame (S a) l vs) cs h) in
    run program mx n t) = Some (r,z) ->
    exists y, (let! t := step mx o (State (Frame (S a) l vs) cs m) in
    run program mx n t) = Some (r,y) /\ eqh z y).
  { destruct (step mx o _) as [[f' cs' h']|] eqn:H; [|discriminate].
    destruct (step_memory _ _ _ _ _ _ E H) as [m' [M U]]. rewrite M.
    apply IHn. exact U. }
  destruct o; try (apply R; exact F).
  destruct cs, vs as [|[x|b|] [|y ys]]; try (apply R; exact F).
  inversion F; subst. exists m; auto.
Qed.

Lemma normalize f cs h m :
  eqh h m -> link (State f cs h) (State f cs m).
Proof.
  intros E r z [n F].
  destruct (run_memory n f cs m h r z ltac:(intro b; symmetry; apply E) F)
    as [y [Y U]].
  exists y; split; [exists n; exact Y|intro b; symmetry; apply U].
Qed.

Definition cells := list (option N).
Definition init := map (@Some N).
Definition size {A} (xs : list A) := N.of_nat (length xs).
Definition fill (w : list N) (d : cells) := init w ++ skipn (length w) d.
Definition world (g : list N) d u o t : heap :=
  fun b => match b with
  | src => init g | dst => d | count => [u] | offset => [o]
  | temp => t | null => []
  end.

Lemma beq x y : internal_N_beq x y = (x =? y).
Proof.
  destruct (internal_N_beq x y) eqn:E.
  - symmetry. apply N.eqb_eq. now apply internal_N_dec_bl.
  - symmetry. apply N.eqb_neq. intros ->. now rewrite internal_N_dec_lb in E.
Qed.

(* Execute n instructions of the imported list. The first subgoal checks
   the entire segment; its computed endpoint becomes the second goal. *)
Ltac go n := eapply chain; [apply (walked n)|].
Ltac close_world := apply normalize; intros []; reflexivity.
Ltac compute_path :=
  cbn [walk dispatch nth_error program step binary value_beq block_beq N.eqb Pos.eqb flag
    replaceAt Nat.leb Nat.ltb Nat.sub length firstn skipn rev app repeat andb negb].

Inductive kind := Start | Stop | One | Many | Lit.
Definition tag k : N :=
  match k with Start => 0 | Stop => 1 | One => 2 | Many => 3 | Lit => 4 end.
Definition special c :=
  existsb (N.eqb c) [92;63;42;43;124;46;94;36;123;125;91;93;40;41].
Definition spell k c :=
  match k with
  | Start => [92;65] | Stop => [92;122] | One => [91;94;47;93]
  | Many => [91;94;47;93;42] | Lit => if special c then [92;c] else [c]
  end.

Ltac checks :=
  repeat first [progress compute_path | rewrite beq
    | match goal with
      | |- context [?x <=? ?k] =>
        rewrite (proj2 (N.leb_le x k) ltac:(first [reflexivity | unfold unitMax in *; lia]))
      end].

(* A true arm skips the remaining || tests, three instructions per arm.
   A false arm advances to the next actual comparison. *)
Ltac literal n remaining c :=
  go n; [checks; reflexivity|];
  lazymatch goal with
  | |- link (State (Frame _ _ [flag (c =? ?x)]) _ _) _ =>
    destruct (c =? x);
    [ let k := eval compute in (remaining*3+15)%nat in
      go k; [reflexivity|close_world]
    | cbn [orb]; lazymatch remaining with
      | O => go 10%nat; [reflexivity|close_world]
      | S ?r => literal 7%nat r c
      end ]
  end.

Lemma fragment g d u o t k c cs pc env :
  c <= unitMax -> length t = 5%nat ->
  link (State (Frame 0 [num (tag k); num c; ptr temp] []) (Frame pc env [] :: cs)
        (world g d u o t))
       (State (Frame pc env [num (size (spell k c))]) cs
        (world g d u o (fill (spell k c) t))).
Proof.
  intros H T. do 5 (destruct t as [|? t]; [discriminate|]).
  destruct t; [|discriminate].
  destruct k.
  - go 19%nat; [reflexivity|close_world].
  - go 25%nat; [reflexivity|close_world].
  - go 41%nat; [reflexivity|close_world].
  - go 52%nat; [reflexivity|close_world].
  - go 24%nat; [reflexivity|].
    cbn [spell special existsb tag internal_N_beq internal_positive_beq N.eqb Pos.eqb].
    go 4%nat; [checks; reflexivity|].
    destruct (c =? 92); [go 52%nat; [reflexivity|close_world]|].
    literal 5%nat 12%nat c.
Qed.

Lemma size_app {A} (a b : list A) : size (a ++ b) = size a + size b.
Proof. unfold size. rewrite length_app, Nat2N.inj_add. reflexivity. Qed.
Lemma size_cons {A} (a : A) b : size (a::b) = 1 + size b.
Proof. unfold size. cbn [length]. lia. Qed.
Lemma size_one (a : N) : size [a] = 1.
Proof. reflexivity. Qed.

Lemma read_prefix h b p c tail :
  b <> null -> h b = init p ++ Some c :: tail ->
  readCell h b (size p) = Some c.
Proof.
  intros E H. unfold readCell, size. destruct (block_eq_dec b null); [congruence|].
  rewrite H, Nat2N.id, nth_error_app2 by (unfold init; rewrite length_map; lia).
  unfold init. rewrite length_map, Nat.sub_diag. reflexivity.
Qed.

Lemma write_prefix g d u o t p c :
  size p < size d ->
  writeCell (world g (fill p d) u o t) dst (size p) c =
    Some (fun b => if block_eq_dec b dst then fill (p ++ [c]) d
                   else world g (fill p d) u o t b).
Proof.
  intro H. unfold writeCell. cbn [world block_eq_dec block_beq].
  assert (W : replaceAt (length p) (Some c) (fill p d) = fill (p ++ [c]) d).
  { unfold size in H. revert d H. induction p; intros [|x d] F;
      cbn [length] in F; try lia; [reflexivity|].
    cbn [fill init map length skipn app replaceAt]. f_equal. apply IHp; lia. }
  assert (K : size p < size (fill p d)).
  { unfold fill, init, size in *. rewrite length_app, length_map, length_skipn. lia. }
  unfold size in K |- *. rewrite (proj2 (N.ltb_lt _ _) K), Nat2N.id, W. reflexivity.
Qed.

Definition apEnv b lim n i :=
  [ptr b; num lim; ptr count; ptr temp; num n; i].
Definition writing b p (d : cells) :=
  if block_eq_dec b null then d else fill p d.
Definition allowed b lim (d : cells) :=
  b = null \/ (b = dst /\ lim <= size d).

Ltac compare_path :=
  repeat first [progress checks
    | match goal with
      | |- context [?x <? ?y] =>
        first [rewrite (proj2 (N.ltb_lt x y) ltac:(lia))
              |rewrite (proj2 (N.ltb_ge x y) ltac:(lia))]
      | |- context [?x =? ?y] =>
        first [rewrite (proj2 (N.eqb_eq x y) ltac:(lia))
              |rewrite (proj2 (N.eqb_neq x y) ltac:(lia))]
      end].

Lemma read_used g d o t u :
  readCell (world g d (Some u) o t) count 0 = Some u.
Proof. reflexivity. Qed.

Lemma read_text g d u o t done w x xs :
  w = done ++ x :: xs ->
  readCell (world g d u o (fill w t)) temp (size done) = Some x.
Proof.
  intros ->. eapply read_prefix; [discriminate|].
  cbn [world]. unfold fill, init. rewrite map_app, <- app_assoc. reflexivity.
Qed.

(* The old text p is followed by the already copied part of w. The
   counter stays at |p| until the loop has finished. *)
Lemma copy_loop g d o t p lim cs w done rest :
  w = done ++ rest -> size p + size w <= lim -> lim <= mx -> lim <= size d ->
  let atLoop pc q :=
    State (Frame pc (apEnv dst lim (size w) (num (size q))) []) cs
      (world g (fill (p ++ q) d) (Some (size p)) o (fill w t)) in
  link (atLoop 260%nat done) (atLoop 277%nat w).
Proof.
  intros E F M D here. unfold here, apEnv. clear here.
  revert done E. induction rest as [|x xs IH]; intros done E.
  - rewrite app_nil_r in E. subst done.
    apply (walked 4%nat). compare_path. reflexivity.
  - assert (B : size done < size w) by (rewrite E, size_app, size_cons; lia).
    eapply chain; [|apply (IH (done ++ [x])); rewrite <- app_assoc; exact E].
    go 17%nat.
    + compare_path. rewrite read_used. compare_path.
      rewrite (read_text _ _ _ _ _ _ _ _ _ E). compute_path.
      rewrite <- size_app, write_prefix by (rewrite size_app; lia).
      compare_path. reflexivity.
    + rewrite app_assoc, (size_app done), size_one. close_world.
Qed.

Definition appendFrame b lim (w : list N) :=
  Frame 243 (apEnv b lim (size w) unset) [].

Lemma append_full g d o t (p : list N) lim cs w b a l :
  size p <= lim -> lim < size p + size w ->
  let h := world g d (Some (size p)) o t in
  link (State (appendFrame b lim w) (Frame a l [] :: cs) h)
       (State (Frame a l [num 0]) cs h).
Proof.
  intros B F h. unfold h, appendFrame, apEnv. apply (walked 10%nat).
  compute_path. rewrite read_used. compare_path. reflexivity.
Qed.

Lemma append_ok g d o t p lim cs w b a l :
  size p + size w <= lim -> lim <= mx -> allowed b lim d ->
  link (State (appendFrame b lim w) (Frame a l [] :: cs)
          (world g (writing b p d) (Some (size p)) o (fill w t)))
       (State (Frame a l [num 1]) cs
          (world g (writing b (p ++ w) d) (Some (size (p ++ w))) o (fill w t))).
Proof.
  intros F M A. unfold appendFrame, apEnv.
  destruct A as [->|[-> D]].
  - go 22%nat.
    + compute_path. rewrite read_used. compare_path. rewrite read_used.
      compare_path. reflexivity.
    + rewrite size_app. close_world.
  - eapply chain.
    2: { eapply chain.
         - exact (copy_loop g d o t p lim (Frame a l [] :: cs) w [] w eq_refl F M D).
         - unfold apEnv. go 10%nat.
           + compute_path. rewrite read_used. compare_path. reflexivity.
           + rewrite size_app. close_world. }
    rewrite app_nil_r. apply (walked 15%nat).
    compute_path. rewrite read_used. compare_path. reflexivity.
Qed.

(* A functional specification on the remaining glob. p is the text so far.
   Test the next whole fragment before looking for the next token. *)
Record answer := Answer { code : N; text : list N; position : N }.
Definition emit lim i p w (next : list N -> answer) :=
  if size p + size w <=? lim then next (p ++ w) else Answer 2 p i.
Definition ordinary c := if c =? 63 then One else if c =? 42 then Many else Lit.

Fixpoint pass lim i p (s : list N) :=
  match s with
  | [] => emit lim i p (spell Stop 0) (fun z => Answer 0 z i)
  | c :: rest =>
    if c =? 92 then
      match rest with
      | [] => Answer 1 p i
      | x :: xs => emit lim i p (spell Lit x) (fun z => pass lim (i+1+1) z xs)
      end
    else emit lim i p (spell (ordinary c) c) (fun z => pass lim (i+1) z rest)
  end.
Definition convert lim g := pass lim 0 (spell Start 0) g.

Lemma replay s lim i p a :
  pass lim i p s = a -> code a = 0 ->
  size p <= size (text a) /\
  forall l, size (text a) <= l -> pass l i p s = a.
Proof.
  revert s i p a. fix IH 1. intros [|c s] i p a A R.
  - cbn [pass] in A |- *. unfold emit in A |- *.
    destruct (_ <=? lim) eqn:B; subst a; [|discriminate].
    cbn [text]. rewrite size_app. split; [lia|].
    intros l L. rewrite (proj2 (N.leb_le _ _) L). reflexivity.
  - cbn [pass] in A |- *. destruct (c =? 92).
    + destruct s as [|x xs]; [subst; discriminate|].
      unfold emit in A |- *. destruct (_ <=? lim); [|subst; discriminate].
      destruct (IH xs _ _ _ A R) as [K Y]. rewrite size_app in K.
      split; [lia|]. intros l L. rewrite (proj2 (N.leb_le _ _) (N.le_trans _ _ _ K L)). auto.
    + unfold emit in A |- *. destruct (_ <=? lim); [|subst; discriminate].
      destruct (IH s _ _ _ A R) as [K Y]. rewrite size_app in K.
      split; [lia|]. intros l L. rewrite (proj2 (N.leb_le _ _) (N.le_trans _ _ _ K L)). auto.
Qed.

Definition scanEnv y (g : list N) b lim n i c k :=
  [ptr y;num (size g);ptr b;num lim;ptr count;ptr offset;ptr temp;num n;num i;c;k].
Definition back a l cs r h := State (Frame a l [num r]) cs h.
Definition returns g b d a l cs s r :=
  exists t, link s (back a l cs (code r)
    (world g (writing b (text r) d) (Some (size (text r))) (Some (position r)) t)).

Lemma before g b d a l cs s t r :
  link s t -> returns g b d a l cs t r -> returns g b d a l cs s r.
Proof.
  intros A [q B]. exists q. eapply chain; eassumption.
Qed.

Lemma scratch_length k c t :
  length t = 5%nat -> length (fill (spell k c) t) = 5%nat.
Proof.
  intro H. unfold fill, init. rewrite length_app, length_map, length_skipn, H.
  destruct k; cbn [spell]; try reflexivity. destruct (special c); reflexivity.
Qed.

Definition headState y g b lim n i c k a l cs d p o t :=
  State (Frame 320 (scanEnv y g b lim n i c k) []) (Frame a l [] :: cs)
    (world g (writing b p d) (Some (size p)) o t).

Lemma token_step y g b lim n j c k a l cs d p i t next :
  c <= unitMax -> length t = 5%nat ->
  size p <= lim -> lim <= mx -> allowed b lim d ->
  (forall w, size w <= lim ->
    forall n c k o t, length t = 5%nat ->
    returns g b d a l cs (headState y g b lim n j c k a l cs d w o t) (next w)) ->
  returns g b d a l cs
    (State (Frame 368 (scanEnv y g b lim n j (num c) (num (tag k))) [])
      (Frame a l [] :: cs) (world g (writing b p d) (Some (size p)) (Some i) t))
    (emit lim i p (spell k c) next).
Proof.
  intros C T B M D IH.
  eapply before.
  { eapply chain; [apply (walked 4%nat); reflexivity|].
    apply (fragment _ _ _ _ _ k c); assumption. }
  set (w := spell k c). unfold emit. destruct (size p + size w <=? lim) eqn:E.
  - apply N.leb_le in E. eapply before.
    { eapply chain; [apply (walked 7%nat); reflexivity|].
      eapply chain; [apply (append_ok _ _ _ _ p lim _ w b _ _ E M D)|].
      apply (walked 3%nat). reflexivity. }
    apply IH; [rewrite size_app; exact E|apply scratch_length; assumption].
  - apply N.leb_gt in E. exists (fill w t).
    go 7%nat; [reflexivity|].
    eapply chain; [apply (append_full _ _ _ _ p lim _ w b _ _ B E)|].
    apply (walked 4%nat). reflexivity.
Qed.

Lemma end_step y g b lim n c k a l cs d p o t :
  length t = 5%nat -> size p <= lim -> lim <= mx -> allowed b lim d ->
  returns g b d a l cs (headState y g b lim n (size g) c k a l cs d p o t)
    (pass lim (size g) p []).
Proof.
  intros T B M D. unfold headState.
  eapply before with (t := State (Frame 388 (scanEnv y g b lim n (size g) c k) [])
    (Frame a l [] :: cs) (world g (writing b p d) (Some (size p)) (Some (size g)) t)).
  { unfold scanEnv. go 8%nat; [compare_path; reflexivity|close_world]. }
  eapply before.
  { eapply chain; [apply (walked 6%nat); reflexivity|].
    apply (fragment _ _ _ _ _ Stop 0); [apply N.le_0_l|exact T]. }
  cbn [pass]. unfold emit. set (w := spell Stop 0).
  exists (fill w t). go 7%nat; [reflexivity|].
  destruct (size p + size w <=? lim) eqn:E.
  - apply N.leb_le in E.
    eapply chain; [apply (append_ok _ _ _ _ p lim _ w b _ _ E M D)|].
    apply (walked 4%nat). reflexivity.
  - apply N.leb_gt in E.
    eapply chain; [apply (append_full _ _ _ _ p lim _ w b _ _ B E)|].
    apply (walked 4%nat). reflexivity.
Qed.

Lemma source g d u o t q c s :
  g = q ++ c :: s ->
  readCell (world g d u o t) src (size q) = Some c.
Proof.
  intros ->. eapply read_prefix; [discriminate|].
  cbn [world]. unfold init. rewrite map_app. reflexivity.
Qed.

Definition inside pc g b lim n j c k a l cs d p i t :=
  State (Frame pc (scanEnv src g b lim n j (num c) (num (tag k))) [])
    (Frame a l [] :: cs) (world g (writing b p d) (Some (size p)) (Some i) t).

Lemma read_one g b lim n c k a l cs d p o t q x s :
  g = q ++ x :: s -> size g <= mx ->
  link (headState src g b lim n (size q) c k a l cs d p o t)
    (inside 335%nat g b lim n (size q + 1) x Lit a l cs d p (size q) t).
Proof.
  intros G M.
  assert (B : size q < size g) by (rewrite G, size_app, size_cons; lia).
  unfold headState, inside, scanEnv.
  eapply chain with (t := State
    (Frame 328 (scanEnv src g b lim n (size q) c k) []) (Frame a l [] :: cs)
    (world g (writing b p d) (Some (size p)) (Some (size q)) t)).
  - go 8%nat; [compare_path; reflexivity|close_world].
  - unfold scanEnv. apply (walked 7%nat). compare_path.
    rewrite (source _ _ _ _ _ _ _ _ G). reflexivity.
Qed.

Lemma unquoted g b lim n j c a l cs d p i t :
  c <= unitMax -> (c =? 92) = false ->
  link (inside 335%nat g b lim n j c Lit a l cs d p i t)
       (inside 368%nat g b lim n j c (ordinary c) a l cs d p i t).
Proof.
  intros C E. unfold inside, scanEnv, ordinary.
  go 4%nat; [checks; reflexivity|]. rewrite E.
  go 5%nat; [checks; reflexivity|]. destruct (c =? 63).
  - apply (walked 5%nat). reflexivity.
  - go 5%nat; [checks; reflexivity|]. destruct (c =? 42).
    + apply (walked 4%nat). reflexivity.
    + apply (walked 1%nat). reflexivity.
Qed.

Lemma quoted g b lim n x a l cs d p t q s :
  g = q ++ 92 :: x :: s -> size g <= mx ->
  link (inside 335%nat g b lim n (size q+1) 92 Lit a l cs d p (size q) t)
       (inside 368%nat g b lim n (size q+1+1) x Lit a l cs d p (size q) t).
Proof.
  intros G M. assert (B : size q + 1 < size g)
    by (rewrite G, size_app, !size_cons; lia).
  unfold inside, scanEnv. apply (walked 14%nat).
  compare_path.
  assert (G' : g = (q ++ [92]) ++ x :: s) by (rewrite <- app_assoc; exact G).
  pose proof (source g (writing b p d) (Some (size p)) (Some (size q)) t
    _ _ _ G') as R. rewrite size_app, size_one in R. rewrite R. reflexivity.
Qed.

(* q is the consumed part of g, s is the structurally decreasing suffix.
   A successful append re-establishes this invariant at the next token. *)
Lemma scan_loop y g b lim a l cs d :
  (y = src \/ (y = null /\ g = [])) ->
  size g <= mx -> lim <= mx -> allowed b lim d ->
  forall s q, g = q ++ s -> Forall (fun x => x <= unitMax) s ->
  forall p, size p <= lim ->
  forall n c k o t, length t = 5%nat ->
  returns g b d a l cs (headState y g b lim n (size q) c k a l cs d p o t)
    (pass lim (size q) p s).
Proof.
  intros Y M L D. revert y g Y M. fix IH 5.
  intros y g Y M [|x s] q G V p B n c k o t T.
  - rewrite app_nil_r in G. rewrite <- G. apply end_step; assumption.
  - assert (Y' : y = src).
    { destruct Y as [Y|[_ E]]; auto. rewrite E in G.
      symmetry in G. apply app_eq_nil in G. destruct G. discriminate. }
    inversion V as [|? ? X S']; subst.
    eapply before; [apply (read_one _ _ _ _ _ _ _ _ _ _ _ _ _ q x s eq_refl M)|].
    cbn [pass]. destruct (x =? 92) eqn:E.
    + apply N.eqb_eq in E. subst x. destruct s as [|z zs].
      * exists t. unfold inside, scanEnv. apply (walked 11%nat).
        rewrite size_app, size_one. compare_path. reflexivity.
      * eapply before; [apply (quoted _ _ _ _ z _ _ _ _ _ _ q zs eq_refl M)|].
        inversion S' as [|? ? Z Zs].
        eapply token_step; try eassumption.
        intros w W. specialize (IH _ _ Y M zs (q ++ [92; z]) ltac:(rewrite <- app_assoc; reflexivity)
          Zs w W). rewrite size_app, size_cons, size_one, N.add_assoc in IH. exact IH.
    + eapply before; [apply unquoted; assumption|].
      eapply token_step; try eassumption.
      intros w W. specialize (IH _ _ Y M s (q ++ [x]) ltac:(rewrite <- app_assoc; reflexivity) S' w W).
      rewrite size_app, size_one in IH. exact IH.
Qed.

Definition args y (g : list N) b cap :=
  [ptr y;num (size g);ptr b;num cap;ptr count;ptr offset].
Definition scanFrame y g b lim :=
  Frame 288 (args y g b lim ++ repeat unset 5) [].

Lemma scan y g b lim a l cs d u o t :
  (y = src \/ (y = null /\ g = [])) ->
  size g <= mx -> Forall (fun x => x <= unitMax) g ->
  2 <= lim -> lim <= mx -> allowed b lim d ->
  returns g b d a l cs (State (scanFrame y g b lim) (Frame a l [] :: cs)
    (world g d u o t)) (convert lim g).
Proof.
  intros Y M V B L D.
  set (h := world g d u o (repeat None 5)).
  set (env := args y g b lim ++ [ptr temp; unset; unset; unset; unset]).
  eapply before with (t := State (Frame 0 [num 0; num 0; ptr temp] [])
      (Frame 296 env [] :: Frame a l [] :: cs) h).
  { go 8%nat; [reflexivity|close_world]. }
  unfold h. eapply before; [apply (fragment _ _ _ _ _ Start 0);
    [apply N.le_0_l|reflexivity]|].
  set (w := spell Start 0). set (scratch' := fill w (repeat None 5)).
  set (env' := args y g b lim ++ [ptr temp; num (size w); unset; unset; unset]).
  eapply before with (t := State (appendFrame b lim w)
    (Frame 313 env' [] :: Frame a l [] :: cs)
    (world g (writing b [] d) (Some 0) (Some 0) scratch')).
  { go 17%nat; [reflexivity|]. apply normalize. intros []; try reflexivity.
    destruct b; reflexivity. }
  eapply before; [apply (append_ok _ _ _ _ [] lim _ w b _ _ B L D)|].
  eapply before; [apply (walked 5%nat); reflexivity|].
  apply (scan_loop y g b lim a l cs d Y M L D g [] eq_refl V w B).
  reflexivity.
Qed.

Lemma position_ok s lim i p :
  let r := pass lim i p s in
  code r = 0 -> position r = i + size s.
Proof.
  revert s i p. fix IH 1. intros [|c s] i p r. unfold r; cbn [pass].
  - unfold emit. destruct (_ <=? lim); [|discriminate].
    cbn [position]. change (size (@nil N)) with 0. lia.
  - unfold r. cbn [pass]. destruct (c =? 92).
    + destruct s as [|x xs]; [discriminate|].
      unfold emit. destruct (_ <=? lim); [|discriminate].
      intro E. rewrite (IH xs _ _ E), !size_cons. lia.
    + unfold emit. destruct (_ <=? lim); [|discriminate].
      intro E. rewrite (IH s _ _ E), size_cons. lia.
Qed.

(* The public relation mentions all caller-visible memory. The private
   scratch array is neither an input to the specification nor observable. *)
Record response := Response { status : N; result : N; errorOffset : N; output : cells }.
Definition spec g b cap d :=
  let r := convert limit g in
  let n := size (text r) in
  if code r =? 0 then
    if block_eq_dec b null then Response 0 n (size g) d
    else if cap <=? n then Response 3 n (size g) d
    else Response 0 n (size g) (fill (text r ++ [0]) d)
  else Response (code r) 0 (position r) d.

Definition meets s g r :=
  exists h, finishes s (status r) h /\
    h src = init g /\ h dst = output r /\
    h count = [Some (result r)] /\ h offset = [Some (errorOffset r)].

Lemma transfer s t g r : link s t -> meets t g r -> meets s g r.
Proof.
  intros A [h [F P]]. destruct (A _ _ F) as [m [G E]].
  exists m. split; [exact G|]. repeat rewrite E. exact P.
Qed.

Ltac finish n :=
  eapply transfer; [apply (walked n); reflexivity|];
  eexists; split; [exists 1%nat; reflexivity|repeat split].

Lemma bounds : 2 <= limit /\ limit <= mx.
Proof. vm_compute; split; discriminate. Qed.

Definition start y g b cap d u o t :=
  State (Frame entry (args y g b cap ++ [unset; unset]) []) [] (world g d u o t).

Theorem converter_correct y g b cap d u o t :
  (y = src \/ (y = null /\ g = [])) ->
  size g <= mx -> Forall (fun x => x <= unitMax) g ->
  cap <= mx -> (b = null \/ (b = dst /\ cap <= size d)) ->
  meets (start y g b cap d u o t) g (spec g b cap d).
Proof.
  intros Y M V C D. destruct bounds as [B L].
  set (env := args y g b cap ++ [num limit; unset]).
  eapply transfer with (t := State (scanFrame y g null limit)
    [Frame 422 env []] (world g d u o t)).
  { apply (walked 14%nat). reflexivity. }
  destruct (scan y g null limit 422%nat env [] d u o t Y M V B L
    (or_introl eq_refl)) as [tmp A].
  eapply transfer; [exact A|]. unfold spec.
  destruct (convert limit g) as [[|rc] w off] eqn:E.
  2: { finish 11%nat. }
  assert (P : off = size g).
  { pose proof (position_ok g limit 0 (spell Start 0)) as H.
    unfold convert in E. rewrite E in H. apply H. reflexivity. }
  subst off. cbn [code text position N.eqb]. unfold back, env, args.
  destruct D as [->|[-> D]].
  - finish 10%nat.
  - cbn [block_eq_dec block_beq].
    eapply transfer; [apply (walked 9%nat); reflexivity|].
    unfold writing. cbn [block_eq_dec block_beq].
    eapply transfer.
    { apply (walked 5%nat). compute_path. rewrite read_used. compute_path. reflexivity. }
    destruct (cap <=? size w) eqn:K; [finish 2%nat|].
    apply N.leb_gt in K.
    destruct (replay g limit 0 (spell Start 0) _ E eq_refl) as [W R].
    change (2 <= size w) in W.
    specialize (R (cap-1) ltac:(cbn [text]; lia)).
    set (env' := args y g dst cap ++ [num limit; num 0]).
    eapply transfer with (t := State (scanFrame y g dst (cap-1))
      [Frame 458 env' []] (world g d (Some (size w)) (Some (size g)) tmp)).
    { apply (walked 11%nat). compare_path. reflexivity. }
    destruct (scan y g dst (cap-1) 458%nat env' [] d (Some (size w)) (Some (size g)) tmp
      Y M V ltac:(lia) ltac:(lia) ltac:(right; split; [reflexivity|lia])) as [tmp' A'].
    unfold convert in A'. rewrite R in A'. eapply transfer; [exact A'|].
    unfold back, env', args, writing. cbn [code text position block_eq_dec block_beq].
    eapply transfer.
    { apply (walked 12%nat). checks. rewrite read_used. checks.
      rewrite write_prefix by lia. reflexivity. }
    finish 1%nat.
Qed.

Lemma more_fuel n s r extra :
  run program mx n s = Some r ->
  run program mx (n + extra) s = Some r.
Proof.
  revert s. induction n; intros [[a l v] cs h] H; [discriminate|].
  cbn [Nat.add run] in *. destruct (nth_error program a) as [o|]; [|discriminate].
  assert (K : (let! t := step mx o (State (Frame (S a) l v) cs h) in
    run program mx n t) = Some r ->
    (let! t := step mx o (State (Frame (S a) l v) cs h) in
    run program mx (n+extra) t) = Some r).
  { destruct (step mx o _); [apply IHn|discriminate]. }
  destruct o; try (apply K; exact H).
  destruct cs, v as [|[x|b|] [|y ys]]; try (apply K; exact H). exact H.
Qed.

Theorem imported_converter y g b cap d u o t :
  (y = src \/ (y = null /\ g = [])) ->
  size g <= mx -> Forall (fun x => x <= unitMax) g ->
  cap <= mx -> (b = null \/ (b = dst /\ cap <= size d)) ->
  let r := spec g b cap d in
  exists steps h,
    (forall fuel, (steps <= fuel)%nat ->
      run program mx fuel (start y g b cap d u o t) = Some (status r, h)) /\
    h src = init g /\ h dst = output r /\
    h count = [Some (result r)] /\ h offset = [Some (errorOffset r)].
Proof.
  intros Y M V C D r.
  destruct (converter_correct y g b cap d u o t Y M V C D) as [h [[n F] U]].
  exists n, h. split; [|exact U]. intros fuel B.
  replace fuel with (n + (fuel - n))%nat by lia. apply more_fuel. exact F.
Qed.

Print Assumptions imported_converter.
