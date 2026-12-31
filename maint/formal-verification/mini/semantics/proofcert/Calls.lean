import Fragment
import Copy

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 2000000
set_option maxRecDepth 5000

-- Changes confined to fresh stack blocks, above an arbitrary caller frame.
structure Frame (n : Block) (m m' : Mem) : Prop where
  valid : ∀ {b ch z perm}, b < n →
    m'.validAccess ch b z perm = m.validAccess ch b z perm
  read : ∀ {b ch z v}, b < n → m.load ch b z = some v → m'.load ch b z = some v
  next : m.nextblock ≤ m'.nextblock
  perm : ∀ {b z k p}, b < n → m'.perm b z k p = m.perm b z k p

variable {m m' m'' : Mem} {b j n : Block} {z l : Int}
  {ch : MemoryChunk} {v : Val}

theorem Frame.trans (h : Frame n m m') (k : Frame n m' m'') : Frame n m m'' :=
  ⟨fun hlt => (k.valid hlt).trans (h.valid hlt), fun hlt hread => k.read hlt (h.read hlt hread),
   Nat.le_trans h.next k.next, fun hlt => (k.perm hlt).trans (h.perm hlt)⟩

theorem Frame.alloc (l : Int) (h : n ≤ m.nextblock) : Frame n m (m.alloc 0 l).1 := by
  constructor
  · intro b ch z p hb
    unfold Mem.validAccess
    rw [Mem.rangePerm_alloc_other _ _ _ (Nat.ne_of_lt (Nat.lt_of_lt_of_le hb h))]
  · intro b ch z v hb hl
    exact Mem.load_alloc_other _ _ _ (decide_eq_true (Nat.lt_of_lt_of_le hb h)) hl
  · exact Nat.le_succ _
  · intro b z k p hb
    exact Mem.perm_alloc_other _ _ _ (Nat.ne_of_lt (Nat.lt_of_lt_of_le hb h))

theorem Frame.store (hp : 1 ≤ b) (h : n ≤ b) (hs : m.store ch b z v = some m') :
    Frame n m m' := by
  constructor
  · intro a c r p _
    unfold Mem.validAccess
    rw [Mem.rangePerm_store hs]
  · intro a c r w ha hl
    exact Mem.load_store_other hp hs hl (.inl (Nat.ne_of_lt (Nat.lt_of_lt_of_le ha h)))
  · exact Nat.le_of_eq (Mem.nextblock_store hs).symm
  · exact fun _ => Mem.perm_store hs

theorem Frame.free (hp : 1 ≤ b) (h : n ≤ b) (hf : m.free b 0 l = some m') :
    Frame n m m' := by
  constructor
  · intro a c r p ha
    unfold Mem.validAccess
    rw [Mem.rangePerm_free_outside hp hf (fun _ _ _ =>
      .inl (Nat.ne_of_lt (Nat.lt_of_lt_of_le ha h)))]
  · intro a c r w ha hl
    rwa [Mem.load_free hp hf (fun _ _ _ => .inl (Nat.ne_of_lt (Nat.lt_of_lt_of_le ha h)))]
  · exact Nat.le_of_eq (Mem.nextblock_free hf).symm
  · intro a r k p ha
    exact Mem.perm_free_outside hp hf (.inl (Nat.ne_of_lt (Nat.lt_of_lt_of_le ha h)))

def Owned (m : Mem) (b : Block) (l : Int) : Prop :=
  ∀ z, 0 ≤ z → z < l → m.perm b z .Cur .Freeable = true

theorem newOwned (m : Mem) (l : Int) (h : 1 ≤ m.nextblock) :
    Owned (m.alloc 0 l).1 m.nextblock l := by
  intro z lo hi
  simp [Mem.perm, Mem.alloc, PMap.set, PMap.get, PTree.get_set_same h, lo, hi,
    permOrder', Permission.order]

theorem Owned.alloc (h : Owned m b z) (l : Int) (hne : b ≠ m.nextblock) :
    Owned (m.alloc 0 l).1 b z :=
  fun i lo hi => by rw [Mem.perm_alloc_other _ _ _ hne]; exact h i lo hi

theorem Owned.store {q : Block} {r : Int} (h : Owned m b z)
    (hs : m.store ch q r v = some m') : Owned m' b z :=
  fun i lo hi => by rw [Mem.perm_store hs]; exact h i lo hi

theorem Owned.writes {q : Block} {r : Int} {xs : List I32} (h : Owned m b z)
    (hs : Writes q m r xs m') : Owned m' b z := by
  induction hs with
  | nil => exact h
  | cons hs _ ih => exact ih (h.store hs)

theorem Owned.free {q : Block} {r : Int} (h : Owned m b z)
    (hq : 1 ≤ q) (ne : b ≠ q) (hf : m.free q 0 r = some m') : Owned m' b z :=
  fun i lo hi => by rw [Mem.perm_free_outside hq hf (.inl ne)]; exact h i lo hi

theorem Owned.range {z : Int} (h : Owned m b l) (lo : 0 ≤ z) (p : Permission) :
    m.rangePerm b z l .Cur p = true := by
  rw [Mem.rangePerm]
  split
  · rename_i lt
    have hp := h z lo lt
    have enough : m.perm b z .Cur p = true := by
      unfold Mem.perm permOrder' at hp ⊢
      cases hv : PMap.get b m.memAccess z .Cur with
      | none => simp [hv] at hp
      | some q =>
        cases q <;> cases p <;> simp [hv, Permission.order, Permission.rank] at hp ⊢
    rw [Bool.and_eq_true]
    exact ⟨enough, h.range (z := z+1) (by omega) p⟩
  · rfl
termination_by (l - z).toNat
decreasing_by omega

theorem Owned.writable (h : Owned m b ch.size) (align : zdivides ch.align 0 = true) :
    m.validAccess ch b 0 .Writable = true := by
  unfold Mem.validAccess
  rw [Int.zero_add, Bool.and_eq_true]
  exact ⟨h.range (Int.le_refl _) _, align⟩

theorem Owned.release (h : Owned m b l) : ∃ mf, m.free b 0 l = some mf := by
  simp [Mem.free, h.range (Int.le_refl _) .Freeable]

def env3 (j : Block) := ((emptyEnv.set 38 (j,T7)).set 39 (j+1,unitTy)).set 40 (j+2,ptrTy)

macro "blockArith" : tactic => `(tactic| (simp only [Block, Positive] at *; omega))

theorem env3_blocks (ge : CGenv) (j : Block) :
    blocksOfEnv ge (env3 j) = [(j+2,0,8),(j,0,4),(j+1,0,unitChunk.size)] := by
  simp [env3,emptyEnv,PTree.empty,PTree.set]
  rfl

theorem free3 (ge : CGenv) (hj : 1 ≤ j)
    (h₀ : Owned m j 4) (h₁ : Owned m (j+1) unitChunk.size) (h₂ : Owned m (j+2) 8) :
    ∃ mf, m.freeList (blocksOfEnv ge (env3 j)) = some mf ∧ Frame j m mf := by
  obtain ⟨ma, ha⟩ := h₂.release
  have h₀' := h₀.free (by blockArith : 1 ≤ j+2) (by blockArith) ha
  have h₁' := h₁.free (by blockArith : 1 ≤ j+2) (by blockArith) ha
  obtain ⟨mb, hb⟩ := h₀'.release
  obtain ⟨mf, hc⟩ := (h₁'.free hj (by blockArith) hb).release
  refine ⟨mf, ?_, (Frame.free (by blockArith) (by blockArith) ha).trans
    ((Frame.free hj (by blockArith) hb).trans (Frame.free (by blockArith) (by blockArith) hc))⟩
  simp [env3_blocks, Mem.freeList, ha, hb, hc]

variable {p : Block} {c : I32}

theorem fragment_entry (ge : CGenv) (k : I32) (norm : UnitValue c)
    (pos : 1 ≤ p) (old : p < m.nextblock)
    (hw : ∀ i : Nat, i < 5 → m.validAccess unitChunk p (byteAt i) .Writable = true) :
    let j := m.nextblock
    ∃ ma mb, AllocVariables ge emptyEnv m (fn_fragment.fnParams ++ fn_fragment.fnVars)
        (env3 j) ma ∧
      BindParameters ge (env3 j) ma fn_fragment.fnParams [.Vint k,.Vint c,.Vptr p 0] mb ∧
      Frame j m mb ∧ Owned mb j 4 ∧ Owned mb (j+1) unitChunk.size ∧ Owned mb (j+2) 8 ∧
      localVal (env3 j) mb 38 T7 .Mint32 (.Vint k) ∧ Scratch (env3 j) mb p c := by
  let j := m.nextblock
  have hj : 1 ≤ j := Nat.le_trans pos (Nat.le_of_lt old)
  let m₁ := (m.alloc 0 4).1
  let m₂ := (m₁.alloc 0 unitChunk.size).1
  let ma := (m₂.alloc 0 8).1
  have e₁ : m₁.nextblock = j + 1 := rfl
  have e₂ : m₂.nextblock = j + 2 := rfl
  have h₀ : Owned ma j 4 := ((newOwned m 4 hj).alloc unitChunk.size
    (Nat.ne_of_lt (Nat.lt_succ_self _))).alloc 8 (by rw [e₂]; exact Nat.ne_of_lt (by blockArith))
  have h₁ : Owned ma (j+1) unitChunk.size :=
    (newOwned m₁ unitChunk.size (by rw [e₁]; blockArith)).alloc 8 (by rw [e₁, e₂]; blockArith)
  have h₂ : Owned ma (j+2) 8 := newOwned m₂ 8 (by rw [e₂]; blockArith)
  have g₀ : (env3 j).get 38 = some (j, T7) := by
    simp [env3, PTree.get_set_ne (show 38 ≠ 40 by decide),
      PTree.get_set_ne (show 38 ≠ 39 by decide), PTree.get_set_same (show 1 ≤ 38 by decide)]
  have g₁ : (env3 j).get 39 = some (j+1, unitTy) := by
    simp [env3, PTree.get_set_ne (show 39 ≠ 40 by decide),
      PTree.get_set_same (show 1 ≤ 39 by decide)]
  have g₂ : (env3 j).get 40 = some (j+2, ptrTy) := by
    simp [env3, PTree.get_set_same (show 1 ≤ 40 by decide)]
  obtain ⟨ma₁, hs₀⟩ := writable_store (h₀.writable (ch := .Mint32) rfl) (.Vint k)
  obtain ⟨ma₂, hs₁⟩ := writable_store ((h₁.store hs₀).writable (ch := unitChunk) rfl) (.Vint c)
  obtain ⟨mb, hs₂⟩ := writable_store
    (((h₂.store hs₀).store hs₁).writable (ch := .Mint64) rfl) (.Vptr p 0)
  have frame : Frame j m mb :=
    (Frame.alloc 4 (Nat.le_refl _)).trans
      ((Frame.alloc unitChunk.size (show j ≤ m₁.nextblock by rw [e₁]; blockArith)).trans
      ((Frame.alloc 8 (show j ≤ m₂.nextblock by rw [e₂]; blockArith)).trans
      ((Frame.store hj (Nat.le_refl _) hs₀).trans
      ((Frame.store (by blockArith) (by blockArith) hs₁).trans
        (Frame.store (by blockArith) (by blockArith) hs₂)))))
  refine ⟨ma, mb, ?_, ?_, frame, ((h₀.store hs₀).store hs₁).store hs₂,
    ((h₁.store hs₀).store hs₁).store hs₂, ((h₂.store hs₀).store hs₁).store hs₂,
    ⟨j, g₀, ?_⟩, ⟨⟨_, g₂, Mem.load_store_same (by blockArith) hs₂⟩, ⟨_, g₁, ?_⟩, norm, pos,
     ?_, ?_, fun i hi => (frame.valid old).trans (hw i hi)⟩⟩
  · exact .alloc_variables_cons _ _ _ _ _ m₁ j _ _ rfl
      (.alloc_variables_cons _ _ _ _ _ m₂ (j+1) _ _ rfl
        (.alloc_variables_cons _ _ _ _ _ ma (j+2) _ _ rfl (.alloc_variables_nil _ _)))
  · exact .bind_parameters_cons _ _ _ _ _ _ _ _ _ _ g₀
      (.assign_loc_value _ .Mint32 _ rfl rfl hs₀)
      (.bind_parameters_cons _ _ _ _ _ _ _ _ _ _ g₁
        (.assign_loc_value _ unitChunk _ rfl rfl hs₁)
        (.bind_parameters_cons _ _ _ _ _ _ _ _ _ _ g₂
          (.assign_loc_value _ .Mint64 _ rfl rfl hs₂) (.bind_parameters_nil _)))
  · exact Mem.load_store_other (by blockArith) hs₂
      (Mem.load_store_other (by blockArith) hs₁ (Mem.load_store_same hj hs₀) (.inl (by blockArith)))
      (.inl (by blockArith))
  · have hl := Mem.load_store_same (by blockArith) hs₁
    rw [show Val.loadResult unitChunk (.Vint c) = .Vint c from norm] at hl
    exact Mem.load_store_other (by blockArith) hs₂ hl (.inl (by blockArith))
  · intro a t ha
    change (env3 j).get 40 = _ at ha
    rw [g₂, Option.some.injEq, Prod.mk.injEq] at ha
    have : p < j := old
    blockArith
  · intro a t ha
    change (env3 j).get 39 = _ at ha
    rw [g₁, Option.some.injEq, Prod.mk.injEq] at ha
    have : p < j := old
    blockArith

theorem fragment_call (S : ExtSpec) (ge : CGenv) (t : Token) (norm : UnitValue c)
    (pos : 1 ≤ p) (old : p < m.nextblock)
    (hw : ∀ i : Nat, i < 5 → m.validAccess unitChunk p (byteAt i) .Writable = true) :
    ∃ mf mb mc, EvalFuncall S ge m (.Internal fn_fragment) [.Vint t.kind,.Vint c,.Vptr p 0]
        E0 mf (.Vlong (word (spelling c t).length)) ∧
      Frame m.nextblock m mb ∧ Writes p mb 0 (spelling c t) mc ∧ Frame m.nextblock mc mf := by
  obtain ⟨ma, mb, alloc, bind, frame, h₀, h₁, h₂, hk, scratch⟩ :=
    fragment_entry ge t.kind norm pos old hw
  obtain ⟨mc, run, writes⟩ := fragment_body S ge t hk scratch
  obtain ⟨mf, free, frame'⟩ := free3 ge (Nat.le_trans pos (Nat.le_of_lt old))
    (h₀.writes writes) (h₁.writes writes) (h₂.writes writes)
  refine ⟨mf, mb, mc, .eval_funcall_internal _ _ _ _ _ _ _ _ _ _ _ ?_ alloc bind run
    ?_ free, frame, writes, frame'⟩
  · repeat' first | exact .list_norepet_nil | refine .list_norepet_cons _ _ (by decide) ?_
  · cases t <;> simp only [spelling]
    all_goals try split
    all_goals exact ⟨(by intro contra; cases contra), rfl⟩

#print axioms fragment_call
end Mini
