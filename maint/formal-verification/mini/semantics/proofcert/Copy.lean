import MiniProof

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1600000
set_option maxRecDepth 4000

abbrev word (i : Nat) := BitVec.ofNat 64 i
abbrev byteAt (i : Nat) : Int := ↑i * unitChunk.size
abbrev addr (i : I64) :=
  Ptrofs.add 0 (Ptrofs.mul (Ptrofs.repr unitChunk.size) (Ptrofs.ofInt64 i))

theorem addr_exact (i : I64) (h : byteAt i.toNat < 2^64) :
    Ptrofs.unsigned (addr i) = byteAt i.toNat := by
  have pos : 0 < unitChunk.size := by decide
  have hs : Ptrofs.repr unitChunk.size = BitVec.ofNat 64 unitChunk.size.toNat := by decide
  have small : unitChunk.size.toNat < 2^64 := by decide
  have hi : unitChunk.size.toNat * i.toNat < 2^64 := by
    rw [Nat.mul_comm]
    apply Int.ofNat_lt.mp
    rw [Int.natCast_mul, Int.toNat_of_nonneg (Int.le_of_lt pos)]
    exact h
  unfold addr
  rw [hs]
  change (↑((0#64 + BitVec.ofNat 64 unitChunk.size.toNat *
    BitVec.ofInt 64 (↑i.toNat)).toNat) : Int) = _
  simp only [BitVec.zero_add, BitVec.ofInt_natCast, BitVec.ofNat_toNat,
    BitVec.setWidth_eq, BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt small,
    Nat.mod_eq_of_lt hi, Int.natCast_mul, Int.toNat_of_nonneg (Int.le_of_lt pos)]
  exact Int.mul_comm _ _

abbrev atIndex (x : Ident) (i : Expr) :=
  Expr.Ederef (.Ebinop .Oadd (readVar x ptrTy) i ptrTy) unitTy
abbrev ix := readVar 47 T3
abbrev copyGuard := Expr.Ebinop .Olt ix (readVar 46 T3) T7
abbrev copyStep := Statement.Sdo (.Epostincr .Incr (.Evar 47 T3) T3)
abbrev copyOne := Statement.Sdo (.Eassign (atIndex 42 (.Ebinop .Oadd usedExpr ix T3))
  (.Evalof (atIndex 45 ix) unitTy) unitTy)
abbrev copyLoop := Statement.Sfor .Sskip copyGuard copyStep copyOne
abbrev copyInit := Statement.Sdo (.Eassign (.Evar 47 T3) (intConst 0) T3)

structure Layout where
  used : Block
  ofs : Ptrofs
  index : Block
  dst : Block
  src : Block
  u : I64
  lim : I64
  n : I64
  text : Nat → I32

structure CopyState (e : CEnv) (m : Mem) (a : Layout) : Prop where
  count : Count e m a.used a.ofs a.u a.lim a.n
  buf : localVal e m 42 ptrTy .Mint64 (.Vptr a.dst 0)
  text : localVal e m 45 ptrTy .Mint64 (.Vptr a.src 0)
  idx : e.get 47 = some (a.index, T3)
  fit : a.u.toNat + a.n.toNat ≤ a.lim.toNat
  bytes : byteAt a.lim.toNat ≤ 2^64
  indexPos : 1 ≤ a.index
  dstPos : 1 ≤ a.dst
  usedPos : 1 ≤ a.used
  distinct : a.index ≠ a.dst
  apart : ∀ q, q = a.index ∨ q = a.dst →
    a.src ≠ q ∧ a.used ≠ q ∧ ∀ x, 42 ≤ x → x ≤ 46 → Apart e x q
  input : ∀ i, i < a.n.toNat →
    m.load unitChunk a.src (byteAt i) = some (.Vint (a.text i)) ∧ UnitValue (a.text i)
  output : ∀ i, i < a.n.toNat →
    m.validAccess unitChunk a.dst (byteAt (a.u.toNat + i)) .Writable = true
  counter : m.validAccess .Mint64 a.used (Ptrofs.unsigned a.ofs) .Writable = true
  index : m.validAccess .Mint64 a.index 0 .Writable = true

variable {S : ExtSpec} {ge : CGenv} {e : CEnv} {m m' : Mem} {a : Layout} {i : Nat}

theorem CopyState.after {q : Block} {z : Int} {ch : MemoryChunk} {v : Val}
    (h : CopyState e m a) (where_ : q = a.index ∨ q = a.dst)
    (hs : m.store ch q z v = some m') : CopyState e m' a := by
  have pos : 1 ≤ q := by rcases where_ with rfl | rfl; exact h.indexPos; exact h.dstPos
  obtain ⟨src, used, loc⟩ := h.apart q where_
  exact {
    h with
    count := ⟨h.count.limit.after pos (loc 43 (by decide) (by decide)) hs,
      h.count.count.after pos (loc 46 (by decide) (by decide)) hs,
      h.count.used.after pos (loc 44 (by decide) (by decide)) hs,
      Mem.load_store_other pos hs h.count.load (.inl used), h.count.valid⟩
    buf := h.buf.after pos (loc 42 (by decide) (by decide)) hs
    text := h.text.after pos (loc 45 (by decide) (by decide)) hs
    input := fun i hi => ⟨Mem.load_store_other pos hs (h.input i hi).1 (.inl src),
                           (h.input i hi).2⟩
    output := fun i hi => writable_after (h.output i hi) hs
    counter := writable_after h.counter hs
    index := writable_after h.index hs }

abbrev Index (m : Mem) (a : Layout) (i : Nat) :=
  m.load .Mint64 a.index 0 = some (.Vlong (word i))

theorem CopyState.readI (h : CopyState e m a) (idx : Index m a i) :
    EvalSimpleRvalue ge e m ix (.Vlong (word i)) :=
  localVal.read (x := 47) (ty := T3) (ch := .Mint64) ⟨a.index, h.idx, idx⟩ rfl rfl

theorem CopyState.test (h : CopyState e m a) (idx : Index m a i) (hi : i ≤ a.n.toNat) :
    EvalExpression S ge e m copyGuard E0 m (Val.ofBool (decide (i < a.n.toNat))) := by
  have cmp : Wrd.ltu (word i) a.n = decide (i < a.n.toNat) := by
    simp [Wrd.ltu, Wrd.unsigned, word, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt hi a.n.isLt)]
  rw [← cmp]
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.readI idx) (h.count.count.read rfl rfl) rfl) ?_
  pureExpr

theorem CopyState.inc (h : CopyState e m a) (idx : Index m a i)
    (hs : m.store .Mint64 a.index 0 (.Vlong (word (i+1))) = some m') :
    ExecStmt S ge e m copyStep E0 m' .normal := by
  rw [show word (i+1) = word i + 1 from BitVec.ofNat_add i 1] at hs
  exact .exec_Sdo _ _ _ _ _ (.Vlong (word i)) (.eval_expression_intro _ _ _ _ _ _ _
    (.eval_postincr _ _ _ _ _ E0 m (.Evar 47 T3) a.index Ptrofs.zero .Full (.Vlong (word i))
      (.Vlong (word i + 1)) (.Vlong (word i + 1)) _ m' E0 E0 (.eval_var _ _ _ _)
      (.esl_var_local _ _ _ h.idx) (.deref_loc_value .Mint64 _ rfl rfl idx) rfl rfl
      (.assign_loc_value _ .Mint64 _ rfl rfl hs) rfl) (.esr_val _ _))

theorem CopyState.one (h : CopyState e m a) (idx : Index m a i) (hi : i < a.n.toNat)
    (hs : m.store unitChunk a.dst (byteAt (a.u.toNat + i)) (.Vint (a.text i)) = some m') :
    ExecStmt S ge e m copyOne E0 m' .normal := by
  have fit := h.fit
  have bound := h.bytes
  have safe (j : Nat) (hj : j < a.lim.toNat) : byteAt j < 2^64 :=
    Int.lt_of_lt_of_le (Int.mul_lt_mul_of_pos_right (Int.ofNat_lt.mpr hj)
      (show 0 < unitChunk.size by decide)) bound
  have iw : (word i).toNat = i := Nat.mod_eq_of_lt (Nat.lt_trans hi a.n.isLt)
  have off : (a.u + word i).toNat = a.u.toNat + i := by
    rw [BitVec.toNat_add, iw, Nat.mod_eq_of_lt (by have := a.lim.isLt; omega)]
  have src := addr_exact (word i) (by rw [iw]; exact safe _ (by omega))
  have dst := addr_exact (a.u + word i) (by rw [off]; exact safe _ (by omega))
  rw [iw] at src
  rw [off] at dst
  have l : EvalSimpleLvalue ge e m (atIndex 42 (.Ebinop .Oadd usedExpr ix T3))
      a.dst (addr (a.u + word i)) .Full :=
    .esl_deref _ _ _ _ (.esr_binop _ _ _ _ _ _ _ (h.buf.read rfl rfl)
      (.esr_binop _ _ _ _ _ _ (.Vlong (a.u + word i)) h.count.deref (h.readI idx) rfl) rfl)
  have r : EvalSimpleLvalue ge e m (atIndex 45 ix) a.src (addr (word i)) .Full :=
    .esl_deref _ _ _ _ (.esr_binop _ _ _ _ _ _ _ (h.text.read rfl rfl) (h.readI idx) rfl)
  obtain ⟨hl, norm⟩ := h.input i hi
  rw [← src] at hl
  rw [← dst] at hs
  refine simpleAssign l (.esr_rvalof _ _ _ _ unitTy _ r rfl rfl
    (.deref_loc_value unitChunk _ rfl rfl hl)) (norm.cast _) rfl rfl hs ?_ ?_
  all_goals pureExpr

-- This records all the writes, including writes to the private loop variable.
inductive Copies (a : Layout) : Nat → Mem → Mem → Prop
  | done (m : Mem) : Copies a a.n.toNat m m
  | step {i : Nat} {m m₁ m₂ mf : Mem} : i < a.n.toNat →
      m.store unitChunk a.dst (byteAt (a.u.toNat + i)) (.Vint (a.text i)) = some m₁ →
      m₁.store .Mint64 a.index 0 (.Vlong (word (i+1))) = some m₂ →
      Copies a (i+1) m₂ mf → Copies a i m mf

theorem loop (S : ExtSpec) (ge : CGenv) {m : Mem} {i : Nat} (h : CopyState e m a) (idx : Index m a i)
    (hi : i ≤ a.n.toNat) :
    ∃ mf, ExecStmt S ge e m copyLoop E0 mf .normal ∧ Copies a i m mf ∧ CopyState e mf a := by
  have test := h.test (S := S) (ge := ge) idx hi
  by_cases lt : i < a.n.toNat
  · rw [decide_eq_true lt] at test
    obtain ⟨m₁, hs⟩ := writable_store (h.output i lt) (.Vint (a.text i))
    have h₁ := h.after (.inr rfl) hs
    have idx₁ : Index m₁ a i := Mem.load_store_other h.dstPos hs idx (.inl h.distinct)
    obtain ⟨m₂, ht⟩ := writable_store h₁.index (.Vlong (word (i+1)))
    have h₂ := h₁.after (.inl rfl) ht
    have idx₂ : Index m₂ a (i+1) := Mem.load_store_same h.indexPos ht
    obtain ⟨mf, rest, writes, final⟩ := loop S ge h₂ idx₂ lt
    exact ⟨mf, .exec_Sfor_loop _ _ _ _ _ E0 _ _ E0 _ _ E0 _ E0 _ _ test rfl
      (h.one idx lt hs) .normal (h₁.inc idx₁ ht) rest, .step lt hs ht writes, final⟩
  · rw [decide_eq_false lt] at test
    have eq : i = a.n.toNat := by omega
    subst i
    exact ⟨m, .exec_Sfor_false _ _ _ _ _ _ _ _ test rfl, .done _, h⟩
termination_by a.n.toNat - i

theorem append_write (S : ExtSpec) (ge : CGenv) (h : CopyState e m a)
    (valid : m.weakValidPointer a.dst 0 = true) :
    ∃ m₁ m₂ mf, ExecStmt S ge e m fn_append.fnBody E0 mf (ret 1) ∧
      m.store .Mint64 a.index 0 (.Vlong 0) = some m₁ ∧ Copies a 0 m₁ m₂ ∧
      m₂.store .Mint64 a.used (Ptrofs.unsigned a.ofs) (.Vlong (a.u + a.n)) = some mf ∧
      mf.load .Mint64 a.used (Ptrofs.unsigned a.ofs) = some (.Vlong (a.u + a.n)) ∧
      (a.u + a.n).toNat = a.u.toNat + a.n.toNat := by
  have hg := h.count.guard (ge := ge) (S := S)
  rw [decide_eq_false (Nat.not_lt.mpr h.fit)] at hg
  have cmp : semBinaryOperation ge.genvCenv .One (.Vptr a.dst 0) ptrTy (.Vlong 0) T1 m =
      some (.Vint 1) := by
    change (if m.weakValidPointer a.dst 0 then Val.cmpDifferentBlocks .Cne else none).map
      Val.ofBool = _
    rw [valid]
    rfl
  have hb : EvalExpression S ge e m nonnullExpr E0 m (.Vint 1) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.buf.read rfl rfl)
      (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) cmp) ?_
    pureExpr
  obtain ⟨m₁, hs⟩ := writable_store h.index (.Vlong 0)
  have init : ExecStmt S ge e m copyInit E0 m₁ .normal := by
    refine simpleAssign (.esl_var_local _ _ _ h.idx) (.esr_val (.Vint 0) T7) rfl rfl rfl
      hs (.eval_var _ _ _ _) (.eval_val _ _ _ _)
  have h₁ := h.after (.inl rfl) hs
  have idx : Index m₁ a 0 := Mem.load_store_same h.indexPos hs
  obtain ⟨m₂, run, writes, h₂⟩ := loop S ge h₁ idx (Nat.zero_le _)
  obtain ⟨mf, ht⟩ := writable_store h₂.counter (.Vlong (a.u + a.n))
  refine ⟨m₁, m₂, mf, ?_, hs, writes, ht, Mem.load_store_same h.usedPos ht, ?_⟩
  · exact seq (branch (d := false) hg rfl (.exec_Sskip _ _))
      (seq (branch (d := true) hb rfl (seq init run)) (seq (h₂.count.update ht) (returnInt 1)))
  · rw [BitVec.toNat_add, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt h.fit a.lim.isLt)]

#print axioms append_write

theorem byteAt_step {j k : Nat} (h : j < k) :
    byteAt j + unitChunk.size ≤ byteAt k := by
  have mul := Int.mul_le_mul_of_nonneg_right (Int.ofNat_le.mpr h)
    (show 0 ≤ unitChunk.size by decide)
  rw [Int.natCast_succ, Int.add_mul, Int.one_mul] at mul
  exact mul

theorem Copies.preserve {b : Block} {ch : MemoryChunk} {z : Int} {v : Val}
    (run : Copies a i m m') (dst : 1 ≤ a.dst) (idx : 1 ≤ a.index)
    (ne : b ≠ a.index) (hl : m.load ch b z = some v)
    (sep : b ≠ a.dst ∨ z + ch.size ≤ byteAt (a.u.toNat+i) ∨ byteAt (a.u.toNat+a.n.toNat) ≤ z) :
    m'.load ch b z = some v := by
  induction run with
  | done => exact hl
  | @step i m m₁ m₂ mf hi hs ht _ ih =>
    have bound := byteAt_step (Nat.add_lt_add_left hi a.u.toNat)
    have next := byteAt_step (Nat.add_lt_add_left (Nat.lt_succ_self i) a.u.toNat)
    have size : 0 < unitChunk.size := by decide
    have hl' := Mem.load_store_other dst hs hl (by
      rcases sep with h | h
      · exact .inl h
      · exact .inr (by omega))
    apply ih (Mem.load_store_other idx ht hl' (.inl ne))
    rcases sep with h | h | h
    · exact .inl h
    · exact .inr (.inl (Int.le_trans (by omega) next))
    · exact .inr (.inr h)

theorem Copies.readback (run : Copies a i m m') (dst : 1 ≤ a.dst) (idx : 1 ≤ a.index)
    (ne : a.dst ≠ a.index) (valid : ∀ j, j < a.n.toNat → UnitValue (a.text j))
    (j : Nat) (lo : i ≤ j) (hi : j < a.n.toNat) :
    m'.load unitChunk a.dst (byteAt (a.u.toNat+j)) = some (.Vint (a.text j)) := by
  induction run with
  | done => omega
  | @step i m m₁ m₂ mf lt hs ht rest ih =>
    by_cases eq : i = j
    · subst i
      have write := Mem.load_store_same dst hs
      rw [show Val.loadResult unitChunk (.Vint (a.text j)) = .Vint (a.text j)
            from valid j hi] at write
      exact rest.preserve dst idx ne (Mem.load_store_other idx ht write (.inl ne))
        (.inr (.inl (byteAt_step (Nat.add_lt_add_left (Nat.lt_succ_self j) a.u.toNat))))
    · exact ih (by omega)

theorem append_memory (S : ExtSpec) (ge : CGenv) (h : CopyState e m a)
    (valid : m.weakValidPointer a.dst 0 = true) :
    ∃ mf, ExecStmt S ge e m fn_append.fnBody E0 mf (ret 1) ∧
      mf.load .Mint64 a.used (Ptrofs.unsigned a.ofs) = some (.Vlong (a.u + a.n)) ∧
      (∀ j, j < a.n.toNat →
        mf.load unitChunk a.dst (byteAt (a.u.toNat+j)) = some (.Vint (a.text j))) ∧
      ∀ b ch z v, b ≠ a.index → b ≠ a.used →
        (b ≠ a.dst ∨ z + MemoryChunk.size ch ≤ byteAt a.u.toNat ∨
          byteAt (a.u.toNat+a.n.toNat) ≤ z) →
        m.load ch b z = some v → mf.load ch b z = some v := by
  obtain ⟨_,_,mf,run,init,copy,finish,len,_⟩ := append_write S ge h valid
  refine ⟨mf,run,len,?_,?_⟩
  · intro j hj
    have read := copy.readback h.dstPos h.indexPos h.distinct.symm
      (fun j hj => (h.input j hj).2) j (Nat.zero_le _) hj
    exact Mem.load_store_other h.usedPos finish read
      (.inl (h.apart a.dst (.inr rfl)).2.1.symm)
  · intro b ch z v ne nu sep hl
    exact Mem.load_store_other h.usedPos finish
      (copy.preserve h.dstPos h.indexPos ne
        (Mem.load_store_other h.indexPos init hl (.inl ne)) sep) (.inl nu)

#print axioms append_memory
end Mini
