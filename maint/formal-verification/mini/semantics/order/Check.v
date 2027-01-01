From Stdlib Require Import List ZArith Bool.
From compcert Require Import AST Ctypes Csyntax.
Require Import Orders Scalar Projection Effects Resources.
Require Mini Canary Calls.
Import ListNotations.

Definition passes full t :=
  match effects full t with Some _ => true | None => false end.

Lemma certified t : passes true t = true -> accepts t.
Proof.
  unfold passes. destruct (effects true t) eqn:E; [|discriminate].
  intro. exact (effects_sound _ _ E).
Qed.

(* Every internal definition, also analyzed as an entry point. *)
Definition mini := program_trees Mini.prog.
Definition present id :=
  match find_body (internals (prog_defs Mini.prog)) id with
  | Some _ => true | None => false
  end.
Example entries_present :
    forallb present [Mini._fragment; Mini._append; Mini._scan; Mini._pcre2_mini_convert]
    = true.
Proof. vm_compute. reflexivity. Qed.

Example all_effects : forallb (passes true) mini = true.
Proof. vm_compute. reflexivity. Qed.
Example all_resources : forallb inferred mini = true.
Proof. vm_compute. reflexivity. Qed.

Theorem mini_A : Forall accepts mini.
Proof.
  apply Forall_forall. intros t H.
  exact (certified _ (proj1 (forallb_forall _ _) all_effects t H)).
Qed.
Theorem mini_B : Forall accepts mini.
Proof.
  apply Forall_forall. intros t H.
  exact (resources_sound _ (proj1 (forallb_forall _ _) all_resources t H)).
Qed.

Definition body := root (internals (prog_defs Mini.prog)) Target.
Definition scan := body Mini.f_scan.
Definition fragment := body Mini.f_fragment.
Definition append := body Mini.f_append.
Definition public := body Mini.f_pcre2_mini_convert.

(* Check both the mode and the target-specific chunk. *)
Definition access_eq (a b : access) : {a = b} + {a <> b}.
Proof. decide equality; try apply same; decide equality. Defined.

Definition touches t k m ch :=
  match effects true t with
  | None => False
  | Some l => if in_dec access_eq (Access k ch m) l then True else False
  end.

Example scan_reads_and_increments :
    touches scan (Target Mini._pattern) Read Mini.unitChunk /\
    touches scan (Slot xH Mini._i) Increment Mini.sizeChunk /\
    touches scan (Target Mini._used) Write Mini.sizeChunk /\
    touches scan (Target Mini._buffer) Write Mini.unitChunk.
Proof. vm_compute. repeat split. Qed.

Definition profile t names := map (fun x => need (Target x) t) names.
Example public_resources :
    profile public [Mini._pattern; Mini._buffer; Mini._result_length; Mini._error_offset]
    = [Shared; Exclusive; Exclusive; Exclusive].
Proof. vm_compute. reflexivity. Qed.
Example helper_resources :
    profile fragment [Mini._out] = [Exclusive] /\
    profile append [Mini._used; Mini._text; Mini._buffer] =
      [Exclusive; Shared; Exclusive] /\
    need (Slot xH Mini._text) scan = Exclusive.
Proof. vm_compute. repeat split. Qed.

Example pattern_preserved l z old new :
    schedules public l z ->
    replay (Target Mini._pattern) z (Some old) = Some new ->
    old = new.
Proof.
  apply (frame_preserved _ _ Shared).
  - apply principal. unfold owns. vm_compute. split; [discriminate|reflexivity].
  - discriminate.
Qed.

Definition probe := root (internals (prog_defs Canary.prog)) Target.
Definition alias := root (internals (prog_defs Canary.prog))
                         (fun _ => Target Canary._p).

(* Full effect check, unsequenced-only diagnostic, resource check. *)
Definition report t := (passes true t, passes false t, inferred t).
Definition ok := (true,true,true).
Definition conflict := (false,false,false).
Definition order_only := (false,true,false).
Example classifications :
  map report
    [probe Canary.f_sum; probe Canary.f_nested;
     probe Canary.f_bad; probe Canary.f_good;
     probe Canary.f_independent; alias Canary.f_independent;
     probe Canary.f_shared; probe Canary.f_ordered_calls;
     probe Canary.f_separate_calls; probe Canary.f_alias_calls]
  = [ok; ok; conflict; ok; ok; conflict; ok; order_only; ok; order_only].
Proof. vm_compute. reflexivity. Qed.

Local Open Scope Z_scope.

(* These are derivations over the actual projected return expressions.
   Invoke marks a body, not its arguments. *)
Lemma call_constant n :
    computes (Then quiet (Invoke (Pure n))) n [] [].
Proof.
  eapply c_then with (l:=[]) (r:=[]) (l':=[]) (r':=[]); constructor.
  constructor.
Qed.

Example sum_value : computes (probe Canary.f_sum) 8 [] [].
Proof.
  vm_compute.
  eapply c_both with (vx:=3) (vy:=5) (l:=[]) (r:=[]);
    [apply call_constant|apply call_constant|constructor].
Qed.

Example nested_value : computes (probe Canary.f_nested) 11 [] [].
Proof.
  vm_compute.
  eapply c_both with (vx:=8) (vy:=3) (l:=[]) (r:=[]);
    [|apply call_constant|constructor].
  eapply c_then with (l:=[]) (r:=[]) (l':=[]) (r':=[]); [constructor|].
  apply c_call. exact sum_value.
Qed.

Example nested_all_orders h v l z :
    computes (probe Canary.f_nested) v l z -> runs h z -> v = 11.
Proof.
  intros C R. refine (proj1 (scalar_unique _ _ _ _ _ _ _ _ _ C nested_value R _)).
  - apply certified. vm_compute. reflexivity.
  - intro k; discriminate.
Qed.

Corollary nested_agrees h v l z :
    computes (probe Canary.f_nested) v l z -> runs h z ->
    Calls.pure Canary.f_nested v.
Proof. intros C R. rewrite (nested_all_orders _ _ _ _ C R). exact Calls.pure_nested. Qed.

Definition bump k := Access k Mint32 Increment.
Definition fetch k := Access k Mint32 Read.
Definition single (a : access) := Then quiet (Touch a).
Lemma one_event a v : how a <> Write ->
    computes (single a) v [(a,v)] [(a,v)].
Proof.
  intro H. eapply c_then with (l:=[]) (r:=[(a,v)]) (l':=[]) (r':=[(a,v)]);
    [constructor|constructor; auto].
Qed.

Definition count := bump (Global Canary._counter).
Definition next_call := Then quiet (Invoke (single count)).
Lemma next_value v : computes next_call v [(count,v)] [(count,v)].
Proof.
  eapply c_then with (l:=[]) (r:=[(count,v)]) (l':=[]) (r':=[(count,v)]);
    [constructor|]. apply c_call, one_event. discriminate.
Qed.

Definition first_two := [(count,0);(count,1)].
Example a_first : computes (probe Canary.f_ordered_calls) (-1) first_two first_two.
Proof.
  vm_compute.
  eapply c_both with (vx:=0) (vy:=1) (l:=[(count,0)]) (r:=[(count,1)]);
    [apply next_value|apply next_value|]. constructor. constructor.
Qed.
Example b_first :
    computes (probe Canary.f_ordered_calls) 1 [(count,1);(count,0)] first_two.
Proof.
  vm_compute.
  eapply c_both with (vx:=1) (vy:=0) (l:=[(count,1)]) (r:=[(count,0)]);
    [apply next_value|apply next_value|]. apply wright. constructor. constructor.
Qed.
Example both_runs : runs (fun _ => 0) first_two.
Proof.
  intro k. cbn [first_two replay run]. unfold step. cbn [count bump fst snd how place].
  destruct (same (Global Canary._counter) k); discriminate.
Qed.
Example counter_result : after (fun _ => 0) first_two (Global Canary._counter) = 2.
Proof. vm_compute. reflexivity. Qed.
Example not_invariant : ~accepts (probe Canary.f_ordered_calls).
Proof.
  intro H. destruct (scalar_unique _ _ _ _ _ _ _ _ H a_first b_first
    both_runs both_runs). discriminate.
Qed.

(* The abstract access contract also fails for the unsequenced case.
   This is NOT an assignment of an ISO C result to undefined behavior. *)
Definition idx := Slot xH Canary._i.
Example bad_changes_prediction : ~accepts (probe Canary.f_bad).
Proof.
  intro H.
  assert (C : computes (Both Plus (single (bump idx)) (single (fetch idx)))
                  0 [(bump idx,0);(fetch idx,0)] [(fetch idx,0);(bump idx,0)]).
  { eapply c_both with (vx:=0) (vy:=0) (l:=[(bump idx,0)]) (r:=[(fetch idx,0)]);
      [apply one_event; discriminate|apply one_event; discriminate|].
    apply wright. constructor. constructor. }
  specialize (H _ _ (scheduled _ _ _ _ C) idx (Some 0)). vm_compute in H. discriminate.
Qed.

(* A pointer parameter is itself read before its target is accessed.
   Interleave the two pointer loads, then read q before bumping p. *)
Definition ptr x := Access (Slot xH x) Mptr Read.
Definition p := ptr Canary._p.
Definition q := ptr Canary._q.
Definition b := bump (Target Canary._p).
Definition deref a x := Then (single a) (Touch x).

Lemma inside_out k :
    computes (Both Plus (deref p b) (deref q (fetch k)))
      0 [(p,0); (b,0); (q,0); (fetch k,0)] [(p,0); (q,0); (fetch k,0); (b,0)].
Proof.
  eapply c_both with (vx:=0) (vy:=0) (l:=[(p,0);(b,0)]) (r:=[(q,0);(fetch k,0)])
                     (l':=[(p,0);(b,0)]) (r':=[(q,0);(fetch k,0)]).
  - eapply c_then with (l:=[(p,0)]) (r:=[(b,0)]) (l':=[(p,0)]) (r':=[(b,0)]);
      [apply one_event; discriminate|constructor; discriminate].
  - eapply c_then with (l:=[(q,0)]) (r:=[(fetch k,0)]) (l':=[(q,0)]) (r':=[(fetch k,0)]);
      [apply one_event; discriminate|constructor; discriminate].
  - apply wleft, wright, wright, wleft, wnil.
Qed.

Example separated_interleaving :
    computes (probe Canary.f_independent)
      0 [(p,0);(b,0);(q,0);(fetch (Target Canary._q),0)]
        [(p,0);(q,0);(fetch (Target Canary._q),0);(b,0)] /\
    accepts (probe Canary.f_independent).
Proof.
  split; [exact (inside_out (Target Canary._q))|].
  apply resources_sound. vm_compute. reflexivity.
Qed.

Example aliased_interleaving : ~accepts (alias Canary.f_independent).
Proof.
  intro H. specialize (H _ _ (scheduled _ _ _ _ (inside_out (Target Canary._p)))
                           (Target Canary._p) (Some 0)).
  vm_compute in H. discriminate.
Qed.

Example no_alias_split :
    ~exists h, forall k, models k (alias Canary.f_independent) (h k).
Proof. rewrite <- feasible. vm_compute. discriminate. Qed.
