# 4. Choosing a verification strategy

[Contents](README.md) · [Previous: Memory](03-memory.md) · [Next: The experiment](05-experiment.md)

If we had the time to prove just one more thing, what should it be?
We know that a mathematical printer produces meaningful text and that a
particular C writer behaves well in two states. **Nothing yet connects
the printer to the sequence of calls the C converter makes.** That
connection, rather than a larger grammar, is the most useful next lesson.

## A first refinement proof, on paper

A *refinement* replaces an abstract operation by more concrete steps
while preserving its specified observations. For the fragment, imagine
a machine with an unread input list and a logical output list. Write
`(g, E)` for its state, after the header. It has just two rules:

```text
(a :: rest, E)  -->  (rest, E ++ emit(a))
([], E)         -->  Done(E ++ back ++ [0])
```

This is an **abstract converter**, not yet an abstract machine for C.
A C machine needs at least control (which statement comes next),
local values, a memory of live objects and their contents, and rules
for expressions, calls, returns and external effects. Think of a pointer
as an object identity and offset, not merely a large integer. A one-past
pointer can exist without designating a readable element.

Here is a small simulation. At the head of the C `while` loop, split
the original glob as `u ++ v`, consumed and unread. Relate the machines
by requiring:

```text
abstract input       = v
pattern              = pattern_start + |u|
pattern_end          = pattern_start + |u| + |v|
E                    = front ++ concatenate(map emit u)
concrete output      satisfies I(E, k, p, B) from chapter 3
in_atomic = after_starstar = no_slash_z = false; result = 0
```

Here input atoms each occupy one byte. Require the object and arithmetic
assumptions of chapters 1 and 3 throughout. At initialization `u` is
empty. The header establishes `I` by two string writes. For the `?`
iteration of `a?.` we get:

```text
abstract    (?. , "(?s)\Aa") ------------------> (. , "(?s)\Aa[^/]")
                    |                                      |
C           load '?' and advance                            |
            write_str("[^", 2)  -> write('/') -> write(']') -> continue
```

There is no requirement for the states to correspond halfway through
the wildcard. The relation holds again at the loop head. The `a` case
uses one single write; the dot case uses two, first backslash, then dot.
No other dispatch branch is reachable under this grammar. Each step
decreases `|v|` by one, and the inner string writer terminates by its
own variant. With `v` empty the epilogue issues the suffix and zero.
The size test then gives the caller-buffer contract. This is why it
was worth proving the writer lemma for **any** stream, not just a
particular character class.

### Why two passes agree

Run the simulation twice with different arrays and capacities. The
invariants have the **same** `u`, `v`, `E` and `k` but possibly different
`p` and `B`. No branch choosing the next fragment inspects the stored
prefix. The dummy flag changes the final capacity check, not the stream.
Thus a successful sizing pass and an unchanged input determine exactly
the requests of the real pass. This is a *relational* property of two
executions. Equality of lengths alone would allow the second pass to
print 15 incorrect bytes.

There is one more boundary in allocation mode. Let `H` be
`sizeof(pcre2_memctl)`, `w` the bytes per code unit, `M` the maximum
`size_t` and `L` the returned length. We need:

```text
H + w (L + 1) ≤ M
       L + 1  ≤ floor((M - H) / w)
       L      ≤ floor((M - H) / w) - 1
```

The last form explains the guard in `pcre2_pattern_convert`. Establish
`w > 0` and that the quotient is at least one before treating that last
subtraction as unsigned C. The guard protects this allocation expression;
it cannot retroactively prove that the earlier count was exact.

```text
allocator result                               allocation end
      |                                               |
      v                                               v
      +------------------+----------------------+-----+
      | pcre2_memctl     | L code units         |  0  |
      +------------------+----------------------+-----+
                         ^
                         returned pointer
```

[`PRIV(memctl_malloc)`](../../src/pcre2_context.c) copies the allocator
information into the prefix when passed the context's memory control
block. `pcre2_converted_pattern_free` steps back in **bytes** and invokes
the saved callback with the original base and memory data. A proof
needs alignment, layout, ownership of the whole live block, a lifetime
for the callback's data, and a contract for that callback. A useful
postcondition gives the caller a single right to dispose of the block.
It is consumed by freeing. This is the kind of bookkeeping that
**separation logic** makes explicit: `P * Q` means that disjoint parts
of memory satisfy `P` and `Q`. The star here has nothing to do with
repetition.

## What would a machine proof about C say?

A Hoare triple `{P} program {Q}` commonly means *partial correctness*:
if started in `P` and it returns, the result satisfies `Q`. Check the
logic's definition: some triples also guarantee safety, but do not
exclude divergence. A program that loops forever must not count as a
correct converter. For **total correctness** ask for all of:

```text
For each initial state representing a permitted call,
and each permitted behavior of the environment:
  every reachable operation is defined in the chosen C semantics;
  every maximal execution terminates normally;
  its return code, memory, ownership and effects satisfy the contract.
```

In a small-step model, an execution is a sequence of machine transitions.
Safety rules out a non-final state with no legal next step (or an
explicit error transition, depending on the semantics). Termination
rules out an infinite sequence. A simulation allowing arbitrarily many
C steps per abstract step must also rule out spinning forever *between*
two corresponding states. The inner variants above do real work.
An allocator allowed to run forever defeats the theorem regardless of
the loop proof.

There is no single unqualified "C VM" that covers all builds. Choose
a C dialect, target data layout, preprocessor definitions, headers
and model of the standard library. Keep the preprocessed translation
unit and the correspondence to its source revision reproducible.
Check diagnostics and supported constructs first. For example:

| C expression or operation | Proof obligation beyond the list model |
|---|---|
| `pattern + plength` | A suitable live array exists; forming the pointer is permitted even before any dereference. |
| `*pattern++` | The old pointer designates an initialized readable unit; the successor is still in bounds or one past. |
| `out.output - use_buffer` | Same array and representable difference; a cast afterwards does not justify the subtraction. |
| `memcpy` in the POSIX path | Correct byte count, valid regions and no overlap. |
| Calling through `memctl->free` | Compatible function type, valid arguments and the allocator's ownership protocol. |

Proving something of a hand-transcribed function still leaves a
transcription obligation. Proving it of a parsed C syntax tree leaves
the parser, preprocessing and model assumptions to account for.
Proving it of C is not automatically proving it of a particular binary.
A verified compiler can bridge part of that gap for supported programs
and targets. Linking, assembly, runtime services and foreign callbacks
still need an argument. In particular, compiling the **JIT generator**
correctly is not a proof about the machine code it generates.

## Which tools would I try?

There are two largely independent choices: the language in which to
describe matches, and the route from existing C to a proof obligation.
A beautiful definition in one system can become a liability if it must
be re-created, without a correspondence proof, in another.

| Route | First PCRE2 experiment | What you gain, and what you still owe |
|---|---|---|
| [Rocq](https://rocq-prover.org/) with [VST](https://vst.cs.princeton.edu/) and [CompCert](https://compcert.org/) | Reuse `emit` and prove a separation-logic specification of the writer over CompCert Clight. | One logic for inductive semantics and C heap proofs; a route towards verified compilation. Budget for representation predicates, front-end restrictions and a **separate termination argument** for ordinary partial-correctness proofs. |
| [Isabelle/HOL and AutoCorres2](https://www.isa-afp.org/entries/AutoCorres2.html) | Import the helper, inspect the lifted state transformer and prove a correspondence to `take`. | The tool produces abstraction theorems rather than requiring a hand rewrite. Check generated guards, termination conditions, supported C and what heap or word abstractions actually permit. A good alternative if lifting existing C is the priority. |
| [Lean](https://lean-lang.org/) | Define the grammar and an executable ordered matcher; prove the suffix lemma. | Good fit for inductive data and executable definitions. [ProofCert](https://github.com/facebookresearch/proofcert) offers a C bridge, subject to [target and termination qualifications](05-experiment.md). |
| [Frama-C](https://www.frama-c.com/) Eva and WP | Run the chapter 3 harness, then annotate both writers in ACSL and give the string loop a variant. | Close to the maintained C, with automated arithmetic and frame checks. Eva approximates reachable states; WP generates logical goals. Review the chosen memory model, proof obligations, unresolved goals, termination and external contracts. |
| [CBMC](https://www.cprover.org/cbmc/) | Give a harness nondeterministic atoms and capacities up to fixed limits and compare the returned stream with a reference. | Checks many concrete C paths symbolically. Enable the intended runtime checks and unwinding assertions; prove the chosen bounds cover all loops **in that harness**. No induction to arbitrary input lengths follows. |
| [Why3](https://www.why3.org/) or [Dafny](https://dafny.org/) | Write the cursor algorithm with sequences, invariants and a decreasing measure. | An approachable way to learn deductive verification with automated provers. A verified WhyML or Dafny implementation is not the existing C function. |
| [SMT-LIB](https://smt-lib.org/) with [Z3](https://microsoft.github.io/z3guide/) | Isolate a guard, bit mask or size inequality. | Quick countermodels and small proofs of implications. You own the encoding; standalone `unsat` is a solver result, not a kernel-checked source theorem. |

The **trusted base** is what must work correctly for a claim to hold.
In chapter 2 tactics can be complicated because their proof terms are
checked by a kernel. For the standalone SMT and Eva runs we rely on
the tools' analyses directly. All routes rely on humans to choose the
right statement. A precondition that silently rules out empty globs
can make every proof easier while answering the wrong question.

For a local safety project I would try **Frama-C on the two writers**, in parallel
with a small pure specification like chapter 2. For an eventual single
machine-checked theorem, I would then try **one** of VST or AutoCorres2
on the same two functions before expanding the grammar. Compare whether
the actual configured source imports, whether the proof covers the
one-past case and termination, and how much proof changes when a
single write is replaced by a two-unit string write. Those are more
informative selection criteria than the length of the first demo.

The subsequent discussion changed the priority: a single argument
connecting C to matching semantics matters more than the quickest local
check. [Chapter 5](05-experiment.md) records that decision. We stop at C
source; the compiler and binary discussion above describes the boundary,
not additional work required by the experiment.

## Grow the language one difficulty at a time

1. **Escaping and errors.** Replace the list of atoms with a parser of
   code units returning `Ok atoms` or `Error(code, offset)`. A quoted
   question mark consumes two input units and produces one literal
   atom. Change the simulation's input index from atom count to consumed
   code units. Include the trailing-escape error from chapter 1.
2. **One terminal star.** With no other stars, specify `g*` by splitting
   the subject into a prefix accepted by `g` and a suffix with no `/`.
   For `a*` the converter prints `(?s)\Aa(*COMMIT)[^/]*+\z`. The
   possessive repetition can consume the maximal non-separator suffix:
   giving any of it back cannot help `\z`. The literal prefix is fixed
   and anchored, so there is no earlier choice to recover. Do not
   reuse that argument for a star followed by another atom.
3. **Interior stars and `**`.** `a*b` needs to leave a `b` for the
   suffix. `**/b` can start with `(?:\A|/)` after `(?s)` instead of a
   fixed start anchor. Model search positions, atomic groups and
   commitment, not just concatenation. Prove each optimization under
   its actual side conditions.
4. **Classes, encodings and options.** Separate decoded characters from
   indices into the original code units. State which character tables
   are used at conversion and at match time. `convert_glob_char_in_class`
   explicitly uses defaults; do not assume a future caller's tables agree.
   Treat widths, UTF validation, EBCDIC and context settings as named
   parameters or separate theorems.
5. **POSIX conversion.** Reuse the external contract shape, not the
   glob loop invariant. `convert_posix` starts with `(*NUL)`, tracks
   bracket and escape state, reserves a terminator slot and can return
   immediately on a short buffer. On a dummy pass it reuses storage
   between items. At the accounting point the logical total is
   `convlength + (p - pp)`, not the distance from the buffer base.
   Prove a bound on each temporary segment before claiming sizing works.

## From conversion to matching

Grammar tells us how to read a pattern, not which match to return.
For `a|aa` on `aa`, both alternatives match at zero. The ordinary
backtracking matcher chooses `[0,1)`; POSIX leftmost-longest calls for
`[0,2)`. The [DFA interface](../../doc/pcre2matching.adoc) can return
multiple ends, longest first with default options and enough space.
Even two matches with the same span may differ: `(a)|(a)` sets the
first capture, not the second, in an ordinary successful search on `a`.
A set of accepted strings forgets all of this information.

As a next model, let a matcher return an **ordered sequence of possible
states**. A state contains the current offset and capture environment.
For a finite fragment without control verbs or repetition:

```text
results(Literal c, s, i, env) =
    [(i+1, env)] if i < |s| and s[i] = c, otherwise []
results(Alt p q, s, i, env) =
    results(p,s,i,env) ++ results(q,s,i,env)
results(Seq p q, s, i, env) =
    concatenate [results(q,s,j,e) for (j,e) in results(p,s,i,env)]
```

Take the first success **after** evaluating the continuation. For
`(a|aa)b` on `aab`, the first branch leaves `ab` and the following `b`
fails. The second leaves `b` and succeeds. Taking just the first result
inside `Alt` would lose the match. A capture node must record the span
of each successful branch in that branch's environment. Add repetition
only after specifying empty iterations; a recursive call on exactly the
same subject suffix is not a termination proof. Backreferences need
access to captured text. Control verbs may remove choices, not merely
add or reorder them.

An instructive precedent is [Warblre](https://github.com/LindenRegex/Warblre),
a mechanization of ECMAScript regex semantics. Study how an executable
specification is related to prose. It is neither PCRE2's dialect nor a
proof of a C implementation.

```text
pattern units --parse--> syntax --semantics--> ordered outcomes
     |                                               ^
     | pcre2_compile                                 | observation relation
     v                                               |
  bytecode ---- interpreter / DFA / JIT ------> API observations
```

Eventually the upper path needs syntax errors and offsets, scoped
options and a precise account of search and captures. The lower path
needs a representation theorem for bytecode, preservation proofs for
optimizations, and **different** observation relations for different
APIs. Start with one width, interpreter only, no callouts, and a stated
resource policy. Then distinguish `NoMatch`, `Match(spans)`, partial
results and errors. A limit error is not evidence of non-membership.
Nor should the specification permit arbitrary errors on every input:
give a separate progress or sufficient-resources theorem. If callbacks
are admitted, specify their effects and termination too.

The best first milestone is a sentence small enough to review:
*For every permitted caller buffer and every glob in chapter 1, the
configured C converter terminates without undefined operations and
returns exactly the specified text and length or the specified short
buffer error.* The lessons supply pieces of that proof, not the theorem
itself. Once it exists, changing one assumption at a time will show
exactly which parts of the argument a new feature invalidates.
