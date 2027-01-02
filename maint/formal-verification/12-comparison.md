# 12. What changed our minds?

[Contents](README.md) · [Previous: A portable machine](11-portable.md) · [Replay](10-borrowed.md#replaying-this-chapter)

**Historical checkpoint.** This comparison is of the examples and path
proofs only. [Chapter 13](13-total.md) takes up the objection that this
was too early to choose a route and carries the loop invariant below
through the public call.

**For the next proof about maintained C, I would start with Rocq
and Clight. For learning how a portable semantics works, I would
start with the small Lean machine.** These recommendations answer
different questions. We have now proved something about an actual
imported Clight function on both machine sizes. We also know how
much easier it is to state certain properties if we choose our own
objects and arithmetic. We have not proved that those choices
faithfully implement C.

## The evidence, not a league table

Every route imported all four functions from the unchanged specimen.
Every supported configuration completed the [ten cases](09-operations.md#what-exactly-is-compared).
Here a configuration is a route, size width and code-unit width.
Six means 32/64 crossed with 8/16/32. Three means 64 only. These are
distinct source configurations, not tests on six physical machines.

| Route | Configurations | Evidence for the examples | General result actually checked |
|---|---:|---|---|
| Rocq / CompCert | 6 | Extracted C interpreter returns 0 from `main` | Terminating Clight body derivation for the rejection path of `append`, unchanged memory, both word widths |
| Lean / ProofCert | 3 | Csyntax strategy reaches a zero return from `main` | Successful check implies existence of a Csem trace; no universal `append` contract here |
| Rocq / portable | 6 | Closed Rocq examples reduced and proved | Heap write law, guard, rejection, successful null-buffer count on generated instructions |
| Lean / portable | 6 | Executable `#guard` checks | Same symbolic path and heap properties in Lean |

The stock and portable results are not ordered by strength. The
Clight result handles a real block, byte offset, machine load and
word representation, but doesn't take the successful branch. The
portable proof takes that branch for **all counts that fit** in
query mode, but a `count` object there is a one-cell list. ProofCert
executes the copy loop and checks its consequences in the examples;
it doesn't thereby quantify over the loop bound.

On our shared Linux x86-64 host, `python3 "$check" all --export ...`
took about **23 seconds** for 21 configurations after building the
tools. This includes preprocessing, generating inputs, launching
checkers and checking the examples and proofs. It excludes external
project builds. One observation, not a speed ranking.

There is a useful maintenance comparison hiding in the file sizes.
The common runner is 124 lines and the Clang translator 295. The
portable machines plus their path proofs are 217 lines of Rocq and
187 of Lean. The Clight proof adds 41 lines, and the ProofCert driver
and implication 25. These are physical source lines including blanks,
not a measure of logical difficulty. A short driver can stand on a
very large dependency, and it does not buy the same theorem. In
particular **our own front end is larger than either of our machines**.

## Deliberately break it

We tried the following changes separately in temporary copies. To
repeat one without touching the maintained file, preserve the relative
paths of the header and specimen:

```sh
trial=$(mktemp -d)
mkdir -p "$trial/src" "$trial/maint/formal-verification"
cp src/pcre2.h.generic src/pcre2_export.h src/pcre2_mini_convert.c "$trial/src/"
cp -R maint/formal-verification/mini "$trial/maint/formal-verification/"
cd "$trial/maint/formal-verification/mini"
# Edit ../../../src/pcre2_mini_convert.c. Use a fresh copy for each change.
python3 semantics/check.py lean
```

Use the other selectors individually to see more than the first
failure. `all` deliberately stops at the first problem. The older
runner is `python3 check.py lean`, not `semantics/check.py`.

**1. Rename a local.** Change just `append`'s loop variable and all
its uses from `i` to `j`. The old recognizer reported a token mismatch.
The new four routes passed, including the symbolic proofs. Using
declaration identity rather than matching a variable name paid off
immediately. This is not a promise of refactoring independence:
the Clight proof still names a generated temporary and the portable
proofs still refer to positions within a basic block.

**2. Break a spelling.** In the literal predicate replace `c == '+'`
by `c == '_'`. All four routes failed. CompCert returned row 4,
ProofCert didn't obtain a successful `main`, Rocq couldn't unify
`true` with `false`, and Lean displayed a failing `checkRun` on
`[43]`. This time the example table contains `+`. It is doing the
work here, **not** the general theorem about `append`. The earlier
mathematical proof had a different reason to detect this change:
it related the entire escape set to a separate specification.

**3. Lie about overflow.** Change only the first return in `append`:

```diff
 if (n > limit - *used)
-  return 0;
+  return 1;
```

We first ran this with just the nine public calls. All of them could
still succeed! In particular a short output buffer is checked **after**
the measuring pass. The public wrapper never asks the writer to
append into that short buffer. None of those inputs ran the line we
changed. The ProofCert route passed all three widths. The CompCert
interpreter passed, then the Clight return derivation failed. Both
portable proofs failed at the final equality for `append_reject`.
No enormous example was necessary for any of those proofs.

That result suggested the tenth row: call `scan` directly, with a
null destination and a limit of zero. Even the opening anchor is too
long. Repeating the mutation with this row made ProofCert fail too.
We improved the **coverage of a test**, not the strength of its
theorem. Keeping that distinction visible is the point of the trial.

**4. Leave the language.** In `scan` initialize `i` from
`(PCRE2_SIZE)pattern` instead of zero. The shared portable importer
reported an unsupported `CStyleCastExpr`. This is a third kind of
failure. We have neither proved that an execution is wrong nor
found a counterexample: we decline to give this operation a meaning.
That is exactly the policy we wanted for pointer-to-integer casts.

## Where does this leave the four goals?

```text
 ordinary C     -- trusted parsing/lowering -->   operational program
                                                         |
                                              two paths of append
                                                         |
                                       ... missing loop and call proofs ...
                                                         |
 mathematical glob  -- chapter 7 -->  tokens  -->  spelling and meaning
```

**A. Defined execution and termination.** We have terminating
derivations for specific paths, and concrete full executions, not a
proof over every legal caller. Fuel makes an evaluator total even
for a program that loops forever. A theorem that the evaluator
returns `some` is what rules out running out of fuel in a given case.
For a nondeterministic semantics we also have to say whether the
claim concerns one execution or all executions.

**B. API and memory.** We now have actual memory-preservation and
count-update results on imported control flow. We still need to
derive the entry hypotheses at each call and prove the public error
precedence, offsets, output frame and terminating zero for all inputs.
The caller contract also allows a null pattern at length zero; the
examples use a non-null empty input. Sentinel-filled outputs do not
by themselves prove independence from the old output contents.

**C. Exact translation.** The old proofs quantify over the grammar
and serializer. The new machines execute the real `fragment` and
`scan` bodies on examples. There is **no theorem joining those two
facts** yet. Nor has a prover verified GCC preprocessing, the
declaration slice, the Rust exporter or our Clang-to-instruction
translation. Two machines accepting the same wrong instruction
stream would not detect an importer bug.

**D. Meaning.** The chapter 7 language theorem remains about the
mathematical interpretations. It hasn't silently become a theorem
about PCRE2 compilation, the interpreter, DFA or JIT. No new grammar
feature was needed to discover the present gaps.

## A concrete next decision

Take the missing **non-null, successful** path of `append` next.
Fix the old count `u`, a readable scratch prefix `xs` of length `n`,
and `u+n <= limit`. At the loop head, after `i` copies, aim for:

```text
0 <= i <= n                         variant: n - i
*used = u                           not u+i yet
destination[0:u]     = old prefix
destination[u:u+i]   = xs[0:i]
destination[u+i:end] = old suffix from u+i, including uninitialized cells
scratch, input and other caller objects unchanged
```

The variant is a natural number that strictly decreases on the back
edge. The invariant tells us which read is initialized and why the
next write fits. After the loop the separate `*used += n` matters:
moving it into the loop would invalidate this invariant. Connect the
result to `pass_ok`, then use it **twice** for `scan` and the wrapper.

I would do this first on Clight, retaining the portable model as a
readable specification and differential check. The important question
is whether the extra proof effort buys protection against mistakes we
would otherwise make in our own semantics. If we retain the small
machine long term, prove a simulation for its operations against an
established semantics, rather than maintaining two unconnected
claims of correctness. If Lean is preferred, the comparable next
milestone is a ProofCert function contract and a termination argument,
not more runs of `main`. The current x86-64 restriction would still
need an explicit plan. Those are engineering tradeoffs we can now
discuss with an actual failed proof in hand.
