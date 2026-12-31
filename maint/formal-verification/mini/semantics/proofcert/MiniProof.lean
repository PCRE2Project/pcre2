import Program
import SafeCompCert.CsemDirect.Bigstep.ToSteps
import CompCert.Common.MemoryAllocProof

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini

set_option maxHeartbeats 1200000
set_option maxRecDepth 4000

abbrev unitTy := (fn_fragment.fnParams[1]!).2
abbrev ptrTy := CType.Tpointer unitTy noattr
abbrev sizePtr := CType.Tpointer T3 noattr

def localVal (e : CEnv) (m : Mem) (x : Ident) (ty : CType) (ch : MemoryChunk) (v : Val) :=
  ∃ b, e.get x = some (b, ty) ∧ m.load ch b 0 = some v

abbrev readVar (x : Ident) (ty : CType) := Expr.Evalof (.Evar x ty) ty
abbrev intConst (v : I32) := Expr.Eval (.Vint v) T7
abbrev ret (v : I32) := Outcome.return (some (.Vint v, T7))

variable {S : ExtSpec} {ge : CGenv} {e : CEnv} {m m' : Mem}
  {x : Ident} {ty : CType} {ch : MemoryChunk} {v : Val}

theorem localVal.read (h : localVal e m x ty ch v) (ha : accessMode ty = .By_value ch)
    (hn : typeIsVolatile ty = false) :
    EvalSimpleRvalue ge e m (readVar x ty) v := by
  obtain ⟨b, he, hl⟩ := h
  exact .esr_rvalof _ _ _ _ _ _ (.esl_var_local _ _ _ he) rfl hn
    (.deref_loc_value _ _ ha hn hl)

-- A pure expression has no effectful subterms to reduce.
theorem pureBin {a b : Expr} {op : BinaryOperation}
    (h : EvalExpr S ge e m .RV a E0 m a) (k : EvalExpr S ge e m .RV b E0 m b) :
    EvalExpr S ge e m .RV (.Ebinop op a b ty) E0 m (.Ebinop op a b ty) :=
  .eval_binop _ _ _ E0 _ _ _ E0 _ _ _ _ h k

macro "pureExpr" : tactic =>
  `(tactic| repeat' first
    | apply EvalExpr.eval_val
    | apply EvalExpr.eval_var
    | apply EvalExpr.eval_sizeof
    | apply EvalExpr.eval_deref
    | apply EvalExpr.eval_cast
    | refine EvalExpr.eval_valof _ _ _ _ _ _ _ rfl ?_
    | apply pureBin)

theorem pureValue {a : Expr} (h : EvalSimpleRvalue ge e m a v)
    (h' : EvalExpr S ge e m .RV a E0 m a) : EvalExpression S ge e m a E0 m v :=
  .eval_expression_intro _ _ _ _ _ _ _ h' h

theorem seq {a b : Statement} {out : Outcome} {mid : Mem}
    (h : ExecStmt S ge e m a E0 mid .normal) (k : ExecStmt S ge e mid b E0 m' out) :
    ExecStmt S ge e m (.Ssequence a b) E0 m' out :=
  .exec_Sseq_1 _ _ _ _ E0 _ E0 _ _ h k

theorem branch {a : Expr} {b c : Statement} {out : Outcome} {mid : Mem} {d : Bool}
    (h : EvalExpression S ge e m a E0 mid v) (hb : boolVal v a.typeof mid = some d)
    (k : ExecStmt S ge e mid (if d then b else c) E0 m' out) :
    ExecStmt S ge e m (.Sifthenelse a b c) E0 m' out :=
  .exec_Sifthenelse _ _ _ _ _ E0 _ _ E0 _ _ _ h hb k

theorem returnInt (n : I32) :
    ExecStmt S ge e m (.Sreturn (some (intConst n))) E0 m (ret n) :=
  .exec_Sreturn_some _ _ _ _ _ _ (pureValue (.esr_val _ _) (.eval_val _ _ _ _))

abbrev usedExpr := Expr.Evalof (.Ederef (readVar 44 sizePtr) T3) T3
abbrev fullExpr := Expr.Ebinop .Ogt (readVar 46 T3)
  (.Ebinop .Osub (readVar 43 T3) usedExpr T3) T7

structure Count (e : CEnv) (m : Mem) (p : Block) (o : Ptrofs) (u l n : I64) : Prop where
  limit : localVal e m 43 T3 .Mint64 (.Vlong l)
  count : localVal e m 46 T3 .Mint64 (.Vlong n)
  used : localVal e m 44 sizePtr .Mint64 (.Vptr p o)
  load : m.load .Mint64 p (Ptrofs.unsigned o) = some (.Vlong u)
  valid : u.toNat ≤ l.toNat

variable {p : Block} {o : Ptrofs} {u l n : I64}

theorem Count.deref (h : Count e m p o u l n) :
    EvalSimpleRvalue ge e m usedExpr (.Vlong u) :=
  .esr_rvalof _ _ _ _ _ _ (.esl_deref _ _ _ _ (h.used.read rfl rfl))
    rfl rfl (.deref_loc_value .Mint64 _ rfl rfl h.load)

theorem Count.guard (h : Count e m p o u l n) :
    EvalExpression S ge e m fullExpr E0 m
      (Val.ofBool (decide (l.toNat < u.toNat + n.toNat))) := by
  have cmp : Wrd.ltu (l - u) n = decide (l.toNat < u.toNat + n.toNat) := by
    have hv := h.valid
    simp only [Wrd.ltu, Wrd.unsigned, BitVec.toNat_sub_of_le (BitVec.le_def.mpr hv)]
    apply Bool.eq_iff_iff.mpr
    simp only [decide_eq_true_eq]
    omega
  rw [← cmp]
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.count.read rfl rfl)
    (.esr_binop _ _ _ _ _ _ (.Vlong (l - u)) (h.limit.read rfl rfl) h.deref rfl) rfl) ?_
  pureExpr

theorem append_reject (S : ExtSpec) (ge : CGenv) (h : Count e m p o u l n)
    (full : l.toNat < u.toNat + n.toNat) :
    ExecStmt S ge e m fn_append.fnBody E0 m (ret 0) := by
  have hg := h.guard (ge := ge) (S := S)
  rw [decide_eq_true full] at hg
  refine .exec_Sseq_2 _ _ _ _ _ _ _ ?_ (by intro contra; cases contra)
  exact branch (d := true) hg rfl (returnInt 0)

#print axioms append_reject

abbrev nonnullExpr := Expr.Ebinop .One (readVar 42 ptrTy) (.Ecast (intConst 0) T1) T7
abbrev updateExpr := Expr.Eassignop .Oadd (.Ederef (readVar 44 sizePtr) T3) (readVar 46 T3) T3 T3

theorem Count.update (h : Count e m p o u l n)
    (hs : m.store .Mint64 p (Ptrofs.unsigned o) (.Vlong (u + n)) = some m') :
    ExecStmt S ge e m (.Sdo updateExpr) E0 m' .normal := by
  refine .exec_Sdo _ _ _ _ _ (.Vlong (u + n)) (.eval_expression_intro _ _ _ _ _ _ _
    (.eval_assignop _ _ _ _ _ _ _ E0 m (.Ederef (readVar 44 sizePtr) T3)
      E0 m (readVar 46 T3) p o .Full (.Vlong u) (.Vlong n)
      (.Vlong (u + n)) (.Vlong (u + n)) _ E0 E0 m' ?_ ?_
      (.esl_deref _ _ _ _ (h.used.read rfl rfl))
      (.deref_loc_value .Mint64 _ rfl rfl h.load)
      (h.count.read rfl rfl) rfl rfl (.assign_loc_value _ .Mint64 _ rfl rfl hs) rfl)
    (.esr_val _ _))
  all_goals pureExpr

theorem append_query (S : ExtSpec) (ge : CGenv) (h : Count e m p o u l n)
    (buf : localVal e m 42 ptrTy .Mint64 (.Vlong 0))
    (fit : u.toNat + n.toNat ≤ l.toNat)
    (pos : 1 ≤ p) (hw : m.validAccess .Mint64 p (Ptrofs.unsigned o) .Writable = true) :
    ∃ mf, ExecStmt S ge e m fn_append.fnBody E0 mf (ret 1) ∧
      m.store .Mint64 p (Ptrofs.unsigned o) (.Vlong (u + n)) = some mf ∧
      mf.load .Mint64 p (Ptrofs.unsigned o) = some (.Vlong (u + n)) ∧
      (u + n).toNat = u.toNat + n.toNat := by
  have hg := h.guard (ge := ge) (S := S)
  rw [decide_eq_false (Nat.not_lt.mpr fit)] at hg
  have hb : EvalExpression S ge e m nonnullExpr E0 m (.Vint 0) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (buf.read rfl rfl)
      (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) rfl) ?_
    pureExpr
  obtain ⟨mf, hs⟩ : ∃ mf, m.store .Mint64 p (Ptrofs.unsigned o) (.Vlong (u + n)) = some mf :=
    by simp [Mem.store, hw]
  refine ⟨mf, ?_, hs, Mem.load_store_same pos hs, ?_⟩
  · exact seq (branch (d := false) hg rfl (.exec_Sskip _ _))
      (seq (branch (d := false) hb rfl (.exec_Sskip _ _)) (seq (h.update hs) (returnInt 1)))
  · rw [BitVec.toNat_add, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt fit l.isLt)]

#print axioms append_query

abbrev unitChunk : MemoryChunk :=
  match accessMode unitTy with
  | .By_value c => c
  | _ => .Mbool

def UnitValue (x : I32) := Val.loadResult unitChunk (.Vint x) = .Vint x

theorem UnitValue.cast {x : I32} (h : UnitValue x) (m : Mem) :
    semCast (.Vint x) unitTy unitTy m = some (.Vint x) :=
  congrArg some h

theorem UnitValue.fromInt {x : I32} (h : UnitValue x) (m : Mem) :
    semCast (.Vint x) T7 unitTy m = some (.Vint x) :=
  congrArg some h

def Apart (e : CEnv) (id : Ident) (b : Block) :=
  ∀ a t, e.get id = some (a, t) → a ≠ b

theorem localVal.after {b : Block} {z : Int} {a : MemoryChunk} {w : Val}
    (h : localVal e m x ty ch v) (pos : 1 ≤ b) (sep : Apart e x b)
    (hs : m.store a b z w = some m') : localVal e m' x ty ch v := by
  obtain ⟨c, he, hl⟩ := h
  exact ⟨c, he, Mem.load_store_other pos hs hl (.inl (sep c ty he))⟩

theorem writable_after {b q : Block} {z r : Int} {a : MemoryChunk} {w : Val}
    (h : m.validAccess ch q r .Writable = true)
    (hs : m.store a b z w = some m') : m'.validAccess ch q r .Writable = true := by
  unfold Mem.validAccess
  rw [Mem.rangePerm_store hs]
  exact h

theorem writable_store {b : Block} {z : Int}
    (h : m.validAccess ch b z .Writable = true) (w : Val) :
    ∃ m', m.store ch b z w = some m' := by simp [Mem.store, h]

theorem simpleAssign {l r : Expr} {b : Block} {ofs : Ptrofs} {w : Val}
    (hl : EvalSimpleLvalue ge e m l b ofs .Full) (hr : EvalSimpleRvalue ge e m r v)
    (cast : semCast v r.typeof l.typeof m = some w)
    (ha : accessMode l.typeof = .By_value ch) (hn : typeIsVolatile l.typeof = false)
    (hs : m.store ch b (Ptrofs.unsigned ofs) w = some m')
    (pl : EvalExpr S ge e m .LV l E0 m l) (pr : EvalExpr S ge e m .RV r E0 m r) :
    ExecStmt S ge e m (.Sdo (.Eassign l r l.typeof)) E0 m' .normal :=
  .exec_Sdo _ _ _ _ _ w (.eval_expression_intro _ _ _ _ _ _ _
    (.eval_assign _ _ _ _ _ E0 _ _ E0 _ _ _ _ _ _ _ _ E0 _ pl pr hl hr cast
      (.assign_loc_value _ _ _ ha hn hs) rfl) (.esr_val _ _))

inductive Writes (b : Block) : Mem → Int → List I32 → Mem → Prop
  | nil (m z) : Writes b m z [] m
  | cons {m m₁ m₂ z x xs} :
      m.store unitChunk b z (.Vint x) = some m₁ →
      Writes b m₁ (z + unitChunk.size) xs m₂ → Writes b m z (x :: xs) m₂

theorem Writes.preserves {b : Block} {z r : Int} {a : Block} {xs : List I32}
    (h : Writes b m z xs m') (pos : 1 ≤ b) (hl : m.load ch a r = some v)
    (sep : a ≠ b ∨ r + ch.size ≤ z ∨ z + xs.length * unitChunk.size ≤ r) :
    m'.load ch a r = some v := by
  have size : 0 < unitChunk.size := by decide
  induction h with
  | nil => exact hl
  | @cons m m₁ m₂ z x xs hs _ ih =>
    rw [List.length_cons, Int.natCast_add, Int.natCast_one, Int.add_mul, Int.one_mul] at sep
    have nn := Int.mul_nonneg (Int.natCast_nonneg xs.length) (Int.le_of_lt size)
    rcases sep with ne | sep
    · exact ih (Mem.load_store_other pos hs hl (.inl ne)) (.inl ne)
    · exact ih (Mem.load_store_other pos hs hl (.inr (by omega))) (.inr (by omega))

theorem Writes.readback {b : Block} {z : Int} {xs : List I32}
    (h : Writes b m z xs m') (pos : 1 ≤ b) (norm : ∀ x ∈ xs, UnitValue x)
    (i : Nat) (hi : i < xs.length) :
    m'.load unitChunk b (z + i * unitChunk.size) = some (.Vint xs[i]) := by
  induction h generalizing i with
  | nil => simp at hi
  | @cons m m₁ m₂ z x xs hs rest ih =>
    cases i with
    | zero =>
      simp only [Int.natCast_zero, Int.zero_mul, Int.add_zero, List.getElem_cons_zero]
      have hl := Mem.load_store_same pos hs
      rw [show Val.loadResult unitChunk (.Vint x) = .Vint x from norm x (by simp)] at hl
      exact rest.preserves pos hl (.inr (.inl (Int.le_refl _)))
    | succ i =>
      have hi' := Nat.lt_of_succ_lt_succ hi
      rw [List.getElem_cons_succ, Int.natCast_succ, Int.add_mul, Int.one_mul,
          show z + (↑i * unitChunk.size + unitChunk.size) =
            z + unitChunk.size + ↑i * unitChunk.size by omega]
      exact ih (fun x hx => norm x (by simp [hx])) i hi'
end Mini
