(* 2A: infer a list of typed may-effects bottom-up. *)
From Stdlib Require Import List Bool.
Require Import Orders.
Import ListNotations.

Definition compatible (a b : access) :=
  if same (place a) (place b) then
    match how a, how b with Read, Read => true | _, _ => false end
  else true.

Lemma compatible_apart a b : compatible a b = true -> apart a b.
Proof.
  unfold compatible, apart. destruct (same _ _); [|auto].
  destruct (how a), (how b); intuition discriminate.
Qed.

Definition merge (parallel : bool) (x y : option (list access)) :=
  match x, y with
  | Some l, Some r =>
      if negb parallel || forallb (fun a => forallb (compatible a) r) l
      then Some (l ++ r) else None
  | _, _ => None
  end.

(* In the diagnostic mode, a function body still has to pass on its
   own, but its effects cannot conflict *unsequenced* with its siblings.
   Arguments are outside Invoke. Only the full mode certifies replay. *)
Fixpoint effects (full : bool) (t : tree) : option (list access) :=
  match t with
  | Invalid => None
  | Pure _ => Some []
  | Touch a => Some [a]
  | Then x y | Either x y => merge false (effects full x) (effects full y)
  | Both _ x y => merge true (effects full x) (effects full y)
  | Many x => effects full x
  | Invoke x => option_map (fun l => if full then l else []) (effects full x)
  end.

Lemma effects_cover full t : forall l, effects full t = Some l ->
    no_conflict full t /\ forall a, footprint full t a -> In a l.
Proof.
  induction t; intros l E; simpl in *; try discriminate;
    try (inversion E; subst; simpl; tauto).
  - destruct (effects full t1), (effects full t2); try discriminate.
    inversion E; subst. specialize (IHt1 _ eq_refl); specialize (IHt2 _ eq_refl).
    split; [tauto|intro; rewrite in_app_iff; firstorder].
  - destruct (effects full t1), (effects full t2); try discriminate.
    inversion E; subst. specialize (IHt1 _ eq_refl); specialize (IHt2 _ eq_refl).
    split; [tauto|intro; rewrite in_app_iff; firstorder].
  - destruct (effects full t1) as [p|], (effects full t2) as [q|]; try discriminate.
    simpl in E. destruct (forallb _ _) eqn:H; try discriminate.
    inversion E; subst. specialize (IHt1 _ eq_refl); specialize (IHt2 _ eq_refl).
    split; [|intro; rewrite in_app_iff; firstorder].
    repeat split; try tauto. intros a b A B. apply compatible_apart.
    rewrite forallb_forall in H. specialize (H a (proj2 IHt1 a A)).
    rewrite forallb_forall in H. exact (H b (proj2 IHt2 b B)).
  - auto.
  - destruct (effects full t); try discriminate.
    specialize (IHt _ eq_refl). destruct full; inversion E; subst; firstorder.
Qed.

Theorem effects_sound t l : effects true t = Some l -> accepts t.
Proof. intro E. exact (all_orders _ (proj1 (effects_cover _ _ _ E))). Qed.
