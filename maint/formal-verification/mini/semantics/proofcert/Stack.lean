import Calls
open CompCert SafeCompCert.CsemDirect.Bigstep
namespace Mini

set_option maxHeartbeats 1500000

-- Stack blocks persist across stores and nested calls, which may increase
-- nextblock but never change the access rights of their caller's blocks.
structure Rights (n : Block) (m m' : Mem) : Prop where
  valid : ∀ {b ch z perm}, b < n →
    m'.validAccess ch b z perm = m.validAccess ch b z perm
  next : m.nextblock ≤ m'.nextblock
  perm : ∀ {b z k p}, b < n → m'.perm b z k p = m.perm b z k p

variable {m m' m'' : Mem} {j n b : Block} {z : Int} {ch : MemoryChunk} {v : Val}

theorem Frame.rights (h : Frame n m m') : Rights n m m' := ⟨h.valid,h.next,h.perm⟩

theorem Frame.weaken (h : Frame n m m') (le : j ≤ n) : Frame j m m' :=
  ⟨fun hb => h.valid (Nat.lt_of_lt_of_le hb le), fun hb => h.read (Nat.lt_of_lt_of_le hb le),
   h.next, fun hb => h.perm (Nat.lt_of_lt_of_le hb le)⟩

theorem Frame.refl (n : Block) (m : Mem) : Frame n m m :=
  ⟨fun _ => rfl, fun _ h => h, Nat.le_refl _, fun _ => rfl⟩

theorem Rights.trans (h : Rights n m m') (k : Rights n m' m'') : Rights n m m'' :=
  ⟨fun hlt => (k.valid hlt).trans (h.valid hlt), Nat.le_trans h.next k.next,
    fun hlt => (k.perm hlt).trans (h.perm hlt)⟩

theorem Rights.weaken (h : Rights n m m') (le : j ≤ n) : Rights j m m' :=
  ⟨fun hb => h.valid (Nat.lt_of_lt_of_le hb le), h.next,
    fun hb => h.perm (Nat.lt_of_lt_of_le hb le)⟩

theorem Rights.store (hs : m.store ch b z v = some m') : Rights n m m' := by
  refine ⟨?_, Nat.le_of_eq (Mem.nextblock_store hs).symm, fun _ => Mem.perm_store hs⟩
  intro a c r p _
  unfold Mem.validAccess
  rw [Mem.rangePerm_store hs]

theorem Rights.weak (h : Rights n m m') (hb : b < n) :
    m'.weakValidPointer b z = m.weakValidPointer b z := by
  unfold Mem.weakValidPointer Mem.validPointer
  rw [h.perm hb, h.perm hb]

theorem Rights.chain (h : Rights m.nextblock m m') (k : Rights m'.nextblock m' m'') :
    Rights m.nextblock m m'' := h.trans (k.weaken h.next)

theorem Owned.through (h : Owned m b z) (r : Rights n m m') (hb : b < n) :
    Owned m' b z :=
  fun i lo hi => by rw [r.perm hb]; exact h i lo hi

def Stack (m : Mem) (j : Block) : List Int → Prop
  | [] => j ≤ m.nextblock
  | l :: ls => Owned m j l ∧ Stack m (j+1) ls

theorem Stack.bound {ls} (h : Stack m j ls) : j + ls.length ≤ m.nextblock := by
  induction ls generalizing j with
  | nil => exact h
  | cons l ls ih =>
    rw [Stack] at h
    have eq : j + (l :: ls).length = j+1+ls.length := by simp [Block, Positive]; omega
    rw [eq]
    exact ih h.2

theorem Stack.through {ls} (h : Stack m j ls) (r : Rights m.nextblock m m') : Stack m' j ls := by
  induction ls generalizing j with
  | nil => exact Nat.le_trans h r.next
  | cons l ls ih =>
    have bound := h.bound
    rw [Stack] at h ⊢
    exact ⟨h.1.through r (Nat.lt_of_lt_of_le (Nat.lt_add_of_pos_right (by simp)) bound), ih h.2⟩

def mkEnv (e : CEnv) (j : Block) : List (Ident × CType) → CEnv
  | [] => e
  | (id,ty) :: rest => mkEnv (e.set id (j,ty)) (j+1) rest

def sizes (ge : CGenv) (xs : List (Ident × CType)) := xs.map (fun x => sizeof ge.genvCenv x.2)

theorem alloc_all (ge : CGenv) (e : CEnv) (xs : List (Ident × CType)) (hp : 1 ≤ m.nextblock) :
    ∃ ma, AllocVariables ge e m xs (mkEnv e m.nextblock xs) ma ∧
      Frame m.nextblock m ma ∧ Stack ma m.nextblock (sizes ge xs) := by
  induction xs generalizing e m with
  | nil => exact ⟨m,.alloc_variables_nil _ _,Frame.refl _ _,Nat.le_refl _⟩
  | cons x xs ih =>
    obtain ⟨id,ty⟩ := x
    let l := sizeof ge.genvCenv ty
    let m₁ := (m.alloc 0 l).1
    have inc : m.nextblock < m₁.nextblock := Nat.lt_succ_self _
    obtain ⟨ma, a, f, s⟩ :=
      ih (m := m₁) (e.set id (m.nextblock,ty)) (Nat.le_trans hp (Nat.le_of_lt inc))
    refine ⟨ma, .alloc_variables_cons _ _ _ _ _ m₁ m.nextblock _ _ rfl a,
      (Frame.alloc _ (Nat.le_refl _)).trans (f.weaken (Nat.le_of_lt inc)), ?_⟩
    exact And.intro ((newOwned m l hp).through f.rights inc) s

-- All parameters of append, scan and the public function are pointers or
-- unsigned long. They are all stored with Mint64 by this target.
def Bindable (e : CEnv) (j : Block) :
    List (Ident × CType) → List Val → List Int → Prop
  | [], [], _ => True
  | (x,t) :: ps, w :: ws, l :: ls =>
    l = 8 ∧ e.get x = some (j,t) ∧ accessMode t = .By_value .Mint64 ∧
    typeIsVolatile t = false ∧ Val.loadResult .Mint64 w = w ∧ Bindable e (j+1) ps ws ls
  | _, _, _ => False

def Loaded (m : Mem) (j : Block) : List Val → Prop
  | [] => True
  | w :: ws => m.load .Mint64 j 0 = some w ∧ Loaded m (j+1) ws

theorem bind_all (ge : CGenv) {e : CEnv} {ps : List (Ident × CType)} {vs ls}
    (hp : 1 ≤ j) (stk : Stack m j ls) (ok : Bindable e j ps vs ls) :
    ∃ mb, BindParameters ge e m ps vs mb ∧ Frame j m mb ∧
      Rights m.nextblock m mb ∧ Loaded mb j vs := by
  induction ps generalizing m j vs ls with
  | nil =>
    cases vs
    · exact ⟨m, .bind_parameters_nil _, Frame.refl _ _, (Frame.refl _ _).rights, trivial⟩
    · exact False.elim ok
  | cons x ps ih =>
    obtain ⟨id,t⟩ := x
    cases vs with
    | nil => exact False.elim ok
    | cons w ws =>
      cases ls with
      | nil => exact False.elim ok
      | cons l ls =>
        rw [Bindable] at ok
        obtain ⟨rfl,get,access,vol,norm,ok⟩ := ok
        rw [Stack] at stk
        obtain ⟨m₁, hs⟩ := writable_store (stk.1.writable (ch := .Mint64) rfl) w
        obtain ⟨mb,bind,fr,rights,loads⟩ :=
          ih (Nat.le_add_left 1 j) (stk.2.through (Rights.store hs)) ok
        have hl := Mem.load_store_same hp hs
        rw [norm] at hl
        exact ⟨mb, .bind_parameters_cons _ _ _ _ _ _ _ _ _ _ get
          (.assign_loc_value _ _ _ access vol hs) bind,
          (Frame.store hp (Nat.le_refl _) hs).trans (fr.weaken (Nat.le_succ _)),
          (Rights.store hs).chain rights, And.intro (fr.read (Nat.lt_succ_self _) hl) loads⟩

def localEnv (f : CompCert.Function) (j : Block) := mkEnv emptyEnv j (f.fnParams ++ f.fnVars)
def localSizes (ge : CGenv) (f : CompCert.Function) := sizes ge (f.fnParams ++ f.fnVars)

theorem enter (ge : CGenv) (f : CompCert.Function) (vs : List Val) (hp : 1 ≤ m.nextblock)
    (ok : Bindable (localEnv f m.nextblock) m.nextblock f.fnParams vs (localSizes ge f)) :
    ∃ ma mb, AllocVariables ge emptyEnv m (f.fnParams ++ f.fnVars) (localEnv f m.nextblock) ma ∧
      BindParameters ge (localEnv f m.nextblock) ma f.fnParams vs mb ∧
      Frame m.nextblock m mb ∧ Stack mb m.nextblock (localSizes ge f) ∧ Loaded mb m.nextblock vs := by
  obtain ⟨ma,alloc,frame,stk⟩ := alloc_all ge emptyEnv (f.fnParams ++ f.fnVars) hp
  obtain ⟨mb,bind,frame',rights,loads⟩ := bind_all ge hp stk ok
  exact ⟨ma,mb,alloc,bind,frame.trans frame',stk.through rights,loads⟩

def CanFree (j : Block) (m : Mem) : List (Block × Int × Int) → Prop
  | [] => True
  | (q,lo,hi) :: rest =>
    lo = 0 ∧ j ≤ q ∧ Owned m q hi ∧ (∀ t ∈ rest, t.1 ≠ q) ∧ CanFree j m rest

theorem CanFree.after {xs l} (h : CanFree j m xs)
    (sep : ∀ t ∈ xs, t.1 ≠ b) (pos : 1 ≤ b)
    (hf : m.free b 0 l = some m') : CanFree j m' xs := by
  induction xs with
  | nil => trivial
  | cons t xs ih =>
    obtain ⟨q,lo,hi⟩ := t
    rw [CanFree] at h ⊢
    exact ⟨h.1,h.2.1,h.2.2.1.free pos (sep _ List.mem_cons_self) hf,
      h.2.2.2.1,ih h.2.2.2.2 (fun t ht => sep t (List.mem_cons_of_mem _ ht))⟩

theorem release_all {xs} (hp : 1 ≤ j) (h : CanFree j m xs) :
    ∃ mf, m.freeList xs = some mf ∧ Frame j m mf := by
  induction xs generalizing m with
  | nil => exact ⟨m,rfl,Frame.refl _ _⟩
  | cons t xs ih =>
    obtain ⟨q,lo,hi⟩ := t
    rw [CanFree] at h
    obtain ⟨rfl,le,own,sep,rest⟩ := h
    have pos := Nat.le_trans hp le
    obtain ⟨m₁,hf⟩ := own.release
    obtain ⟨mf,free,frame⟩ := ih (rest.after sep pos hf)
    exact ⟨mf, by simp [Mem.freeList,hf,free], (Frame.free pos le hf).trans frame⟩

end Mini
