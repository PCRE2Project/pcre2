import Loop
open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 2000000
set_option maxRecDepth 5000

abbrev clearUsed := Statement.Sdo (.Eassign (.Ederef (readVar 44 sizePtr) T3) (intConst 0) T3)
abbrev clearIndex := Statement.Sdo (.Eassign (.Evar 47 T3) (intConst 0) T3)

variable {a : PassArgs} {m₀ m : Mem} {w : List I32}

theorem Core.initialize (S : ExtSpec) (h : Core a m₀ m w) (cnt : Read64 m a.used w.length) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m clearIndex E0 mf .normal ∧
      Cursor a m₀ mf w 0 := by
  obtain ⟨_,_,_,_,_,_,_,_,own,_⟩ := h.stack
  have pos : 1 ≤ m₀.nextblock+8 := by blockArith
  have hu := h.pre.usedOld
  obtain ⟨mf,hs⟩ := writable_store (own.writable (ch := .Mint64) rfl) (.Vlong 0)
  exact ⟨mf,simpleAssign (.esl_var_local _ T3 _ (by getLocal)) (.esr_val (.Vint 0) T7)
    rfl rfl rfl hs (.eval_var _ _ _ _) (.eval_val _ _ _ _),
    ⟨h.localStore (by blockArith) hs,Mem.load_store_other pos hs cnt (.inl (by blockArith)),
      Mem.load_store_same pos hs⟩⟩

theorem Core.zero (S : ExtSpec) (h : Core a m₀ m [])
    (data : FragmentData m₀.nextblock m [92,65]) :
    ∃ m₁ m₂, ExecStmt S globals (scanEnv m₀.nextblock) m clearUsed E0 m₁ .normal ∧
      ExecStmt S globals (scanEnv m₀.nextblock) m₁ (offsetStmt (intConst 0)) E0 m₂ .normal ∧
      Core a m₀ m₂ [] ∧ Read64 m₂ a.used 0 ∧ Read64 m₂ a.off 0 ∧
      FragmentData m₀.nextblock m₂ [92,65] := by
  obtain ⟨m₁,hs⟩ := writable_store h.current.usedWrite (.Vlong 0)
  have h₁ := h.countStore (.inl rfl) hs
  obtain ⟨m₂,ht⟩ := writable_store h₁.current.offWrite (.Vlong 0)
  have pre := h.pre
  refine ⟨m₁,m₂,simpleAssign (.esl_deref _ T3 _ _ (h.used.read rfl rfl))
    (.esr_val (.Vint 0) T7) rfl rfl rfl hs ?_ (.eval_val _ _ _ _),
    simpleAssign (.esl_deref _ T3 _ _ (h₁.offset.read rfl rfl)) (.esr_val (.Vint 0) T7)
      rfl rfl rfl ht ?_ (.eval_val _ _ _ _), h₁.countStore (.inr rfl) ht,
    Mem.load_store_other pre.offPos ht (Mem.load_store_same pre.usedPos hs) (.inl pre.distinct),
    Mem.load_store_same pre.offPos ht,
    (data.store pre.usedPos pre.usedOld hs).store pre.offPos pre.offOld ht⟩
  all_goals pureExpr

theorem scan_body (S : ExtSpec) (h : Core a m₀ m []) :
    let r := scanSpec a.limit a.glob
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m fn_scan.fnBody E0 mf (ret r.rc) ∧
      Done a m₀ mf r := by
  obtain ⟨m₁,e₁,h₁,data,_⟩ := h.emit (anchorArgs S _ _ .start)
  obtain ⟨m₂,m₃,e₂,e₃,h₃,cnt,off,ready⟩ := h₁.zero S data
  obtain ⟨m₄,e₄,h₄,cnt',keep⟩ := h₃.add S cnt ready
  dsimp only [scanSpec]
  split <;> rename_i fit
  · change ([] : List I32).length + ([92,65] : List I32).length ≤ a.limit at fit
    simp only [acc,ite_eq_left fit] at e₄ h₄ cnt'
    obtain ⟨m₅,e₅,cursor⟩ := h₄.initialize S cnt'
    obtain ⟨mf,run,done⟩ := (runLoop S a.glob cursor ⟨Nat.zero_add _,rfl⟩).seq
    exact ⟨mf,seq e₁ (seq e₂ (seq e₃ (seq e₄ (seq e₅ run)))),done⟩
  · change ¬ ([] : List I32).length + ([92,65] : List I32).length ≤ a.limit at fit
    simp only [acc,ite_eq_right fit] at e₄ h₄ cnt'
    have off' := keep h₃.current.offOld h.pre.distinct.symm h.pre.dstOff off
    exact ⟨m₄,seq e₁ (seq e₂ (seq e₃
      (.exec_Sseq_2 _ _ _ _ _ _ _ e₄ (by intro contra; cases contra)))),⟨h₄,cnt',off'⟩⟩

theorem scan_call : ScanTheorem := by
  intro S a m₀ pre
  obtain ⟨ma,mb,alloc,bind,h⟩ := Core.begin a pre
  obtain ⟨mc,run,done⟩ := scan_body S h
  have hp := Nat.le_trans pre.usedPos (Nat.le_of_lt pre.usedOld)
  obtain ⟨mf,free,leave⟩ := releaseScan hp done.stack
  refine ⟨mf,.eval_funcall_internal _ _ _ _ _ _ _ _ _ _ _ ?_ alloc bind run ?_ free,
    ⟨done.finish pre leave,leave.read pre.usedOld done.count,leave.read pre.offOld done.offset⟩⟩
  · repeat' first | exact .list_norepet_nil | refine .list_norepet_cons _ _ (by decide) ?_
  · exact ⟨(by intro contra; cases contra),rfl⟩

#print axioms scan_call
end Mini
