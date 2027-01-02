# 20. What would we trust?

[Contents](README.md) · [Previous: Objects](19-objects.md) · [Replay](16-pipeline.md#replay)

Here are two functions. Before reading on, decide where in the new
pipeline you would try to prove that `*p` is a legal read.

```c
int live(void)                 int expired(void)
{                              {
  int *p;                        int *p;
  int local;
  {                              {
                                   int local;
    local = 3;                     local = 3;
    p = &local;                    p = &local;
  }                              }
  return *p;                     return *p;
}                              }
```

On the left, `local` is alive at the return. On the right, the end
of the inner block ends its lifetime. The pointer value becomes
indeterminate. Even a machine that leaves the bytes exactly where
they were doesn't make the second program good C.

We gave [these functions](mini/semantics/arithmetic/Scopes.c.in) to
the **earliest** CompCert exporter we use. Here is the whole proof
that the two exported functions agree:

```coq
Example indistinguishable : f_live = f_expired.
Proof. reflexivity. Qed.
```

Not just the same answer; the same term. In
[Lifetime.v](mini/semantics/arithmetic/Lifetime.v), `both_calls`
actually constructs both CompCert calls. From any memory, allocate a
pointer slot and an integer slot, store 3, store the pointer, load the
pointer and integer, free both slots, and return 3. Same final memory
for the two runs. This isn't a vacuous equality between two functions
that can never run.

Look at [the front end](https://github.com/AbsInt/CompCert/blob/v3.18/driver/Frontend.ml#L87-L105):
`~unblock: true` precedes conversion to Csyntax. The local declarations
have been lifted. Both functions now have two locals allocated at
function entry. The braces in *both* examples are deliberate: we
didn't even leave a difference in the association of the sequences.
No predicate on the exported functions alone can distinguish the cases.
This is a stronger reason to keep a pre-import check than “perhaps
we'll want better diagnostics”.

Our [small diagnostic](mini/semantics/scopes.py) asks Clang about the
same selected, preprocessed declarations **before** lifting. It looks
for references to inner-scope variables under `&` or array-to-pointer
conversion. It uses declaration identities, not spelling. It flags
`expired: local`, clears `live`, and finds no such cases in any layout
of the converter. Notice why: the five-element scratch array is in the
function's outer block. The loop's inner scalars need no addresses.

This is a conservative review prompt for the experiment, **not** a
general escape analysis. It may flag even an innocent `&array[i]`
because `i` was declared in a loop. It doesn't find all ways of
creating, exporting or invalidating pointers. An outer local can
outlive its use in this example but still be wrongly returned to its
caller. The Clang JSON parser and this Python code aren't verified.
The diagnostic isn't a new coding rule for PCRE2.

## What question did we end up asking?

Our original ambition was a mathematical account of which subjects
match a regex and a proof about the production library. We deliberately
changed the **specimen**, not that ambition. We wanted ordinary C to
remain authoritative, proof files maintained beside it, a replayable
command, and no dependence on proving a compiler back end or a binary.
For now exact recursive glob-to-text translation is the agreed stopping
point. A proof about emitted text is not a proof that PCRE2 interprets
that text as intended.

After the multi-prover comparison we chose Rocq primarily for the C
infrastructure. Then three requests changed the shape of the study:

* **Keep Clight for functional reasoning, but look before lowering.**
  Reuse the two verified passes; don't silently include optional
  normalization. Keep obligations even when the value is discarded.
* **Don't make ordinary C unwriteable.** In particular, examine
  `f() + g()` including the callees; don't diagnose it on spelling.
  If we don't care which evaluation order wins, show why. If it's
  easier to rewrite a dubious expression, say so.
* **Aim at portable, defined C, not just a forgiving interpreter.**
  Distinguish harmless intermediate `Vundef` in the model from an
  illegal source operation. Permit *defined* wrap. Document target
  choices, and don't mistake a particular ABI for the C standard.

One important correction to the shorthand in our discussion: **ordinary
signed overflow is undefined**. It is *unsigned* arithmetic that has
the modular guarantee. See the [C99 draft with corrigenda](https://www.open-std.org/jtc1/sc22/wg14/www/docs/n1256.pdf),
6.2.5p9, 6.5p2 and p5, 6.5.6p8 and 6.2.4p2. For the distinction between
unsequenced operations and indeterminately sequenced function executions,
see [C11 N1570](https://www.open-std.org/jtc1/sc22/wg14/www/docs/n1570.pdf),
5.1.2.3, 6.5p2 and 6.5.2.2p10. The original experiment used C99;
[the live verification suite](../Verification.md) now targets C11.
We aren't importing an entire ISO edition as an axiom.

Try classifying these cases before looking at the last column:

| Case | Concern | Evidence or response |
|---|---|---|
| `UINT_MAX + 1u` | Defined wrap | `wrap` returns zero. Whether zero is right is a functional question. |
| `INT_MAX + 1; return 7;` | Undefined even though discarded | CompCert returns 7. All three stricter arithmetic routes reject it. |
| Read uninitialized scratch beyond the fragment | Storage permission isn't initialization | `prefix_canary` proves the fresh extra cell loads as `Vundef`. The copy proof needs only the initialized prefix. |
| Read and modify `i` in unsequenced operands | Undefined, not two acceptable answers | Both order checks reject `i++ + i`. A choice of order doesn't fix it. |
| Two calls increment a shared counter | Body order can affect the result | Same final count, two different differences. Diagnostic mode and full independence deliberately disagree. |
| `f() + g()` with constant results | Unspecified order, irrelevant here | Both checks pass; scalar schedules and concrete strategy calls agree. |
| `pattern + 2` for a one-unit subarray | Invalid formation, even without a load | Region canary denies formation despite a larger enclosing allocation. |
| `expired` above | Lifetime ended before dereference | Flag before Csyntax; even the source execution proof is too late. |

## What prior work changed our design?

These were the most useful comparisons, not additional tools that
must be installed. The distinction between *borrowing an idea* and
*importing a proved theorem* matters here.

* [Krebbers, Leroy and Wiedijk, *Formal C semantics: CompCert and the C standard*](https://xavierleroy.org/publi/Formal-C-CompCert.pdf)
  explains why a compiler semantics and a portability checker have
  different obligations. Our discarded addition and block-lifetime
  examples make the difference observable on this version. We imported
  CompCert's proofs, not a theorem of equivalence with ISO C.
* [Krebbers's thesis](https://www.robbertkrebbers.nl/research/thesis.pdf)
  and [CH₂O](https://robbertkrebbers.nl/research/ch2o/) take objects,
  permissions and expression order seriously. [Cerberus](https://www.repository.cam.ac.uk/items/ea7fff60-301b-450f-afbc-bd82a2704989)
  is another useful point of comparison for the meaning of C. Our
  subobject schema is an experiment inspired by this work, not an
  implementation of either semantics.
* [Frumin, Gondelman and Krebbers, ESOP 2019](https://iris-project.org/pdfs/2019-esop-c.pdf)
  use verified symbolic execution and separation logic to avoid
  enumerating expression orders. This is why we tried inferring
  authority, not just searching a list of access pairs. The ability
  to leave real proof obligations to a person is a design feature.
* [Frama-C RTE](https://www.frama-c.com/download/frama-c-rte-manual.pdf)
  makes potential runtime errors explicit; [Eva](https://www.frama-c.com/download/frama-c-eva-manual.pdf)
  illustrates the difficulty of side effects across calls. The
  [VST sum-array lesson](https://softwarefoundations.cis.upenn.edu/vc-current/Verif_sumarray.html)
  shows what signed range obligations look like *inside* a Clight proof.
  Our additional problem was preserving obligations Clight never sees.
* [Tristan and Leroy on translation validation](https://xavierleroy.org/publi/validation-scheduling.pdf)
  motivate checking a producer's answer rather than trusting its search.
  [VeriFast certification for Clight](https://arxiv.org/abs/2110.11034)
  and [for CH₂O](https://arxiv.org/abs/2308.15567) illustrate how the
  choice of target theorem changes a certificate project. Our small
  validator checks range witnesses; it does **not** validate arbitrary
  C-to-Clight transformations.
* [Verasco](https://xavierleroy.org/publi/verasco-popl2015.pdf) is a
  useful model for scaling verified analysis. Its choice of an already
  lowered language, C#minor, also explains why adopting an analyzer
  isn't by itself a solution to our earlier-source question.

## Comparing the actual experiments

We ran the same converter across 32- and 64-bit x86 with 8-, 16- and
32-bit units. The arithmetic canaries have no unit-width parameter:
there are two targets, not six independent arithmetic experiments.
The three arithmetic approaches share a fragment; both order analyses
share a projection; the typed object experiment extends the region
one. We didn't build twelve complete alternative C interpreters.

The [combined replay](16-pipeline.md#replay) passed: six scope and
converter layouts, the lifetime pair and 17 arithmetic functions on
both targets, and both order analyses on all six layouts. With the
toolchains already built, `/usr/bin/time` reported 202 seconds elapsed
and 694,400 KiB maximum resident set size on a shared Linux worker.
That includes fresh imports and recompilation of the proof scripts;
it isn't a runtime measurement of the converter. The generated files
use `From Coq`, which Rocq 9.3.1 warns is the old spelling of
`From Stdlib`. We didn't edit them to silence it.

| Approach | What the machine checked | Cost and failure mode |
|---|---|---|
| 0: Reconstruct the passes | `match_prog` twice, direct earlier guard proofs, restored Clight2 API proof, strategy nondivergence and exact returning status | Closest to upstream. Fresh names, the debug parameter and proof tactics selecting subtrees are maintenance points. No backwards progress theorem. |
| 1A: Instrument | Checked execution of the selected arithmetic path, including discarded values, agrees with the inductive rules | Easy to compute on closed cases. Path specialization isn't a universal loop invariant. The target is a Gallina plan, not modified production C or an instrumented Clight program. |
| 1B: Side conditions | Symbolic guards and promotions, actual source calls, and a separate reachable-site theorem on the converter | Good fit for invariant reuse. The converter's unsigned-only shortcut rejects harmless signed arithmetic too. A failed Boolean gives poor source locations. |
| 1C: Validate | For every plan, existence of a certificate iff the checks succeed; malformed, missing and extra evidence rejected | Untrusted producer, small proof. Doing almost the same arithmetic again saves little. The per-run words aren't a proof for arbitrary inputs. |
| 2A: Typed effects | Coverage of projected accesses; commutation for all paired schedules; separates two kinds of conflict | Easier to explain the offending pair. Cross products and call expansion grow; merging an array into one root costs precision. |
| 2B: Infer resources | Equivalence with existence of a compatible split; commutation and a frame result in the access model | More machinery, more useful contracts. Still needs real disjointness and a proof that concrete execution respects the projection. |
| 3A: Regions | Stronger caller hypotheses imply `legal`; real Clight calls preserve the regions, initialized prefixes and untouched tail | Relatively direct reuse. A region doesn't tell us the declared type. Stricter than necessary for zero-length objects. |
| 3B: Typed objects | Same call plus type/extent agreement, concrete typed observations, scratch declarations and terminator store | Distinguishes equal-sized but incompatible objects. Requires a supplied schema; not full C effective type or provenance. |

This isn't a vote by proof length. Still, the size of the work is
instructive. Count the handwritten `.v` files (including comments,
excluding generated imports). The two pass wrappers and skip proofs
take about 150 lines; the earlier guard, about 90. The library-call
bridge and reachable-site/return proofs together are about 550.
The object refinements and witnesses are about 820. The three
arithmetic approaches share about 660 lines before the lifetime pair.
The two order algorithms themselves are about 60 and 180 lines; with
projection, semantics, examples and concrete calls the order study is
about 1,000. Most of the work is saying what an algorithm **means**
and demonstrating that it is being applied to the right thing.

One practical surprise: a proof that reduced a particular large
function again in the entry-state argument spent over two minutes
checking a single `Qed` before we stopped it. Reusing
`function_ptr_translated` and factoring the global-block argument
into a lemma over an arbitrary program made that proof routine.
The compiler already knew the correspondence. Asking the kernel to
rediscover it at a concrete program was the expensive part.

### A student experiment: two green checks and a red one

In a disposable copy, add `2147483647 + 1;` immediately before
`PCRE2_SIZE limit = ...` in the public converter. Don't run that C.
Use the single-layout `--keep` command in chapter 16. On our 64/8
run both `Mini.vo` and `Scan.vo` were produced. The first failure
was `inventory` in `Sites.v` (now run before the Clight proof).
Look at the new `Sdo` in `Source.v`
and at the proof of `append_failure` for comparison. No change to
the caller's expected text could have detected the discarded addition.

For the opposite experiment, start again from the unchanged checkout.
Change `2147483646 + 1` in the `discarded` arithmetic fixture to
`2147483645 + 2`. The syntax changes; the arithmetic certificate and
proof still work. Change it to `2147483647 + 1` instead. Now the
certificate can't exist. This is the difference between validating
a property and pinning a file hash.

## Where the proof ends

Here's the ledger for the original goals. The verbs are important.

| Goal | What we can now say |
|---|---|
| A. Defined, safe, terminating | All Clight2 paths return. The strategy cannot diverge and any return has the right status. All reachable Csem arithmetic sites satisfy the restricted policy. Not yet an all-orders proof of source progress or ISO definedness. |
| B. API and effects | Exact results, lengths, offsets, initialized output and frame in the final Clight2 memory. The strategy's returning memory injects into such a memory. We haven't reflected the caller's observations back through that injection. |
| C. Translation | The same recursive transform and error precedence as before, now for Clight computed in Rocq from the typed import. |
| D. Meaning | The agreed stopping point is exact text. Neither this work nor the operation canaries prove production PCRE2 matching semantics. |

We assume the documented encoding and caller obligations, eight-bit
bytes, ASCII syntax constants, the selected unsigned unit types,
32-bit `int` and the selected `size_t`, pointer, alignment and layout
rules. The exporter makes choices about enums and conversions. There
is no international-character decoding. Six layouts aren't six
proofs about all ABIs: no EBCDIC, big-endian or LLP64 claim follows.
The C front end, typedef selection and export remain trusted; so do
the Rocq kernel and the imported assumptions reported by
`Print Assumptions`. No verified compilation or executing binary is
part of the conclusion.

**My choice for the next increment is Clight2 plus source side
conditions, typed effects first, and regions with typed declarations
where the distinction matters.** Keep 1A as an executable way to
understand the conditions. Use 1C when someone can supply a genuinely
expensive witness, not for comparing two bounds. Use 2B when we need
to infer helper preconditions instead of repeatedly expanding callees.
I wouldn't turn the current arithmetic whitelist or scope diagnostic
into a project-wide dialect.

The hardest missing step isn't another classification table. Pick
`pattern[i++]` and relate a concrete reduction to its projected
accesses. Show that the caller's region and loop invariant give each
read a defined value, that the old index selects the same element in
every permitted order, and that no intermediate pointer escapes its
array. Preserve this relation across the suspended call and return.
That would connect the order and object proofs to source progress
instead of merely running them alongside one another. The proved
budget argument would then take care of termination for the selected
strategy; a separate argument would still be needed for **all**
source choices. That is a much more precise target than “prove the
compiler backwards”.
