
-- A raw input suffix determines both the value read and the next suffix.
theorem pop {xs : List Nat} (suffix : g.drop i = x::xs) :
    i < g.length ∧ readCell (mem g d u o t) src i = some x ∧ g.drop (i+1) = xs := by
  have a := congrArg List.length suffix
  simp at a
  have b := congrArg (fun ys => ys[0]?) suffix
  simp at b
  refine ⟨by omega, by simp [readCell,mem,b], ?_⟩
  simpa using congrArg (List.drop 1) suffix

theorem dispatch (p : Block) (len : Nat) (b : Block) (l : Nat) (sz idx : Value)
    (c : Nat) (hc : c ≤ top) (ne : c ≠ 92) (cs : List Frame) (h : Heap) :
    ∃ k, k ≤ 4 ∧ spell k c = ordinary c ∧
      Edge (st 335 (S p len b l sz idx (num c) (num 4)) [] cs h)
           (st 368 (S p len b l sz idx (num c) (num k)) [] cs h) := by
  have q := quoteTest p len b l sz idx c hc cs h
  have a := oneTest p len b l sz idx c hc cs h
  have m := manyTest p len b l sz idx c hc cs h
  simp only [ne, ↓reduceIte] at q
  by_cases one : c = 63
  · simp only [one, ↓reduceIte] at a
    subst c
    exact ⟨2,by decide,rfl,q.trans (a.trans ⟨4,fun _ => rfl⟩)⟩
  simp only [one, ↓reduceIte] at a
  by_cases many : c = 42
  · subst c
    exact ⟨3,by decide,rfl,q.trans (a.trans (m.trans ⟨3,fun _ => rfl⟩))⟩
  simp only [many, ↓reduceIte] at m
  exact ⟨4,by decide,by simp [ordinary,one,many,spell],q.trans (a.trans m)⟩

variable {p b : Block} {lim : Nat} {pre : List Nat}

abbrev loopAt (p b : Block) (g : List Nat) (lim i : Nat) (sz c k : Value)
    (r : Frame) (cs : List Frame) (h : Heap) :=
  st 320 (S p g.length b lim sz (num i) c k) [] (r::cs) h

theorem readFirst {xs : List Nat} (suffix : g.drop i = x::xs) (bound : g.length ≤ mx)
    (b : Block) (lim : Nat) (sz c k : Value) (r : Frame) (cs : List Frame) :
    Edge (loopAt src b g lim i sz c k r cs (mem g d u o t))
      (st 335 (S src g.length b lim sz (num (i+1)) (num x) (num 4))
        [] (r::cs) (mem g d u (some i) t)) := by
  let e := S src g.length b lim sz (num i) c k
  let h := mem g d u (some i) t
  have lt := (pop suffix (d := d) (u := u) (o := some i) (t := t)).1
  refine Edge.trans (b := st 324 e [] (r::cs) (mem g d u o t)) ?_ ?_
  · refine ⟨4, ?_⟩
    intro n
    change run code mx (n+1) (st 323 e [flag (i < g.length)] (r::cs) (mem g d u o t)) = _
    rw [show flag (i < g.length) = num 1 by simp [flag,lt]]
    rfl
  refine Edge.trans (b := st 328 e [] (r::cs) h) ⟨4,fun n => ?_⟩ ?_
  · exact storeStep (n := n) (pc := 328) (e := e) (vs := []) (cs := r::cs)
      (saveOffset (g := g) (u := u) (d := d) (o := o) (t := t) (x := i))
  let e' := e.set 8 (num (i+1))
  refine Edge.trans (b := st 330 e' [num i,ptr src] (r::cs) h) ⟨2,fun n => ?_⟩ ?_
  · exact postStep (n := n) (pc := 330) (e := e) (vs := [ptr src]) (cs := r::cs) (h := h)
      (k := 8) (by rfl) (Nat.lt_of_lt_of_le lt bound)
  refine Edge.trans (b := st 331 e' [num x] (r::cs) h) ⟨1,fun n => ?_⟩ ⟨4,fun _ => rfl⟩
  exact loadStep (n := n) (pc := 331) (e := e') (vs := []) (cs := r::cs)
    (pop suffix (d := d) (u := u) (o := some i) (t := t)).2.1

theorem readQuoted {xs : List Nat} (suffix : g.drop i = x::xs) (bound : g.length ≤ mx)
    (b : Block) (lim : Nat) (sz : Value) (cs : List Frame) :
    Edge (st 340 (S src g.length b lim sz (num i) (num 92) (num 4)) [] cs (mem g d u o t))
      (st 368 (S src g.length b lim sz (num (i+1)) (num x) (num 4)) [] cs (mem g d u o t)) := by
  let e := S src g.length b lim sz (num i) (num 92) (num 4)
  let h := mem g d u o t
  obtain ⟨lt,read,_⟩ := pop suffix (d := d) (u := u) (o := o) (t := t)
  refine Edge.trans (b := st 346 e [] cs h) ?_ ?_
  · refine ⟨4, ?_⟩
    intro n
    change run code mx (n+1) (st 343 e [flag (i == g.length)] cs h) = _
    rw [show flag (i == g.length) = num 0 by simp [flag, Nat.ne_of_lt lt]]
    rfl
  let e' := e.set 8 (num (i+1))
  refine Edge.trans (b := st 348 e' [num i,ptr src] cs h) ⟨2,fun n => ?_⟩ ?_
  · exact postStep (n := n) (pc := 348) (e := e) (vs := [ptr src]) (cs := cs) (h := h)
      (k := 8) (by rfl) (Nat.lt_of_lt_of_le lt bound)
  refine Edge.trans (b := st 349 e' [num x] cs h) ⟨1,fun n => ?_⟩ ⟨2,fun _ => rfl⟩
  exact loadStep (n := n) (pc := 349) (e := e') (vs := []) (cs := cs) read

-- The continuation needs to know only the scratch length, not which
-- positions still contain data from the preceding call to fragment.
theorem emitToken (r : Frame) (cs : List Frame) (sz : Value) (k c j : Nat)
    (hk : k ≤ 4) (hc : c ≤ top) (ps : List Piece)
    (ht : t.length = 5) (valid : pre.length ≤ lim)
    (room : legal b lim d) (bound : lim ≤ mx)
    (resume : ∀ t', t'.length = 5 → (pre ++ spell k c).length ≤ lim →
      Returns (loopAt src b g lim j (num (spell k c).length) (num c) (num k) r cs
        (mem g (written b (pre ++ spell k c) d) (some (pre ++ spell k c).length) (some i) t'))
        g d b r cs (measure lim g.length (pre ++ spell k c) ps)) :
    Returns (st 368 (S src g.length b lim sz (num j) (num c) (num k)) [] (r::cs)
        (mem g (written b pre d) (some pre.length) (some i) t))
        g d b r cs (measure lim g.length pre (emit i (spell k c) :: ps)) := by
  let e := S src g.length b lim sz (num j) (num c) (num k)
  let w := spell k c
  let e' := S src g.length b lim (num w.length) (num j) (num c) (num k)
  have init : w.length ≤ t.length := by rw [ht]; exact shortSpell k c
  have f := fragment (g := g) (d := written b pre d) (u := some pre.length) (o := some i)
    k c hk hc ⟨372,e,[]⟩ (r::cs) ht
  have a := appendAll (g := g) (o := some i) pre w lim b ⟨379,e',[]⟩ (r::cs)
    valid room bound init
  refine Edge.thenReturn (Edge.trans ⟨4,fun _ => rfl⟩ f) ?_
  refine Edge.thenReturn (Edge.trans ⟨7,fun _ => rfl⟩ a) ?_
  rw [measure]
  by_cases fit : pre.length + w.length ≤ lim
  · rw [ite_eq_left fit,ite_eq_left fit]
    exact Edge.thenReturn ⟨3,fun _ => rfl⟩
      (resume (fill w t) ((fillLen init).trans ht) (by rw [List.length_append]; exact fit))
  · rw [ite_eq_right fit,ite_eq_right fit]
    exact ⟨fill w t,4,fun _ => rfl⟩

theorem finishScan (r : Frame) (cs : List Frame) (sz c k : Value)
    (ht : t.length = 5) (valid : pre.length ≤ lim)
    (room : legal b lim d) (bound : lim ≤ mx) :
    Returns (loopAt p b g lim g.length sz c k r cs
        (mem g (written b pre d) (some pre.length) o t))
      g d b r cs (measure lim g.length pre (transform g.length [])) := by
  let e := S p g.length b lim sz (num g.length) c k
  let h := mem g (written b pre d) (some pre.length) o t
  let h' := mem g (written b pre d) (some pre.length) (some g.length) t
  refine Edge.thenReturn (z := st 384 e [] (r::cs) h) ?_ ?_
  · refine ⟨4, ?_⟩
    intro n
    change run code mx (n+1) (st 323 e [flag (g.length < g.length)] (r::cs) h) = _
    rw [show flag (g.length < g.length) = num 0 by simp [flag]]
    rfl
  refine Edge.thenReturn (z := st 388 e [] (r::cs) h') ⟨4,fun n => ?_⟩ ?_
  · exact storeStep (n := n) (pc := 388) (e := e) (vs := []) (cs := r::cs)
      (saveOffset (g := g) (d := written b pre d) (u := some pre.length) (o := o)
        (t := t) (x := g.length))
  have f := fragment (g := g) (d := written b pre d) (u := some pre.length) (o := some g.length)
    1 0 (by decide) (by decide) ⟨394,e,[]⟩ (r::cs) ht
  refine Edge.thenReturn (Edge.trans ⟨6,fun _ => rfl⟩ f) ?_
  let e' := S p g.length b lim (num 2) (num g.length) c k
  have a := appendAll (g := g) (o := some g.length) pre [92,122] lim b
    ⟨401,e',[]⟩ (r::cs) valid room bound (t := t) (by simp [ht])
  refine Edge.thenReturn (Edge.trans ⟨7,fun _ => rfl⟩ a) ?_
  rw [transform,measure]
  split <;> exact ⟨fill [92,122] t,4,fun _ => rfl⟩

theorem scanLoop {p : Block} {t : Cells} {o : Option Nat}
    (xs : List Nat) (i : Nat) (pre : List Nat) (r : Frame) (cs : List Frame)
    (sz c k : Value) (suffix : g.drop i = xs) (pos : i ≤ g.length)
    (input : g.length ≤ mx) (units : ∀ a ∈ g, a ≤ top)
    (ptrOk : p = src ∨ (p = null ∧ g = []))
    (ht : t.length = 5) (valid : pre.length ≤ lim) (room : legal b lim d) (bound : lim ≤ mx) :
    Returns (loopAt p b g lim i sz c k r cs (mem g (written b pre d) (some pre.length) o t))
      g d b r cs (measure lim g.length pre (transform i xs)) := by
  cases xs with
  | nil =>
    have a := congrArg List.length suffix
    simp at a
    have eq : i = g.length := by omega
    subst i
    exact finishScan r cs sz c k ht valid room bound
  | cons y ys =>
    have srcOk : p = src := by
      rcases ptrOk with h | ⟨_,eq⟩
      · exact h
      · simp [eq] at suffix
    subst p
    have bounded : ∀ a ∈ y::ys, a ≤ top := by
      rw [← suffix]
      exact fun a h => units a (List.mem_of_mem_drop h)
    have hy := bounded y (by simp)
    have lt := (pop suffix (d := d) (u := some pre.length) (o := o) (t := t)).1
    have tail := (pop suffix (d := d) (u := some pre.length) (o := o) (t := t)).2.2
    refine Edge.thenReturn (readFirst suffix input b lim sz c k r cs) ?_
    simp only [transform.eq_def i (y::ys)]
    split
    next quoted =>
      subst y
      refine Edge.thenReturn (quoteTest src g.length b lim sz (num (i+1)) 92 hy _ _) ?_
      cases ys with
      | nil =>
        have a := congrArg List.length tail
        simp at a
        have eq : i+1 = g.length := by omega
        refine ⟨t,6,?_⟩
        intro n
        change run code mx (n+3) (st 343 (S src g.length b lim sz (num (i+1)) (num 92) (num 4))
          [flag ((i+1) == g.length)] (r::cs)
          (mem g (written b pre d) (some pre.length) (some i) t)) = _
        rw [show flag ((i+1) == g.length) = num 1 by simp [flag,eq]]
        rfl
      | cons z zs =>
        obtain ⟨lt',_,tail'⟩ := pop tail (d := d) (u := some pre.length) (o := o) (t := t)
        refine Edge.thenReturn (readQuoted tail input b lim sz _) ?_
        refine emitToken (i := i) (pre := pre) r cs sz 4 z (i+2) (by decide)
          (bounded z (by simp)) (transform (i+2) zs) ht valid room bound ?_
        intro t' ht' valid'
        exact scanLoop zs (i+2) _ r cs _ _ _ tail' lt' input units (.inl rfl)
          ht' valid' room bound
    next unquoted =>
      obtain ⟨kind,hk,word,edge⟩ := dispatch src g.length b lim sz (num (i+1)) y hy unquoted
        (r::cs) (mem g (written b pre d) (some pre.length) (some i) t)
      rw [← word]
      refine Edge.thenReturn edge (emitToken r cs sz kind y (i+1) hk hy (transform (i+1) ys)
        ht valid room bound ?_)
      intro t' ht' valid'
      exact scanLoop ys (i+1) _ r cs _ _ _ tail lt input units (.inl rfl)
        ht' valid' room bound
termination_by xs.length
decreasing_by all_goals subst_vars; simp; omega

abbrev startScan (p : Block) (len : Nat) (b : Block) (l : Nat) :=
  args p len b l ++ List.replicate 5 unset

theorem scan (r : Frame) (cs : List Frame) (input : g.length ≤ mx)
    (units : ∀ a ∈ g, a ≤ top) (ptrOk : p = src ∨ (p = null ∧ g = []))
    (room : legal b lim d) (bound : lim ≤ mx) (start : 2 ≤ lim) :
    Returns (st 288 (startScan p g.length b lim) [] (r::cs) (mem g d u o t))
      g d b r cs (spec g lim) := by
  let blank : Cells := List.replicate 5 none
  let anchor := [92,65]
  let e := S p g.length b lim unset unset unset unset
  let e' := S p g.length b lim (num 2) unset unset unset
  have reset : (fun a => if a = temp then blank else mem g d u o t a) =
      mem g d u o blank := by funext a; cases a <;> rfl
  have f := fragment (g := g) (d := d) (u := u) (o := o) 0 0
    (by decide) (by decide) ⟨296,e,[]⟩ (r::cs) (t := blank) rfl
  refine Edge.thenReturn (Edge.trans ?_ f) ?_
  · refine ⟨8, ?_⟩
    intro n
    rw [← reset]
    rfl
  let t' := fill anchor blank
  refine Edge.thenReturn (z := st 302 e' [] (r::cs) (mem g d (some 0) o t')) ⟨6,fun n => ?_⟩ ?_
  · exact storeStep (n := n) (pc := 302) (e := e') (vs := []) (cs := r::cs)
      (saveCount (g := g) (d := d) (u := u) (o := o) (t := t') (x := 0))
  refine Edge.thenReturn (z := st 307 e' [] (r::cs) (mem g d (some 0) (some 0) t')) ⟨5,fun n => ?_⟩ ?_
  · exact storeStep (n := n) (pc := 307) (e := e') (vs := []) (cs := r::cs)
      (saveOffset (g := g) (d := d) (u := some 0) (o := o) (t := t') (x := 0))
  have a := appendAll (g := g) (o := some 0) [] anchor lim b ⟨313,e',[]⟩ (r::cs)
    (by simp) room bound (t := blank) (by decide)
  have fits : ([] : List Nat).length + anchor.length ≤ lim := start
  rw [ite_eq_left fits, show written b [] d = d by simp [written,fill]] at a
  refine Edge.thenReturn (Edge.trans ⟨6,fun _ => rfl⟩ a) ?_
  unfold spec
  rw [measure, ite_eq_left fits]
  refine Edge.thenReturn ?_ (scanLoop (p := p) (t := t') (o := some 0)
    g 0 anchor r cs (num 2) unset unset (by simp) (by simp) input units ptrOk rfl start room bound)
  exact ⟨5,fun _ => rfl⟩
