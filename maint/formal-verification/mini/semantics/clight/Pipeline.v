(* Source.v is the only input to the two passes. *)
From Stdlib Require Import List.
From compcert Require Import Coqlib Errors AST Linking Ctypes SimplExpr
  SimplExprspec SimplExprproof SimplLocals SimplLocalsproof Clight.
Require Source.
Import ListNotations.
Local Open Scope error_monad_scope.

(* The exporter uses 128,129,... for anonymous temporaries. Check freshness
   against the actual parameters and locals, not a guessed maximum name. *)
Definition lower (ce : composite_env) (f : Csyntax.function) : res function :=
  match transl_stmt ce (Csyntax.fn_body f) (mkgenerator 128%positive []) with
  | Err msg => Error msg
  | Res body g _ =>
      assertion (list_disjoint_dec ident_eq
        (map fst (Csyntax.fn_params f ++ Csyntax.fn_vars f))
        (map fst (gen_trail g)));
      OK (mkfunction (Csyntax.fn_return f) (Csyntax.fn_callconv f)
        (Csyntax.fn_params f) (Csyntax.fn_vars f) (gen_trail g) body)
  end.

Definition lower_fd ce (fd : Csyntax.fundef) : res fundef :=
  match fd with
  | Internal f => do tf <- lower ce f; OK (Internal tf)
  | External ef args r cc => OK (External ef args r cc)
  end.

Lemma lower_ok p fd tf :
  lower_fd (prog_comp_env p) fd = OK tf -> tr_fundef p fd tf.
Proof.
  destruct fd; simpl; intros E; monadInv E; constructor.
  unfold lower in EQ.
  destruct (transl_stmt _ _ _) eqn:T; monadInv EQ.
  constructor; simpl; auto. eapply transl_stmt_meets_spec; eauto.
Qed.

Definition first (p : Csyntax.program) : res program :=
  do q <- AST.transform_partial_program (lower_fd (prog_comp_env p)) p;
  OK {| prog_defs := AST.prog_defs q; prog_public := AST.prog_public q;
        prog_main := AST.prog_main q; prog_types := prog_types p;
        prog_comp_env := prog_comp_env p; prog_comp_env_eq := prog_comp_env_eq p |}.

Lemma first_ok p q : first p = OK q -> SimplExprproof.match_prog p q.
Proof.
  unfold first. intros E; monadInv E. split; [|reflexivity].
  unfold program_of_program; simpl. destruct x; simpl.
  eapply match_transform_partial_program2; [exact EQ| |].
  - intros. apply lower_ok; auto.
  - intros. congruence.
Qed.

(* Abstract over the extraction-time debug switch, then compute with it
   off. This uses the installed pass, not a transcription of its rules. *)
Definition second (debug : unit -> bool) : program -> res program :=
  ltac:(let body := eval unfold SimplLocals.transf_program, transf_fundef,
          transf_function, simpl_stmt, Sset_debug, add_debug_params, add_debug_vars
          in SimplLocals.transf_program in
        let abs := eval pattern Compopts.debug in body in
        lazymatch abs with ?f Compopts.debug => exact (f debug) end).

Lemma second_ok p q :
  second Compopts.debug p = OK q -> SimplLocalsproof.match_prog p q.
Proof. exact (match_transf_program p q). Qed.

Definition succeeds {A} (r : res A) :=
  match r with OK _ => True | Error _ => False end.
Definition checked {A} (r : res A) : succeeds r -> A :=
  match r with OK x => fun _ => x | Error _ => fun h => False_rect _ h end.

Definition one := Eval vm_compute in checked (first Source.prog) I.
Definition no_debug := fun _ : unit => false.
Definition two := Eval vm_compute in checked (second no_debug one) I.
Theorem source_match : SimplExprproof.match_prog Source.prog one.
Proof. apply first_ok. vm_compute. reflexivity. Qed.
Theorem locals_match : Compopts.debug tt = false -> SimplLocalsproof.match_prog one two.
Proof.
  intro D. apply second_ok.
  unfold second. rewrite D. vm_compute. reflexivity.
Qed.

Definition find_body (id : ident) :=
  match Maps.PTree.get id (AST.prog_defmap two) with
  | Some (Gfun (Internal f)) => OK f
  | _ => Error (msg "missing definition")
  end.
Definition f_fragment := Eval vm_compute in checked (find_body Source._fragment) I.
Definition f_append := Eval vm_compute in checked (find_body Source._append) I.
Definition f_scan := Eval vm_compute in checked (find_body Source._scan) I.
Definition f_pcre2_mini_convert :=
  Eval vm_compute in checked (find_body Source._pcre2_mini_convert) I.
