
abbrev limit := mx / unitBytes - 1

structure Answer where
  status : Nat
  length : Nat
  pos : Nat
  cells : Cells

def expected (result : Report) (buf : Block) (capacity : Nat) (old : Cells) : Answer :=
  if result.rc ≠ 0 then ⟨result.rc,0,result.pos,old⟩
  else if buf = null then ⟨0,result.word.length,result.pos,old⟩
  else if capacity ≤ result.word.length then ⟨3,result.word.length,result.pos,old⟩
  else ⟨0,result.word.length,result.pos,fill (result.word ++ [0]) old⟩

-- Existential time, universal extra fuel. Scratch is not observable by
-- the caller; all the other blocks are specified exactly.
def Done (s : State) (g : List Nat) (a : Answer) :=
  ∃ time scratch, ∀ extra,
    run code mx (extra+time) s =
      some (a.status, mem g a.cells (some a.length) (some a.pos) scratch)

theorem doneEdge {s z a} (e : Edge s z) (ok : Done z g a) : Done s g a := by
  obtain ⟨k,edge⟩ := e
  obtain ⟨time,t,run⟩ := ok
  exact ⟨time+k,t,fun extra => by rw [← Nat.add_assoc,edge,run]⟩

abbrev wrapper (p : Block) (len : Nat) (b : Block) (cap : Nat) (rc : Value) :=
  args p len b cap ++ [num limit,rc]

theorem writePass (cap : Nat) (input : g.length ≤ mx) (units : ∀ a ∈ g, a ≤ top)
    (ptrOk : p = src ∨ (p = null ∧ g = []))
    (bounded : cap ≤ mx) (room : cap ≤ d.length)
    (res : Report) (first : spec g limit = res) (success : res.rc = 0)
    (fit : res.word.length < cap) :
    Done (st 448 (wrapper p g.length dst cap (num 0)) [] []
      (mem g d (some res.word.length) (some res.pos) t))
      g ⟨0,res.word.length,res.pos,fill (res.word ++ [0]) d⟩ := by
  have pass := replay (emit 0 [92,65] :: transform 0 g) limit g.length []
    (by change (spec g limit).rc = 0; rw [first,success])
  have second : spec g (cap-1) = res := by
    rw [← first]
    apply pass.2.2
    change (spec g limit).word.length ≤ cap-1
    rw [first]; omega
  have minimum : 2 ≤ res.word.length := by
    have h : spec g limit = measure limit g.length [92,65] (transform 0 g) := by
      unfold spec
      rw [measure,ite_eq_left (by decide)]
      rfl
    rw [← first,h]
    exact (replay _ _ _ _ (by rw [← h,first,success])).1
  let e := wrapper p g.length dst cap (num 0)
  let h := mem g d (some res.word.length) (some res.pos) t
  obtain ⟨t',again⟩ := scan (u := some res.word.length) (o := some res.pos) (t := t)
    ⟨458,e,[]⟩ [] input units ptrOk (b := dst) (d := d) (lim := cap-1)
    (.inr ⟨rfl,by omega⟩) (by omega) (by omega)
  rw [second,success,show written dst res.word d = fill res.word d by simp [written]] at again
  refine doneEdge (s := st 448 e [] [] h) (z := st 455 e
    [num (cap-1),ptr dst,num g.length,ptr p] [] h) ⟨7,fun n => ?_⟩ ?_
  · exact subStep (e := e) (vs := [ptr dst,num g.length,ptr p]) (cs := []) (h := h)
      (n := n) (pc := 455) (a := cap) (b := 1) (by omega)
  refine doneEdge (Edge.trans ⟨3,fun _ => rfl⟩ again) ?_
  have space : res.word.length < d.length := by omega
  refine ⟨14,t',?_⟩
  intro n
  change pending (n+2) 470 .store e [num 0,num res.word.length,ptr dst] []
    (mem g (fill res.word d) (some res.word.length) (some res.pos) t') = _
  rw [storeStep (saveDst (by rw [fillLen (by omega)]; exact space)), fillNext space]
  rfl

theorem afterMeasure (cap : Nat) (input : g.length ≤ mx) (units : ∀ a ∈ g, a ≤ top)
    (ptrOk : p = src ∨ (p = null ∧ g = [])) (bounded : cap ≤ mx) (room : legal b cap d)
    (res : Report) (first : spec g limit = res) :
    Done (st 422 (wrapper p g.length b cap unset) [num res.rc] []
      (mem g d (some res.word.length) (some res.pos) t))
      g (expected res b cap d) := by
  let h := mem g d (some res.word.length) (some res.pos) t
  let e := wrapper p g.length b cap (num res.rc)
  by_cases ok : res.rc = 0
  · rw [ok]
    simp only [expected,ok,ne_eq,not_true_eq_false,↓reduceIte]
    rcases room with rfl | ⟨rfl,space⟩
    · exact ⟨11,t,fun _ => rfl⟩
    · let env := wrapper p g.length dst cap (num 0)
      refine doneEdge (z := st 445 env [flag (cap ≤ res.word.length)] [] h) ⟨14,fun _ => rfl⟩ ?_
      by_cases small : cap ≤ res.word.length
      · rw [show flag (cap ≤ res.word.length) = num 1 by simp [flag,small]]
        simp only [small,↓reduceIte]
        exact ⟨3,t,fun _ => rfl⟩
      · rw [show flag (cap ≤ res.word.length) = num 0 by simp [flag,small]]
        simp only [small,↓reduceIte]
        exact doneEdge ⟨1,fun _ => rfl⟩ (writePass cap input units ptrOk bounded space
          res first ok (by omega))
  · rw [expected,ite_eq_left ok]
    refine doneEdge (z := st 427 e [] [] h) ?_ ?_
    · refine ⟨5,?_⟩
      intro n
      change run code mx (n+1) (st 426 e [flag (res.rc != 0)] [] h) = _
      rw [show flag (res.rc != 0) = num 1 by simp [flag,ok]]
      rfl
    refine doneEdge (z := st 432 e [] [] (mem g d (some 0) (some res.pos) t))
      ⟨5,fun n => ?_⟩ ⟨2,t,fun _ => rfl⟩
    exact storeStep (pc := 432) (n := n) (e := e) (vs := []) (cs := [])
      (saveCount (g := g) (d := d) (u := some res.word.length) (o := some res.pos)
        (t := t) (x := 0))

theorem imported_converter (g : List Nat) (d t : Cells) (u o : Option Nat)
    (p b : Block) (cap : Nat) (input : g.length ≤ mx) (units : ∀ a ∈ g, a ≤ top)
    (ptrOk : p = src ∨ (p = null ∧ g = [])) (bounded : cap ≤ mx) (room : legal b cap d) :
    Done (st entry (args p g.length b cap ++ List.replicate (slots-6) unset) [] []
      (mem g d u o t)) g (expected (spec g limit) b cap d) := by
  obtain ⟨t',first⟩ := scan (u := u) (o := o) (t := t) (d := d)
    ⟨422,wrapper p g.length b cap unset,[]⟩ [] input units ptrOk
    (b := null) (lim := limit) (.inl rfl) (by decide) (by decide)
  rw [show written null (spec g limit).word d = d by simp [written]] at first
  exact doneEdge (Edge.trans ⟨14,fun _ => rfl⟩ first)
    (afterMeasure (t := t') cap input units ptrOk bounded room (spec g limit) rfl)

#print axioms imported_converter
end Mini
end Total
