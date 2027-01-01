(* A value-producing sublanguage for the canaries. Values are mathematical
   integers. No writes except postincrement, no branches or loops. *)
From Stdlib Require Import List ZArith.
Require Import Orders.
Import ListNotations.

Definition calculate op (x y : Z) :=
  match op with Plus => (x + y)%Z | Minus => (x - y)%Z | Other => 0%Z end.

Inductive computes : tree -> Z -> trace -> trace -> Prop :=
  | c_pure n : computes (Pure n) n [] []
  | c_load a v : how a <> Write -> computes (Touch a) v [(a,v)] [(a,v)]
  | c_then x y vx vy l l' r r' :
      computes x vx l l' -> computes y vy r r' ->
      computes (Then x y) vy (l ++ r) (l' ++ r')
  | c_both op x y vx vy l l' r r' z :
      computes x vx l l' -> computes y vy r r' -> weave l' r' z ->
      computes (Both op x y) (calculate op vx vy) (l ++ r) z
  | c_call x v l l' : computes x v l l' -> computes (Invoke x) v l l'.

Lemma scheduled t v l z : computes t v l z -> schedules t l z.
Proof. induction 1; econstructor; eauto. Qed.

Definition heap := region -> Z.
Definition runs (h : heap) (z : trace) :=
  forall k, replay k z (Some (h k)) <> None.
Definition after (h : heap) (z : trace) : heap :=
  fun k => match replay k z (Some (h k)) with Some v => v | None => 0%Z end.

Lemma prefix h l r : runs h (l ++ r) -> runs h l /\ runs (after h l) r.
Proof.
  intros H. split; intro k; specialize (H k); rewrite replay_app in H.
  - intro E; rewrite E, failed in H; contradiction.
  - unfold after. destruct (replay k l (Some (h k))); auto.
    rewrite failed in H; contradiction.
Qed.

Lemma prediction a v h : how a <> Write -> runs h [(a,v)] -> h (place a) = v.
Proof.
  intros N H. specialize (H (place a)).
  unfold step in *; simpl in H. unfold step in H; simpl in H.
  destruct (same (place a) (place a)); [|contradiction].
  destruct (Z.eqb (h (place a)) v) eqn:E; [now apply Z.eqb_eq|].
  destruct (how a); contradiction.
Qed.

Lemma canonical_unique t v l z : computes t v l z ->
  forall w r u, computes t w r u -> forall h, runs h l -> runs h r ->
    v = w /\ l = r.
Proof.
  induction 1; intros w s u C h L R; inversion C; subst; try solve [auto].
  - pose proof (prediction _ _ _ H L).
    assert (h (place a) = w) by (apply prediction; auto).
    subst; auto.
  - apply prefix in L as [L1 L2]; apply prefix in R as [R1 R2].
    edestruct IHcomputes1 as [-> E]; eauto. subst.
    edestruct IHcomputes2 as [-> ->]; eauto.
  - apply prefix in L as [L1 L2]; apply prefix in R as [R1 R2].
    edestruct IHcomputes1 as [-> E]; eauto. subst.
    edestruct IHcomputes2 as [-> ->]; eauto.
  - eauto.
Qed.

(* Arbitrary payloads, not just a fixed set of predictions. Different
   schedules cannot cause different successful reads, answers or stores. *)
Theorem scalar_unique t h v l z w r u :
    accepts t -> computes t v l z -> computes t w r u ->
    runs h z -> runs h u ->
    v = w /\ forall k, after h z k = after h u k.
Proof.
  intros A C D Z U.
  pose proof (A _ _ (scheduled _ _ _ _ C)) as CZ.
  pose proof (A _ _ (scheduled _ _ _ _ D)) as DU.
  assert (L : runs h l) by (intro k; rewrite <- CZ; apply Z).
  assert (R : runs h r) by (intro k; rewrite <- DU; apply U).
  destruct (canonical_unique _ _ _ _ C _ _ _ D _ L R) as [-> ->].
  split; [reflexivity|]. intro k. unfold after. rewrite CZ, DU. reflexivity.
Qed.
