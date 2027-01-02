# Learning formal verification with PCRE2

These chapters record experiments in chronological order. For the current
source allowlist, C11 policy, replay commands and remaining gaps see
[the living verification guide](../Verification.md).

What should `a?.` match? Try `ab.`, `a/.`, `abx` and `ab.` followed
by a newline. With `/` as the path separator, only the first should
match. Now try `a`, a newline and a dot. That should match too.

This is a good first specification. It distinguishes a wildcard from a
literal dot, a path separator from a newline, and **end of subject** from
**just before a final newline**. But it is still only five examples. How
could we say what happens on *every* subject? And how would we know that
the code in this repository really does it?

These are worked lessons for maintainers, not a claim that PCRE2 is
verified. They follow [pcre2_convert.c](../../src/pcre2_convert.c) at
`bef2466` and the [conversion manual](../../doc/pcre2convert.adoc).
The public function is `pcre2_pattern_convert()`. It returns **pattern
text**, not a compiled pattern or a match.

1. [From examples to a contract](01-contract.md). Call the library, then
   decide exactly what a correct result would be, including on failure.
2. [Proving a translation](02-translation.md). Give a small glob language
   two independent meanings and connect them by induction in Rocq (Coq).
3. [From lists to C memory](03-memory.md). Derive a loop invariant, check
   it with Z3, and run Frama-C Eva on a function taken from this checkout.
4. [Choosing a verification strategy](04-strategy.md). Compare tools,
   design a source-level proof, and work back from the much harder
   theorem about matching.
5. [Designing the experiment](05-experiment.md). Follow the discussion
   that led to four proof goals, one new C specimen and three contenders.
6. [From C to a checkable model](06-import.md). Run the experiment,
   inspect the generated files, and identify what has to be trusted.
7. [One proof, three ways](07-proofs.md). Work through the grammar,
   two passes, output storage and meaning in Rocq, Lean and Isabelle.
8. [Results and maintenance](08-results.md). Compare actual costs,
   a wrong change, a harmless refactoring and the remaining gaps.
9. [Importing operations, not spellings](09-operations.md). Keep the
   converter fixed, change the front end and run four new experiments.
10. [Borrowing C semantics](10-borrowed.md). Interpret C in CompCert and
    ProofCert and prove a branch of the imported Clight function.
11. [A portable C machine](11-portable.md). Build two small interpreters
    with opaque pointers and prove two paths through the generated code.
12. [What changed our minds?](12-comparison.md). Compare the evidence,
    deliberately break the program and choose the next theorem.
13. [From one call to every call](13-total.md). Specify error precedence,
    prove both loops and connect the two passes on the portable machines.
14. [What counts as execution?](14-execution.md). Follow the same contract
    into CompCert and ProofCert, and distinguish a run from all runs.
15. [Where does C enter Rocq?](15-compcert.md). Follow `pattern[i++]`
    through three trees, locate the choices made by each library, and
    prove one statement of the actual export yourself.
16. [Rebuilding Clight inside Rocq](16-pipeline.md). Run the two passes,
    prove the same guard three ways, and follow a library call through
    the compiler's forward simulations.
17. [What if nobody uses the answer?](17-arithmetic.md). Compare checked
    execution, side conditions and validated arithmetic certificates.
18. [Does it matter which operand goes first?](18-order.md). Try two
    interprocedural analyses without outlawing calls in expressions.
19. [Which array does the pointer belong to?](19-objects.md). Distinguish
    bounds, permission, initialization, lifetime and declared type.
20. [What would we trust?](20-portability.md). Break the converter,
    find two different C functions with identical exports, and compare
    the results and remaining proof obligations.

Read in order on a first visit. Chapters 1-4 are the original inline
lessons; use a temporary directory for their examples. Chapters 5-8 are
a separate, runnable study of [the mini converter](mini/), not a rewrite
of the library. For the short route, start with [replay](06-import.md)
and [what passed](08-results.md). Chapters 9-12 revisit the same C with
[a new checker](mini/semantics/check.py) in Rocq and Lean. For the
universal proofs, start with [the replay instructions](13-total.md#replay).
For the current Rocq source experiments, use [chapter 16](16-pipeline.md#replay).
No proof tools are needed to build PCRE2.

## The map for chapters 1-4

```text
                  translate and print
  glob syntax --------------------------> regex text
      |                                        |
      | glob rules                             | interpret regex
      v                                        v
  accepts subject?  <----- same answer? ----> accepts subject?

  C input objects ---- pcre2_pattern_convert ----> C result objects
        |                                                |
        +-- represent the glob?     represent the text? --+
```

The top square asks whether a translation preserves **meaning**. The
bottom line asks whether a particular program **implements** the
translation. Neither implies the other. A perfect printer can be given
the wrong translation. A correct translation on paper can be printed
into a buffer one unit too short.

Here is the evidence we will obtain. Notice that the columns do not form a
single scale from weak to strong.

| Experiment | What varies? | What is actually checked? |
|---|---|---|
| Native C | Three output modes, a short buffer and five subjects for one glob | Public API in one build |
| Rocq | All finite globs in our fragment and all finite subjects | Meaning of emitted text under a small interpreter |
| Z3 | Arbitrary nonnegative counts and capacities | Preservation of a mathematical cursor invariant |
| Eva | A fixed last store, then every possible byte when full | Stores and counter updates in the extracted C helper |

For instance, the Rocq proof covers arbitrarily long inputs, including
ones no machine here could store. The C experiment knows that a pointer
has to point into an object. Both are useful precisely because they
leave **different** things out.
