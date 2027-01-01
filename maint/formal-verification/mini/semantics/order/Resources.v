(* 2B: infer a resource assertion for each region. No effect summaries. *)
From Stdlib Require Import List Bool ZArith.
Require Import Orders.
Import ListNotations.

Inductive permission := Empty | Shared | Exclusive | Clash.

(* Sequential reuse versus simultaneous splitting. Shared is duplicable
   read-only authority, not a positive fraction of a write token. *)
Definition join (split : bool) (l r : permission) :=
  match l, r with
  | Clash, _ | _, Clash => Clash
  | Empty, p | p, Empty => p
  | Shared, Shared => Shared
  | _, _ => if split then Clash else Exclusive
  end.

Definition request a :=
  match how a with Read => Shared | _ => Exclusive end.

Fixpoint need (k : region) (t : tree) : permission :=
  match t with
  | Invalid => if same k Null then Clash else Empty
  | Pure _ => Empty
  | Touch a => if same k (place a) then request a else Empty
  | Then x y | Either x y => join false (need k x) (need k y)
  | Both _ x y => join true (need k x) (need k y)
  | Many x | Invoke x => need k x
  end.

Definition owns p q := q <> Clash /\ join false p q = q.
Definition assertion := permission -> Prop.
Definition star (P Q : assertion) : assertion := fun heap =>
  exists l r, P l /\ Q r /\ owns (join true l r) heap.

(* A declarative spec. At each unordered composition we must actually
   exhibit two compatible subheaps; a sequence can use the same one. *)
Fixpoint models (k : region) (t : tree) : assertion :=
  match t with
  | Then x y | Either x y => fun p => models k x p /\ models k y p
  | Both _ x y => star (models k x) (models k y)
  | Many x | Invoke x => models k x
  | _ => owns (need k t)
  end.

Lemma reuse p q h :
    owns p h /\ owns q h <-> owns (join false p q) h.
Proof. destruct p, q, h; unfold owns; simpl; intuition discriminate. Qed.

Lemma splitting p q h :
    star (owns p) (owns q) h <-> owns (join true p q) h.
Proof.
  split.
  - intros [l [r [P [Q H]]]].
    assert (M : owns (join true p q) (join true l r) \/ join true l r = Clash).
    { destruct p, q, l, r; unfold owns in *; simpl in *; intuition discriminate. }
    destruct M as [M|M].
    + generalize (join true p q) (join true l r) M H.
      intros a b. destruct a,b,h; unfold owns; simpl; intuition discriminate.
    + rewrite M in H. destruct h; unfold owns in *; simpl in *; intuition discriminate.
  - intro H. exists p,q. destruct p,q; unfold owns in *; simpl in *;
      try (destruct h; simpl in *); intuition discriminate.
Qed.

Theorem principal k t : forall h, models k t h <-> owns (need k t) h.
Proof.
  induction t; intro h; simpl; try reflexivity; try apply IHt;
    try (rewrite IHt1, IHt2; apply reuse).
  rewrite <- splitting. unfold star. setoid_rewrite IHt1. setoid_rewrite IHt2.
  reflexivity.
Qed.

Fixpoint keys (t : tree) :=
  match t with
  | Invalid => [Null]
  | Pure _ => []
  | Touch a => [place a]
  | Then x y | Either x y | Both _ x y => keys x ++ keys y
  | Many x | Invoke x => keys x
  end.

Definition available p := match p with Clash => false | _ => true end.
Definition inferred t :=
  forallb (fun k => available (need k t)) (nodup same (keys t)).

Lemma outside k t : ~In k (keys t) -> need k t = Empty.
Proof.
  induction t; simpl; intro H; try auto;
    try (destruct (same _ _); [exfalso; auto|reflexivity]);
    rewrite in_app_iff in H; rewrite IHt1, IHt2 by tauto; reflexivity.
Qed.

Definition supplied t := forall k, need k t <> Clash.

Lemma supply t : inferred t = true -> supplied t.
Proof.
  unfold inferred. rewrite forallb_forall. intros H k.
  destruct (in_dec same k (keys t)) as [I|N].
  - specialize (H k (proj2 (nodup_In same _ _) I)).
    destruct (need k t); discriminate.
  - rewrite outside by auto. discriminate.
Qed.

Theorem feasible t :
    inferred t = true <-> exists h, forall k, models k t (h k).
Proof.
  split.
  - intro H. exists (fun k => need k t). intro k. apply principal.
    split; [exact (supply t H k)|]. destruct (need k t); reflexivity.
  - intros [h H]. unfold inferred. apply forallb_forall.
    intros k _. specialize (H k). apply principal in H.
    unfold owns in H. destruct (need k t); try reflexivity.
    destruct (h k); simpl in *; intuition discriminate.
Qed.

Lemma parts split l r : join split l r <> Clash -> l <> Clash /\ r <> Clash.
Proof. destruct l,r; simpl; intuition discriminate. Qed.

Lemma authority t a : uses t a -> forall k, k = place a ->
    owns (request a) (need k t) \/ need k t = Clash.
Proof.
  unfold uses. induction t; simpl; intros U k E; try contradiction; try auto.
  - subst. destruct (same _ _); [|congruence].
    destruct (request a); unfold owns; simpl; intuition discriminate.
  - destruct U; [specialize (IHt1 H k E)|specialize (IHt2 H k E)];
      destruct (need k t1), (need k t2), (request a);
      unfold owns in *; simpl in *; intuition discriminate.
  - destruct U; [specialize (IHt1 H k E)|specialize (IHt2 H k E)];
      destruct (need k t1), (need k t2), (request a);
      unfold owns in *; simpl in *; intuition discriminate.
  - destruct U; [specialize (IHt1 H k E)|specialize (IHt2 H k E)];
      destruct (need k t1), (need k t2), (request a);
      unfold owns in *; simpl in *; intuition discriminate.
Qed.

Lemma resource_safe t : supplied t -> safe t.
Proof.
  unfold safe. induction t; unfold supplied in *; simpl in *; intro S; try solve [auto].
  - specialize (S Null). contradiction.
  - split; [apply IHt1|apply IHt2]; intro k; apply (parts _ _ _ (S k)).
  - split; [apply IHt1|apply IHt2]; intro k; apply (parts _ _ _ (S k)).
  - repeat split; try (apply IHt1 || apply IHt2; intro k; apply (parts _ _ _ (S k))).
    intros a b A B. unfold apart. destruct (same (place a) (place b)); [right|auto].
    pose proof (authority _ _ A _ eq_refl) as P.
    pose proof (authority _ _ B _ e) as Q. specialize (S (place a)).
    unfold request, owns in *.
    destruct (need (place a) t1), (need (place a) t2); simpl in *; try contradiction;
      destruct (how a), (how b); simpl in *; intuition discriminate.
Qed.

Theorem resources_sound t : inferred t = true -> accepts t.
Proof. intro H. exact (all_orders _ (resource_safe _ (supply _ H))). Qed.

Lemma read_only k t p :
    models k t p -> p <> Exclusive ->
    forall a, uses t a -> place a = k -> how a = Read.
Proof.
  rewrite principal. intros M N a U E.
  pose proof (authority _ _ U k (eq_sym E)) as A.
  unfold owns, request in *.
  destruct (need k t), p; simpl in *; try solve [intuition discriminate];
    destruct (how a); simpl in *; intuition discriminate.
Qed.

(* A frame property in the executable semantics: an absent or shared
   token never suffices to change an arbitrary framed value. *)
Theorem frame_preserved k t p l z old new :
    models k t p -> p <> Exclusive -> schedules t l z ->
    replay k z (Some old) = Some new -> old = new.
Proof.
  intros M N H. pose proof (covered _ _ _ H) as C. clear H l.
  induction z as [|e z IH]; intro R.
  - inversion R. reflexivity.
  - apply IH; [intros a A; apply C; now right|].
    change (replay k z (step k e (Some old)) = Some new) in R.
    unfold step in R. destruct (same (place (fst e)) k) as [E|]; [|exact R].
    rewrite (read_only k t p M N _ (C e (or_introl eq_refl)) E) in R.
    destruct (Z.eqb old (snd e)); [exact R|].
    rewrite failed in R. discriminate.
Qed.
