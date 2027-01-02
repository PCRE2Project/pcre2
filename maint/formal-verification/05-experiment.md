# 5. Designing the experiment

[Contents](README.md) · [Previous: Strategy](04-strategy.md) · [Next: From C to a model](06-import.md)

Imagine that we have proved the most beautiful theorem about a glob
converter. A maintainer changes `+` to `_` in a C character test. Every
proof still passes. What, exactly, have we verified?

That question determined the design of this second set of lessons. We
actually made this change in a disposable copy. Keep a prediction for
[chapter 8](08-results.md).

## How the brief changed

This is a record of the design discussion, not a transcript.

The original ambition was to give PCRE2 a formal grammar and matching
semantics, then prove that the library computes the prescribed results.
The first request was to learn how to get there without assuming Lean,
using pattern conversion as training wheels. Chapters 1-4 separated a
meaning-preservation proof from two small experiments on storage. They
left open whether the program at the bottom of the diagram implemented
the function at the top.

The next request was for **one ordinary C program** written for the
experiment. Keep the real PCRE2 size and character types. No UTF. Cover
32- and 64-bit machines and all three character widths. Explain the
requirements in English beside the code. A maintainer should be able to
change it, update nearby proofs and run a single unattended check. The
proof could concern a manually synchronized parallel program, or the
algorithm could be imported mechanically. Verified compilation and
binary correctness were explicitly out of scope.

Our first plan put WhyML first: practice invariants on a parallel
imperative program, try Frama-C WP on the actual C, compare CBMC, then
attempt an integrated theorem in Isabelle. WhyML and Dafny filled a
similar role. CBMC's [loop contracts](https://diffblue.github.io/cbmc/contracts-loops.html)
go beyond bounded enumeration; the issue was not that it could *only*
unroll loops. Rather, the goal was also to formalize languages and
compose proofs about them. Standalone SMT and Eva remained useful
for more local questions.

Then came the decisive clarification: **all four levels matter**, and
substantial proof-writing work is acceptable if the maintained C remains
the thing being checked. That shifts the tradeoff. A proof may be expensive
to discover but cheap to replay. Having to reconstruct the whole argument
after an innocuous edit would be a much worse outcome. We therefore
selected three interactive theorem provers for the same experiment.

| Goal | Question | A superficially encouraging result that is insufficient |
|---|---|---|
| A. Execution | Is every admitted execution defined and terminating? | If it returns, the answer is right. |
| B. API | Are status, lengths, offsets, writes and frame correct? | The text looks right when the buffer is large. |
| C. Translation | Is the output exactly the specified sequence of units? | Both passes return the same length. |
| D. Meaning | Does that regex accept exactly the intended subjects? | The emitted pattern compiles. |

The final request was to implement and compare all three, using current
upstream releases, not to pick a winner on paper. We chose the same
small source importer for all three. This controls an important variable,
but it also limits the conclusions: we compared **three provers on one
abstraction**, not three mature C verification stacks. The difference
matters especially at A. [Chapter 6](06-import.md) identifies the trusted
translation work and [chapter 8](08-results.md) records incomplete goals.

## Which part of C should we inherit?

We considered opaque object identities plus offsets, or an address-sized
byte store recording which bytes have been initialized. Both are useful.
Neither answers every question about C. If a structure contains two
adjacent arrays, a numerical address inside the structure does not by
itself justify indexing from the first array into the second. Likewise
"the read returns an arbitrary value" is not the same specification as
"the read is forbidden". This [discussion of local variables in the
original AutoCorres](https://github.com/seL4/l4v/issues/955) illustrates
the distinction; it is not a finding about AutoCorres2.

Here are the three routes we weighed for a more complete source proof:

* **Rocq.** Reuse [CompCert's C semantics](https://compcert.org/doc/)
  directly, or use [VST](https://vst.cs.princeton.edu/) to manage heap
  ownership. The compiler need not be run. Ordinary partial correctness
  still needs a termination argument. [CompCert 3.18's configure
  script](https://github.com/AbsInt/CompCert/blob/v3.18/configure)
  accepts Rocq 9.0 through 9.2, not the 9.3.1 used here. We did not
  override the version check in the first experiment. [Chapter 10](10-borrowed.md)
  reports what happened when we did. [Warblre](https://github.com/LindenRegex/Warblre)
  remains an especially relevant precedent on the language side.
* **Lean 4.** We initially underestimated the C ecosystem.
  [ProofCert's guide](https://github.com/facebookresearch/proofcert/blob/554a8664e47b9158d5d90c620e6452575683d1b0/verifier/docs/PROVE_A_FUNCTION.md)
  describes a real bridge to a Lean port of CompCert Csem, but its
  exporter targets Linux x86-64. Its [trusted-base notes](https://github.com/facebookresearch/proofcert/blob/554a8664e47b9158d5d90c620e6452575683d1b0/verifier/docs/toolchain/TRUSTED_BASE.md)
  distinguish safety, partial correctness and **may**-termination. One
  returning execution is not all executions returning. Its pinned Lean
  4.35.0 also differs from the upstream release used here.
* **Isabelle/HOL.** [AutoCorres2](https://www.isa-afp.org/entries/AutoCorres2.html)
  is particularly attractive because it derives correspondence theorems
  as it lifts C operations into simpler mathematical ones. It was our
  initial favourite for a full integration. The AFP distribution host
  was unavailable here; the development sources list additional sessions
  including Simpl and Word_Lib. We used stock HOL for the common trial,
  not an unpinned development AFP. We have **not** established that
  AutoCorres2 can or cannot handle this specimen.

These observations explain a choice, not a universal ranking. A project
that can pin older compatible releases may rationally choose differently.

## A specimen we can finish reading

Read [the complete C file](../../src/pcre2_mini_convert.c). Originally a
standalone experiment, it now builds as an experimental public symbol
in each width, using [the library header](../../src/pcre2.h.in). The earlier sketch
included bracket classes, range diagnostics and possibly allocation.
For the comparative pilot we chose the smaller escape-and-copy operation
and made it into a usable whole converter. Brackets are literal. There
is no allocator, not even a hypothetical infallible one. This removes
an assumption and gives us a genuine caller-buffer problem.

```text
glob ::= empty | ordinary glob | "\" unit glob | "?" glob | "*" glob
ordinary ::= any unit other than 92, 63 or 42
```

`?` consumes one unit other than slash. `*` consumes any number of
non-slashes, including zero. There is no directory globstar. A backslash
quotes exactly one unit. No special dotfile or newline rules. The target
is anchored with `\A` and `\z`, using default non-UTF options and an
explicit subject length. Unlike chapter 1, no `(?s)` is needed: **all**
wildcards are negated classes. No control verbs, no optimization claim.

```text
glob             output
empty            \A\z
a?.              \Aa[^/]\.\z
*.c              \A[^/]*\.c\z
\*               \A\*\z
[a]              \A\[a\]\z
```

Latin-1 gives the 8-bit codes their numerical meaning. The 16- and
32-bit interfaces carry UCS-2 and UCS-4 units without decoding. There
is no test of scalar validity: the algorithm treats **every** value of
the unsigned type as a unit. The syntax constants require an
ASCII-compatible execution character set. Embedded zero is data, not
a sentinel. Neither the code nor the theorem asserts that arbitrarily
large results can be compiled within PCRE2's pattern or resource limits.

```c
int pcre2_mini_convert(PCRE2_SPTR pattern, PCRE2_SIZE length,
                       PCRE2_UCHAR *buffer, PCRE2_SIZE capacity,
                       PCRE2_SIZE *result_length, PCRE2_SIZE *error_offset);
```

Take `*.c`. The output has 2 + 5 + 2 + 1 + 2 = 12 units. A query
returns 12. A capacity of 12 returns `PCRE2_MINI_SHORT`, length 12 and offset
3, without changing any destination cell. Capacity 13 succeeds. Now
try a lone final backslash with capacity zero: the sizing pass catches
`PCRE2_MINI_ESCAPE` before capacity is considered. This differs intentionally
from the library converter's interface. In particular the two output
cells have distinct jobs.

**Exercise.** Why does the sizing pass use
`PCRE2_SIZE_MAX / sizeof(PCRE2_UCHAR) - 1` rather than `SIZE_MAX - 1`?

**Answer.** A length counts units, but the largest representable array
size counts bytes. For 32-bit `size_t` and four-byte units, at most
1,073,741,823 whole units fit that arithmetic bound. One is reserved
for zero. This is a necessary bound, not a promise that such an object
can actually be allocated.
