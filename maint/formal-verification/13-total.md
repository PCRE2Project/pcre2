# 13. From one call to every call

[Contents](README.md) · [Previous: The first comparison](12-comparison.md) · [Next: What counts as execution?](14-execution.md)

Suppose `append` is perfect. Can the converter still be wrong? Yes. Move
`*offset = i` below the first `pattern[i++]` and it will report a trailing
backslash **one place too late**. No theorem just about `append` will
notice. Even a proof of the output text for every valid glob won't notice.

The question after chapter 12 was a fair one: *Why did you stop there?
Was there something in the C or in the provers that made the whole proof
impossible?* We had stopped at a feasibility experiment. That wasn't a
technical impossibility. The request now is to carry **all four** routes
as far as the public contract before judging them, not to pick the most
promising one and extrapolate. We kept the [C](../../src/pcre2_mini_convert.c)
unchanged, including the postfix increments, scratch array and two scans.

We also agreed on a precise stopping point for **D**. Give a recursive
meaning to a glob **as text to emit**, rather than as a set of subjects.
**C** still asks whether the actual stores spell exactly that text.
This replaces the matching question for this exercise; it doesn't solve
it. There is no assumption that compiling a given list of units will
produce a matcher with particular behaviour. [Chapter 7](07-proofs.md)
is still useful if you want to study that other question.

## Replay

Use the [tool setup](09-operations.md) and, for the two external
semantics, [the pinned builds](10-borrowed.md#replaying-this-chapter).
Run from the repository root:

```sh
export CLANG=/usr/bin/clang    # system Clang with both sets of headers
check=maint/formal-verification/mini/semantics/check.py
python3 -B "$check" rocq --proofs
python3 -B "$check" lean --proofs
python3 -B "$check" compcert --proofs
python3 -B "$check" proofcert --proofs
# Or all four, stopping at the first failing command:
python3 -B "$check" all --proofs
```

The `compcert` proof driver now uses the reconstructed tree from
[chapter 16](16-pipeline.md#replay). Use `compcert --source` to include
the complementary canaries too. With neither flag you get the older
example study. These are different
questions even when both commands exit zero. For a single generated file
to step through, see the [Rocq](mini/semantics/portable_rocq/README.md)
and [Lean](mini/semantics/portable_lean/README.md) drivers. Neither
requires the external C semantics. Both reparse the header and the four
definitions for each of the six layouts. The proof does not run on an
input corpus. It runs on a program with the **arguments left as variables**.

## Write down the answer before looking at memory

Take the four input units `\*?x`. Here backslash is a real input unit.
We want the first star to be literal, not a second wildcard. Annotate
each request with the raw index at which we could reject it:

| Index | Reason | Units to append | Cumulative length |
|---:|---|---|---:|
| 0 | Start | `\A` | 2 |
| 0 | Quoted star | `\*` | 4 |
| 2 | Question mark | `[^/]` | 8 |
| 3 | Ordinary x | `x` | 9 |
| 4 | End | `\z` | 11 |

With capacity 11 the result is **short**, length 11, offset 4, no stores
to the destination. With 12 the last store is a zero at index 11. A zero
*inside* the glob would instead have been copied as data. These statements
are about indices and units, not `strlen` or byte counts.

Here is the actual [Lean recursion](mini/semantics/portable_lean/Transform.lean).
`92` is backslash. The opening anchor is prepended once by `spec`.

```lean
def transform (i : Nat) : List Nat → List Piece
  | [] => [emit i [92,122]]
  | c::rest =>
    if c = 92 then
      match rest with
      | [] => [escape i]
      | x::xs => emit i (literal x) :: transform (i+2) xs
    else emit i (ordinary c) :: transform (i+1) rest
```

`ordinary` expands `?` and `*` to `[^/]` and `[^/]*`. `literal` prefixes
backslash precisely for backslash, `? * + | . ^ $ { } [ ] ( )`. In
particular, the quoted branch never calls `ordinary`. The remaining
choice is *when* to notice an invalid glob. Why not return `None` for
a trailing backslash and otherwise concatenate all those fragments?

Consider the input consisting of star, then backslash. Pretend the scan
limit is six units. The start fits, the star would take us to seven, and
we **must not** report the trailing escape. At limit seven the star fits
and the escape wins. Limits this small are a teaching example for the
helper; they are **not** what a six-unit public buffer means. The public
first pass uses `SIZE_MAX / sizeof(unit) - 1`, independent of capacity.
The following fold captures the priority even for enormous inputs:

```lean
def measure (lim last : Nat) (pre : List Nat) : List Piece → Report
  | [] => ⟨0,last,pre⟩
  | escape i :: _ => ⟨1,i,pre⟩
  | emit i w :: tail =>
    if pre.length + w.length ≤ lim then measure lim last (pre++w) tail
    else ⟨2,i,pre⟩
```

This is mathematical addition; it can't wrap. The C test subtracts
instead. On failure the helper still knows the prefix it managed to
count. The public wrapper resets the reported length to zero. Mixing
those two interfaces would give us the wrong induction hypothesis.

Rocq's [proof](mini/semantics/portable_rocq/Proof.v) fuses the two
recursions in `pass`: inspect the next token, check the length, recurse
on the suffix. Its initial prefix is already `\A`; `bounds` discharges
the obligation that the opening always fits the public measuring limit.
These are independent specifications to read and compare, not a
machine-checked equivalence between Rocq and Lean.

## How can a finite checker prove termination with no test bound?

In the portable machines, an unsuccessful `run` could mean a bad load,
an arithmetic failure, **or simply that we stopped the clock**. The
following would therefore be a poor theorem:

```text
if run returns a value then that value is the expected answer
```

It would hold for a converter that loops forever. Lean instead proves
the following [final condition](mini/semantics/portable_lean/Public.lean):

```lean
def Done (s : State) (g : List Nat) (a : Answer) :=
  ∃ time scratch, ∀ extra,
    run code mx (extra+time) s =
      some (a.status, mem g a.cells (some a.length) (some a.pos) scratch)
```

Read the quantifiers in order. **For each legal call**, find some finite
time; every larger budget gives the same answer. The time may depend on
the input. The result contains the *original* list `g`, the entire final
destination and both size cells. Only private scratch is hidden. The
Rocq `imported_converter` similarly exhibits a successful budget, then
uses `more_fuel` to prove stability for every greater one.

How do we build that witness? A convenient intermediate statement is:

```lean
def Edge (a b : State) : Prop :=
  ∃ k, ∀ n, run code mx (n+k) a = run code mx n b
```

An `Edge` alone doesn't prove that either run succeeds. But take two
edges costing `i` and `j` and substitute:

```text
run (n + (j + i)) a  =  run ((n + j) + i) a
                     =  run (n + j) b
                     =  run n c
```

Now plug in a successful continuation at `c`. This is why the arbitrary
`n` matters. We can prove a helper once, with an arbitrary caller frame
and return address, and reuse it while constructing either scan.
Rocq uses `walked` and `link` and relates heaps pointwise: the same
cells at every block suffice even if the functions that implement the
heaps aren't definitionally identical.

## Two decreasing quantities, not one

```text
public call
  |-- scan(null, arithmetic limit) ------ error: zero length, return
  |          |                            query or short: return
  |          +-- for each request:
  |                fragment -> append -> copy (writer only)
  |
  +-- scan(dst, capacity - 1) ---------- store zero, return
```

For a fragment `w`, let `pre` be the already committed output. The
[Lean copy proof](mini/semantics/portable_lean/Copy.lean) describes the
destination after `i` iterations by

```text
fill (pre ++ take i w) old
where fill xs old = map some xs ++ drop (length xs) old
```

If `old` is `[?, ?, ?, 77]`, `pre` is `[65]` and `w` is `[92,42]`,
the three states are `[65,?, ?,77]`, `[65,92,?,77]`, `[65,92,42,77]`.
Here `?` means uninitialized, not the glob token. This formula doesn't
read those cells. It preserves their state. And `*used` remains **one**
through all three states: C updates it after the loop.

At the loop head let `u = length pre`, `n = length w`. The earlier
guard establishes `n <= limit - u`, with `u <= limit`. If `i < n` then
`u+i < u+n <= limit`, so the addition fits, the store is in bounds and
the scratch read is from the initialized prefix. `fillNext` accounts for
that store. `n-i` strictly decreases. The query branch skips the loop
altogether; the rejecting branch doesn't even increment the count.

For [the outer loop](mini/semantics/portable_lean/Scan.lean), induct on
the **unconsumed input**, not on the count of emitted units. Keep the
equation `consumed ++ remaining = original` (or its indexed suffix
equivalent). A quote followed by a unit removes two, a non-quote removes
one, a dangling quote returns immediately. In particular the second
postincrement is justified by a *new* bounds fact. Preserve the index
from **before** the first read for either error. At the empty suffix
there is still work: append the footer, which can itself overflow.

## The limit changes between calls

Here is an easy trap. We measured at a huge limit. We write at
`capacity - 1`, which can be much **smaller**. Monotonicity in the
direction “more space never hurts” doesn't justify this call.

Both developments prove `replay`: if the first pass succeeds with word
`w`, **every** limit at least `length w` gives the very same report.
Prove simultaneously that the current prefix is no longer than the
final word. At an emission, apply that strengthened induction hypothesis
to the next prefix. It fits the new limit, so the second execution can
take the same branch. An escape or rejection contradicts first-pass
success. At the empty request list the position is the input length.

The wrapper needs exactly this result: it has ruled out `capacity <= L`,
so `L <= capacity - 1`. It can subtract safely, run the second scan,
then write at `L < capacity`. On success the caller sees
`fill (w ++ [0]) old`, not `fill w old`. On every other path, including
a successful query, the caller sees `old`. Neither proof assumes the
output was initially zeroed, nor that a non-null input pointer is
available for length zero.

## Try to fool it

In a [disposable copy](12-comparison.md#deliberately-break-it) change
`c == '('` to `c == '_'` in `fragment`. This changes no branch lengths.
It makes a literal `(` lose its backslash and an underscore gain one.
We ran both portable example commands: **all six layouts passed in
each**. Neither character occurs in the ten workloads. Then we ran:

```sh
python3 -B semantics/portable_rocq/run.py --bits 32 --width 8
python3 -B semantics/portable_lean/run.py --bits 32 --width 8
```

Both failed. Rocq couldn't identify the selected literal length with
the case for codes 40 and 41. Lean couldn't reduce the test at instruction
207 to its claimed continuation for 40. This is more informative than
an input-file checksum failing: the changed comparison was imported,
but the proof still demanded the old answer. Not every failed proof
indicates a bug, of course. Even a harmless change in instruction
numbering may require repairs.

One practical lesson: the *shape* of a proof can dominate checking
cost. Reducing a long instruction sequence with an unresolved symbolic
store used several gigabytes here. We split at loads, stores and
arithmetic operations, proving the side condition before continuing.
Lean also uses a balanced instruction lookup tree instead of traversing
the list from its head at each step. `runWith` takes the lookup function;
the older examples still use list lookup. The tree is generated from
the same import, not proved equivalent to the list in Lean. This is
part of the trusted front end, as is Clang lowering. The next chapter
asks what we gain by borrowing a much richer definition of C.
