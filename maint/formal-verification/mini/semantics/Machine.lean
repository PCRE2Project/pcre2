import Init

namespace Portable

inductive Block where
  | src | dst | count | offset | temp | null
  deriving DecidableEq, BEq

inductive Value where
  | num (n : Nat) | ptr (b : Block) | unset
  deriving BEq

abbrev Heap := Block → List (Option Nat)

def readCell (h : Heap) (b : Block) (i : Nat) : Option Nat :=
  if b = .null then none else (h b)[i]?.join

def writeCell (h : Heap) (b : Block) (i x : Nat) : Option Heap :=
  if b = .src ∨ b = .null ∨ i ≥ (h b).length then none
  else some (fun a => if a = b then (h b).set i (some x) else h a)

theorem write_law {h h' : Heap} {b : Block} {i x : Nat}
    (ok : writeCell h b i x = some h') :
    b ≠ .src ∧ b ≠ .null ∧ i < (h b).length ∧ readCell h' b i = some x ∧
    ∀ a j, a ≠ b ∨ j ≠ i → readCell h' a j = readCell h a j := by
  unfold writeCell at ok
  split at ok
  · contradiction
  · rename_i valid
    simp only [not_or, Nat.not_le] at valid
    obtain ⟨hs, hn, hi⟩ := valid
    cases ok
    refine ⟨hs, hn, hi, ?_, ?_⟩
    · simp [readCell, hn, hi]
    · intro a j other
      by_cases eq : a = b
      · subst a
        have ne : i ≠ j := Ne.symm (other.resolve_left (fun f => f rfl))
        simp [readCell, ne]
      · simp [readCell, eq]

inductive Op where
  | push (n : Nat) | fetch (i : Nat) | put (i : Nat) | post (i : Nat) | fits (n : Nat)
  | load | store | nilPtr | scratch | discard | negate
  | plus | minus | divide | same | different | less | greater | atMost
  | jz (pc : Nat) | jump (pc : Nat) | invoke (pc arity slots : Nat) | ret | trap

abbrev Values := List Value
structure Frame where
  pc : Nat
  locals : Values
  stack : Values

structure State extends Frame where
  calls : List Frame
  heap : Heap

def flag (b : Bool) : Value := .num (if b then 1 else 0)

def binary (maxVal : Nat) (op : Op) (a b : Value) : Option Value :=
  match op, a, b with
  | .same, x, y => some (flag (x == y))
  | .different, x, y => some (flag (x != y))
  | .less, .num x, .num y => some (flag (x < y))
  | .greater, .num x, .num y => some (flag (x > y))
  | .atMost, .num x, .num y => some (flag (x ≤ y))
  | .plus, .num x, .num y => if x + y ≤ maxVal then some (.num (x+y)) else none
  | .minus, .num x, .num y => if y ≤ x then some (.num (x-y)) else none
  | .divide, .num x, .num y => if y = 0 then none else some (.num (x/y))
  | _, _, _ => none

-- pc has already advanced at instruction dispatch.
def step (maxVal : Nat) (op : Op) (s : State) : Option State := do
  let vs := s.stack
  let env := s.locals
  match op, vs with
  | .push n, _ => return {s with stack := .num n :: vs}
  | .nilPtr, _ => return {s with stack := .ptr .null :: vs}
  | .scratch, _ =>
    let h := fun b => if b = Block.temp then List.replicate 5 none else s.heap b
    return {s with heap := h, stack := .ptr .temp :: vs}
  | .fetch i, _ =>
    let x ← env[i]?
    guard (x != .unset)
    return {s with stack := x :: vs}
  | .put i, x :: tail =>
    guard (i < env.length)
    return {s with locals := env.set i x, stack := tail}
  | .post i, _ =>
    let .num x ← env[i]? | none
    guard (x < maxVal)
    return {s with locals := env.set i (.num (x+1)), stack := .num x :: vs}
  | .fits n, .num x :: _ => guard (x ≤ n); return s
  | .load, .num i :: .ptr b :: tail =>
    let x ← readCell s.heap b i
    return {s with stack := .num x :: tail}
  | .store, .num x :: .num i :: .ptr b :: tail =>
    let h ← writeCell s.heap b i x
    return {s with heap := h, stack := tail}
  | .discard, _ :: tail => return {s with stack := tail}
  | .negate, .num x :: tail => return {s with stack := flag (x == 0) :: tail}
  | .jz target, .num x :: tail =>
    return {s with pc := if x = 0 then target else s.pc, stack := tail}
  | .jump target, _ => return {s with pc := target}
  | .invoke target n slots, _ =>
    guard (n ≤ vs.length ∧ n ≤ slots)
    let caller : Frame := ⟨s.pc, env, vs.drop n⟩
    let args := (vs.take n).reverse ++ List.replicate (slots-n) .unset
    return ⟨⟨target, args, []⟩, caller :: s.calls, s.heap⟩
  | .ret, [x] =>
    let caller :: rest := s.calls | none
    return ⟨{caller with stack := x :: caller.stack}, rest, s.heap⟩
  | _, b :: a :: tail =>
    let x ← binary maxVal op a b
    return {s with stack := x :: tail}
  | _, _ => none

def runWith (fetchOp : Nat → Option Op) (maxVal : Nat) : Nat → State → Option (Nat × Heap)
  | 0, _ => none
  | fuel+1, s => do
    let op ← fetchOp s.pc
    match op, s.calls, s.stack with
    | .ret, [], [.num rc] => return (rc, s.heap)
    | _, _, _ => runWith fetchOp maxVal fuel (← step maxVal op {s with pc := s.pc+1})

def run (p : List Op) := runWith (fun i => p[i]?)

def checkRun (p : List Op) (entry slots maxVal : Nat) (g : List Nat)
    (cap : Option Nat) (rc len off : Nat) (out : List Nat) : Bool :=
  let n := cap.getD 0
  let h : Heap := fun
    | .src => g.map some
    | .dst => List.replicate n (some 99)
    | .count | .offset => [none]
    | _ => []
  let args : Values := [.ptr .src, .num g.length, .ptr (if cap.isSome then .dst else .null),
                        .num n, .ptr .count, .ptr .offset]
  let locals := args ++ List.replicate (slots - args.length) .unset
  match run p maxVal 10000 ⟨⟨entry, locals, []⟩, [], h⟩ with
  | none => false
  | some (status, m) => status == rc && m .count == [some len] &&
      m .offset == [some off] && m .dst == out.map some && m .src == g.map some

end Portable
open Portable
