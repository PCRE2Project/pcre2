import Link

open CompCert SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1800000
set_option maxRecDepth 5000

def ptr : Option Block → Val
  | none => .Vlong 0
  | some b => .Vptr b 0

theorem ptr_load (d : Option Block) : Val.loadResult .Mint64 (ptr d) = ptr d := by
  cases d <;> rfl

abbrev W64 (m : Mem) (q : Block) := m.validAccess .Mint64 q 0 .Writable = true
abbrev Read64 (m : Mem) (q : Block) (n : Nat) := m.load .Mint64 q 0 = some (.Vlong (word n))

def Cells (m : Mem) (d : Option Block) (u : Nat) (w : List I32) :=
  ∀ b, d = some b → ∀ i (hi : i < w.length),
    m.load unitChunk b (byteAt (u+i)) = some (.Vint w[i])

structure Dest (m : Mem) (d : Option Block) (l : Nat) : Prop where
  pos : ∀ b, d = some b → 1 ≤ b
  old : ∀ b, d = some b → b < m.nextblock
  bytes : ∀ b, d = some b → byteAt l ≤ 2^64
  weak : ∀ b, d = some b → m.weakValidPointer b 0 = true
  space : ∀ b, d = some b → ∀ i, i < l → m.validAccess unitChunk b (byteAt i) .Writable = true

variable {m ma mb mc mf : Mem} {d : Option Block} {u l j p q : Nat}
  {w : List I32}

theorem destNone : Dest m none l :=
  ⟨by simp, by simp, by simp, by simp, by simp⟩

theorem Dest.through (h : Dest m d l) (r : Rights m.nextblock m mf) : Dest mf d l :=
  ⟨h.pos, fun b eq => Nat.lt_of_lt_of_le (h.old b eq) r.next, h.bytes,
    fun b eq => (r.weak (h.old b eq)).trans (h.weak b eq),
    fun b eq i hi => (r.valid (h.old b eq)).trans (h.space b eq i hi)⟩

theorem word_nat (h : u < 2^64) : (word u).toNat = u := Nat.mod_eq_of_lt h

structure AppPre (m : Mem) (d : Option Block) (p q u l : Nat) (w : List I32) : Prop where
  dest : Dest m d l
  qpos : 1 ≤ q
  qold : q < m.nextblock
  pold : p < m.nextblock
  qsep : d ≠ some q
  psep : d ≠ some p
  room : W64 m q
  count : Read64 m q u
  le : u ≤ l
  small : l < 2^64
  short : w.length < 2^64
  data : Cells m (some p) 0 w
  norm : ∀ x ∈ w, UnitValue x

structure AppPost (m mf : Mem) (d : Option Block) (q u : Nat) (w : List I32) : Prop where
  rights : Rights m.nextblock m mf
  count : Read64 mf q (u + w.length)
  written : Cells mf d u w
  keep : ∀ {b ch z v}, b < m.nextblock → b ≠ q →
    (d ≠ some b ∨ z + MemoryChunk.size ch ≤ byteAt u ∨ byteAt (u+w.length) ≤ z) →
    m.load ch b z = some v → mf.load ch b z = some v

theorem Copies.rights {a : Layout} {i n} (h : Copies a i m mf) : Rights n m mf := by
  induction h with
  | done => exact (Frame.refl _ _).rights
  | step _ hs ht _ ih => exact (Rights.store hs).trans ((Rights.store ht).trans ih)

def appArgs (d : Option Block) (p q l n : Nat) :=
  [ptr d,.Vlong (word l),.Vptr q 0,.Vptr p 0,.Vlong (word n)]

macro "bind64" : tactic =>
  `(tactic| (repeat' first | apply And.intro | rfl | exact True.intro | apply ptr_load | getLocal))

theorem appEntry (d : Option Block) (p q l n j : Nat) :
    Bindable (appEnv j) j fn_append.fnParams (appArgs d p q l n) appSizes := by
  bind64

theorem appGet (j : Nat) (x : Ident) (lo : 42 ≤ x) (hi : x ≤ 46)
    (b : Block) (t : CType) (h : (appEnv j).get x = some (b,t)) :
    j ≤ b ∧ b < j+5 := by
  have cases : x = 42 ∨ x = 43 ∨ x = 44 ∨ x = 45 ∨ x = 46 := by
    simp only [Ident,Positive] at *; omega
  rcases cases with rfl|rfl|rfl|rfl|rfl <;>
    simp (disch := decide) only [appEnv,mkEnv,PTree.get_set_ne,PTree.get_set_same,
      Option.some.injEq, Prod.mk.injEq,Block,Positive] at h ⊢ <;> omega

theorem appBody (S : ExtSpec) (pre : AppPre m d p q u l w)
    (fr : Frame m.nextblock m mb) (stk : Stack mb m.nextblock appSizes)
    (params : Loaded mb m.nextblock (appArgs d p q l w.length)) :
    let j := m.nextblock
    ∃ mc, ExecStmt S globals (appEnv j) mb fn_append.fnBody E0 mc
        (ret (if u+w.length ≤ l then 1 else 0)) ∧
      Stack mc j appSizes ∧
      (if u+w.length ≤ l then AppPost m mc d q u w else Frame j m mc) := by
  let j : Nat := m.nextblock
  have jp : 1 ≤ j := Nat.le_trans pre.qpos (Nat.le_of_lt pre.qold)
  have wu := word_nat (Nat.lt_of_le_of_lt pre.le pre.small)
  have wl := word_nat pre.small
  have wn := word_nat pre.short
  obtain ⟨buf,lim,used,txt,num,_⟩ := params
  have h : Count (appEnv j) mb q 0 (word u) (word l) (word w.length) :=
    ⟨⟨j+1,by getLocal,lim⟩,⟨j+4,by getLocal,num⟩,⟨j+2,by getLocal,used⟩,
      fr.read pre.qold pre.count, by rw [wu,wl]; exact pre.le⟩
  have hb : localVal (appEnv j) mb 42 ptrTy .Mint64 (ptr d) := ⟨j,by getLocal,buf⟩
  have space : W64 mb q := (fr.valid pre.qold).trans pre.room
  dsimp only
  by_cases fit : u+w.length ≤ l
  · rw [ite_eq_left fit]
    have ok : (word u).toNat + (word w.length).toNat ≤ (word l).toNat := by rwa [wu,wn,wl]
    cases d with
    | none =>
      obtain ⟨mc,run,hs,hl,_⟩ := append_query S globals h hb ok pre.qpos space
      refine ⟨mc,run,stk.through (Rights.store hs),?_⟩
      rw [ite_eq_left fit]
      refine ⟨fr.rights.trans (Rights.store hs),?_,by simp [Cells],?_⟩
      · unfold Read64 word
        rw [BitVec.ofNat_add]
        exact hl
      · intro b ch z v old ne _ read
        exact Mem.load_store_other pre.qpos hs (fr.read old read) (.inl ne)
    | some b =>
      have pd := pre.dest.pos b rfl
      have old : b < j := pre.dest.old b rfl
      have sep : b ≠ q := fun eq => pre.qsep (congrArg some eq)
      let a : Layout := ⟨q,0,j+5,b,p,word u,word l,word w.length,fun i => w[i]?.getD 0⟩
      have cp : CopyState (appEnv j) mb a := by
        refine ⟨h,hb,⟨j+3,by getLocal,txt⟩,by getLocal,ok,?_,by dsimp [a]; blockArith,
          pd,pre.qpos,by dsimp [a]; blockArith,?_,?_,?_,space,?_⟩
        · dsimp only [a]; rw [wl]; exact pre.dest.bytes b rfl
        · intro r hr
          have op : p < j := pre.pold
          have oq : q < j := pre.qold
          have bp : b ≠ p := fun eq => pre.psep (congrArg some eq)
          dsimp only [a] at hr ⊢
          refine ⟨by blockArith, by blockArith, ?_⟩
          intro x lo hi c t get
          have := appGet j x lo hi c t get
          blockArith
        · intro i hi
          dsimp only [a] at hi ⊢
          rw [wn] at hi
          rw [List.getElem?_eq_getElem hi, Option.getD_some]
          have read := pre.data p rfl i hi
          rw [Nat.zero_add] at read
          exact ⟨fr.read pre.pold read,pre.norm _ (List.getElem_mem hi)⟩
        · intro i hi
          dsimp only [a] at hi ⊢
          rw [wn] at hi
          rw [wu,fr.valid old]
          exact pre.dest.space b rfl _ (by omega)
        · obtain ⟨_,_,_,_,_,own,_⟩ := stk
          exact own.writable (ch := .Mint64) rfl
      obtain ⟨_,_,mc,run,init,copy,finish,len,_⟩ :=
        append_write S globals cp ((fr.rights.weak old).trans (pre.dest.weak b rfl))
      have rights : Rights mb.nextblock mb mc :=
        (Rights.store init).trans (copy.rights.trans (Rights.store finish))
      refine ⟨mc,run,stk.through rights,?_⟩
      rw [ite_eq_left fit]
      refine ⟨fr.rights.chain rights,?_,?_,?_⟩
      · unfold Read64 word
        rw [BitVec.ofNat_add]
        exact len
      · intro b' eq i hi
        cases eq
        have lt : i < a.n.toNat := by dsimp only [a]; rwa [wn]
        have read := copy.readback pd cp.indexPos cp.distinct.symm
          (fun i hi => (cp.input i hi).2) i (Nat.zero_le _) lt
        dsimp only [a] at read
        rw [wu,List.getElem?_eq_getElem hi,Option.getD_some] at read
        exact Mem.load_store_other pre.qpos finish read (.inl sep)
      · intro c ch z v hc ne away read
        have neq : c ≠ a.index := Nat.ne_of_lt (Nat.lt_of_lt_of_le hc (Nat.le_add_right _ 5))
        refine Mem.load_store_other pre.qpos finish
          (copy.preserve pd cp.indexPos neq
            (Mem.load_store_other cp.indexPos init (fr.read hc read) (.inl neq)) ?_) (.inl ne)
        dsimp only [a]
        rw [wu,wn]
        rcases away with h | h
        · exact .inl (fun eq => h (congrArg some eq.symm))
        · exact .inr h
  · simp only [ite_eq_right fit]
    exact ⟨mb, append_reject S globals h (by rw [wu,wn,wl]; omega), stk,fr⟩

theorem append_call (S : ExtSpec) (pre : AppPre m d p q u l w) :
    ∃ mf, EvalFuncall S globals m (.Internal fn_append) (appArgs d p q l w.length)
        E0 mf (.Vint (if u+w.length ≤ l then 1 else 0)) ∧
      (if u+w.length ≤ l then AppPost m mf d q u w else Frame m.nextblock m mf) := by
  have hp := Nat.le_trans pre.qpos (Nat.le_of_lt pre.qold)
  obtain ⟨ma,mb,alloc,bind,fr,stk,params⟩ :=
    enter globals fn_append _ hp (appEntry d p q l w.length m.nextblock)
  obtain ⟨mc,run,stk',post⟩ := appBody S pre fr stk params
  obtain ⟨mf,free,leave⟩ := releaseApp hp stk'
  refine ⟨mf,.eval_funcall_internal _ _ _ _ _ _ _ _ _ _ _ ?_ alloc bind run ?_ free,?_⟩
  · repeat' first | exact .list_norepet_nil | refine .list_norepet_cons _ _ (by decide) ?_
  · exact ⟨(by intro contra; cases contra),rfl⟩
  · split at post <;> rename_i h
    · rw [ite_eq_left h]
      exact ⟨post.rights.trans leave.rights,leave.read pre.qold post.count,
        fun b eq i hi => leave.read (pre.dest.old b eq) (post.written b eq i hi),
        fun hb ne sep hl => leave.read hb (post.keep hb ne sep hl)⟩
    · rw [ite_eq_right h]
      exact post.trans leave

#print axioms append_call
end Mini
