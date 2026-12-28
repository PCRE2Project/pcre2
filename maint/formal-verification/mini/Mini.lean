import Init

-- The importer substitutes the C stores, including the literal argument c.
inductive Token where
  | start | stop | one | many | lit (c : Nat)

def fragment : Token → List Nat
  | .start => @START@
  | .stop => @STOP@
  | .one => @ONE@
  | .many => @MANY@
  | .lit c => if c ∈ @SPECIAL@ then @QUOTED@ else @PLAIN@

inductive Rx where
  | beginText | endText | except (c : Nat) | repeatExcept (c : Nat) | exact (c : Nat)

def compileToken : Token → Rx
  | .start => .beginText
  | .stop => .endText
  | .one => .except 47
  | .many => .repeatExcept 47
  | .lit c => .exact c

def spell : Rx → List Nat
  | .beginText => [92, 65]
  | .endText => [92, 122]
  | .except c => [91, 94, c, 93]
  | .repeatExcept c => [91, 94, c, 93, 42]
  | .exact c =>
    if c ∈ [92, 63, 42, 43, 124, 46, 94, 36, 123, 125, 91, 93, 40, 41]
    then [92, c] else [c]

theorem fragment_ok (t : Token) : fragment t = spell (compileToken t) := by
  cases t <;> simp [fragment, spell, compileToken, or_left_comm, or_comm, or_assoc]

-- The abstract append loop: on success return just the newly written suffix.
def pass (limit used : Nat) : List Token → Option (List Nat)
  | [] => some []
  | t :: ts =>
    let w := fragment t
    if w.length ≤ limit - used then
      (pass limit (used + w.length) ts).map (w ++ ·)
    else none

theorem store_safe (used limit n i : Nat) (h : used ≤ limit)
    (fit : n ≤ limit - used) (index : i < n) :
    used + i < limit ∧ used + n ≤ limit := by omega

def render (ts : List Token) := (ts.map compileToken).flatMap spell

theorem pass_ok (ts : List Token) (limit used : Nat) (h : used ≤ limit) :
    pass limit used ts =
      if used + (render ts).length ≤ limit then some (render ts) else none := by
  induction ts generalizing used with
  | nil => simp [pass, render, h]
  | cons t ts ih =>
    have step : render (t :: ts) = fragment t ++ render ts := by
      simp [render, fragment_ok]
    rw [step, List.length_append, pass]
    by_cases fit : (fragment t).length ≤ limit - used
    · simp only [fit, ↓reduceIte, ih (used + (fragment t).length) (by omega), Nat.add_assoc]
      split <;> rfl
    · have no : ¬used + ((fragment t).length + (render ts).length) ≤ limit := by omega
      simp [fit, no]

-- Boundaries occur only at the two ends of a whole-subject match.
def globChunk : Token → List Nat → Prop
  | .start, s | .stop, s => s = []
  | .one, s => ∃ x, s = [x] ∧ x ≠ 47
  | .many, s => 47 ∉ s
  | .lit c, s => s = [c]

def regexChunk : Rx → List Nat → Prop
  | .beginText, s | .endText, s => s = []
  | .except c, s => ∃ x, s = [x] ∧ x ≠ c
  | .repeatExcept c, s => ∀ x ∈ s, x ≠ c
  | .exact c, s => s = [c]

def accepts {α : Type} (chunk : α → List Nat → Prop) : List α → List Nat → Prop
  | [], s => s = []
  | a :: rest, s => ∃ u v, s = u ++ v ∧ chunk a u ∧ accepts chunk rest v

theorem meaning (ts : List Token) (s : List Nat) :
    accepts globChunk ts s ↔ accepts regexChunk (ts.map compileToken) s := by
  have atom (t : Token) (u : List Nat) : globChunk t u ↔ regexChunk (compileToken t) u := by
    cases t <;> try rfl
    change 47 ∉ u ↔ ∀ x ∈ u, x ≠ 47
    exact ⟨fun h x mem eq => h (eq ▸ mem), fun h mem => h 47 mem rfl⟩
  induction ts generalizing s with
  | nil => rfl
  | cons t ts ih => simp only [accepts, List.map_cons, atom, ih]

theorem conversion (ts : List Token) (s : List Nat) (limit : Nat)
    (fit : (render ts).length ≤ limit) :
    pass limit 0 ts = some (render ts) ∧
    (accepts globChunk ts s ↔ accepts regexChunk (ts.map compileToken) s) := by
  exact ⟨by simp [pass_ok, fit], meaning ts s⟩

-- A declarative grammar of well-formed inputs, separate from the scanner.
inductive Reads : List Nat → List Token → Prop where
  | empty : Reads [] []
  | quote : Reads g ts → Reads (92 :: c :: g) (.lit c :: ts)
  | one : Reads g ts → Reads (63 :: g) (.one :: ts)
  | many : Reads g ts → Reads (42 :: g) (.many :: ts)
  | plain : c ≠ 92 → c ≠ 63 → c ≠ 42 → Reads g ts → Reads (c :: g) (.lit c :: ts)

def scan : List Nat → Option (List Token)
  | [] => some []
  | c :: rest =>
    if c = @ESC@ then
      match rest with
      | [] => none
      | x :: xs => (scan xs).map (.lit x :: ·)
    else
      let t := if c = @ONE_TEST@ then Token.one else if c = @MANY_TEST@ then .many else .lit c
      (scan rest).map (t :: ·)

theorem scan_ok (h : Reads g ts) : scan g = some ts := by
  induction h <;> rw [scan.eq_def] <;> simp_all

theorem trailing (h : Reads g ts) : scan (g ++ [92]) = none := by
  induction h <;> simp only [List.cons_append, List.nil_append] <;>
    rw [scan.eq_def] <;> simp_all

inductive Result where
  | error | query (n : Nat) | short (n : Nat) | written (w : List Nat)

def convert (g : List Nat) (limit : Nat) (capacity : Option Nat) : Result :=
  match scan g with
  | none => .error
  | some ts =>
    let tokens := Token.start :: ts ++ [.stop]
    match pass limit 0 tokens with
    | none => .error
    | some w =>
      match capacity with
      | none => .query w.length
      | some n =>
        if n ≤ w.length then .short w.length else
        match pass (n - 1) 0 tokens with
        | none => .error
        | some v => .written (v ++ [0])

def expected (w : List Nat) (capacity : Option Nat) : Result :=
  match capacity with
  | none => .query w.length
  | some n => if w.length < n then .written (w ++ [0]) else .short w.length

theorem overflow (h : Reads g ts) (cap : Option Nat)
    (large : limit < (render (.start :: ts ++ [.stop])).length) :
    convert g limit cap = .error := by
  simp only [convert, scan_ok h, pass_ok _ _ 0 (Nat.zero_le _), Nat.zero_add,
    Nat.not_le_of_lt large, ↓reduceIte]

theorem end_to_end (h : Reads g ts) (s : List Nat) (limit : Nat) (cap : Option Nat)
    (fit : (render (.start :: ts ++ [.stop])).length ≤ limit) :
    convert g limit cap = expected (render (.start :: ts ++ [.stop])) cap ∧
    (accepts globChunk ts s ↔ accepts regexChunk (ts.map compileToken) s) := by
  refine ⟨?_, meaning ts s⟩
  simp only [convert, scan_ok h, (conversion _ s limit fit).1]
  cases cap with
  | none => rfl
  | some n =>
    simp only [expected, pass_ok _ _ 0 (Nat.zero_le _), Nat.zero_add]
    by_cases enough : (render (.start :: ts ++ [.stop])).length < n
    · have room : (render (.start :: ts ++ [.stop])).length ≤ n - 1 := by omega
      simp only [enough, room, Nat.not_le_of_lt enough, ↓reduceIte]
    · simp only [enough, Nat.le_of_not_lt enough, ↓reduceIte]

-- None in a cell means uninitialized. None outside the list means no
-- execution: a store was attempted when there was no writable slot.
abbrev Cells := List (Option Nat)

def copy : List Nat → Cells → Option Cells
  | [], m => some m
  | _ :: _, [] => none
  | x :: xs, _ :: tail => (copy xs tail).map (some x :: ·)

theorem copy_ok (w : List Nat) (m : Cells) (fit : w.length ≤ m.length) :
    copy w m = some (w.map some ++ m.drop w.length) := by
  induction w generalizing m with
  | nil => simp [copy]
  | cons x xs ih =>
    cases m with
    | nil => simp at fit
    | cons y ys =>
      simp only [List.length_cons, Nat.succ_le_succ_iff] at fit
      simp [copy, ih ys fit]

def applyResult (r : Result) (m : Cells) : Option Cells :=
  match r with
  | .written w => copy w m
  | _ => some m

theorem buffer_correct (h : Reads g ts) (limit : Nat) (m : Cells)
    (fit : (render (.start :: ts ++ [.stop])).length ≤ limit) :
    let w := render (.start :: ts ++ [.stop])
    applyResult (convert g limit (some m.length)) m =
      if w.length < m.length then some ((w ++ [0]).map some ++ m.drop (w.length + 1))
      else some m := by
  rw [(end_to_end h [] limit (some m.length) fit).1]
  simp only [expected]
  split
  · simp only [applyResult]
    rw [copy_ok _ _ (by rw [List.length_append]; exact ‹_ < _›)]
    simp
  · rfl

#print axioms end_to_end
#print axioms buffer_correct
