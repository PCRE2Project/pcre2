import Copy
import Fragment

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1000000
set_option maxRecDepth 4000

-- Select continuations from the imported statements, not from a model of
-- the caller. Skipping a statement here does not prove its execution.
def after : Nat → Statement → Statement
  | 0, s => s
  | j+1, .Ssequence _ s => after j s
  | _, _ => .Sbreak

def firstStmt : Statement → Statement
  | .Ssequence s _ => s
  | _ => .Sbreak

abbrev apiDecision := after 2 fn_pcre2_mini_convert.fnBody
abbrev apiFinish := after 6 fn_pcre2_mini_convert.fnBody

def scanTail : Statement :=
  match firstStmt (after 5 fn_scan.fnBody) with
  | .Swhile _ body => after 3 body
  | _ => .Sbreak

variable {e : CEnv} {m : Mem} {q b : Block} {o : Ptrofs} {rc : I32}
  {S : ExtSpec} {ge : CGenv} {s : Statement} {out : Outcome}

theorem early {x y : Statement} (h : ExecStmt S ge e m x E0 m out) (hn : out ≠ .normal) :
    ExecStmt S ge e m (.Ssequence x y) E0 m out :=
  .exec_Sseq_2 _ _ _ _ _ _ _ h hn

theorem dangling (S : ExtSpec) (ge : CGenv) (length : I64)
    (hc : localVal e m 39 unitTy unitChunk (.Vint 92))
    (hi : localVal e m 47 T3 .Mint64 (.Vlong length))
    (hl : localVal e m 50 T3 .Mint64 (.Vlong length)) :
    ExecStmt S ge e m scanTail E0 m (ret 1) := by
  have eq : EvalExpression S ge e m (.Ebinop .Oeq ix (readVar 50 T3) T7) E0 m (.Vint 1) := by
    have cmp : semBinaryOperation ge.genvCenv .Oeq (.Vlong length) T3 (.Vlong length) T3 m =
        some (.Vint 1) := by
      change some (Val.ofBool (length == length)) = _
      rw [BEq.rfl]
      rfl
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (hi.read rfl rfl) (hl.read rfl rfl) cmp) ?_
    pureExpr
  refine early (branch (d := true) (testUnit hc 92) rfl ?_) (by intro h; cases h)
  exact early (branch (d := true) eq rfl (returnInt 1)) (by intro h; cases h)

abbrev readPost (i : Expr) := Expr.Evalof (atIndex 49 i) unitTy
abbrev readNext := Statement.Sdo (.Eassign (.Evar 39 unitTy)
  (readPost (.Epostincr .Incr (.Evar 47 T3) T3)) unitTy)

-- In the big-step strategy the postincrement happens before the residual
-- read. Thus the pattern pointer and unit loads must hold in m₁.
theorem read_next {m₁ m₂ : Mem} {p j a : Block} {i : I64} {c : I32}
    (hj : e.get 47 = some (j,T3)) (ha : e.get 39 = some (a,unitTy))
    (hi : m.load .Mint64 j 0 = some (.Vlong i))
    (inc : m.store .Mint64 j 0 (.Vlong (i+1)) = some m₁)
    (pat : localVal e m₁ 49 ptrTy .Mint64 (.Vptr p 0))
    (fit : byteAt i.toNat < 2^64)
    (input : m₁.load unitChunk p (byteAt i.toNat) = some (.Vint c))
    (norm : UnitValue c)
    (put : m₁.store unitChunk a 0 (.Vint c) = some m₂) :
    ExecStmt S ge e m readNext E0 m₂ .normal := by
  have post : EvalExpr S ge e m .RV (.Epostincr .Incr (.Evar 47 T3) T3)
      E0 m₁ (.Eval (.Vlong i) T3) :=
    .eval_postincr _ _ _ _ _ E0 m (.Evar 47 T3) j Ptrofs.zero .Full (.Vlong i)
      (.Vlong (i+1)) (.Vlong (i+1)) _ m₁ E0 E0 (.eval_var _ _ _ _)
      (.esl_var_local _ _ _ hj) (.deref_loc_value .Mint64 _ rfl rfl hi) rfl rfl
      (.assign_loc_value _ .Mint64 _ rfl rfl inc) rfl
  have lv : EvalSimpleLvalue ge e m₁ (atIndex 49 (.Eval (.Vlong i) T3)) p (addr i) .Full :=
    .esl_deref _ _ _ _ (.esr_binop _ _ _ _ _ _ _ (pat.read rfl rfl) (.esr_val _ _) rfl)
  rw [← addr_exact i fit] at input
  refine .exec_Sdo _ _ _ _ _ (.Vint c) (.eval_expression_intro _ _ _ _ _ _ _
    (.eval_assign _ _ _ _ _ E0 m (.Evar 39 unitTy) E0 m₁ (readPost (.Eval (.Vlong i) T3))
      a Ptrofs.zero .Full (.Vint c) (.Vint c) _ E0 m₂ (.eval_var _ _ _ _)
      (.eval_valof _ _ _ _ _ _ _ rfl (.eval_deref _ _ _ _ _ _ _
        (.eval_binop _ _ _ E0 m (readVar 49 ptrTy) _ E0 _ _ _ _ ?_ post)))
      (.esl_var_local _ _ _ ha)
      (.esr_rvalof _ _ _ _ _ _ lv rfl rfl (.deref_loc_value unitChunk _ rfl rfl input))
      (norm.cast m₁) (.assign_loc_value _ unitChunk _ rfl rfl put) rfl)
    (.esr_val _ _))
  pureExpr

structure LastEscape (e : CEnv) (m : Mem) (p q j a k : Block) (i : I64) : Prop where
  posQ : 1 ≤ q
  posJ : 1 ≤ j
  posA : 1 ≤ a
  posK : 1 ≤ k
  pq : p ≠ q
  pj : p ≠ j
  qj : q ≠ j
  qa : q ≠ a
  qk : q ≠ k
  ja : j ≠ a
  jk : j ≠ k
  ak : a ≠ k
  hj : e.get 47 = some (j,T3)
  ha : e.get 39 = some (a,unitTy)
  hk : e.get 38 = some (k,T7)
  offset : localVal e m 51 sizePtr .Mint64 (.Vptr q 0)
  pat : localVal e m 49 ptrTy .Mint64 (.Vptr p 0)
  length : localVal e m 50 T3 .Mint64 (.Vlong (i+1))
  last : (i+1).toNat = i.toNat + 1
  lenSep : ∀ x ∈ [q,j,a,k], Apart e 50 x
  patSep : ∀ x ∈ [q,j], Apart e 49 x
  idx : m.load .Mint64 j 0 = some (.Vlong i)
  fit : byteAt i.toNat < 2^64
  input : m.load unitChunk p (byteAt i.toNat) = some (.Vint 92)
  wq : m.validAccess .Mint64 q 0 .Writable = true
  wj : m.validAccess .Mint64 j 0 .Writable = true
  wa : m.validAccess unitChunk a 0 .Writable = true
  wk : m.validAccess .Mint32 k 0 .Writable = true

theorem scan_escape (S : ExtSpec) (ge : CGenv) {p j a k : Block} {i : I64}
    (h : LastEscape e m p q j a k i) :
    ∃ m₁ m₂ m₃ mf, ExecStmt S ge e m (after 5 fn_scan.fnBody) E0 mf (ret 1) ∧
      m.store .Mint64 q 0 (.Vlong i) = some m₁ ∧
      m₁.store .Mint64 j 0 (.Vlong (i+1)) = some m₂ ∧
      m₂.store unitChunk a 0 (.Vint 92) = some m₃ ∧
      m₃.store .Mint32 k 0 (.Vint 4) = some mf ∧
      mf.load .Mint64 q 0 = some (.Vlong i) := by
  have idx : localVal e m 47 T3 .Mint64 (.Vlong i) := ⟨j,h.hj,h.idx⟩
  have guard : EvalExpression S ge e m (.Ebinop .Olt ix (readVar 50 T3) T7) E0 m (.Vint 1) := by
    have cmp : Wrd.ltu i (i+1) = true := by
      simp only [Wrd.ltu, Wrd.unsigned, h.last, decide_eq_true_eq]
      omega
    have test : semBinaryOperation ge.genvCenv .Olt (.Vlong i) T3 (.Vlong (i+1)) T3 m =
        some (.Vint 1) := by
      change some (Val.ofBool (Wrd.ltu i (i+1))) = _
      rw [cmp]
      rfl
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (idx.read rfl rfl) (h.length.read rfl rfl) test) ?_
    pureExpr
  obtain ⟨m₁, hq⟩ := writable_store h.wq (.Vlong i)
  obtain ⟨m₂, hj⟩ := writable_store (writable_after h.wj hq) (.Vlong (i+1))
  obtain ⟨m₃, ha⟩ := writable_store (writable_after (writable_after h.wa hq) hj) (.Vint 92)
  obtain ⟨mf, hk⟩ := writable_store
    (writable_after (writable_after (writable_after h.wk hq) hj) ha) (.Vint 4)
  have pat := (h.pat.after h.posQ (h.patSep q (by simp)) hq).after h.posJ
    (h.patSep j (by simp)) hj
  have input := Mem.load_store_other h.posJ hj
    (Mem.load_store_other h.posQ hq h.input (.inl h.pq)) (.inl h.pj)
  have hi := Mem.load_store_other h.posQ hq h.idx (.inl h.qj.symm)
  have tail := dangling S ge (i+1)
    (e := e) (m := mf)
    ⟨a,h.ha,Mem.load_store_other h.posK hk (Mem.load_store_same h.posA ha) (.inl h.ak)⟩
    ⟨j,h.hj,Mem.load_store_other h.posK hk
      (Mem.load_store_other h.posA ha (Mem.load_store_same h.posJ hj) (.inl h.ja)) (.inl h.jk)⟩
    ((((h.length.after h.posQ (h.lenSep q (by simp)) hq).after h.posJ
      (h.lenSep j (by simp)) hj).after h.posA (h.lenSep a (by simp)) ha).after h.posK
      (h.lenSep k (by simp)) hk)
  refine ⟨m₁,m₂,m₃,mf,?_,hq,hj,ha,hk,Mem.load_store_other h.posK hk
    (Mem.load_store_other h.posA ha
      (Mem.load_store_other h.posJ hj (Mem.load_store_same h.posQ hq) (.inl h.qj))
        (.inl h.qa)) (.inl h.qk)⟩
  refine .exec_Sseq_2 _ _ _ _ _ _ _ (.exec_Swhile_stop _ _ _ _ E0 _ _ E0 _ _ _ guard rfl
    (seq ?_ (seq (read_next h.hj h.ha hi hj pat h.fit input rfl ha) (seq ?_ tail)))
    (.return _)) (by intro contra; cases contra)
  · refine simpleAssign (.esl_deref _ T3 _ _ (h.offset.read rfl rfl)) (idx.read rfl rfl)
      rfl rfl rfl hq ?_ ?_
    all_goals pureExpr
  · exact simpleAssign (.esl_var_local _ _ _ h.hk) (.esr_val (.Vint 4) T7) rfl rfl rfl hk
      (.eval_var _ _ _ _) (.eval_val _ _ _ _)

abbrev byteLimit : I64 := (BitVec.allOnes 64 / Ptrofs.repr unitChunk.size) - 1
abbrev limitExpr := Expr.Ebinop .Osub
  (.Ebinop .Odiv (.Eval (.Vlong (BitVec.allOnes 64)) T3) (.Esizeof unitTy T3) T3)
  (intConst 1) T3

theorem api_limit (S : ExtSpec) (ge : CGenv) (hq : e.get 43 = some (q,T3))
    (hw : m.validAccess .Mint64 q 0 .Writable = true) :
    ∃ mf, ExecStmt S ge e m (firstStmt fn_pcre2_mini_convert.fnBody) E0 mf .normal ∧
      m.store .Mint64 q 0 (.Vlong byteLimit) = some mf ∧
      byteLimit.toNat = (2^64 - 1) / unitChunk.size.toNat - 1 := by
  obtain ⟨mf, hs⟩ := writable_store hw (.Vlong byteLimit)
  have he : EvalSimpleRvalue ge e m limitExpr (.Vlong byteLimit) :=
    .esr_binop _ _ _ _ _ _ _
      (.esr_binop _ _ _ _ _ _ (.Vlong (Wrd.divu (BitVec.allOnes 64) (Ptrofs.repr unitChunk.size)))
        (.esr_val _ _) (.esr_sizeof _ _) rfl)
      (.esr_val _ _) rfl
  refine ⟨mf, simpleAssign (.esl_var_local _ _ _ hq) he rfl rfl rfl hs
    (.eval_var _ _ _ _) ?_, hs, by decide⟩
  pureExpr

abbrev rcTest (op : BinaryOperation) := Expr.Ebinop op (readVar 56 T7) (intConst 0) T7
abbrev nullTest := Expr.Ebinop .Oeq (readVar 42 ptrTy) (.Ecast (intConst 0) T1) T7
abbrev result := Expr.Evalof (.Ederef (readVar 54 sizePtr) T3) T3

theorem rcZero (h : localVal e m 56 T7 .Mint32 (.Vint 0)) :
    EvalExpression S ge e m (rcTest .One) E0 m (.Vint 0) := by
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.read rfl rfl) (.esr_val _ _) rfl) ?_
  pureExpr

theorem retRc (h : localVal e m 56 T7 .Mint32 (.Vint rc)) :
    ExecStmt S ge e m (.Sreturn (some (readVar 56 T7))) E0 m (ret rc) := by
  refine .exec_Sreturn_some _ _ _ _ _ _ (pureValue (h.read rfl rfl) ?_)
  pureExpr

theorem api_error (S : ExtSpec) (ge : CGenv) (h : localVal e m 56 T7 .Mint32 (.Vint rc))
    (bad : rc ≠ 0) (ptr : localVal e m 54 sizePtr .Mint64 (.Vptr q o))
    (pos : 1 ≤ q) (sep : Apart e 56 q)
    (hw : m.validAccess .Mint64 q (Ptrofs.unsigned o) .Writable = true) :
    ∃ mf, ExecStmt S ge e m apiDecision E0 mf (ret rc) ∧
      m.store .Mint64 q (Ptrofs.unsigned o) (.Vlong 0) = some mf ∧
      mf.load .Mint64 q (Ptrofs.unsigned o) = some (.Vlong 0) := by
  have cmp : semBinaryOperation ge.genvCenv .One (.Vint rc) T7 (.Vint 0) T7 m =
      some (.Vint 1) := by
    change some (Val.ofBool (!(rc == 0))) = _
    rw [beq_eq_false_iff_ne.mpr bad]
    rfl
  have hg : EvalExpression S ge e m (rcTest .One) E0 m (.Vint 1) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.read rfl rfl) (.esr_val _ _) cmp) ?_
    pureExpr
  obtain ⟨mf, hs⟩ := writable_store hw (.Vlong 0)
  refine ⟨mf, .exec_Sseq_2 _ _ _ _ _ _ _ (branch (d := true) hg rfl
    (seq ?_ (retRc (h.after pos sep hs)))) (by intro contra; cases contra), hs,
    Mem.load_store_same pos hs⟩
  refine simpleAssign (.esl_deref _ T3 _ _ (ptr.read rfl rfl)) (.esr_val (.Vint 0) T7)
    rfl rfl rfl hs ?_ (.eval_val _ _ _ _)
  pureExpr

theorem api_query (S : ExtSpec) (ge : CGenv) (h : localVal e m 56 T7 .Mint32 (.Vint 0))
    (buf : localVal e m 42 ptrTy .Mint64 (.Vlong 0)) :
    ExecStmt S ge e m apiDecision E0 m (ret 0) := by
  have hb : EvalExpression S ge e m nullTest E0 m (.Vint 1) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (buf.read rfl rfl)
      (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) rfl) ?_
    pureExpr
  exact seq (branch (d := false) (rcZero h) rfl (.exec_Sskip _ _))
    (early (branch (d := true) hb rfl (returnInt 0)) (by intro contra; cases contra))

theorem api_short (S : ExtSpec) (ge : CGenv) (capacity length : I64)
    (h : localVal e m 56 T7 .Mint32 (.Vint 0))
    (buf : localVal e m 42 ptrTy .Mint64 (.Vptr b 0))
    (valid : m.weakValidPointer b 0 = true)
    (cap : localVal e m 53 T3 .Mint64 (.Vlong capacity))
    (ptr : localVal e m 54 sizePtr .Mint64 (.Vptr q o))
    (hl : m.load .Mint64 q (Ptrofs.unsigned o) = some (.Vlong length))
    (short : capacity.toNat ≤ length.toNat) :
    ExecStmt S ge e m apiDecision E0 m (ret 3) := by
  have cmp : semBinaryOperation ge.genvCenv .Oeq (.Vptr b 0) ptrTy (.Vlong 0) T1 m =
      some (.Vint 0) := by
    change (if m.weakValidPointer b 0 then Val.cmpDifferentBlocks .Ceq else none).map
      Val.ofBool = _
    rw [valid]
    rfl
  have hb : EvalExpression S ge e m nullTest E0 m (.Vint 0) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (buf.read rfl rfl)
      (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) cmp) ?_
    pureExpr
  have test : semBinaryOperation ge.genvCenv .Ole (.Vlong capacity) T3 (.Vlong length) T3 m =
      some (.Vint 1) := by
    change some (Val.ofBool (!Wrd.ltu length capacity)) = _
    have lt : Wrd.ltu length capacity = false := by
      simp [Wrd.ltu, Wrd.unsigned, short]
    rw [lt]
    rfl
  have hc : EvalExpression S ge e m (.Ebinop .Ole (readVar 53 T3) result T7) E0 m (.Vint 1) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (cap.read rfl rfl)
      (.esr_rvalof _ _ _ _ _ _ (.esl_deref _ _ _ _ (ptr.read rfl rfl)) rfl rfl
        (.deref_loc_value .Mint64 _ rfl rfl hl)) test) ?_
    pureExpr
  exact seq (branch (d := false) (rcZero h) rfl (.exec_Sskip _ _))
    (seq (branch (d := false) hb rfl (.exec_Sskip _ _))
      (early (branch (d := true) hc rfl (returnInt 3)) (by intro contra; cases contra)))

theorem api_terminate (S : ExtSpec) (ge : CGenv) (length : I64)
    (h : localVal e m 56 T7 .Mint32 (.Vint 0))
    (buf : localVal e m 42 ptrTy .Mint64 (.Vptr b 0))
    (ptr : localVal e m 54 sizePtr .Mint64 (.Vptr q o))
    (hl : m.load .Mint64 q (Ptrofs.unsigned o) = some (.Vlong length))
    (fit : byteAt length.toNat < 2^64)
    (pos : 1 ≤ b) (sep : Apart e 56 b)
    (hw : m.validAccess unitChunk b (byteAt length.toNat) .Writable = true) :
    ∃ mf, ExecStmt S ge e m apiFinish E0 mf (ret 0) ∧
      m.store unitChunk b (byteAt length.toNat) (.Vint 0) = some mf ∧
      mf.load unitChunk b (byteAt length.toNat) = some (.Vint 0) := by
  have hg : EvalExpression S ge e m (rcTest .Oeq) E0 m (.Vint 1) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.read rfl rfl) (.esr_val _ _) rfl) ?_
    pureExpr
  have read : EvalSimpleRvalue ge e m result (.Vlong length) :=
    .esr_rvalof _ _ _ _ _ _ (.esl_deref _ _ _ _ (ptr.read rfl rfl)) rfl rfl
      (.deref_loc_value .Mint64 _ rfl rfl hl)
  have l : EvalSimpleLvalue ge e m (atIndex 42 result) b (addr length) .Full :=
    .esl_deref _ _ _ _ (.esr_binop _ _ _ _ _ _ _ (buf.read rfl rfl) read rfl)
  obtain ⟨mf, hs⟩ := writable_store hw (.Vint 0)
  refine ⟨mf, seq (branch (d := true) hg rfl ?_) (retRc (h.after pos sep hs)), hs,
    Mem.load_store_same pos hs⟩
  rw [← addr_exact length fit] at hs
  refine simpleAssign l (.esr_val (.Vint 0) T7) rfl rfl rfl hs ?_ (.eval_val _ _ _ _)
  pureExpr

#print axioms dangling
#print axioms scan_escape
#print axioms api_limit
#print axioms api_error
#print axioms api_query
#print axioms api_short
#print axioms api_terminate
end Mini
