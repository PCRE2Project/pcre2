# 8. Results and maintenance

[Contents](README.md) · [Previous: Three proofs](07-proofs.md) · [Replay](06-import.md)

**All three provers checked the common model. None established full
ISO C correctness.** The most revealing difference appeared when two
literal tests in the C code exchanged places. That changed nothing
about the converter's behavior, but broke two of our first proofs.

## The scorecard

The proof files are [Rocq](mini/Mini.v), [Lean](mini/Mini.lean) and
[Isabelle](mini/Mini.thy). Each has the same eleven named lemmas and
theorems. Here is the common coverage; the entries are the same for
all three, not a union of different results.

| Goal | Machine-checked result | Not established |
|---|---|---|
| A. Defined execution and termination | Total recursive models; `store_safe` bounds the cursor and each copy index; `copy_ok` rules out exhausting modeled cells under its premise. | A simulation of all C operations, actual pointer validity, initialization of every C read, preservation of values through every promotion, or termination in an independent C semantics. |
| B. API | `end_to_end` covers sizing, short output and success for well-formed, representable input. `buffer_correct` proves termination by zero and untouched tail or unchanged short buffer. `trailing` and `overflow` cover rejection in the model. | Exact syntax/overflow error distinction, precedence, offsets, and the C frame on all errors. |
| C. Exact translation | `scan_ok`, `fragment_ok`, `pass_ok` and `conversion` relate raw grammatical input, C-derived spellings, the capacity test and the independent serializer. | Correctness of the restricted importer and of the manual lifting of the fixed C control flow. |
| D. Meaning | `meaning` proves both directions of whole-subject acceptance for every token list and subject in the mathematical language. | A verified decoder of emitted PCRE2 text, compilation, actual engine behavior or resource bounds. |

For example, a sizing limit of 10,000 and a capacity of zero are quite
different parameters in the theorem. Neither is fixed to a small test
bound. But an arbitrary natural-number limit does not by itself give a
theorem about an implementation of `size_t`.

| `size_t` / pointer bits | 8-bit units | 16-bit units | 32-bit units |
|---|---|---|---|
| 32 | GCC, QEMU, imported | GCC, QEMU, imported | GCC, QEMU, imported |
| 64 | GCC, native, imported, matcher | GCC, native, imported, matcher | GCC, native, imported, matcher |

The preprocessed helpers agreed across all six. Every row is **tested**
and shares the model proofs, not a separate proof for a machine ABI.
Neither a big-endian C execution nor Windows LLP64 was tested.

## Cost of replay

One run on a shared Linux x86-64 host, with two reported processors and
about 7.5 GiB RAM. These figures are observations, not a benchmark of
the underlying logics. Count physical lines, including comments and
blank lines, in the checked-in templates. They include **both**
specification and lifted program as well as the proof; tactics alone
are not the maintenance cost.

| System | Template lines | First check | Immediate repeat | First peak RSS |
|---|---:|---:|---:|---:|
| Rocq 9.3.1 | 256 | 0.90 s | 0.83 s | 422,952 KiB |
| Lean 4.37.1 | 210 | 0.72 s | 0.72 s | 517,976 KiB |
| Isabelle2026 | 196 | 9.43 s | 5.15 s | 1,488,776 KiB |

Shared costs at the time: 170 lines of [C](../../src/pcre2_mini_convert.c),
12 of standalone header (since replaced by [pcre2.h](../../src/pcre2.h.in)),
86 of [examples](mini/test_mini_convert.c)
and 197 of [driver and importer](mini/check.py). We did not time
individual authors' thinking or estimate person-months from line counts.

For reproduction use the exported directory from chapter 6. Run the
three checker commands there separately under `/usr/bin/time -f '%e %M'`.
Use `-c` on the first Isabelle build only. We excluded installation,
native runs and Python generation. The first check had no project
artifacts to reuse; upstream libraries and the HOL heap were already
built and the OS file cache was **not** flushed. The second invokes
the same commands without editing. Rocq and Lean recheck the file;
Isabelle can reuse its session. This measures unchanged replay, not
editor latency. RSS is the tool's reported maximum, not the sum over
simultaneous processes. Java startup and session management are very
visible on an example this small.

## Two controlled changes

Make these edits only in a disposable checkout. Each time run
`python3 maint/formal-verification/mini/check.py` followed by **one** of
`rocq`, `lean`, `isabelle`. `all` stops on the first failure.

### Change 1: break something the examples miss

In `fragment` change `c == '+'` to `c == '_'`. Do not touch the
specification. Now `a+` would print `\Aa+\z` rather than `\Aa\+\z`.
For example the subject `aa` distinguishes the meanings. The six
ordinary C example runs still passed. The importer accepted the program:
this is a supported predicate, not an unfamiliar C construct.

All three rejected `fragment_ok`. The first Rocq proof reported that
it could not unify the two literal spellings. Lean displayed the
remaining equality for `Token.lit`. Isabelle simplified the goal down
to conditions involving **95 and 43**, the codes of `_` and `+`. Those
numbers are quite a useful hint. No tool independently diagnosed
the intended glob semantics from the C source. The independent
serialization specification is what gave them something to disagree with.

### Change 2: change nothing observable

Restore `+`, then swap the order of the tests for `+` and `|`. Both are
pure comparisons. The C meaning has not changed. The generated membership
list, however, now contains `124,43` instead of `43,124`.

Initially our Lean proof said `cases t <;> rfl`. Rocq used
`destruct t; reflexivity`. Both asked the kernel to identify expressions
by computation alone. Both failed. An unknown `c` is not a concrete
number on which we can simply run the two membership tests. Isabelle's
`by (cases t) simp_all` succeeded unchanged.

This was an opportunity to improve the proof rather than constrain
the C programmer. The committed Lean lemma now normalizes disjunctions:

```lean
cases t <;> simp [fragment, spell, compileToken, or_left_comm, or_comm, or_assoc]
```

In Rocq we split on the membership decisions, expand `In` and discharge
the contradictory cases by propositional reasoning (`tauto`). We
replayed the reordered case successfully and repeated the incorrect
mutation to make sure both revised proofs still rejected it. No change
was required to the grammar, buffer proofs or meaning theorem. This is
the kind of maintenance locality we wanted.

It is a modest test. Adding a second separator or classes would be a
larger experiment. Even renaming the C counter currently requires an
importer edit. We did **not** demonstrate cheap arbitrary C refactoring.

## What differed in practice?

**Rocq.** The distinction between boolean arithmetic tests and logical
inequalities was particularly visible. We used `Nat.leb_le` and
`Nat.leb_gt` to expose facts to `lia`. This makes the argument explicit
but costs some lines. `Print Assumptions` reported `Closed under the
global context` for the two final theorems. This is about logical
dependencies, not validation of the importer. The source build through
opam was the most involved compilation step.

**Lean.** Core Lean was enough. `omega` made cursor arithmetic concise.
One failed arithmetic goal treated two differently simplified forms
of the output length as independent quantities. Rewriting just the
length of append instead of simplifying everything solved it. The
lesson was to control the normal form, not to add a stronger arithmetic
assumption. `#print axioms` reported `propext`, `Classical.choice` and
`Quot.sound` for both final theorems. No additional project axiom was
needed. The release binary was convenient, though large.

**Isabelle.** The declarative proof of `pass_ok` most closely resembles
the pencil-and-paper version. The simplifier handled the reordered
predicate without help. It also eagerly unfolded the first anchor
when we wanted to reason abstractly about the whole pass. Excluding
`pass.simps` at that step let the general theorem do the work. We built
the session with `quick_and_dirty=false`. This trial used Isabelle's
ordinary HOL foundations, not a separate axiom audit. The distribution
and session startup cost more than the tiny proof suggests.

## What would I choose now?

For learning from this specimen I would start with Lean or Rocq: the
short replay loop makes editing a failed proof inexpensive. For a
reader who wants a structured mathematical argument, start with the
Isabelle `pass_ok` proof. The observed differences in proof length and
time are not a sound basis for selecting a C verification stack.

The decisive remaining experiment is a **source-level refinement
theorem**. Take `append`, give it an actual live array, permissions,
an initialized scratch prefix, a size cell and a machine limit. Derive
its state transition from an established C semantics. Prove that all
executions terminate, no store is attempted outside the writable
region, and the resulting prefix is the one used by `pass_ok`. Repeat
on two pointer widths. This is where I would try AutoCorres2 first,
with Rocq and a compatible Clight front end as the other candidate.
The preference is still a hypothesis about those tools, not a result
of the HOL comparison.

Only after closing that gap would I grow the grammar. A larger grammar
would give us more impressive theorems about lists, but it would not
make the connection to the maintained C one bit stronger.

[Next: Importing operations, not spellings](09-operations.md). The next
request narrowed the field to Rocq and Lean. We kept the grammar and C
fixed and tried two different ways of giving that C a meaning in each.
