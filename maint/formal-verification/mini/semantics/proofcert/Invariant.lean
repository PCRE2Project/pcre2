import Invoke

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1600000
set_option maxRecDepth 5000

structure PassArgs where
  pat : Option Block
  glob : List I32
  dst : Option Block
  limit : Nat
  used : Nat
  off : Nat

def PassArgs.values (a : PassArgs) : List Val :=
  [ptr a.pat, .Vlong (word a.glob.length), ptr a.dst, .Vlong (word a.limit),
   .Vptr a.used 0, .Vptr a.off 0]

structure Pre (a : PassArgs) (m : Mem) : Prop where
  length : a.glob.length < 2^64
  limit : a.limit < 2^64
  dest : Dest m a.dst a.limit
  usedPos : 1 ≤ a.used
  offPos : 1 ≤ a.off
  usedOld : a.used < m.nextblock
  offOld : a.off < m.nextblock
  distinct : a.used ≠ a.off
  dstUsed : a.dst ≠ some a.used
  dstOff : a.dst ≠ some a.off
  usedWrite : W64 m a.used
  offWrite : W64 m a.off
  input : ∀ i (hi : i < a.glob.length), ∃ p, a.pat = some p ∧ p < m.nextblock ∧
    p ≠ a.used ∧ p ≠ a.off ∧ a.dst ≠ some p ∧ byteAt i < 2^64 ∧
    m.load unitChunk p (byteAt i) = some (.Vint a.glob[i]) ∧ UnitValue a.glob[i]

-- In the writing pass w is exactly the initialized prefix. In both passes
-- old loads outside the counters and that prefix must remain valid.
structure External (a : PassArgs) (m₀ m : Mem) (w : List I32) : Prop where
  rights : Rights m₀.nextblock m₀ m
  filled : Cells m a.dst 0 w
  keep : ∀ {b ch z v}, b < m₀.nextblock → b ≠ a.used → b ≠ a.off →
    (a.dst ≠ some b ∨ byteAt w.length ≤ z) →
    m₀.load ch b z = some v → m.load ch b z = some v

structure Core (a : PassArgs) (m₀ m : Mem) (w : List I32) : Prop extends External a m₀ m w where
  pre : Pre a m₀
  stack : Stack m m₀.nextblock scanSizes
  params : Loaded m m₀.nextblock a.values
  le : w.length ≤ a.limit

variable {a : PassArgs} {m₀ m m' m'' : Mem} {w xs : List I32} {j b i : Nat}
  {ch : MemoryChunk} {z : Int} {v : Val}

theorem Pre.through (h : Pre a m) (r : Rights m.nextblock m m')
    (read : ∀ {b ch z v}, b < m.nextblock → b ≠ a.used → b ≠ a.off →
      a.dst ≠ some b → m.load ch b z = some v → m'.load ch b z = some v) : Pre a m' := by
  refine { h with dest := h.dest.through r
                  usedOld := Nat.lt_of_lt_of_le h.usedOld r.next
                  offOld := Nat.lt_of_lt_of_le h.offOld r.next
                  usedWrite := (r.valid h.usedOld).trans h.usedWrite
                  offWrite := (r.valid h.offOld).trans h.offWrite
                  input := ?_ }
  intro i hi
  obtain ⟨p,pat,old,pu,po,pd,fit,hl,norm⟩ := h.input i hi
  exact ⟨p,pat,Nat.lt_of_lt_of_le old r.next,pu,po,pd,fit,read old pu po pd hl,norm⟩

theorem Core.current (h : Core a m₀ m w) : Pre a m :=
  h.pre.through h.rights (fun hb hu ho hd => h.keep hb hu ho (.inl hd))

theorem Core.top (h : Core a m₀ m w) : m₀.nextblock+11 ≤ m.nextblock := h.stack.bound

theorem External.enter (a : PassArgs) (fr : Frame m₀.nextblock m₀ m) : External a m₀ m [] :=
  ⟨fr.rights,by simp [Cells], fun hb _ _ _ => fr.read hb⟩

theorem External.finish (h : External a m₀ m w) (pre : Pre a m₀)
    (fr : Frame m₀.nextblock m m') : External a m₀ m' w :=
  ⟨h.rights.trans fr.rights,fun b eq i hi => fr.read (pre.dest.old b eq) (h.filled b eq i hi),
   fun hb hu ho hd hl => fr.read hb (h.keep hb hu ho hd hl)⟩

theorem scanBind (a : PassArgs) (j : Nat) :
    Bindable (scanEnv j) j fn_scan.fnParams a.values scanSizes := by bind64

theorem Core.begin (a : PassArgs) (pre : Pre a m₀) :
    ∃ ma mb,
      AllocVariables globals emptyEnv m₀ (fn_scan.fnParams ++ fn_scan.fnVars)
        (scanEnv m₀.nextblock) ma ∧
      BindParameters globals (scanEnv m₀.nextblock) ma fn_scan.fnParams a.values mb ∧
      Core a m₀ mb [] := by
  have hp := Nat.le_trans pre.usedPos (Nat.le_of_lt pre.usedOld)
  obtain ⟨ma,mb,alloc,bind,fr,stk,params⟩ :=
    enter globals fn_scan _ hp (scanBind a m₀.nextblock)
  exact ⟨ma,mb,alloc,bind,External.enter a fr,pre,stk,params,Nat.zero_le _⟩

theorem Core.pattern (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 49 ptrTy .Mint64 (ptr a.pat) := by
  obtain ⟨pat,_⟩ := h.params
  exact ⟨m₀.nextblock,by getLocal,pat⟩

theorem Core.length (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 50 T3 .Mint64 (.Vlong (word a.glob.length)) := by
  obtain ⟨_,len,_⟩ := h.params
  exact ⟨m₀.nextblock+1,by getLocal,len⟩

theorem Core.buf (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 42 ptrTy .Mint64 (ptr a.dst) := by
  obtain ⟨_,_,buf,_⟩ := h.params
  exact ⟨m₀.nextblock+2,by getLocal,buf⟩

theorem Core.limit (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 43 T3 .Mint64 (.Vlong (word a.limit)) := by
  obtain ⟨_,_,_,lim,_⟩ := h.params
  exact ⟨m₀.nextblock+3,by getLocal,lim⟩

theorem Core.used (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 44 sizePtr .Mint64 (.Vptr a.used 0) := by
  obtain ⟨_,_,_,_,u,_⟩ := h.params
  exact ⟨m₀.nextblock+4,by getLocal,u⟩

theorem Core.offset (h : Core a m₀ m w) :
    localVal (scanEnv m₀.nextblock) m 51 sizePtr .Mint64 (.Vptr a.off 0) := by
  obtain ⟨_,_,_,_,_,o,_⟩ := h.params
  exact ⟨m₀.nextblock+5,by getLocal,o⟩

theorem paramsKeep (h : Loaded m m₀.nextblock a.values)
    (keep : ∀ {b ch z v}, m₀.nextblock ≤ b → b < m₀.nextblock+6 →
      m.load ch b z = some v → m'.load ch b z = some v) :
    Loaded m' m₀.nextblock a.values := by
  obtain ⟨h₀,h₁,h₂,h₃,h₄,h₅,_⟩ := h
  refine And.intro (keep (Nat.le_refl _) (by blockArith) h₀) ?_
  refine And.intro (keep (by blockArith) (by blockArith) h₁) ?_
  refine And.intro (keep (by blockArith) (by blockArith) h₂) ?_
  refine And.intro (keep (by blockArith) (by blockArith) h₃) ?_
  refine And.intro (keep (by blockArith) (by blockArith) h₄) ?_
  exact And.intro (keep (by blockArith) (by blockArith) h₅) trivial

-- Changing a local, or a caller's counter, never changes the initialized prefix.
theorem Core.advance (h : Core a m₀ m w) (rights : Rights m.nextblock m m')
    (keep : ∀ {b ch z v}, b < m₀.nextblock+6 → b ≠ a.used → b ≠ a.off →
      m.load ch b z = some v → m'.load ch b z = some v) : Core a m₀ m' w := by
  have old := h.pre.usedOld
  have off := h.pre.offOld
  refine ⟨⟨h.rights.chain rights,?_,?_⟩,h.pre,h.stack.through rights,paramsKeep h.params ?_,h.le⟩
  · intro b eq i hi
    have hb := h.pre.dest.old b eq
    exact keep (by blockArith) (fun e => h.pre.dstUsed (e ▸ eq))
      (fun e => h.pre.dstOff (e ▸ eq)) (h.filled b eq i hi)
  · intro b ch z v hb hu ho hd hl
    exact keep (by blockArith) hu ho (h.keep hb hu ho hd hl)
  · intro b ch z v lo hi hl
    exact keep hi (Nat.ne_of_gt (Nat.lt_of_lt_of_le old lo))
      (Nat.ne_of_gt (Nat.lt_of_lt_of_le off lo)) hl

theorem Core.localStore (h : Core a m₀ m w) (lo : m₀.nextblock+6 ≤ b)
    (hs : m.store ch b z v = some m') : Core a m₀ m' w := by
  apply h.advance (Rights.store hs)
  intro r c s x hr _ _ hl
  exact Mem.load_store_other (by blockArith) hs hl (.inl (Nat.ne_of_lt (Nat.lt_of_lt_of_le hr lo)))

theorem Core.countStore (h : Core a m₀ m w) (sel : b = a.used ∨ b = a.off)
    (hs : m.store ch b z v = some m') : Core a m₀ m' w := by
  apply h.advance (Rights.store hs)
  intro r c s x _ hu ho hl
  rcases sel with rfl | rfl
  · exact Mem.load_store_other h.pre.usedPos hs hl (.inl hu)
  · exact Mem.load_store_other h.pre.offPos hs hl (.inl ho)

theorem Core.append (h : Core a m₀ m w) (fit : w.length + xs.length ≤ a.limit)
    (ap : AppPost m m' a.dst a.used w.length xs) : Core a m₀ m' (w ++ xs) := by
  refine ⟨⟨h.rights.chain ap.rights,?_,?_⟩,h.pre,h.stack.through ap.rights,paramsKeep h.params ?_,
    by rwa [List.length_append]⟩
  · intro b eq i hi
    rw [Nat.zero_add]
    by_cases lt : i < w.length
    · rw [List.getElem_append_left lt]
      have old := h.current.dest.old b eq
      have value := h.filled b eq i lt
      rw [Nat.zero_add] at value
      exact ap.keep old (fun e => h.pre.dstUsed (e ▸ eq)) (.inr (.inl (byteAt_step lt))) value
    · rw [List.getElem_append_right (Nat.le_of_not_lt lt)]
      rw [List.length_append] at hi
      have value := ap.written b eq (i-w.length) (by omega)
      rwa [Nat.add_sub_of_le (Nat.le_of_not_lt lt)] at value
  · intro b ch z v hb hu ho hd hl
    have old := Nat.lt_of_lt_of_le hb h.rights.next
    rw [List.length_append] at hd
    refine ap.keep old hu (hd.imp_right Or.inr) (h.keep hb hu ho ?_ hl)
    refine hd.imp_right (fun hz => Int.le_trans ?_ hz)
    exact Int.mul_le_mul_of_nonneg_right (Int.ofNat_le.mpr (Nat.le_add_right _ _)) (by decide)
  · intro b ch z v lo hi hl
    have old := h.top
    refine ap.keep (by blockArith) (Nat.ne_of_gt (Nat.lt_of_lt_of_le h.pre.usedOld lo))
      (.inl ?_) hl
    intro eq
    exact Nat.not_lt.mpr lo (h.pre.dest.old b eq)

theorem Owned.subrange {l hi : Int} (h : Owned m b l) (lo : 0 ≤ z) (bound : hi ≤ l)
    (p : Permission) : m.rangePerm b z hi .Cur p = true :=
  Owned.range (l := hi) (fun i hi' lt => h i hi' (Int.lt_of_lt_of_le lt bound)) lo p

def Ready (p : Block) (m : Mem) : Prop :=
  1 ≤ p ∧ p < m.nextblock ∧
  ∀ i : Nat, i < 5 → m.validAccess unitChunk p (byteAt i) .Writable = true

theorem Core.scratch (h : Core a m₀ m w) : Ready (m₀.nextblock+6) m := by
  obtain ⟨_,_,_,_,_,_,own,_⟩ := h.stack
  have top := h.top
  refine ⟨by blockArith,by blockArith,?_⟩
  intro i hi
  unfold Mem.validAccess
  rw [Bool.and_eq_true]
  have bound : 0 ≤ byteAt i ∧ byteAt i + unitChunk.size ≤ scratchBytes ∧
      zdivides unitChunk.align (byteAt i) = true := by
    have hx : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 := by omega
    rcases hx with rfl|rfl|rfl|rfl|rfl <;> decide
  exact ⟨own.subrange bound.1 bound.2.1 _,bound.2.2⟩

end Mini
