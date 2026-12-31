
namespace Mini

-- The oracle is a recursive list of emissions, indexed by raw input
-- position. A dangling quote is an error event, not a failed tokenization
-- of the entire input: an earlier overflow must still win.
inductive Piece where
  | emit (pos : Nat) (word : List Nat)
  | escape (pos : Nat)
open Piece

def ordinary (c : Nat) :=
  if c = 63 then [91,94,47,93] else
  if c = 42 then [91,94,47,93,42] else literal c

def transform (i : Nat) : List Nat → List Piece
  | [] => [emit i [92,122]]
  | c::rest =>
    if c = 92 then
      match rest with
      | [] => [escape i]
      | x::xs => emit i (literal x) :: transform (i+2) xs
    else emit i (ordinary c) :: transform (i+1) rest

structure Report where
  rc : Nat
  pos : Nat
  word : List Nat

def measure (lim last : Nat) (pre : List Nat) : List Piece → Report
  | [] => ⟨0,last,pre⟩
  | escape i :: _ => ⟨1,i,pre⟩
  | emit i w :: tail =>
    if pre.length + w.length ≤ lim then measure lim last (pre++w) tail
    else ⟨2,i,pre⟩

def spec (g : List Nat) (lim : Nat) :=
  measure lim g.length [] (emit 0 [92,65] :: transform 0 g)

-- A successful measuring pass is reproducible at ANY limit which fits
-- the final word, even one smaller than the original measuring limit.
theorem replay (ps : List Piece) (lim last : Nat) (pre : List Nat)
    (ok : (measure lim last pre ps).rc = 0) :
    pre.length ≤ (measure lim last pre ps).word.length ∧
    (measure lim last pre ps).pos = last ∧
    ∀ l, (measure lim last pre ps).word.length ≤ l →
      measure l last pre ps = measure lim last pre ps := by
  induction ps generalizing pre with
  | nil => simp [measure]
  | cons p tail ih =>
    cases p with
    | escape => simp [measure] at ok
    | emit i w =>
      simp only [measure] at ok ⊢
      split at ok
      next h =>
        rw [ite_eq_left h]
        obtain ⟨size,pos,again⟩ := ih _ ok
        rw [List.length_append] at size
        refine ⟨by omega,pos,fun l fits => ?_⟩
        rw [ite_eq_left (Nat.le_trans size fits)]
        exact again l fits
      next => contradiction

def legal (buf : Block) (lim : Nat) (d : Cells) :=
  buf = null ∨ (buf = dst ∧ lim ≤ d.length)

abbrev args (p : Block) (len : Nat) (b : Block) (l : Nat) : Values :=
  [ptr p,num len,ptr b,num l,ptr count,ptr offset]

abbrev S (p : Block) (len : Nat) (b : Block) (l : Nat) (size idx c k : Value) :=
  args p len b l ++ [ptr temp,size,idx,c,k]

def Returns (a : State) (g : List Nat) (d : Cells) (b : Block)
    (r : Frame) (cs : List Frame) (res : Report) :=
  ∃ t, Edge a (back r res.rc cs (mem g (written b res.word d) (some res.word.length)
    (some res.pos) t))

theorem Edge.thenReturn {a z : State} {b r cs res} (az : Edge a z)
    (ret : Returns z g d b r cs res) : Returns a g d b r cs res := by
  obtain ⟨t,ret⟩ := ret
  exact ⟨t,az.trans ret⟩

theorem shortSpell (k c : Nat) : (spell k c).length ≤ 5 := by
  unfold spell
  split <;> try decide
  unfold literal
  split <;> simp
