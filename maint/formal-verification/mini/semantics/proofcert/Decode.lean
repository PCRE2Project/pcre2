import Emit
open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1800000
set_option maxRecDepth 5000

abbrev offsetStmt (rhs : Expr) :=
  Statement.Sdo (.Eassign (.Ederef (readVar 51 sizePtr) T3) rhs T3)
abbrev kindStmt (k : I32) := Statement.Sdo (.Eassign (.Evar 38 T7) (intConst k) T7)
abbrev classify := firstStmt scanTail
abbrev loopTest := Expr.Ebinop .Olt ix (readVar 50 T3) T7
abbrev scanBody := Statement.Ssequence (offsetStmt ix)
  (.Ssequence readNext (.Ssequence (kindStmt 4) scanTail))
abbrev scanLoop := Statement.Swhile loopTest scanBody

structure Cursor (a : PassArgs) (m₀ m : Mem) (w : List I32) (i : Nat) : Prop
    extends Core a m₀ m w where
  count : Read64 m a.used w.length
  idx : AtIndex m₀.nextblock m i

structure Got (a : PassArgs) (m₀ m : Mem) (w : List I32) (i o : Nat) (x : I32) : Prop
    extends Cursor a m₀ m w i where
  off : Read64 m a.off o
  norm : UnitValue x
  unit : m.load unitChunk (m₀.nextblock+9) 0 = some (.Vint x)

abbrev KVal (j : Nat) (m : Mem) (k : I32) := m.load .Mint32 (j+10) 0 = some (.Vint k)
variable {S : ExtSpec} {a : PassArgs} {m₀ m m' : Mem} {w : List I32}
  {i o : Nat} {x k : I32}

theorem Cursor.localI (h : Cursor a m₀ m w i) :
    localVal (scanEnv m₀.nextblock) m 47 T3 .Mint64 (.Vlong (word i)) :=
  ⟨m₀.nextblock+8,by getLocal,h.idx⟩

theorem Got.localC (h : Got a m₀ m w i o x) :
    localVal (scanEnv m₀.nextblock) m 39 unitTy unitChunk (.Vint x) :=
  ⟨m₀.nextblock+9,by getLocal,h.unit⟩

theorem Cursor.guard (h : Cursor a m₀ m w i) (le : i ≤ a.glob.length) :
    EvalExpression S globals (scanEnv m₀.nextblock) m loopTest E0 m
      (Val.ofBool (decide (i < a.glob.length))) := by
  have cmp : Wrd.ltu (word i) (word a.glob.length) = decide (i < a.glob.length) := by
    simp only [Wrd.ltu,Wrd.unsigned,word_nat h.pre.length,
      word_nat (Nat.lt_of_le_of_lt le h.pre.length),Int.ofNat_lt]
  rw [← cmp]
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.localI.read rfl rfl)
    (h.length.read rfl rfl) rfl) ?_
  pureExpr

theorem Core.setOff {rhs : Expr} (h : Core a m₀ m w)
    (val : EvalSimpleRvalue globals (scanEnv m₀.nextblock) m rhs (.Vlong (word i)))
    (ty : rhs.typeof = T3)
    (pure : EvalExpr S globals (scanEnv m₀.nextblock) m .RV rhs E0 m rhs) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m (offsetStmt rhs) E0 mf .normal ∧
      Core a m₀ mf w ∧ Read64 mf a.off i ∧
      m.store .Mint64 a.off 0 (.Vlong (word i)) = some mf := by
  obtain ⟨mf,hs⟩ := writable_store h.current.offWrite (.Vlong (word i))
  refine ⟨mf, simpleAssign (.esl_deref _ T3 _ _ (h.offset.read rfl rfl)) val
    (by rw [ty]; rfl) rfl rfl hs ?_ pure, h.countStore (.inr rfl) hs,
    Mem.load_store_same h.pre.offPos hs,hs⟩
  pureExpr

theorem Cursor.read (S : ExtSpec) (h : Cursor a m₀ m w i) (off : Read64 m a.off o)
    (hi : i < a.glob.length) (eq : a.glob[i] = x) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m readNext E0 mf .normal ∧
      Got a m₀ mf w (i+1) o x ∧ (∀ k, KVal m₀.nextblock m k → KVal m₀.nextblock mf k) := by
  obtain ⟨p,pat,old,_,_,_,fit,input,norm⟩ := h.pre.input i hi
  obtain ⟨_,_,_,_,_,_,_,_,ownI,ownC,_⟩ := h.stack
  have oldU := h.pre.usedOld
  have oldO := h.pre.offOld
  have posI : 1 ≤ m₀.nextblock+8 := by blockArith
  have posC : 1 ≤ m₀.nextblock+9 := by blockArith
  obtain ⟨m₁,hs⟩ := writable_store (ownI.writable (ch := .Mint64) rfl) (.Vlong (word (i+1)))
  have h₁ := h.localStore (by blockArith) hs
  obtain ⟨mf,ht⟩ := writable_store ((ownC.store hs).writable (ch := unitChunk) rfl) (.Vint x)
  have h₂ := h₁.localStore (by blockArith) ht
  have pi := h₁.pattern
  rw [pat] at pi
  have ip : m₁.load unitChunk p (byteAt i) = some (.Vint x) := by
    obtain ⟨q,pat',_,_,_,_,_,read,_⟩ := h₁.current.input i hi
    rw [pat,Option.some.injEq] at pat'
    subst q
    rwa [eq] at read
  rw [eq] at norm
  have wi := word_nat (Nat.lt_trans hi h.pre.length)
  have hs' := hs
  rw [show word (i+1) = word i + 1 from BitVec.ofNat_add i 1] at hs'
  have hl := Mem.load_store_same posC ht
  rw [show Val.loadResult unitChunk (.Vint x) = .Vint x from norm] at hl
  refine ⟨mf,read_next (by getLocal) (by getLocal) h.idx hs' pi (by rwa [wi])
    (by rwa [wi]) norm ht,⟨⟨h₂,?_,?_⟩,?_,norm,hl⟩,?_⟩
  · exact Mem.load_store_other posC ht (Mem.load_store_other posI hs h.count
      (.inl (by blockArith))) (.inl (by blockArith))
  · exact Mem.load_store_other posC ht (Mem.load_store_same posI hs) (.inl (by blockArith))
  · exact Mem.load_store_other posC ht (Mem.load_store_other posI hs off
      (.inl (by blockArith))) (.inl (by blockArith))
  · intro k hk
    exact Mem.load_store_other posC ht (Mem.load_store_other posI hs hk
      (.inl (by blockArith))) (.inl (by blockArith))

theorem Got.setKind (S : ExtSpec) (h : Got a m₀ m w i o x) (k : I32) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m (kindStmt k) E0 mf .normal ∧
      Got a m₀ mf w i o x ∧ KVal m₀.nextblock mf k := by
  obtain ⟨_,_,_,_,_,_,_,_,_,_,own,_⟩ := h.stack
  have hu := h.pre.usedOld
  have ho := h.pre.offOld
  have pos : 1 ≤ m₀.nextblock+10 := by blockArith
  obtain ⟨mf,hs⟩ := writable_store (own.writable (ch := .Mint32) rfl) (.Vint k)
  refine ⟨mf,simpleAssign (.esl_var_local _ T7 _ (by getLocal)) (.esr_val (.Vint k) T7)
    rfl rfl rfl hs (.eval_var _ _ _ _) (.eval_val _ _ _ _),
    ⟨⟨h.localStore (by blockArith) hs,Mem.load_store_other pos hs h.count (.inl (by blockArith)),
      Mem.load_store_other pos hs h.idx (.inl (by blockArith))⟩,
      Mem.load_store_other pos hs h.off (.inl (by blockArith)),h.norm,
      Mem.load_store_other pos hs h.unit (.inl (by blockArith))⟩,Mem.load_store_same pos hs⟩

theorem Cursor.beginToken (S : ExtSpec) (h : Cursor a m₀ m w i)
    (hi : i < a.glob.length) (eq : a.glob[i] = x) :
    ∃ m₁ m₂ m₃,
      ExecStmt S globals (scanEnv m₀.nextblock) m (offsetStmt ix) E0 m₁ .normal ∧
      ExecStmt S globals (scanEnv m₀.nextblock) m₁ readNext E0 m₂ .normal ∧
      ExecStmt S globals (scanEnv m₀.nextblock) m₂ (kindStmt 4) E0 m₃ .normal ∧
      Got a m₀ m₃ w (i+1) i x ∧ KVal m₀.nextblock m₃ 4 := by
  obtain ⟨m₁,e₁,h₁,off,hs⟩ := h.setOff (S := S) (i := i) (h.localI.read rfl rfl) rfl
    (by pureExpr)
  have ho := h.pre.offOld
  have cursor : Cursor a m₀ m₁ w i :=
    ⟨h₁,Mem.load_store_other h.pre.offPos hs h.count (.inl h.pre.distinct),
      Mem.load_store_other h.pre.offPos hs h.idx (.inl (by blockArith))⟩
  obtain ⟨m₂,e₂,h₂,_⟩ := cursor.read S off hi eq
  obtain ⟨m₃,e₃,h₃,hk⟩ := h₂.setKind S 4
  exact ⟨m₁,m₂,m₃,e₁,e₂,e₃,h₃,hk⟩

theorem Got.testNo (h : Got a m₀ m w i o x) (ne : x ≠ k) :
    EvalExpression S globals (scanEnv m₀.nextblock) m (testC k) E0 m (.Vint 0) := by
  have test := testUnit (S := S) (ge := globals) h.localC k
  rw [beq_eq_false_iff_ne.mpr ne] at test
  exact test

theorem Got.plain (S : ExtSpec) (h : Got a m₀ m w i o x) (ne : x ≠ 92)
    (lit : KVal m₀.nextblock m 4) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m classify E0 mf .normal ∧
      Got a m₀ mf w i o x ∧ KVal m₀.nextblock mf (nextToken x).kind := by
  by_cases one : x = 63
  · subst x
    obtain ⟨mf,put,h',hk⟩ := h.setKind S 2
    exact ⟨mf,branch (d := false) (h.testNo ne) rfl
      (branch (d := true) (testUnit h.localC 63) rfl put),h',hk⟩
  · by_cases star : x = 42
    · subst x
      obtain ⟨mf,put,h',hk⟩ := h.setKind S 3
      exact ⟨mf,branch (d := false) (h.testNo ne) rfl (branch (d := false) (h.testNo one) rfl
        (branch (d := true) (testUnit h.localC 42) rfl put)),h',hk⟩
    · rw [nextToken,ite_eq_right one,ite_eq_right star]
      exact ⟨m,branch (d := false) (h.testNo ne) rfl (branch (d := false) (h.testNo one) rfl
        (branch (d := false) (h.testNo star) rfl (.exec_Sskip _ _))),h,lit⟩

theorem Got.quote (S : ExtSpec) (h : Got a m₀ m w i o 92) (lit : KVal m₀.nextblock m 4)
    (hi : i < a.glob.length) (eq : a.glob[i] = x) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m classify E0 mf .normal ∧
      Got a m₀ mf w (i+1) o x ∧ KVal m₀.nextblock mf Token.literal.kind := by
  have ne : word i ≠ word a.glob.length := by
    intro he
    have he' := congrArg BitVec.toNat he
    rw [word_nat h.pre.length,word_nat (Nat.lt_trans hi h.pre.length)] at he'
    omega
  have cmp : semBinaryOperation globals.genvCenv .Oeq (.Vlong (word i)) T3
      (.Vlong (word a.glob.length)) T3 m = some (.Vint 0) := by
    change some (Val.ofBool (word i == word a.glob.length)) = _
    rw [beq_eq_false_iff_ne.mpr ne]
    rfl
  have test : EvalExpression S globals (scanEnv m₀.nextblock) m
      (.Ebinop .Oeq ix (readVar 50 T3) T7) E0 m (.Vint 0) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.localI.read rfl rfl)
      (h.length.read rfl rfl) cmp) ?_
    pureExpr
  obtain ⟨mf,read,h',keep⟩ := h.read S h.off hi eq
  exact ⟨mf,branch (d := true) (testUnit h.localC 92) rfl
    (seq (branch (d := false) test rfl (.exec_Sskip _ _)) read),h',keep _ lit⟩

end Mini
