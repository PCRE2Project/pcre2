
open Value Block
set_option maxRecDepth 8192
set_option maxHeartbeats 2000000

abbrev Cells := List (Option Nat)
abbrev st (pc : Nat) (e vs : Values) (cs : List Frame) (h : Heap) : State :=
  ⟨⟨pc,e,vs⟩,cs,h⟩

-- Each edge can be plugged into any terminating continuation.
def Edge (a b : State) : Prop :=
  ∃ k, ∀ n, run code mx (n+k) a = run code mx n b

theorem Edge.trans {a b c : State} (ab : Edge a b) (bc : Edge b c) : Edge a c := by
  obtain ⟨i,hi⟩ := ab
  obtain ⟨j,hj⟩ := bc
  exact ⟨j+i, fun n => by rw [← Nat.add_assoc, hi, hj]⟩

def mem (g : List Nat) (d : Cells) (u o : Option Nat) (t : Cells) : Heap
  | src => g.map some
  | dst => d
  | count => [u]
  | offset => [o]
  | temp => t
  | null => []

variable {g : List Nat} {d t : Cells} {u o : Option Nat} {i x : Nat}

theorem saveTemp (lt : i < t.length) :
    writeCell (mem g d u o t) temp i x = some (mem g d u o (t.set i (some x))) := by
  simp [writeCell, mem, lt]
  funext a; cases a <;> rfl

theorem saveDst (lt : i < d.length) :
    writeCell (mem g d u o t) dst i x = some (mem g (d.set i (some x)) u o t) := by
  simp [writeCell, mem, lt]
  funext a; cases a <;> rfl

theorem saveCount :
    writeCell (mem g d u o t) count 0 x = some (mem g d (some x) o t) := by
  simp [writeCell, mem]
  funext a; cases a <;> rfl

theorem saveOffset :
    writeCell (mem g d u o t) offset 0 x = some (mem g d u (some x) t) := by
  simp [writeCell, mem]
  funext a; cases a <;> rfl

-- Stop reduction at the first non-computational operation.
abbrev pending (n pc : Nat) (op : Op) (e vs : Values) (cs : List Frame) (h : Heap) :=
  (step mx op (st pc e vs cs h)).bind (run code mx n)

theorem storeStep {n pc e vs cs h h' b} (ok : writeCell h b i x = some h') :
    pending n pc .store e (num x :: num i :: ptr b :: vs) cs h =
    run code mx n (st pc e vs cs h') := by
  simp [pending, step, ok]

abbrev F (k c : Nat) : Values := [num k, num c, ptr temp]
abbrev back (r : Frame) (x : Nat) (cs : List Frame) (h : Heap) :=
  st r.pc r.locals (num x :: r.stack) cs h
def fill (w : List Nat) (t : Cells) := w.map some ++ t.drop w.length

theorem fitStep {n pc e vs cs h bound} (ok : x ≤ bound) :
    pending n pc (.fits bound) e (num x :: vs) cs h =
    run code mx n (st pc e (num x :: vs) cs h) := by
  simp [pending, step, guard, ok]

theorem five (ht : t.length = 5) : ∃ a b c d e, t = [a,b,c,d,e] := by
  match t with
  | [a,b,c,d,e] => exact ⟨_,_,_,_,_,rfl⟩
  | [] | [_] | [_,_] | [_,_,_] | [_,_,_,_] | _::_::_::_::_::_::_ => simp at ht

def special := [92,63,42,43,124,46,94,36,123,125,91,93,40,41]
def literal (c : Nat) := if c ∈ special then [92,c] else [c]
def spell (k c : Nat) : List Nat :=
  match k with
  | 0 => [92,65]
  | 1 => [92,122]
  | 2 => [91,94,47,93]
  | 3 => [91,94,47,93,42]
  | _ => literal c

-- LITERAL_TESTS

theorem fragment (k c : Nat) (hk : k ≤ 4) (hc : c ≤ top)
    (r : Frame) (cs : List Frame) (ht : t.length = 5) :
    Edge (st 0 (F k c) [] (r::cs) (mem g d u o t))
      (back r (spell k c).length cs (mem g d u o (fill (spell k c) t))) := by
  have casesK : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 ∨ k = 4 := by omega
  rcases casesK with rfl | rfl | rfl | rfl | rfl
-- FIXED_FRAGMENTS
  · refine Edge.trans (b := st 101 (F 4 c) [] (r::cs) (mem g d u o t)) ⟨24, fun _ => rfl⟩ ?_
    refine (tests0 c hc _ _).trans ?_
    change Edge _ (back r (literal c).length cs (mem g d u o (fill (literal c) t)))
    unfold literal special
    split
    · refine ⟨12, ?_⟩
      intro n
      change pending (n+7) 228 .store (F 4 c) [num 92,num 0,ptr temp] (r::cs) (mem g d u o t) = _
      rw [storeStep (saveTemp (by simp [ht]))]
      change pending (n+3) 232 .store (F 4 c) [num c,num 1,ptr temp] (r::cs)
        (mem g d u o (t.set 0 (some 92))) = _
      rw [storeStep (saveTemp (by simp [ht]))]
      obtain ⟨_,_,_,_,_,rfl⟩ := five ht
      rfl
    · refine ⟨7, ?_⟩
      intro n
      change pending (n+3) 239 .store (F 4 c) [num c,num 0,ptr temp] (r::cs) (mem g d u o t) = _
      rw [storeStep (saveTemp (by simp [ht]))]
      obtain ⟨_,_,_,_,_,rfl⟩ := five ht
      rfl
