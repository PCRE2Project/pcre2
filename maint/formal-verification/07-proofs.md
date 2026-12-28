# 7. One proof, three ways

[Contents](README.md) · [Previous: Import](06-import.md) · [Next: Results](08-results.md)

Open [Mini.v](mini/Mini.v), [Mini.lean](mini/Mini.lean) and
[Mini.thy](mini/Mini.thy) side by side. For interactive use, open the
copies made by `--export` instead. Each file is a complete argument in
its own logic; none calls either of the other two.

## Start at the bottom

Find `end_to_end`. Here is the Rocq statement:

```coq
Theorem end_to_end g ts s lim cap :
  reads g ts -> length (render (Start :: ts ++ [Stop])) <= lim ->
  convert g lim cap = expected (render (Start :: ts ++ [Stop])) cap /\
  (accepts glob_chunk ts s <-> accepts regex_chunk (map compile_token ts) s).
```

Read the implicit universal quantifiers aloud. Choose **any** raw glob
`g`, token list `ts`, subject `s`, sizing limit `lim` and capacity
option `cap`. Give me evidence that `g` spells `ts` according to the
grammar and that the desired text fits the sizing limit. I owe you
two things:

* The modeled two-pass converter gives exactly the specified API
  result, even if the actual caller buffer is too small.
* The glob and the target expression accept precisely the same subject.

Why do these belong together? Expand `render`: it spells the very same
`map compile_token ts` used in the second claim, with start and end
anchors. A theorem about matching an unrelated expression would be
useless. The target here is an **abstract syntax tree plus its specified
serialization**. We have not fed the serialized units to a verified
PCRE2 parser. We also have not quantified over C execution traces.
The name `end_to_end` refers to the two ends of **this model**.

```text
 raw units --- scan_ok ---> tokens ------- meaning ------> target expression
     |                        |                                   |
     |                        | fragment_ok                       | spell
     |                        v                                   v
     |                   requested units ------ pass_ok ----> specified text
     |                                                            |
     +----------------- two passes, capacity ---------------------+
                                  |
                            API result
                                  |
                         copy_ok, buffer_correct
                                  |
                    final initialized prefix and frame
```

## 1. A grammar is not a scanner

Consider the four units `\**?`. The first star is quoted. The second
is a repetition. The final question mark consumes one non-slash unit.
The Lean grammar contains these rules:

```lean
| quote : Reads g ts → Reads (92 :: c :: g) (.lit c :: ts)
| one : Reads g ts → Reads (63 :: g) (.one :: ts)
| many : Reads g ts → Reads (42 :: g) (.many :: ts)
```

Here `::` puts an element at the head. Start with the empty derivation.
Apply `one`, then `many`, then `quote` with `c = 42`. We have built a
proof of `Reads [92,42,42,63] [.lit 42,.many,.one]` without calling a
scanner. The separate `plain` rule excludes all three special units.

The scanner, by contrast, inspects C-derived constants in order. If
the escape test succeeds, the next unit is consumed without testing
whether it is a wildcard. Its recursive call is on a suffix shorter
by two; every other recursive call removes one. Both are structurally
decreasing. `scan_ok` proves that for each grammatical derivation the
scanner produces its tokens. The induction follows the **evidence**,
not all possible C branch combinations.

```lean
theorem scan_ok (h : Reads g ts) : scan g = some ts := by
  induction h <;> rw [scan.eq_def] <;> simp_all
```

`<;>` runs the next tactic on every resulting goal. Unfolding the
defining equation once exposes the tests. The exclusions supplied by
the ordinary-character rule tell the simplifier which branches to take.

The theorem `trailing` uses the same induction to prove that appending
a single backslash to a well-formed glob makes scanning fail. Appending
two is different: the second quotes no further input but is itself
quoted by the first. Neither proof gives us an error *offset*.

## 2. Arithmetic before induction

For the output pass, let `used` count the prefix and `n` the next
fragment. We must not test `used + n > limit` in C: the sum could wrap
before the test. The implementation compares `n` with the remaining
space. Compare the proof of the useful implication:

```coq
Lemma store_safe (used lim n i : nat) :
  used <= lim -> n <= lim - used -> i < n ->
  used + i < lim /\ used + n <= lim.
Proof. lia. Qed.
```

```lean
theorem store_safe (used limit n i : Nat) (h : used ≤ limit)
    (fit : n ≤ limit - used) (index : i < n) :
    used + i < limit ∧ used + n ≤ limit := by omega
```

```isabelle
lemma store_safe:
  fixes used lim n i :: nat
  assumes "used ≤ lim" "n ≤ lim - used" "i < n"
  shows "used + i < lim ∧ used + n ≤ lim"
  using assms by arith
```

These are three forms of the same mathematics. The first conclusion
says every store index is strictly inside the limit. The second says
the **next** cursor may equal it. That non-strict inequality is what
makes the fact reusable. `lia`, `omega` and `arith` handle linear
arithmetic; none of them has discovered that the pointer names a live
array. The lemma is a separate supporting fact, not an automatic
runtime-error check inserted at each C access.

## 3. The induction that does most of the work

In Isabelle the abstract append pass has this recursive case:

```isabelle
pass lim used (t # ts) =
  (let w = fragment t in
   if length w ≤ lim - used then
     map_option ((@) w) (pass lim (used + length w) ts)
   else None)
```

`#` is list construction and `@` concatenation. `map_option` applies
the prefixing operation only on success. This model records the output
in order, but does not assert that the C call stack grows with input.
The C code iterates.

The tempting theorem is `pass lim 0 ts = ...`. Attempt induction.
After writing the first fragment, the recursive call starts at
`length w`, not zero. Our induction hypothesis is useless. Generalize:

```text
for every used ≤ lim:
  pass lim used ts =
    if used + length(render ts) ≤ lim
    then Some(render ts)
    else None
```

This addition occurs in the **specification**, where numbers are
unbounded. It is safe to write there. `pass_ok` proves it by three
cases:

1. No tokens: the empty suffix fits precisely because `used ≤ lim`.
2. The first fragment fits. Its length plus `used` is at most `lim`,
   so apply the induction hypothesis at this new cursor. Associate
   the two additions and use the fact that lengths add under concatenation.
3. The fragment does not fit. Appending more units cannot make it fit.

The relevant proof-engineering idioms are `revert used` before
induction in Rocq, `induction ts generalizing used` in Lean, and
`induction ts arbitrary: used` in Isabelle. The mathematical insight is
identical. Learning to generalize is more transferable than learning
the spelling of a tactic.

## 4. Why the second pass cannot run out of room

The first application of `pass_ok` starts at zero with the maximum
representable text length. `overflow` covers a well-formed glob whose
text exceeds that limit. Otherwise we get the specified text `w`.
Let `L` be its length.

```text
capacity absent       return Query L
capacity n ≤ L        return Short L
capacity n > L        pass (n - 1) 0 tokens; append zero
```

In the last case `n > L` implies `L ≤ n - 1`. Apply `pass_ok` again.
The second result must be the **same w**, not merely something of equal
length. That is stronger than deriving an upper bound on expansion.
Notice how a theorem about arbitrary cursors and arbitrary limits pays
for itself twice.

The C implementation interleaves scanning and counting. Our mathematical
version tokenizes first. On a malformed, extremely long input the C
code could report overflow before it sees the bad escape. The model
uses a single `Error` in either case. This is a deliberate loss of
information, not a proof that the detailed error codes agree.

## 5. Writable does not mean initialized

`buffer_correct` goes one step further. Represent the caller's storage
by a list of optional units. `None` **inside** means an uninitialized
slot. `None` **outside** means an attempted write had no slot. The
function never needs the old value of a slot it replaces.

```lean
def copy : List Nat → Cells → Option Cells
  | [], m => some m
  | _ :: _, [] => none
  | x :: xs, _ :: tail => (copy xs tail).map (some x :: ·)
```

Suppose `w` is `[65,66]` and the caller's cells are
`[None, Some 9, None, Some 7]`. Writing the terminated stream gives:

```text
[Some 65, Some 66, Some 0, Some 7]
                            ^ untouched
```

The general statement is `map Some (w ++ [0]) ++ drop (L + 1) m`
on success, and exactly `m` on short output. The proof of `copy_ok`
consumes one destination cell per list element. A nonempty stream with
an empty destination contradicts the capacity premise. The rest is the
induction hypothesis. This proves the **frame** for the list model; it
does not establish C pointer separation by itself.

## 6. What does a star mean?

In `meaning`, concatenation is an existential split:

```text
accepts (t :: rest) s  iff  there exist u,v with
    s = u ++ v  and  chunk(t,u)  and  accepts(rest,v).
```

Consider `*?` on `ab`. Assigning all of `ab` to the star leaves
nothing for `?`. Assigning just `a` works. The mathematical statement
does not need to choose which alternative to try first. We observe only
whole-subject acceptance, with no captures, control verbs or resource
errors. That simplification would not suffice for the full matcher.

For `Many`, the source says `47` is not in `u`. The target says
every element of `u` differs from `47`. Lean's two implications are:

```lean
exact ⟨fun h x mem eq => h (eq ▸ mem), fun h mem => h 47 mem rfl⟩
```

In English: if a member `x` equalled 47, substituting equals would give
the forbidden membership. Conversely, specialize the universal statement
to 47 itself. The empty chunk satisfies both. For concatenation the
same split witnesses both directions by induction. The two end anchors
are supplied by `render`; matching is defined on the whole subject.
Do not interpret the zero-width boundary cases as a semantics for
arbitrary internal anchors.

**Exercise.** Could we remove the assumption that the output fits the
machine sizing limit from `end_to_end`?

**Answer.** Not without changing the API conclusion: `expected` has
no overflow case. The semantic equivalence still holds without any size
premise. That is why `meaning` is useful independently of `end_to_end`.
