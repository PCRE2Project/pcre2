From Stdlib Require Import List Arith Lia.
Import ListNotations.

Inductive token := Start | Stop | One | Many | Lit (c : nat).

Definition fragment (t : token) : list nat :=
  match t with
  | Start => @START@
  | Stop => @STOP@
  | One => @ONE@
  | Many => @MANY@
  | Lit c => if in_dec Nat.eq_dec c @SPECIAL@ then @QUOTED@ else @PLAIN@
  end.

Inductive rx := BeginR | EndR | Except (c : nat) | RepeatExcept (c : nat) | Exact (c : nat).

Definition compile_token (t : token) : rx :=
  match t with
  | Start => BeginR
  | Stop => EndR
  | One => Except 47
  | Many => RepeatExcept 47
  | Lit c => Exact c
  end.

Definition spell (r : rx) : list nat :=
  match r with
  | BeginR => [92; 65]
  | EndR => [92; 122]
  | Except c => [91; 94; c; 93]
  | RepeatExcept c => [91; 94; c; 93; 42]
  | Exact c =>
      if in_dec Nat.eq_dec c [92;63;42;43;124;46;94;36;123;125;91;93;40;41]
      then [92; c] else [c]
  end.

Lemma fragment_ok t : fragment t = spell (compile_token t).
Proof.
  destruct t; [reflexivity | reflexivity | reflexivity | reflexivity |].
  unfold fragment, compile_token, spell.
  repeat match goal with
    | |- context [in_dec Nat.eq_dec c ?xs] => destruct (in_dec Nat.eq_dec c xs)
    end; try reflexivity; cbn [In] in *; tauto.
Qed.

Fixpoint pass (lim used : nat) (ts : list token) : option (list nat) :=
  match ts with
  | [] => Some []
  | t :: rest =>
      let w := fragment t in
      if length w <=? lim - used then
        option_map (app w) (pass lim (used + length w) rest)
      else None
  end.

Lemma store_safe (used lim n i : nat) :
  used <= lim -> n <= lim - used -> i < n ->
  used + i < lim /\ used + n <= lim.
Proof. lia. Qed.

Definition render ts := flat_map spell (map compile_token ts).

Theorem pass_ok ts lim used : used <= lim ->
  pass lim used ts =
    if used + length (render ts) <=? lim then Some (render ts) else None.
Proof.
  revert used. induction ts as [|t ts IH]; intros used H.
  - change (Some ([] : list nat) = if used + 0 <=? lim then Some [] else None).
    rewrite Nat.add_0_r, (proj2 (Nat.leb_le _ _) H). reflexivity.
  - assert (step : render (t :: ts) = fragment t ++ render ts).
    { rewrite fragment_ok. reflexivity. }
    rewrite step, length_app. cbn [pass].
    destruct (length (fragment t) <=? lim - used) eqn:E.
    + apply Nat.leb_le in E. rewrite IH by lia.
      rewrite Nat.add_assoc. destruct (used + length (fragment t) + length (render ts) <=? lim);
        reflexivity.
    + apply Nat.leb_gt in E.
      destruct (used + (length (fragment t) + length (render ts)) <=? lim) eqn:F;
        [apply Nat.leb_le in F; lia | reflexivity].
Qed.

Definition glob_chunk (t : token) (s : list nat) : Prop :=
  match t with
  | Start | Stop => s = []
  | One => exists x, s = [x] /\ x <> 47
  | Many => ~ In 47 s
  | Lit c => s = [c]
  end.

Definition regex_chunk (r : rx) (s : list nat) : Prop :=
  match r with
  | BeginR | EndR => s = []
  | Except c => exists x, s = [x] /\ x <> c
  | RepeatExcept c => forall x, In x s -> x <> c
  | Exact c => s = [c]
  end.

Fixpoint accepts {A} (chunk : A -> list nat -> Prop) (ts : list A) (s : list nat) : Prop :=
  match ts with
  | [] => s = []
  | a :: rest => exists u v, s = u ++ v /\ chunk a u /\ accepts chunk rest v
  end.

Lemma meaning ts s :
  accepts glob_chunk ts s <-> accepts regex_chunk (map compile_token ts) s.
Proof.
  assert (atom : forall a u, glob_chunk a u <-> regex_chunk (compile_token a) u).
  { intros a u. destruct a; try reflexivity.
    cbn [glob_chunk regex_chunk compile_token]. split.
    - intros H x Hin Heq. subst. contradiction.
    - intros H Hin. exact (H 47 Hin eq_refl). }
  revert s. induction ts as [|t ts IH]; intro s; [reflexivity|].
  cbn [accepts map]. split; intros (u & v & S & H & R); exists u, v;
    repeat split; try assumption; [apply atom | apply IH | apply atom | apply IH]; assumption.
Qed.

Theorem conversion ts s lim : length (render ts) <= lim ->
  pass lim 0 ts = Some (render ts) /\
  (accepts glob_chunk ts s <-> accepts regex_chunk (map compile_token ts) s).
Proof.
  intro H. split; [|apply meaning].
  rewrite pass_ok by lia. rewrite Nat.add_0_l, (proj2 (Nat.leb_le _ _) H). reflexivity.
Qed.

Inductive reads : list nat -> list token -> Prop :=
| empty : reads [] []
| quote c g ts : reads g ts -> reads (92 :: c :: g) (Lit c :: ts)
| single g ts : reads g ts -> reads (63 :: g) (One :: ts)
| star g ts : reads g ts -> reads (42 :: g) (Many :: ts)
| plain c g ts : c <> 92 -> c <> 63 -> c <> 42 -> reads g ts -> reads (c :: g) (Lit c :: ts).

Fixpoint scan (g : list nat) : option (list token) :=
  match g with
  | [] => Some []
  | c :: rest =>
      if c =? @ESC@ then
        match rest with
        | [] => None
        | x :: xs => option_map (cons (Lit x)) (scan xs)
        end
      else
        let t := if c =? @ONE_TEST@ then One else if c =? @MANY_TEST@ then Many else Lit c in
        option_map (cons t) (scan rest)
  end.

Lemma scan_ok g ts : reads g ts -> scan g = Some ts.
Proof.
  intro H. induction H; [reflexivity| | | |].
  all: cbn [scan]; repeat match goal with
    | H : ?c <> ?k |- _ => apply Nat.eqb_neq in H; rewrite H
    end; rewrite IHreads; reflexivity.
Qed.

Lemma trailing g ts : reads g ts -> scan (g ++ [92]) = None.
Proof.
  intro H. induction H; [reflexivity| | | |].
  all: cbn [app scan]; repeat match goal with
    | H : ?c <> ?k |- _ => apply Nat.eqb_neq in H; rewrite H
    end; rewrite IHreads; reflexivity.
Qed.

Inductive result := Error | Query (n : nat) | Short (n : nat) | Written (w : list nat).

Definition convert g lim (cap : option nat) :=
  match scan g with
  | None => Error
  | Some ts =>
    let tokens := Start :: ts ++ [Stop] in
    match pass lim 0 tokens with
    | None => Error
    | Some w =>
      match cap with
      | None => Query (length w)
      | Some n =>
        if n <=? length w then Short (length w) else
        match pass (n - 1) 0 tokens with
        | None => Error
        | Some v => Written (v ++ [0])
        end
      end
    end
  end.

Definition expected (w : list nat) (cap : option nat) :=
  match cap with
  | None => Query (length w)
  | Some n => if length w <? n then Written (w ++ [0]) else Short (length w)
  end.

Theorem overflow g ts lim cap :
  reads g ts -> lim < length (render (Start :: ts ++ [Stop])) ->
  convert g lim cap = Error.
Proof.
  intros H large. unfold convert. rewrite (scan_ok _ _ H), pass_ok by lia.
  rewrite Nat.add_0_l, (proj2 (Nat.leb_gt _ _) large). reflexivity.
Qed.

Theorem end_to_end g ts s lim cap :
  reads g ts -> length (render (Start :: ts ++ [Stop])) <= lim ->
  convert g lim cap = expected (render (Start :: ts ++ [Stop])) cap /\
  (accepts glob_chunk ts s <-> accepts regex_chunk (map compile_token ts) s).
Proof.
  intros H fit. split; [|apply meaning].
  unfold convert. rewrite (scan_ok _ _ H).
  set (tokens := Start :: ts ++ [Stop]) in *.
  rewrite (proj1 (conversion tokens s lim fit)).
  destruct cap as [n|]; [|reflexivity]. unfold expected.
  rewrite pass_ok by lia. rewrite Nat.add_0_l.
  destruct (n <=? length (render tokens)) eqn:E.
  - apply Nat.leb_le in E. rewrite (proj2 (Nat.ltb_ge _ _) E). reflexivity.
  - apply Nat.leb_gt in E. rewrite (proj2 (Nat.ltb_lt _ _) E).
    destruct (length (render tokens) <=? n - 1) eqn:F;
      [reflexivity | apply Nat.leb_gt in F; lia].
Qed.

Definition cells := list (option nat).

Fixpoint copy (w : list nat) (m : cells) : option cells :=
  match w, m with
  | [], _ => Some m
  | _ :: _, [] => None
  | x :: xs, _ :: tail => option_map (cons (Some x)) (copy xs tail)
  end.

Lemma copy_ok w m : length w <= length m ->
  copy w m = Some (map (@Some nat) w ++ skipn (length w) m).
Proof.
  revert m. induction w as [|x xs IH]; intros m H; [reflexivity|].
  destruct m as [|y ys]; cbn in H; [lia|].
  cbn. rewrite IH by lia. reflexivity.
Qed.

Definition apply_result r m :=
  match r with
  | Written w => copy w m
  | _ => Some m
  end.

Theorem buffer_correct g ts lim (m : cells) :
  reads g ts -> length (render (Start :: ts ++ [Stop])) <= lim ->
  let w := render (Start :: ts ++ [Stop]) in
  apply_result (convert g lim (Some (length m))) m =
    if length w <? length m
    then Some (map (@Some nat) (w ++ [0]) ++ skipn (length w + 1) m)
    else Some m.
Proof.
  intros H fit w.
  rewrite (proj1 (end_to_end g ts [] lim (Some (length m)) H fit)).
  fold w. unfold expected. destruct (length w <? length m) eqn:E; [|reflexivity].
  apply Nat.ltb_lt in E. cbn [apply_result].
  rewrite copy_ok by (rewrite length_app; rewrite Nat.add_1_r; exact E).
  rewrite length_app. reflexivity.
Qed.

Print Assumptions end_to_end.
Print Assumptions buffer_correct.
