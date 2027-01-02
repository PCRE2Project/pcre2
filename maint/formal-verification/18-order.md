# 18. Does it matter which operand goes first?

[Contents](README.md) · [Previous: Discarded arithmetic](17-arithmetic.md) · [Next: Objects](19-objects.md)

Here are three additions. Which would you let a proof of the converter
evaluate left to right?

```c
f() + g()           /* both functions return constants */
(*p)++ + *q
i++ + i
```

The first shouldn't require a ban on calls. The second needs information
about the *pointees*, not just the spelling of the parameters. The last
one isn't a request to pick one of two C answers. The modification and
read are unsequenced: the behavior is undefined.

Now try `a() - b()`, where each function returns `counter++`. In C11
and later, the function executions are indeterminately sequenced: one
body executes before the other, but we don't know which. Starting from
zero, both orders leave two in the counter. They return **different
answers**, −1 and +1. Checking only the final memory would miss this.

We tried two independent ways of certifying order independence:

* **2A** computes lists of typed reads, writes and increments and looks
  for interference across unordered operands.
* **2B** asks what resources each operand needs, and whether we can
  split what we own between them. It doesn't call 2A, even to find
  the regions to check.

Both pass **all four internal functions** in each export of the
[mini converter](../../src/pcre2_mini_convert.c), including their direct
calls. Both have soundness proofs for the same small **access
semantics**. This isn't yet an all-orders theorem for `Csem.step`.
The distinction matters even for `pattern[i++]`.

## Replay

Use Python 3, GCC with the two targets' headers, Rocq and the two
`COMPCERT32`/`COMPCERT64` trees in the
[chapter 10 setup](10-borrowed.md#replaying-this-chapter). We used
Rocq 9.3.1 and the same CompCert tag, whose exporter reports 3.17.
No Lean, ProofCert or VST is needed here. From the repository root:

```sh
order=maint/formal-verification/mini/semantics/order
python3 -B "$order/run.py" --bits 64 --width 8 --keep
python3 -B "$order/run.py"
```

The first command requires a fresh `build64x8` inside `order`; omit
`--keep` to discard it. The second checks the Cartesian product of
32- and 64-bit x86 and 8-, 16- and 32-bit units. Each time
[run.py](mini/semantics/order/run.py) calls the existing
[`declarations`](mini/semantics/check.py) on the real source, writes
`Mini.i`, and invokes `clightgen -csyntax`. There is no `-normalize`,
test `main`, string match against a known scanner, or saved tree.
`Mini.v` also receives two constants giving the *expected* access
chunks for those flags. The proof checks them against the actual
accesses. [canaries.c.in](mini/semantics/order/canaries.c.in) goes
through a separate `Canary.i` and `Canary.v`. **Do not compile and
execute this input as a C test.** It deliberately contains invalid uses
of side effects.

To inspect a kept build:

```sh
work="$PWD/$order/build64x8"
cd "$COMPCERT64"
rocq top -quiet $(cat _CoqProject) -Q "$work" ''
```

```coq
From Stdlib Require Import List ZArith.
Require Import Check Orders Scalar Effects Resources Projection.
Require Mini Canary.
Print mini_A.
Print Assumptions mini_B.
Print Assumptions scalar_unique.
Eval vm_compute in report (probe Canary.f_ordered_calls).
Eval vm_compute in need (Target Mini._pattern) public.
Eval vm_compute in need (Slot xH Mini._text) scan.
```

The three computations return `(false, true, false)`, `Shared` and
`Exclusive`. We'll decode the triple below.

## From Csyntax to an order question

Start with the scanner's `c = pattern[i++]`. In
[Projection.v](mini/semantics/order/Projection.v), computing the
address of `i` isn't a read. `Epostincr` is a read-modify-write of
that slot. `Evalof (Evar _pattern ...)` reads the pointer *variable*.
The outer `Evalof (Ederef ...)` reads its *target*. Suppressing pure
nodes, the dependencies look like this:

```text
read slot pattern     increment slot i
             \         /
           unordered (+)
                 |
         read target pattern
                 |
            write slot c
```

The 8-bit/64-bit case uses `Mint8unsigned` for the last read and `Mint64`
for the increment. `scan_reads_and_increments` also checks the writes
through `used` and `buffer`. We keep the chunks but never infer that
two accesses are disjoint just because their types differ.

`Both` means arbitrary interleaving, not just “all of the left operand,
then all of the right” or its reverse. `Then` orders the subtrees.
The comma operator uses `Then`. `&&` and `||` have an optional second
operand after the first, not an unordered pair. Assignment computes
address and value as unordered operands before the store; a conservative
guard rejects pending direct writes to the destination, so we don't
silently put the store of `i = i++` last. `Either` and `Many` forget
the actual branch conditions and iteration counts; statement suffixes
are optional to cover early exits. Analysis checks even unused branches.

For a direct call we analyze arguments as unordered, then look up the
body in the program's internal definitions. `Invoke` encloses the body,
**not the arguments**. A binary path through the syntax gives separate
slots to sibling invocations. The formal pointer `out` in `fragment`
denotes the caller's scratch array when called with `text`. At the
public boundary `scan`'s `used` denotes `result_length`. This
substitution is essential: `tick(p) - tick(p)` doesn't have two
independent counters merely because the two calls have separate frames.
Call depth is bounded by the number of internal definitions; exhaustion,
unknown callees, volatile accesses and unsupported forms give `Invalid`.
Neither checker certifies `Invalid`.

An entry-point analysis starts with separate symbolic targets for
distinct pointer parameters, consistent with the mini caller obligations.
The comparison with `alias` in [Check.v](mini/semantics/order/Check.v)
instead gives both parameters **one** target. These are choices of
region environment, **not proofs of disjointness from C types**.
Pointer parameters must be stable, and distinct roots must stand for
disjoint storage. We merge all indices of an array and all iterations
at a call site. `Null` is a dummy root for the sizing pass; analyzing
the writing branch too does not entitle us to dereference null.

## 2A: What can each side touch?

[Effects.v](mini/semantics/order/Effects.v) produces `Some list` or
`None`. A leaf contributes its region, CompCert memory chunk and access
mode. A sequence or choice concatenates summaries; a loop reuses the
body's. At `Both`, **every** cross pair must have distinct regions or
two read modes. `Increment` isn't a read-only access. In our example,
the left side reads slot `pattern`, the right increments slot `i`.
No conflict. The target read comes afterwards.

`effects_cover` proves two things by induction: every relevant leaf
occurs in the inferred summary, and all unordered nodes meet the
noninterference condition. The first fact justifies using the summaries
in the second. In full mode this gives `effects_sound`. A separate
diagnostic mode checks each function body internally but hides its
accesses at the call boundary. It checks for **unsequenced** interference
in this model, not independence of the order of complete calls.
It is deliberately **not** a justification for choosing an order.

## 2B: Can I lend each side enough?

[Resources.v](mini/semantics/order/Resources.v) works one region at a
time. Our small algebra has no token (`Empty`), duplicable read access
(`Shared`), sole authority (`Exclusive`), and an impossible request
(`Clash`). For two nonempty requirements:

| Requests | Use in sequence or alternative branches | Split between unordered operands |
|---|---|---|
| shared, shared | shared | shared |
| shared, exclusive (either way) | exclusive | clash |
| exclusive, exclusive | exclusive | clash |

For `(*p)++ + *q` we need exclusive access to the first target and
shared access to the second. With distinct targets the split exists
pointwise. With one target it doesn't. In `(i++, i)` the exclusive
token can be **reused** for the later read.

There are two definitions here. `models` is a logical specification:
at unordered composition `star P Q` asks for **two witnesses**, compatible
subresources satisfying the child assertions and jointly covered by the
available authority. `need` *computes* a requirement without searching
for witnesses. `principal` proves that satisfying the specification is
equivalent to owning at least the computed requirement. `feasible`
turns the Boolean checker into an equivalence with existence of a
resource assignment. `outside` justifies checking a finite support;
`authority` ensures that a write couldn't disappear in a merge. From
these we get `resources_sound`.
`frame_preserved` also proves that a successful replay can't alter a
region covered only by an empty or shared token.

The inferred public profile is shared `pattern`, exclusive `buffer`,
`result_length` and `error_offset`. The scanner needs exclusive access
to its scratch array even though `append` only reads it: `fragment`
writes it first. `pattern_preserved` instantiates the frame theorem
on the imported public function. This is separation-logic style, not
VST: no concrete memory ownership, fractional arithmetic, lifetime
proof or initialized-prefix assertion is hidden in those tokens.

## Why should either answer be sound?

Read [Orders.v](mini/semantics/order/Orders.v) starting at `schedules`.
It relates a tree to **two lists of events** with the same choices of
branches, loop counts and payloads: a reference left-first ordering
and a candidate ordering. A read's payload predicts what it will see;
an increment predicts the old value; a store proposes a new value.
At `Both`, `weave` takes the next event from either operand, preserving
each operand's internal order. We even allow events of call bodies to
interleave for this sufficient test, more than the function-execution
rule requires.

The difficult case is when a right event gets ahead of left events.
`move` slides it past an entire independent list, one exchange at a
time. `serialize` repeats this for the weave. `by_commutation` lifts
that argument through the tree for **any** state interpretation with
the stated exchange property. No exchange property is assumed about
CompCert memory. We prove `commute` for our own store: one mathematical
integer per symbolic region, a mismatching prediction gives `None`,
and a failed replay stays failed. Two reads commute even when one
prediction is wrong. Different regions don't affect one another.

Thus `mini_A` and `mini_B` separately prove `Forall accepts mini`:
for every internal body, every paired schedule, every region and every
initial value, replay agrees **including failure**. This isn't an
enumeration of some schedules. Nor does it show that any particular
prediction succeeds.

For the scalar canaries we go further. [Scalar.v](mini/semantics/order/Scalar.v)
retains integer constants, reads, postincrements, sequencing, addition,
subtraction and calls. `computes` relates a result to a pair of traces.
The operand positions determine subtraction, *not* their execution
order. `canonical_unique` proves that two successful canonical runs
from one heap agree even if their predictions weren't fixed in advance.
Together with replay independence, `scalar_unique` proves agreement
of answers and pointwise final stores for any two successful schedules.
This extra theorem isn't about the scanner's control flow or arithmetic.

## Try to break it

The triple in `report` is **2A full / 2A diagnostic / 2B**. All rows
are checked on functions in the separate Csyntax export.

| Expression or condition | Full | Diagnostic | Resources |
|---|---|---|---|
| `f() + g()` and nested `sum() + f()` | yes | yes | yes |
| `i++ + i` | no | no | no |
| `(i++, i)` | yes | yes | yes |
| `(*p)++ + *q`, distinct targets | yes | yes | yes |
| same expression, aliased targets | no | no | no |
| `*p + *p` | yes | yes | yes |
| `a() - b()`, shared counter | no | yes | no |
| `tick(p) - tick(q)`, distinct targets | yes | yes | yes |
| `tick(p) - tick(p)` | no | yes | no |

These aren't just snapshots of classifier outputs. `sum_value` and
`nested_value` derive 8 and 11; `nested_all_orders` forces 11 on every
successful scalar run. We also ran the proof in the other direction
for these examples. [Calls.v](mini/semantics/order/Calls.v) proves
`Cstrategy.eval_funcall` for `f`, `g`, `sum` and `nested` from **any**
memory, with an empty trace and that exact memory on return. `invoke`
resolves the global symbol and function pointer in the actual export;
it doesn't substitute a constant for a call. `nested_agrees` relates
the two results: any successful scalar schedule predicts a result
delivered by the concrete strategy call. This is an instance proof,
not a general proof of the projection.

`inside_out` interleaves the two pointer loads
before the target accesses. `aliased_interleaving` and
`bad_changes_prediction` disprove the replay property by moving a
read ahead of an increment. `no_alias_split` proves there isn't even a
resource assignment satisfying the alias case. These are failures of
independence, not C results for undefined behavior. `a_first` and `b_first` derive
−1 and +1 from the **same** successful observed counter trace
(old values 0, 1); `not_invariant` uses that contradiction to disprove
independence. Rejection alone would not have proved a difference.

## Costs and limits

2A is about 60 lines of Rocq, 2B about 180, on top of roughly 450
shared lines of projection and semantics, plus the concrete checks.
The lists retain duplicates; a parallel merge compares a cross product.
2B instead deduplicates the support and traverses the tree for each
region. In the 32/32 run the effect counts and distinct resource keys
were respectively 52/4 for `fragment`, 23/9 for `append`, 273/42 for
`scan`, and 574/89 for the public entry. These are **static** counts,
not costs per input character. Reproduce them at the prompt with:

```coq
Definition counts t :=
  (match effects true t with None => 0 | Some l => length l end,
   length (nodup same (keys t))).
Eval vm_compute in map counts mini.
```

The final run on a shared Linux worker took about 63 seconds for all six
layouts, including exports and recompiling the proof files for each
layout. This is a replay cost, not a benchmark of the two algorithms.
Both expand a call per syntactic site, so a large call graph can
multiply the work. For a quick refactoring check I'd start with 2A;
for inferring reusable caller obligations and proving frame properties,
2B earns its extra proof code.

The major open step is **adequacy**. The front end, declaration selection
and exporter remain trusted. The Gallina projection is executable on
their output, but we haven't shown that every `Csem` reduction, stuck
state or ISO sequencing obligation is represented by one of our event
plans. A single integer for an array isn't a byte-addressed heap.
`Increment` is atomic here; stores have abstract payloads, not proofs
of their RHS values. We don't prove valid pointers, bounds, integer
ranges, termination, or equal branch choices for arbitrary C runs.
We would need to relate concrete access footprints, intermediate
values and control flow to these schedules before connecting this
result to the [execution theorem](14-execution.md). Neither checker
licenses reversing a compiler simulation.
