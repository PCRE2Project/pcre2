From Stdlib Require Import ZArith List Bool.
From compcert Require Import Integers Values.
Import ListNotations.
Local Open Scope Z_scope.

(* 1A: an instrumented computation. Sequencing keeps the checks even if
   the continuation never looks at the value. *)
Inductive plan :=
| Stop
| Give (v : val)
| CheckSigned (z : Z) (next : plan).

Fixpoint bind (p : plan) (k : val -> plan) : plan :=
  match p with
  | Stop => Stop
  | Give v => k v
  | CheckSigned z q => CheckSigned z (bind q k)
  end.

Definition lift (v : option val) : plan :=
  match v with Some x => Give x | None => Stop end.

Definition fits (z : Z) := Int.min_signed <= z <= Int.max_signed.

Fixpoint run (p : plan) : option val :=
  match p with
  | Stop => None
  | Give v => Some v
  | CheckSigned z q =>
      if (Int.min_signed <=? z) && (z <=? Int.max_signed) then run q else None
  end.

Lemma run_check z q v :
    run (CheckSigned z q) = Some v <-> fits z /\ run q = Some v.
Proof.
  cbn [run]. unfold fits.
  rewrite <- !Z.leb_le, <- andb_true_iff.
  destruct (_ && _); intuition congruence.
Qed.

Lemma run_bind p k v :
    run (bind p k) = Some v <->
    exists x, run p = Some x /\ run (k x) = Some v.
Proof.
  induction p as [|w|z p IH].
  - cbn. split; [discriminate | intros [? [H _]]; discriminate].
  - cbn. split; [intro; exists w; auto | intros [? [H ?]]; congruence].
  - cbn [bind]. rewrite run_check, IH. split.
    + intros [F [x [P K]]]. exists x. rewrite run_check. auto.
    + intros [x [P K]]. apply run_check in P as [F P]. split; [exact F | eauto].
Qed.

Lemma run_lift x : run (lift x) = x.
Proof. destruct x; reflexivity. Qed.

(* 1C: the producer supplies one machine word per signed range check.
   No inequalities in the validator; a word must denote the exact Z. *)
Fixpoint validate (p : plan) (cert : list int) : option val :=
  match p, cert with
  | Give v, [] => Some v
  | CheckSigned z q, w :: ws =>
      if Int.signed w =? z then validate q ws else None
  | _, _ => None
  end.

(* A producer may just truncate everything, even overflowing results. *)
Fixpoint suggest (p : plan) : list int :=
  match p with
  | CheckSigned z q => Int.repr z :: suggest q
  | _ => []
  end.

Lemma suggest_complete p v (A : run p = Some v) : validate p (suggest p) = Some v.
Proof.
  induction p as [|w|z p IH]; [discriminate | exact A |].
  apply run_check in A as [F A]. cbn [validate suggest].
  rewrite Int.signed_repr by exact F. rewrite Z.eqb_refl. auto.
Qed.

Theorem validator_correct p v :
    (exists cert, validate p cert = Some v) <-> run p = Some v.
Proof.
  split; [|intro A; exists (suggest p); apply suggest_complete; exact A].
  induction p as [|w|z p IH]; intros [[|i ws] H]; try discriminate.
  - exact H.
  - cbn [validate] in H. destruct (Int.signed i =? z) eqn:E; [|discriminate].
    apply Z.eqb_eq in E. subst z. apply run_check.
    split; [apply Int.signed_range | apply IH; eauto].
Qed.
