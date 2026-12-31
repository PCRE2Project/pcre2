
theorem fillLen {w : List Nat} (ok : w.length ≤ d.length) :
    (fill w d).length = d.length := by
  simp [fill]; omega

theorem fillNext {w : List Nat} (lt : w.length < d.length) :
    (fill w d).set w.length (some x) = fill (w ++ [x]) d := by
  unfold fill
  rw [List.set_append_right _ _ (by simp)]
  simp
  rw [List.drop_eq_getElem_cons lt]
  rfl

theorem loadStep {n pc e vs cs h b} (ok : readCell h b i = some x) :
    pending n pc .load e (num i :: ptr b :: vs) cs h =
    run code mx n (st pc e (num x :: vs) cs h) := by
  simp [pending, step, ok]

theorem postStep {n pc vs cs h k} {e : Values} (ok : e[k]? = some (num i)) (lt : i < mx) :
    pending n pc (.post k) e vs cs h =
    run code mx n (st pc (e.set k (num (i+1))) (num i :: vs) cs h) := by
  simp [pending, step, guard, ok, lt]

theorem addStep {n pc e vs cs h a b} (ok : a + b ≤ mx) :
    pending n pc .plus e (num b :: num a :: vs) cs h =
    run code mx n (st pc e (num (a+b) :: vs) cs h) := by
  simp [pending, step, binary, ok]

theorem subStep {n pc e vs cs h a b} (ok : b ≤ a) :
    pending n pc .minus e (num b :: num a :: vs) cs h =
    run code mx n (st pc e (num (a-b) :: vs) cs h) := by
  simp [pending, step, binary, ok]

abbrev A (buf : Block) (lim len : Nat) (idx : Value) : Values :=
  [ptr buf,num lim,ptr count,ptr temp,num len,idx]

theorem copyBody (len pos lim i : Nat) (cs : List Frame) (lt : i < len)
    (fit : pos + len ≤ lim) (bound : lim ≤ mx) (room : lim ≤ d.length)
    (read : readCell (mem g d (some pos) o t) temp i = some x) :
    Edge (st 260 (A dst lim len (num i)) [] cs (mem g d (some pos) o t))
      (st 260 (A dst lim len (num (i+1))) [] cs
        (mem g (d.set (pos+i) (some x)) (some pos) o t)) := by
  let e := A dst lim len (num i)
  let h := mem g d (some pos) o t
  have sum : pos+i ≤ mx := by omega
  have space : pos+i < d.length := by omega
  have inc : i < mx := by omega
  refine Edge.trans (b := st 264 e [] cs h) ?_ ?_
  · refine ⟨4, ?_⟩
    intro n
    change run code mx (n+1) (st 263 e [flag (i < len)] cs h) = _
    rw [show flag (i < len) = num 1 by simp [flag, lt]]
    rfl
  refine Edge.trans (b := st 270 e [num (pos+i),ptr dst] cs h) ⟨6,fun n => ?_⟩ ?_
  · exact addStep (n := n) (pc := 270) (e := e) (vs := [ptr dst]) (cs := cs) (h := h) sum
  refine Edge.trans (b := st 273 e [num x,num (pos+i),ptr dst] cs h) ⟨3,fun n => ?_⟩ ?_
  · exact loadStep (n := n) (pc := 273) (e := e) (vs := [num (pos+i),ptr dst]) (cs := cs) read
  let h' := mem g (d.set (pos+i) (some x)) (some pos) o t
  refine Edge.trans (b := st 274 e [] cs h') ⟨1,fun n => ?_⟩ ?_
  · exact storeStep (n := n) (pc := 274) (e := e) (vs := []) (cs := cs) (saveDst space)
  refine Edge.trans (b := st 275 (e.set 5 (num (i+1))) [num i] cs h') ⟨1,fun n => ?_⟩ ⟨2,fun _ => rfl⟩
  exact postStep (n := n) (pc := 275) (e := e) (vs := []) (cs := cs) (h := h')
    (k := 5) (by rfl) inc

-- The counter stays at pre.length during the entire copy loop.
theorem copyLoop (pre w : List Nat) (lim i : Nat) (cs : List Frame)
    (hi : i ≤ w.length) (fit : pre.length + w.length ≤ lim)
    (room : lim ≤ d.length) (bound : lim ≤ mx) (init : w.length ≤ t.length) :
    Edge (st 260 (A dst lim w.length (num i)) [] cs
      (mem g (fill (pre ++ w.take i) d) (some pre.length) o (fill w t)))
      (st 277 (A dst lim w.length (num w.length)) [] cs
      (mem g (fill (pre ++ w) d) (some pre.length) o (fill w t))) := by
  by_cases lt : i < w.length
  · refine Edge.trans ?_ (copyLoop pre w lim (i+1) cs lt fit room bound init)
    let prefixW := pre ++ w.take i
    have get : readCell (mem g (fill prefixW d) (some pre.length) o (fill w t)) temp i =
        some w[i] := by simp [readCell,mem,fill,List.getElem?_append,lt]
    have len : prefixW.length = pre.length+i := by simp [prefixW, Nat.min_eq_left hi]
    have space : prefixW.length < d.length := by omega
    have body := copyBody _ _ _ _ cs lt fit bound (by rw [fillLen (by omega)]; omega) get
    rw [← len, fillNext space] at body
    rw [List.take_succ_eq_append_getElem lt, ← List.append_assoc]
    exact body
  · have eq : i = w.length := by omega
    subst i
    rw [List.take_length]
    refine ⟨4, ?_⟩
    intro n
    change run code mx (n+1) (st 263 (A dst lim w.length (num w.length))
      [flag (w.length < w.length)] cs
      (mem g (fill (pre++w) d) (some pre.length) o (fill w t))) = _
    rw [show flag (w.length < w.length) = num 0 by simp [flag]]
    rfl
termination_by w.length - i

def written (buf : Block) (w : List Nat) (d : Cells) :=
  if buf = dst then fill w d else d

theorem appendAll (pre w : List Nat) (lim : Nat) (buf : Block)
    (r : Frame) (cs : List Frame) (valid : pre.length ≤ lim)
    (room : buf = null ∨ (buf = dst ∧ lim ≤ d.length))
    (bound : lim ≤ mx) (init : w.length ≤ t.length) :
    Edge (st 243 (A buf lim w.length unset) [] (r::cs)
        (mem g (written buf pre d) (some pre.length) o (fill w t)))
      (if pre.length + w.length ≤ lim then
         back r 1 cs (mem g (written buf (pre ++ w) d) (some (pre ++ w).length) o (fill w t))
       else back r 0 cs (mem g (written buf pre d) (some pre.length) o (fill w t))) := by
  let e := A buf lim w.length unset
  let h := mem g (written buf pre d) (some pre.length) o (fill w t)
  refine Edge.trans (b := st 250 e [flag (lim-pre.length < w.length)] (r::cs) h) ?_ ?_
  · refine ⟨7, ?_⟩
    intro n
    change pending (n+1) 249 .minus e [num pre.length,num lim,num w.length] (r::cs) h = _
    rw [subStep valid]
    rfl
  split
  next fit =>
    rw [show flag (lim-pre.length < w.length) = num 0 by
      simp [flag, show ¬lim-pre.length < w.length by omega]]
    have finish (idx : Value) : Edge (st 277 (A buf lim w.length idx) [] (r::cs)
        (mem g (written buf (pre++w) d) (some pre.length) o (fill w t)))
        (back r 1 cs (mem g (written buf (pre++w) d) (some (pre++w).length) o (fill w t))) := by
      refine ⟨10, ?_⟩
      intro n
      let env := A buf lim w.length idx
      let m := mem g (written buf (pre++w) d) (some pre.length) o (fill w t)
      change pending (n+3) 284 .plus env [num w.length,num pre.length,num 0,ptr count] (r::cs) m = _
      rw [addStep (by omega)]
      change pending (n+2) 285 .store env [num (pre.length+w.length),num 0,ptr count] (r::cs)
        (mem g (written buf (pre++w) d) (some pre.length) o (fill w t)) = _
      rw [storeStep saveCount,List.length_append]
      rfl
    rcases room with rfl | ⟨rfl,room⟩
    · exact Edge.trans ⟨5,fun _ => rfl⟩ (finish unset)
    · refine Edge.trans ?_ (Edge.trans (copyLoop pre w lim 0 (r::cs) (by omega) fit room bound init)
        (finish (num w.length)))
      rw [List.take_zero,List.append_nil]
      exact ⟨8,fun _ => rfl⟩
  next full =>
    rw [show flag (lim-pre.length < w.length) = num 1 by
      simp [flag, show lim-pre.length < w.length by omega]]
    exact ⟨3, fun _ => rfl⟩
