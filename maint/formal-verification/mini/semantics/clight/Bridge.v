(* What follows from the two forward simulations for a library call?
   No source progress premise is needed to exclude divergence. *)
From Stdlib Require Import List Lia ZArith.
From compcert Require Import Coqlib AST Linking Integers Values Globalenvs Memory
  Events Smallstep Ctypes Cop Csem SimplExprproof SimplLocalsproof Clight ClightBigstep.
Require Import Mini Determinism Scan.
Require Sites.
Import ListNotations.
Local Open Scope Z_scope.

Section Transport.
Variable last : Clight.state.
Hypothesis terminal : nostep step2 ge last.
Definition remaining n x := starN step2 ge n x E0 last.

Lemma consume x t y :
  plus step2 ge x t y ->
  forall n, remaining n x -> t = E0 /\ exists k, (k < n)%nat /\ remaining k y.
Proof.
  induction 1 using plus_ind2; intros n R; unfold remaining in R; inv R;
    try solve [exfalso; eapply terminal; eauto].
  all: match goal with
    | E : E0 = _ ** _ |- _ => destruct (Eapp_E0_inv _ _ (eq_sym E)); subst
    end.
  all: match goal with
    | P : step2 ge ?x E0 _, Q : step2 ge ?x ?t _ |- _ =>
      destruct (silent_unique _ _ _ _ _ P Q); subst
    end.
  - split; [auto|]. eexists; split; [apply Nat.lt_succ_diag_r|eassumption].
  - destruct (IHplus _ ltac:(eassumption)) as (->&k&L&K).
    split; [reflexivity|exists k; split; [lia|exact K]].
Qed.

Local Abbreviation middle := (SimplLocalsproof.match_states Pipeline.one).
Local Abbreviation front :=
  (SimplExprproof.match_states Source.prog Pipeline.one).
Definition budget n s :=
  exists x y, front s x /\ middle x y /\ remaining n y.
Hypothesis locals_ok : SimplLocalsproof.match_prog Pipeline.one Pipeline.two.

Lemma middle_steps x t x' :
  plus step1 (globalenv Pipeline.one) x t x' ->
  forall y, middle x y -> exists y', plus step2 ge y t y' /\ middle x' y'.
Proof.
  induction 1 using plus_ind2; intros y M;
    destruct (step_simulation _ _ locals_ok _ _ _ H _ M) as (z&A&B).
  - exists z; auto.
  - destruct (IHplus _ B) as (w&C&D). exists w; split; [|auto].
    eapply plus_trans; eauto.
Qed.

Definition chosen := Cstrategy.step (Csem.globalenv Source.prog).
Lemma decreases s t s' n :
  chosen s t s' -> budget n s ->
  t = E0 /\ ((exists k, (k < n)%nat /\ budget k s') \/
    ((measure s' < measure s)%nat /\ budget n s')).
Proof.
  intros E (x&y&A&B&R).
  destruct (SimplExprproof.simulation _ _ Pipeline.source_match _ _ _ E x A)
    as (x'&[Steps|[Steps Less]]&M).
  2: { destruct (star_inv Steps) as [[-> ->]|P].
       - split; [auto|right; split; [auto|exists x,y; auto]].
       - destruct (middle_steps _ _ _ P _ B) as (y'&Q&N).
         destruct (consume _ _ _ Q n R) as (->&k&L&K).
         split; [auto|left; exists k; split; [auto|exists x',y'; auto]]. }
  destruct (middle_steps _ _ _ Steps _ B) as (y'&Q&N).
  destruct (consume _ _ _ Q n R) as (->&k&L&K).
  split; [auto|left; exists k; split; [auto|exists x',y'; auto]].
Qed.

(* Unlike must_return, finite permits a leaf with no outgoing transitions.
   It rules out infinite paths, not bad leaves. *)
Inductive finite : Csem.state -> Prop :=
| bounded s : (forall t s', chosen s t s' -> t = E0) ->
              (forall t s', chosen s t s' -> finite s') -> finite s.

Lemma bounded_source n : forall s, budget n s -> finite s.
Proof.
  induction n using lt_wf_ind. intros s.
  remember (measure s) as w. revert s Heqw.
  induction w using lt_wf_ind. intros s Eq R. subst w. constructor.
  - intros t s' E. exact (proj1 (decreases _ _ _ _ E R)).
  - intros t s' E.
    destruct (decreases _ _ _ _ E R) as (->&[(k&L&K)|[L K]]).
    + apply (H k L); exact K.
    + eapply H0; [exact L|reflexivity|exact K].
Qed.

Lemma follow s t s' :
  star Cstrategy.step (Csem.globalenv Source.prog) s t s' ->
  forall n, budget n s -> exists k, budget k s'.
Proof.
  induction 1; intros n B; [eauto|].
  destruct (decreases _ _ _ _ H B) as (_&[(k&L&K)|[L K]]); eauto.
Qed.

Lemma end_match v m n :
  budget n (Csem.Returnstate v Csem.Kstop m) ->
  exists j tv tm, last = Returnstate tv Kstop tm /\ Mem.inject j m tm /\ Val.inject j v tv.
Proof.
  intros (x&y&A&B&R). inv A.
  match goal with F : forall ce, SimplExprproof.match_cont _ _ ce _ _ |- _ =>
    specialize (F (prog_comp_env Source.prog)); inv F end.
  inv B.
  match goal with F : forall c, match_cont _ _ c _ _ _ _ _ |- _ =>
    specialize (F SimplLocals.VSet.empty); inv F end.
  unfold remaining in R. inv R.
  - do 3 eexists. split; [reflexivity|eauto].
  - match goal with P : step2 _ (Returnstate _ Kstop _) _ _ |- _ => inv P end.
Qed.
End Transport.

Definition api1 := Eval vm_compute in
  Pipeline.checked (Pipeline.lower (prog_comp_env Source.prog)
    Source.f_pcre2_mini_convert) I.
Definition start args m :=
  Csem.Callstate (Internal Source.f_pcre2_mini_convert) args Csem.Kstop m.

Lemma api_lookup :
  exists b, Genv.find_symbol (Csem.globalenv Source.prog) _pcre2_mini_convert = Some b /\
    Genv.find_funct_ptr (Csem.globalenv Source.prog) b =
      Some (Internal Source.f_pcre2_mini_convert) /\
    Genv.find_funct_ptr (globalenv Pipeline.one) b = Some (Internal api1) /\
    Genv.find_funct_ptr ge b = Some (Internal Pipeline.f_pcre2_mini_convert).
Proof. exists (symbol _pcre2_mini_convert). repeat split; vm_compute; reflexivity. Qed.

(* Caller allocations follow globals. Unlike the standalone Clight theorem,
   the locals simulation requires that memory can inject into itself. *)
Definition world (m : mem) args :=
  Ple (Genv.genv_next (globalenv Pipeline.one)) (Mem.nextblock m) /\
  Mem.inject_neutral (Mem.nextblock m) m /\
  Val.inject_list (Mem.flat_inj (Mem.nextblock m)) args args.

Lemma globals_flat (p : Clight.program) hi :
  Ple (Genv.genv_next (globalenv p)) hi ->
  match_globalenvs p (Mem.flat_inj hi) hi.
Proof.
  intro G. constructor; intros.
  - unfold Mem.flat_inj. apply pred_dec_true; auto.
  - unfold Mem.flat_inj in H. destruct (plt _ _); inv H. auto.
  - eapply Plt_Ple_trans; [eapply Genv.genv_symb_range; exact H|exact G].
  - apply Genv.find_funct_ptr_iff in H.
    eapply Plt_Ple_trans; [eapply Genv.genv_defs_range; exact H|exact G].
  - apply Genv.find_var_info_iff in H.
    eapply Plt_Ple_trans; [eapply Genv.genv_defs_range; exact H|exact G].
Qed.

Lemma arguments_casted pat xs d cap u o :
  val_casted_list (api_args pat xs d cap u o) (type_of_params (fn_params api1)).
Proof. destruct pat,d; repeat constructor. Qed.

Lemma start_match m pat xs d cap u o :
  let args := api_args pat xs d cap u o in
  Compopts.debug tt = false -> world m args ->
  exists x, SimplExprproof.match_states Source.prog Pipeline.one (start args m) x /\
    SimplLocalsproof.match_states Pipeline.one x
      (Callstate (Internal Pipeline.f_pcre2_mini_convert) args Kstop m).
Proof.
  intros args D (G&N&V). destruct api_lookup as (b&_&A&B&C).
  destruct (SimplExprproof.function_ptr_translated _ _ Pipeline.source_match _ _ A)
    as (cu&f&L&T&O). rewrite B in L. injection L as L; subst f.
  destruct (function_ptr_translated _ _ (Pipeline.locals_match D) _ _ B)
    as (f&L&U). unfold ge in C. rewrite C in L. injection L as L; subst f.
  exists (Callstate (Internal api1) args Kstop m). split.
  - econstructor; [exact O|exact T|intros; constructor].
  - eapply match_call_state with (j:=Mem.flat_inj (Mem.nextblock m)).
    + exact U.
    + intros. eapply match_Kstop with (hi:=Mem.nextblock m); try apply Ple_refl.
      apply globals_flat; exact G.
    + apply Mem.neutral_inject; exact N.
    + exact V.
    + reflexivity.
    + apply arguments_casted.
Qed.

Theorem converter_strategy m pat xs d cap u o :
  let args := api_args pat xs d cap u o in
  let r := first_pass xs in
  Compopts.debug tt = false -> world m args -> legal m pat xs d cap u o ->
  finite (start args m) /\
  forall t v mf, star Cstrategy.step (Csem.globalenv Source.prog)
    (start args m) t (Csem.Returnstate v Csem.Kstop mf) ->
    v = num (status r d cap) /\
    exists j mt, Mem.inject j mf mt /\
      ensures m pat xs d cap u o r mt /\
      (forall b, d = Some b -> reads mt b 0 (stored r d cap)) /\
      Mem.unchanged_on (frame d (len (stored r d cap)) u o) m mt.
Proof.
  intros args r D W H. destruct (convert_correct _ _ _ _ _ _ _ H)
    as (mt&Call&Total&L&O&Reads&Frame&Effects&Spec).
  pose proof (eval_funcall_steps _ Pipeline.two _ _ _ _ _ _ Call Kstop I) as P.
  destruct (star_starN P) as (n&R).
  destruct (start_match _ _ _ _ _ _ _ D W) as (x&A&B).
  set (last := Returnstate (num (status r d cap)) Kstop mt).
  assert (T : nostep step2 ge last) by (intros t y E; unfold last in E; inv E).
  assert (K : budget last n (start args m)) by (exists x; eexists; split; [exact A|]; split; eassumption).
  pose proof (Pipeline.locals_match D) as M.
  split; [exact (bounded_source last T M n _ K)|].
  intros t v mf S. destruct (follow last T M _ _ _ S n K) as (k&Z).
  destruct (end_match last T _ _ _ Z) as (j&tv&tm&E&J&V).
  unfold last in E. injection E as E1 E2. subst tv tm. split.
  - pose proof (Sites.return_defined _ _ _ _ _ S). unfold num in V.
    inv V; [reflexivity|contradiction].
  - exists j,mt. unfold ensures. auto 8.
Qed.
Print Assumptions converter_strategy.

(* The missing premise is local progress, NOT termination or functional
   correctness. Every non-return must have a next step, including Stuckstate
   if it were reachable. *)
Local Abbreviation path := (star Cstrategy.step (Csem.globalenv Source.prog)).
Definition progress s :=
  forall t x, path s t x ->
    (exists v m, x = Csem.Returnstate v Csem.Kstop m) \/
    exists u y, chosen x u y.
Inductive returns (v : val) : Csem.state -> Prop :=
| done m : returns v (Csem.Returnstate v Csem.Kstop m)
| next s : (exists y, chosen s E0 y) ->
    (forall t y, chosen s t y -> t = E0) ->
    (forall t y, chosen s t y -> returns v y) -> returns v s.

Theorem converter_with_progress m pat xs d cap u o :
  let s := start (api_args pat xs d cap u o) m in
  Compopts.debug tt = false -> world m (api_args pat xs d cap u o) ->
  legal m pat xs d cap u o -> progress s ->
  returns (num (status (first_pass xs) d cap)) s.
Proof.
  intros s D W L G. destruct (converter_strategy _ _ _ _ _ _ _ D W L) as [F Result].
  assert (A : forall x, finite x -> forall t, path s t x ->
    returns (num (status (first_pass xs) d cap)) x).
  { intros x X. induction X as [x Silent _ IH]. intros t P.
    destruct (G _ _ P) as [(v&mf&Eq)|(tr&y&E)].
    - subst x. rewrite <- (proj1 (Result _ _ _ P)). constructor.
    - econstructor 2.
      + exists y. rewrite <- (Silent _ _ E). exact E.
      + exact Silent.
      + intros r z Z.
        apply (IH _ _ Z t). rewrite (Silent _ _ Z) in Z.
        eapply star_right; [exact P|exact Z|rewrite E0_right; auto]. }
  exact (A s F E0 (star_refl _ _ _)).
Qed.

Lemma packed_world (p : Clight.program) mi ma m b :
  Genv.init_mem p = Some mi -> Mem.alloc mi 0 64 = (ma,b) ->
  (exists ch z, Mem.store ch ma b z (num 63) = Some m) ->
  Ple (Genv.genv_next (globalenv p)) (Mem.nextblock m) /\
  Mem.inject_neutral (Mem.nextblock m) m /\ Plt b (Mem.nextblock m).
Proof.
  intros I A (ch&z&G). pose proof (Genv.init_mem_genv_next _ I) as N.
  assert (Next : Mem.nextblock m = Pos.succ (Mem.nextblock mi)).
  { rewrite (Mem.nextblock_store _ _ _ _ _ _ G). eapply Mem.nextblock_alloc; eauto. }
  assert (B : Plt b (Mem.nextblock m)).
  { rewrite Next, (Mem.alloc_result _ _ _ _ _ A). apply Pos.lt_succ_diag_r. }
  split; [rewrite Next, <- N; apply Ple_succ|]. split; [|exact B].
  eapply Mem.store_inject_neutral; [exact G| |exact B|constructor].
  eapply Mem.alloc_inject_neutral; [exact A| |rewrite Next; apply Pos.lt_succ_diag_r].
  eapply Genv.alloc_globals_neutral; [|exact I|apply Mem.empty_inject_neutral|].
  - intros. eapply Plt_Ple_trans; [eapply Genv.genv_symb_range; eassumption|].
    rewrite N,Next. apply Ple_succ.
  - rewrite Next. apply Ple_succ.
Qed.

Example strategy_caller :
  exists m b, let p := Some (Loc b 0) in let d := Some (Loc b 8) in
    let u := Loc b 48 in let o := Loc b 56 in
    legal m p [63] d 9 u o /\ world m (api_args p [63] d 9 u o).
Proof.
  assert (Init : exists m, Genv.init_mem Pipeline.one = Some m).
  { apply Genv.init_mem_exists. intros id v H.
    assert (F : forallb (fun pair => match snd pair with
      | Gfun _ => true | Gvar _ => false end) (prog_defs Pipeline.one) = true)
      by reflexivity.
    rewrite forallb_forall in F. specialize (F _ H). discriminate. }
  destruct Init as (mi&I).
  destruct (packed_alloc mi) as (m&b&ma&A&G&L).
  exists m,b. split; [exact L|].
  unfold store, Mem.storev, pointer, ptr in G. destruct (zle _ _) in G; [|discriminate].
  destruct (packed_world _ _ _ _ _ I A ltac:(do 2 eexists; exact G)) as (D&N&B).
  split; [exact D|]. split; [exact N|].
  assert (P : forall z, Val.inject (Mem.flat_inj (Mem.nextblock m)) (ptr b z) (ptr b z)).
  { intro z. econstructor; [unfold Mem.flat_inj; apply pred_dec_true; auto|].
    rewrite Ptrofs.add_zero. reflexivity. }
  repeat first [apply P | constructor].
Qed.
