import ScanSpec
open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1800000
set_option maxRecDepth 5000

variable {S : ExtSpec} {a : PassArgs} {m₀ m m' ma mb mc : Mem}
  {j i o : Nat} {w xs : List I32} {t : Token} {x : I32} {k c : Expr}

structure Actual (S : ExtSpec) (e : CEnv) (m : Mem) (k c : Expr) (t : Token) (x : I32) : Prop where
  norm : UnitValue x
  hk : EvalSimpleRvalue globals e m k (.Vint t.kind)
  hc : EvalSimpleRvalue globals e m c (.Vint x)
  ck : semCast (.Vint t.kind) k.typeof T7 m = some (.Vint t.kind)
  cc : semCast (.Vint x) c.typeof unitTy m = some (.Vint x)
  pk : EvalExpr S globals e m .RV k E0 m k
  pc : EvalExpr S globals e m .RV c E0 m c

theorem anchorArgs (S : ExtSpec) (e : CEnv) (m : Mem) (t : Token) :
    Actual S e m (intConst t.kind) (intConst 0) t 0 :=
  ⟨rfl,.esr_val _ _,.esr_val _ _,rfl,rfl,.eval_val _ _ _ _,.eval_val _ _ _ _⟩

theorem tokenArgs (S : ExtSpec) (hx : UnitValue x)
    (hk : m.load .Mint32 (j+10) 0 = some (.Vint t.kind))
    (hc : m.load unitChunk (j+9) 0 = some (.Vint x)) :
    Actual S (scanEnv j) m (readVar 38 T7) (readVar 39 unitTy) t x := by
  have lv : localVal (scanEnv j) m 38 T7 .Mint32 (.Vint t.kind) := ⟨j+10,by getLocal,hk⟩
  have cv : localVal (scanEnv j) m 39 unitTy unitChunk (.Vint x) := ⟨j+9,by getLocal,hc⟩
  refine ⟨hx,lv.read rfl rfl,cv.read rfl rfl,rfl,hx.cast _,?_,?_⟩
  all_goals pureExpr

structure FragmentData (j : Nat) (m : Mem) (xs : List I32) : Prop where
  small : xs.length < 2^64
  norm : ∀ x ∈ xs, UnitValue x
  text : Cells m (some (j+6)) 0 xs
  n : Read64 m (j+7) xs.length

theorem FragmentData.store {b : Block} {v : Val} (h : FragmentData j m xs)
    (pos : 1 ≤ b) (old : b < j) (hs : m.store .Mint64 b 0 v = some m') :
    FragmentData j m' xs := by
  refine ⟨h.small,h.norm,?_,Mem.load_store_other pos hs h.n (.inl (by blockArith))⟩
  intro p eq i hi
  cases eq
  exact Mem.load_store_other pos hs (h.text _ rfl i hi) (.inl (by blockArith))

theorem Writes.rights {p : Block} {r : Int} {n : Block} (h : Writes p m r w m') :
    Rights n m m' := by
  induction h with
  | nil => exact (Frame.refl _ _).rights
  | cons hs _ ih => exact (Rights.store hs).trans ih

def DuringFrag (j : Nat) (m m' : Mem) := ∀ {b ch z v}, b < m.nextblock →
  b ≠ j+6 → b ≠ j+7 → m.load ch b z = some v → m'.load ch b z = some v

theorem Core.emit (h : Core a m₀ m w)
    (args : Actual S (scanEnv m₀.nextblock) m k c t x) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m (fragStmt k c) E0 mf .normal ∧
      Core a m₀ mf w ∧ FragmentData m₀.nextblock mf (spelling x t) ∧
      DuringFrag m₀.nextblock m mf := by
  let j : Nat := m₀.nextblock
  have top := h.top
  have jp : 1 ≤ j+7 := by omega
  obtain ⟨pos,old,hw⟩ := h.scratch
  obtain ⟨m₁,ma,mb,call,fr,stores,leave⟩ := fragment_call S globals t args.norm pos old hw
  have rights := fr.rights.trans (stores.rights.trans leave.rights)
  obtain ⟨_,_,_,_,_,_,_,num,_⟩ := h.stack
  have nw : W64 m₁ (j+7) :=
    (num.through rights (by blockArith)).writable (ch := .Mint64) rfl
  obtain ⟨mf,hs⟩ := writable_store nw (.Vlong (word (spelling x t).length))
  have keep : DuringFrag j m mf := by
    intro b ch z v hb ne₁ ne₂ hl
    exact Mem.load_store_other jp hs
      (leave.read hb (stores.preserves pos (fr.read hb hl) (.inl ne₁))) (.inl ne₂)
  obtain ⟨size,norm⟩ := spelling_valid x t args.norm
  refine ⟨mf,fragInvoke args.hk args.hc args.ck args.cc args.pk args.pc call hs,
    h.advance (rights.trans (Rights.store hs)) ?_,
    ⟨by omega,norm,?_,Mem.load_store_same jp hs⟩,keep⟩
  · intro b ch z v hb _ _ hl
    exact keep (by blockArith) (by blockArith) (by blockArith) hl
  · intro b eq i hi
    cases eq
    have hl := stores.readback pos norm i hi
    rw [Int.zero_add] at hl
    rw [Nat.zero_add]
    exact Mem.load_store_other jp hs (leave.read old hl) (.inl (by blockArith))

def acc (l : Nat) (w xs : List I32) :=
  if w.length+xs.length ≤ l then w ++ xs else w

def DuringApp (a : PassArgs) (m m' : Mem) := ∀ {b ch z v}, b < m.nextblock →
  b ≠ a.used → a.dst ≠ some b → m.load ch b z = some v → m'.load ch b z = some v

theorem Core.add (S : ExtSpec) (h : Core a m₀ m w)
    (cnt : Read64 m a.used w.length) (data : FragmentData m₀.nextblock m xs) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m appendTest E0 mf
        (if w.length+xs.length ≤ a.limit then .normal else ret 2) ∧
      Core a m₀ mf (acc a.limit w xs) ∧ Read64 mf a.used (acc a.limit w xs).length ∧
      DuringApp a m mf := by
  have pre := h.current
  have top := h.top
  have sep : a.dst ≠ some (m₀.nextblock+6) := by
    intro eq
    have := h.pre.dest.old _ eq
    blockArith
  have ap : AppPre m a.dst (m₀.nextblock+6) a.used w.length a.limit xs :=
    ⟨pre.dest,pre.usedPos,pre.usedOld,by blockArith,pre.dstUsed,sep,
      pre.usedWrite,cnt,h.le,pre.limit,data.small,data.text,data.norm⟩
  obtain ⟨mf,call,post⟩ := append_call S ap
  have n : localVal (scanEnv m₀.nextblock) m 46 T3 .Mint64 (.Vlong (word xs.length)) :=
    ⟨m₀.nextblock+7,by getLocal,data.n⟩
  refine ⟨mf,appInvoke h.buf h.limit h.used n call,?_⟩
  unfold acc
  split at post <;> rename_i fit
  · simp only [ite_eq_left fit,List.length_append]
    exact ⟨h.append fit post,post.count,fun hb hu hd => post.keep hb hu (.inl hd)⟩
  · simp only [ite_eq_right fit]
    refine ⟨h.advance post.rights ?_,post.read pre.usedOld cnt,fun hb _ _ => post.read hb⟩
    intro b ch z v hb _ _ hl
    exact post.read (by blockArith) hl

abbrev AtIndex (j : Nat) (m : Mem) (i : Nat) := Read64 m (j+8) i

theorem Core.token (S : ExtSpec) (h : Core a m₀ m w)
    (cnt : Read64 m a.used w.length) (off : Read64 m a.off o)
    (idx : AtIndex m₀.nextblock m i) (norm : UnitValue x)
    (hk : m.load .Mint32 (m₀.nextblock+10) 0 = some (.Vint t.kind))
    (hc : m.load unitChunk (m₀.nextblock+9) 0 = some (.Vint x)) :
    let xs := spelling x t
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m (.Ssequence callToken appendTest) E0 mf
        (if w.length+xs.length ≤ a.limit then .normal else ret 2) ∧
      Core a m₀ mf (acc a.limit w xs) ∧ Read64 mf a.used (acc a.limit w xs).length ∧
      Read64 mf a.off o ∧ AtIndex m₀.nextblock mf i := by
  have u := h.pre.usedOld
  have p := h.pre.offOld
  have top := h.top
  obtain ⟨ma,run,h₁,data,keep⟩ := h.emit (tokenArgs S norm hk hc)
  have cnt' := keep h.current.usedOld (by blockArith) (by blockArith) cnt
  have off' := keep h.current.offOld (by blockArith) (by blockArith) off
  have idx' := keep (by blockArith) (by blockArith) (by blockArith) idx
  obtain ⟨mf,add,h₂,cnt'',rest⟩ := h₁.add S cnt' data
  have next := h₁.top
  refine ⟨mf,seq run add,h₂,cnt'',rest h₁.current.offOld h.pre.distinct.symm
    h.pre.dstOff off',rest (by blockArith) (by blockArith) ?_ idx'⟩
  intro eq
  have := h.pre.dest.old _ eq
  blockArith

end Mini
