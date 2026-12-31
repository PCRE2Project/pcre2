import SafeCompCert.CsemDirect.WP.Steps
import SafeCompCert.CsemDirect.Bigstep.Returns
import CompCert.Common.EventsDeterminacy
import CompCert.Common.SenvProof

open CompCert CompCert.Cstrategy CompCert.CstrategyDeterminism
open SafeCompCert.CsemDirect.WP SafeCompCert.CsemDirect.Bigstep

namespace Mini.Strategy
set_option maxHeartbeats 1600000

variable {S : ExtSpec} {g : CGenv} {s x : CState} {t : Trace}

-- Use determinacy *up to matching traces*. It is only silence of the
-- exhibited run that rules out an alternative answer from the environment.
theorem external_unique (ext : ExternalCallDetermAt S g)
    {ef args m v m' w m''}
    (a : externalCall S ef g args m E0 v m')
    (b : externalCall S ef g args m t w m'') :
    t = E0 ∧ w = v ∧ m'' = m' := by
  obtain ⟨traces, same⟩ := ext _ _ _ _ _ _ _ _ _ b a
  cases traces
  exact ⟨rfl, same rfl⟩

theorem read_unique {ty m b ofs bf v w}
    (a : DerefLoc g ty m b ofs bf E0 v) (c : DerefLoc g ty m b ofs bf t w) :
    t = E0 ∧ w = v := by
  by_cases h : typeIsVolatile ty = false
  · exact derefLoc_det h c a
  cases a <;> cases c <;> grind [E0, cases VolatileLoad, cases LoadBitfield]

theorem write_unique {ty m b ofs bf v w u m' m''}
    (a : AssignLoc g ty m b ofs bf v E0 m' w)
    (c : AssignLoc g ty m b ofs bf v t m'' u) :
    t = E0 ∧ m'' = m' ∧ u = w := by
  by_cases h : typeIsVolatile ty = false
  · exact assignLoc_det h c a
  cases a <;> cases c <;> grind [E0, cases VolatileStore, cases StoreBitfield]

theorem bind_unique {e m params vs m' m''}
    (a : BindParameters g e m params vs m') (c : BindParameters g e m params vs m'') :
    m' = m'' := by
  induction a with
  | bind_parameters_nil => cases c; rfl
  | bind_parameters_cons _ _ _ _ _ _ _ _ _ _ lookup put _ ih =>
    cases c with
    | bind_parameters_cons _ _ _ _ _ _ _ _ _ _ other put' rest =>
      rw [lookup] at other
      cases other
      obtain ⟨_,rfl,_⟩ := write_unique put put'
      exact ih rest

theorem stmt_unique (ext : ExternalCallDetermAt S g) (a : Sstep S g s E0 x) :
    DetStep S g s E0 x := by
  cases a with
  | step_do_1 => exact det_do
  | step_do_2 => exact det_val_do
  | step_seq => exact det_seq
  | step_skip_seq => exact det_skip_seq
  | step_continue_seq => exact det_continue_seq
  | step_break_seq => exact det_break_seq
  | step_ifthenelse_1 => exact det_if
  | step_ifthenelse_2 => apply det_val_if; assumption
  | step_while => exact det_while
  | step_while_false => apply det_val_while_false; assumption
  | step_while_true => apply det_val_while_true; assumption
  | step_break_while => exact det_break_while
  | step_dowhile => exact det_dowhile
  | step_dowhile_false => apply det_val_dowhile_false; assumption
  | step_dowhile_true => apply det_val_dowhile_true; assumption
  | step_break_dowhile => exact det_break_dowhile
  | step_for_start => apply det_for_start; assumption
  | step_for => exact det_for
  | step_for_false => apply det_val_for_false; assumption
  | step_for_true => apply det_val_for_true; assumption
  | step_break_for3 => exact det_break_for3
  | step_skip_for4 => exact det_skip_for4
  | step_skip_or_continue_while =>
    rename_i h; rcases h with rfl | rfl
    · exact det_skip_while
    · exact det_continue_while
  | step_skip_or_continue_dowhile =>
    rename_i h; rcases h with rfl | rfl
    · exact det_skip_dowhile
    · exact det_continue_dowhile
  | step_skip_or_continue_for3 =>
    rename_i h; rcases h with rfl | rfl
    · exact det_skip_for3
    · exact det_continue_for3
  | step_return_0 => apply det_return_none; assumption
  | step_return_1 => exact det_return_some
  | step_return_2 => apply det_val_return <;> assumption
  | step_skip_call => apply det_skip_call <;> assumption
  | step_switch => exact det_switch
  | step_expr_switch => apply det_val_switch; assumption
  | step_skip_break_switch =>
    rename_i h; rcases h with rfl | rfl
    · exact det_skip_switch
    · exact det_break_switch
  | step_continue_switch => exact det_continue_switch
  | step_label => exact det_label
  | step_goto => apply det_goto; assumption
  | step_returnstate => exact det_returnstate
  | step_internal_function f args k m e ma mb nr alloc bind =>
    refine ⟨.inr (.step_internal_function f args k m e ma mb nr alloc bind), ?_⟩
    rintro t y (a | a)
    · cases a
    cases a with
    | step_internal_function _ _ _ _ _ _ _ _ alloc' bind' =>
      obtain ⟨rfl,rfl⟩ := allocVariables_det alloc alloc'
      rw [bind_unique bind bind']
      exact ⟨rfl,rfl⟩
  | step_external_function ef ts ty cc args k m v _ mf h =>
    refine ⟨.inr (.step_external_function ef ts ty cc args k m v E0 mf h), ?_⟩
    rintro t y (a | a)
    · cases a
    cases a with
    | step_external_function =>
      rename_i other
      obtain ⟨rfl,rfl,rfl⟩ := external_unique ext h other
      exact ⟨rfl,rfl⟩

theorem expr_unique (ext : ExternalCallDetermAt S g) (a : Cstrategy.Estep S g s E0 x)
    (ok : x ≠ .Stuckstate) : DetStep S g s E0 x := by
  refine ⟨.inl a, ?_⟩
  intro t y other
  cases a with
  | step_expr _ r _ _ _ _ _ eval nv ty =>
    subst ty
    exact (det_expr_simple eval.isSimple (by cases r <;> simp_all) eval).2 t y other
  | step_seqand_true => rename_i ctx r b; exact (det_seqand_true ctx r b).2 t y other
  | step_seqand_false => rename_i ctx r b; exact (det_seqand_false ctx r b).2 t y other
  | step_seqor_true => rename_i ctx r b; exact (det_seqor_true ctx r b).2 t y other
  | step_seqor_false => rename_i ctx r b; exact (det_seqor_false ctx r b).2 t y other
  | step_condition => rename_i ctx r b; exact (det_condition ctx r b).2 t y other
  | step_comma => rename_i ctx r ty; exact (det_comma ctx r ty).2 t y other
  | step_paren => rename_i ctx r cast; exact (det_paren ctx r cast).2 t y other
  | step_call =>
    rename_i ctx cls r args fn ty
    exact (det_call ctx cls r args fn ty).2 t y other
  | step_builtin _ _ ef ts rs ty _ _ _ _ _ _ _ ctx args call =>
    cases step_ctx_inv (a := .Ebuiltin ef ts rs ty) ctx args.isSimpleList other with
    | builtin =>
      rename_i args' call'
      obtain rfl := evalSimpleList_deterministic args args'
      obtain ⟨rfl,rfl,rfl⟩ := external_unique ext call call'
      exact ⟨rfl,rfl⟩
  | step_rvalof_volatile _ _ l ty _ _ _ _ _ _ _ _ ctx left load eq vol =>
    subst ty
    cases step_ctx_inv (a := .Evalof l l.typeof) ctx ⟨left.isSimple,vol⟩ other with
    | rvalof_volatile _ _ _ _ _ _ _ left' load' _ _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain ⟨rfl,rfl⟩ := read_unique load load'
      exact ⟨rfl,rfl⟩
  | step_assign _ _ l r ty _ _ _ _ _ _ _ _ _ _ _ ctx left right cast put _ =>
    cases step_ctx_inv (a := .Eassign l r ty) ctx ⟨left.isSimple,right.isSimple⟩ other with
    | assign _ _ _ _ _ _ _ _ _ _ _ left' right' cast' put' _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain rfl := evalSimpleRvalue_deterministic right right'
      rw [cast] at cast'; cases cast'
      obtain ⟨rfl,rfl,rfl⟩ := write_unique put put'
      exact ⟨rfl,rfl⟩
  | step_assignop_stuck | step_postincr_stuck => contradiction
  | step_assignop _ _ op l r tr ty _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ ctx left load right bin cast put _ traces =>
    obtain ⟨rfl,rfl⟩ := List.append_eq_nil_iff.mp traces.symm
    cases step_ctx_inv (a := .Eassignop op l r tr ty) ctx ⟨left.isSimple,right.isSimple⟩ other with
    | assignop _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ left' load' right' bin' cast' put' _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain ⟨rfl,rfl⟩ := read_unique load load'
      obtain rfl := evalSimpleRvalue_deterministic right right'
      rw [bin] at bin'; cases bin'
      rw [cast] at cast'; cases cast'
      obtain ⟨rfl,rfl,rfl⟩ := write_unique put put'
      exact ⟨rfl,rfl⟩
    | assignop_stuck _ _ _ _ _ _ _ _ _ _ _ left' load' right' stuck _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain ⟨rfl,rfl⟩ := read_unique load load'
      obtain rfl := evalSimpleRvalue_deterministic right right'
      simp only [bin,cast] at stuck
      exact (stuck _ _ _ put).elim
  | step_postincr _ _ op l ty _ _ _ _ _ _ _ _ _ _ _ _ _ _ ctx left load inc cast put eq traces =>
    obtain ⟨rfl,rfl⟩ := List.append_eq_nil_iff.mp traces.symm
    subst ty
    cases step_ctx_inv (a := .Epostincr op l l.typeof) ctx left.isSimple other with
    | postincr _ _ _ _ _ _ _ _ _ _ _ _ _ left' load' inc' cast' put' _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain ⟨rfl,rfl⟩ := read_unique load load'
      rw [inc] at inc'; cases inc'
      rw [cast] at cast'; cases cast'
      obtain ⟨rfl,rfl,rfl⟩ := write_unique put put'
      exact ⟨rfl,rfl⟩
    | postincr_stuck _ _ _ _ _ _ _ _ left' load' stuck _ =>
      obtain ⟨rfl,rfl,rfl⟩ := evalSimpleLvalue_deterministic left left'
      obtain ⟨rfl,rfl⟩ := read_unique load load'
      simp only [inc,cast] at stuck
      exact (stuck _ _ _ put).elim

inductive MustReturn (S : ExtSpec) (g : CGenv) (v : Val) (m : Mem) : CState → Prop
  | returned : MustReturn S g v m (.Returnstate v .Kstop m)
  | advance {a b} : DetStep S g a E0 b → MustReturn S g v m b → MustReturn S g v m a

theorem silent_total (ext : ExternalCallDetermAt S g) {v m}
    (path : Smallstep.Star (Cstrategy.Step S g) s t x)
    (silent : t = E0) (final : x = .Returnstate v .Kstop m) :
    MustReturn S g v m s := by
  induction path with
  | refl => rw [final]; exact .returned
  | step step rest ih =>
    obtain ⟨rfl,rfl⟩ := List.append_eq_nil_iff.mp silent
    have tail := ih rfl final
    refine .advance ?_ tail
    rcases step with a | a
    · refine expr_unique ext a ?_
      intro stuck
      subst_vars
      cases tail with
      | advance h => rcases h.1 with h | h <;> cases h
    · exact stmt_unique ext a

theorem call_total {p : CsyntaxProgram} {m fd args mf v}
    (env : S.ReceptiveDeterminate)
    (call : EvalFuncall S (globalenvC p) m fd args E0 mf v) :
    MustReturn S (globalenvC p) v mf (.Callstate fd args .Kstop m) :=
  silent_total (env.determAt (Genv.globalenv_toSenv_wf p.toProgram))
    (eval_funcall_to_steps call .Kstop rfl) rfl rfl

end Mini.Strategy
