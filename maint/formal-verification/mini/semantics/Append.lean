
-- All blocks except the count cell are arbitrary, including the destination.
def counted (rest : Heap) (u : Nat) : Heap :=
  fun b => if b = .count then [some u] else rest b

def atAppend (rest : Heap) (u lim n : Nat) (buf : Block) (k : Nat) (vs : Values) : State :=
  let env : Values := [.ptr buf, .num lim, .ptr .count, .ptr .temp, .num n, .unset]
  ⟨⟨appendPC + k, env, vs⟩, [], counted rest u⟩

theorem append_guard (mx u lim n fuel : Nat) (buf : Block) (rest : Heap) (valid : u ≤ lim) :
    let here := atAppend rest u lim n buf
    run program mx (fuel+7) (here 0 []) =
      run program mx fuel (here 7 [flag (lim-u < n)]) := by
  intro here
  change (step mx .minus (here 6 [.num u, .num lim, .num n])).bind
    (run program mx (fuel+1)) = _
  have sub : step mx .minus (here 6 [.num u, .num lim, .num n]) =
      some (here 6 [.num (lim-u), .num n]) := by
    simp [here, atAppend, step, binary, valid]
  rw [sub]
  rfl

theorem append_reject (mx u lim n : Nat) (buf : Block) (rest : Heap)
    (valid : u ≤ lim) (full : lim < u + n) :
    run program mx 10 (atAppend rest u lim n buf 0 []) = some (0, counted rest u) := by
  have lt : lim-u < n := by omega
  rw [append_guard mx u lim n 3 buf rest valid, show flag (lim-u < n) = .num 1 by simp [flag, lt]]
  rfl

theorem append_query (mx u lim n : Nat) (rest : Heap)
    (fits : u+n ≤ lim) (bound : lim ≤ mx) :
    run program mx 22 (atAppend rest u lim n .null 0 []) = some (1, counted rest (u+n)) := by
  have ge : ¬lim-u < n := by omega
  rw [append_guard mx u lim n 15 .null rest (by omega),
      show flag (lim-u < n) = .num 0 by simp [flag, ge]]
  let here := atAppend rest u lim n .null
  change (step mx .plus (here 41 [.num n, .num u, .num 0, .ptr .count])).bind
    (run program mx 3) = _
  have add : step mx .plus (here 41 [.num n, .num u, .num 0, .ptr .count]) =
      some (here 41 [.num (u+n), .num 0, .ptr .count]) := by
    simp [here, atAppend, step, binary, Nat.le_trans fits bound]
  rw [add, show counted rest (u+n) = counted (counted rest u) (u+n) by
    funext b; by_cases c : b = .count <;> simp [counted, c]]
  rfl
