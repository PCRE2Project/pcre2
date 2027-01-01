(* A pomset-like access language. Parallel operands are not a choice
   between two serial orders: their individual events may interleave. *)
From Stdlib Require Import List ZArith Bool.
From compcert Require Import AST.
Import ListNotations.

Inductive region :=
  | Slot (frame name : positive)
  | Global (name : positive)
  | Target (parameter : positive)
  | Null.

Definition same (a b : region) : {a = b} + {a <> b}.
Proof. decide equality; apply Pos.eq_dec. Defined.

Inductive mode := Read | Write | Increment.
Record access := Access { place : region; chunk : memory_chunk; how : mode }.
Definition apart (a b : access) :=
  place a <> place b \/ how a = Read /\ how b = Read.

(* Plus and Minus retain just enough data flow for the scalar examples.
   Other denotes an operation erased by the access abstraction. *)
Inductive combine := Plus | Minus | Other.
Inductive tree :=
  | Invalid
  | Pure (n : Z)
  | Touch (a : access)
  | Then (x y : tree)
  | Either (x y : tree)
  | Both (op : combine) (x y : tree)
  | Many (x : tree)
  | Invoke (x : tree).

Fixpoint footprint (full : bool) (t : tree) (a : access) : Prop :=
  match t with
  | Touch b => b = a
  | Then x y | Either x y | Both _ x y => footprint full x a \/ footprint full y a
  | Many x => footprint full x a
  | Invoke x => if full then footprint full x a else False
  | _ => False
  end.
Definition uses := footprint true.

Fixpoint no_conflict (full : bool) (t : tree) : Prop :=
  match t with
  | Invalid => False
  | Pure _ | Touch _ => True
  | Then x y | Either x y => no_conflict full x /\ no_conflict full y
  | Both _ x y => no_conflict full x /\ no_conflict full y /\
      forall a b, footprint full x a -> footprint full y b -> apart a b
  | Many x | Invoke x => no_conflict full x
  end.
Definition safe := no_conflict true.

(* An event records the observed old value for a read or increment,
   or the proposed new value for a store. *)
Definition event := (access * Z)%type.
Definition trace := list event.
Inductive weave : trace -> trace -> trace -> Prop :=
  | wnil r : weave [] r r
  | wleft a l r z : weave l r z -> weave (a::l) r (a::z)
  | wright a l r z : weave l r z -> weave l (a::r) (a::z).

(* Two traces for the same control choices, iterations and event payloads:
   left-first reference order, and an arbitrary candidate schedule. We
   even allow interleaving across calls; safe must survive that relaxation. *)
Inductive schedules : tree -> trace -> trace -> Prop :=
  | s_pure n : schedules (Pure n) [] []
  | s_touch a v : schedules (Touch a) [(a,v)] [(a,v)]
  | s_then x y l l' r r' :
      schedules x l l' -> schedules y r r' ->
      schedules (Then x y) (l ++ r) (l' ++ r')
  | s_yes x y l l' : schedules x l l' -> schedules (Either x y) l l'
  | s_no x y r r' : schedules y r r' -> schedules (Either x y) r r'
  | s_both op x y l l' r r' z :
      schedules x l l' -> schedules y r r' -> weave l' r' z ->
      schedules (Both op x y) (l ++ r) z
  | s_zero x : schedules (Many x) [] []
  | s_more x l l' r r' :
      schedules x l l' -> schedules (Many x) r r' ->
      schedules (Many x) (l ++ r) (l' ++ r')
  | s_call x l l' : schedules x l l' -> schedules (Invoke x) l l'.

Lemma woven l r z : weave l r z -> forall a, In a z -> In a l \/ In a r.
Proof. induction 1; simpl; firstorder congruence. Qed.

Lemma covered t l z : schedules t l z -> forall e, In e z -> uses t (fst e).
Proof.
  induction 1; intros e Hmem; simpl in *;
    try rewrite in_app_iff in Hmem;
    try match goal with W : weave _ _ _ |- _ => apply (woven _ _ _ W) in Hmem end;
    try (destruct Hmem as [<-|[]]; reflexivity); firstorder.
Qed.

(* Replay at one region. A failed prediction is observable, not a
   successful execution. The complete store is the product over regions. *)
Definition step (k : region) (e : event) (s : option Z) : option Z :=
  if same (place (fst e)) k then
    match s with
    | None => None
    | Some old =>
        match how (fst e) with
        | Write => Some (snd e)
        | Read => if Z.eqb old (snd e) then s else None
        | Increment => if Z.eqb old (snd e) then Some (Z.succ old) else None
        end
    end
  else s.

Lemma commute k e f s : apart (fst e) (fst f) ->
    step k e (step k f s) = step k f (step k e s).
Proof.
  unfold step, apart.
  destruct (same (place (fst e)) k), (same (place (fst f)) k);
    try reflexivity.
  intros [N|[E F]]; [congruence|]. rewrite E, F.
  destruct s; [|reflexivity].
  destruct (Z.eqb z (snd e)) eqn:A, (Z.eqb z (snd f)) eqn:B;
    cbn; rewrite ?A, ?B; reflexivity.
Qed.

(* The shuffle argument doesn't depend on our example store. A different
   interpretation must supply its own commutation proof. *)
Section General.
Context {state : Type} (perform : event -> state -> state).
Context (exchange : forall e f s, apart (fst e) (fst f) ->
    perform e (perform f s) = perform f (perform e s)).

Fixpoint run (t : trace) (s : state) :=
  match t with
  | [] => s
  | e::rest => run rest (perform e s)
  end.

Lemma run_app l r s : run (l ++ r) s = run r (run l s).
Proof. revert s; induction l; simpl; auto. Qed.

Lemma move l f : (forall e, In e l -> apart (fst e) (fst f)) ->
    forall s, run l (perform f s) = perform f (run l s).
Proof.
  induction l; simpl; intros A s; [reflexivity|].
  rewrite exchange by auto. apply IHl; auto.
Qed.

Lemma serialize l r z : weave l r z ->
    (forall e f, In e l -> In f r -> apart (fst e) (fst f)) ->
    forall s, run z s = run r (run l s).
Proof.
  induction 1; simpl; intros A s; [reflexivity|apply IHweave; auto|].
  rewrite IHweave by auto. rewrite move by auto. reflexivity.
Qed.

Theorem by_commutation t : safe t -> forall l z, schedules t l z ->
    forall s, run z s = run l s.
Proof.
  unfold safe. intros S l z H; revert S.
  induction H; simpl; intros S s; try reflexivity;
    try rewrite !run_app; try solve [intuition].
  - destruct S. rewrite IHschedules2, IHschedules1; auto.
  - destruct S as [X [Y A]].
    rewrite (serialize _ _ _ H1).
    + rewrite IHschedules2, IHschedules1; auto.
    + intros e f L R. apply A; eapply covered; eauto.
  - rewrite IHschedules2, IHschedules1; auto.
Qed.
End General.

Definition replay k := run (step k).
Lemma replay_app k l r s : replay k (l ++ r) s = replay k r (replay k l s).
Proof. apply run_app. Qed.

Lemma failed k z : replay k z None = None.
Proof.
  induction z; simpl; auto. unfold step at 1. destruct (same _ _); auto.
Qed.

Definition accepts t := forall l z, schedules t l z ->
    forall k s, replay k z s = replay k l s.

Theorem all_orders t : safe t -> accepts t.
Proof.
  intros S l z H k. exact (by_commutation _ (commute k) t S l z H).
Qed.
