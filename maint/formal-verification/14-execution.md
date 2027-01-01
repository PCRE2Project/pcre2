# 14. What counts as execution?

[Contents](README.md) · [Previous: From one call to every call](13-total.md) · [Next: Where does C enter Rocq?](15-compcert.md) · [Replay](13-total.md#replay)

This chapter records the comparison at `967cfe3`. [Chapter 16](16-pipeline.md)
replays the same Clight contract **without** the optional normalization
pass. The measurements and printed trees here describe the earlier run.

Give the converter one question mark and a buffer of nine units. Here
is what the caller should see:

```text
index          0   1   2   3   4   5   6   7   8
destination    \   A   [   ^   /   ]   \   z   0
return = 0           result_length = 8           error_offset = 1
```

The last cell contains the number zero, not the digit `0`. Imagine
proving that the program **can** produce this answer. Now imagine a
second permitted execution that gets stuck trying to read `text[4]`
when only four scratch cells have been initialized. Would our proof
rule it out?

It depends on what we mean by *execution*. The machines in chapter 13
are functions. At any point they either fail or give a unique next
answer. The two systems we borrow in this chapter describe execution
by **relations**. A relation need not give an answer, and it may give
more than one. We will first construct an execution and then see what
we can prove about the alternatives.

## First, can anybody call our function?

A theorem of the form `legal call -> correct result` is true if nobody
can meet `legal`. This is a particularly easy mistake to make when
stating aliasing rules. Suppose we required every pair of accesses to
use different blocks, including two reads of the same input. How would
we ever run the second pass?

There is a small exercise at the end of each concrete proof. Construct
a memory for the call above, **without** initializing the output or
either counter. Here is the statement in
[Rocq](mini/semantics/clight/S9Result.v):

```coq
Example packed_caller (initial_memory : mem) :
  exists m b, legal m (Some (Loc b 0)) [63] (Some (Loc b 8)) 9 (Loc b 48) (Loc b 56).
```

`63` is the input unit `?`. We allocate a single fresh block of 64
bytes, store the question mark, and prove the permission, alignment,
non-overlap and value conditions. For the widest configuration the
layout is:

```text
byte       0    4    8                              44   48      56      64
           | ?  |    | 9 destination units of 4 bytes |    | length | offset |
```

The start addresses stay fixed in the narrower layouts. More space
goes unused. Eight is a **byte offset** and nine is a **unit count**.
Notice that requiring distinct *blocks* would have ruled this caller
out, even though none of the four *regions* overlap.

The [Lean witness](mini/semantics/proofcert/Public.lean) instead proves

```lean
example : ∃ m, Pre ⟨some 1,[63],some 2,9,3,4⟩ m := by
```

Here 1, 2, 3 and 4 are separate block identities; each object starts
at offset zero. We allocate the four blocks in order, establish their
access rights, then initialize only the source. The ProofCert **model**
supports interior pointers. Our **contract** is more restrictive: it
uses dedicated objects to simplify the frame proof. This is a real
difference between the two results, not a difference in what Lean and
Rocq can express.

These witnesses test the premises, not the algorithm. They establish
that the writing case is inhabited. They do not establish that every
reasonable C caller satisfies our formal preconditions. The main
theorems take arbitrary memories and inputs, not just these witnesses.

## What does one store cost?

Return to the copy loop:

```c
buffer[*used + i] = text[i];
```

When we copy the `^` above, `*used` is 2 and `i` is 1. The portable
machine writes cell 3. In the packed 32-bit-unit example the store
starts at byte `8 + 4 * 3 = 20`, covers bytes 20 through 23 and must
leave the `[` at bytes 16 through 19 alone.

The [Clight memory definitions](mini/semantics/clight/Memory.v) make
the different obligations visible:

```coq
Definition at_unit p i := Loc (blk p) (off p + stride*i).
Definition writable ch m p :=
  0 <= off p /\ off p + size_chunk ch <= Ptrofs.modulus /\
  Mem.valid_access m ch (blk p) (off p) Writable.
```

`at_unit` computes with mathematical integers. In contrast, the
program evaluates its addition and pointer arithmetic with finite
words. We must show that the two calculations agree. A correctly
bounded *index* alone would not prove that multiplying by four and
adding a base offset fits. And an address that fits in a word need
not refer to any allocated memory. `valid_access` requires alignment
and the right permission across the whole chunk.

Here is the corresponding [ProofCert lemma](mini/semantics/proofcert/Copy.lean)
for a base offset of zero:

```lean
abbrev byteAt (i : Nat) : Int := ↑i * unitChunk.size
abbrev addr (i : I64) :=
  Ptrofs.add 0 (Ptrofs.mul (Ptrofs.repr unitChunk.size) (Ptrofs.ofInt64 i))

theorem addr_exact (i : I64) (h : byteAt i.toNat < 2^64) :
    Ptrofs.unsigned (addr i) = byteAt i.toNat := by
```

`Ptrofs.mul` multiplies modulo the word size. The proof reduces that
modular product to the ordinary product using `h`. The caller supplies
the bound on the array extent; the loop gives the strict inequality
for this particular index. The [copy proof](mini/semantics/clight/Push.v)
in Rocq also has to keep `*used` readable **with its old value** after
each store. Otherwise the next iteration might copy to the wrong place.

There are two useful conclusions about a successful store:

1. **Read here:** a load from the written location returns the promised
   value. For a narrow store this needs proof that the value survives
   truncation and reloading. `UnitValue` in Lean says just that.
2. **Read elsewhere:** a disjoint load that worked before still returns
   the same value. Apply this repeatedly to prove that writing `^`, `/`,
   `]`, the footer and finally zero never destroys the earlier `[`.

The second fact grows into a **frame**: a description of everything the
caller can rely on outside the result. For Clight,
[`Mem.unchanged_on`](mini/semantics/clight/S9Frame.v) protects permissions
on old blocks and the contents of readable bytes outside the two size
cells and the written prefix, including the zero in that prefix. For
a short buffer the prefix is empty. For ProofCert,
[`External`](mini/semantics/proofcert/Invariant.lean) preserves access
rights and previously successful loads in other old blocks and from
the end of the written prefix onwards in the destination. It excludes
the entire counter blocks; we prove the two values at offset zero
separately. This is not an equality of raw byte maps.

## From a loop body to a call

In normalized Clight, scalar temporaries live in an environment. The
scratch array still needs an address. [The scan theorem](mini/semantics/clight/S7Call.v)
records the life of that object:

```coq
Definition pass_effect m pat xs d lim u o r m' :=
  exists mm t mt, Mem.alloc m 0 (5*stride) = (mm,t) /\
    effect (Cfg pat (len xs) d lim u o t) mm 0 (output r) mt /\
    Mem.free mt t 0 (5*stride) = Some m'.
```

This is the model of an automatic C array, not a call to `malloc`.
Freshness gives separation from the caller. We preserve permission to
free the block even as `fragment` changes its contents. Freeing it
leaves the caller's results readable. The model can always supply a
fresh block; there is no theorem here about exhausting a physical stack.

ProofCert keeps the Csyntax expression `pattern[i++]`. To understand
why this matters, take a glob ending in a lone backslash at index 6.
The scanner stores **6** in the caller's offset, uses **6** to address
the input, and leaves **7** in the local `i`. It must now return 1
without reading index 7. [Cursor.read](mini/semantics/proofcert/Decode.lean)
relates those two indices, the stored unit and the old output prefix.
Its conclusion includes `Got a m₀ mf w (i+1) o x`: `i` advances, `o`
does not. On a quoted pair we use it again with a new bound but the
same saved `o`.

There is quite a bit of work behind that short description. In this
semantics even the six parameters of `scan` have memory blocks.
[Link.lean](mini/semantics/proofcert/Link.lean) identifies the generated
functions and their symbols. [Stack.lean](mini/semantics/proofcert/Stack.lean)
allocates and binds the parameters and locals. The loop must retain
ownership of those blocks and the values of the parameters across
calls to `fragment` and `append`. On return we have to release the
blocks in the order specified by the environment.

The important connection to [chapter 13](13-total.md) is visible in
the writing branch of [Public.lean](mini/semantics/proofcert/Public.lean):

```lean
have same : scanSpec (a.limit-1) a.glob = measure a :=
  second_pass ok (show (measure a).text.length ≤ a.limit-1 by omega)
```

Here `a.limit` means public capacity. `second_pass` is a fact about
[recursive spelling](mini/semantics/proofcert/ScanSpec.lean). It does
not run C. `invokeScan` has just obtained an execution of the *second
imported call* using [scan_call](mini/semantics/proofcert/Scan.lean).
We rewrite its result using `same`. Now we know the second return code
is zero, the measured word is in memory, and the last store fits.
Neither the scanner's correctness nor equality of the passes is an
assumption of the public theorem.

## From one run to every run

Here is the central part of [convert_correct](mini/semantics/clight/S9Result.v),
with the remaining memory conclusions omitted:

```coq
legal m pat xs d cap u o ->
let r := first_pass xs in
exists m',
  eval_funcall function_entry2 ge m (Internal f_pcre2_mini_convert)
    (api_args pat xs d cap u o) E0 m' (num (status r d cap)) /\
  must_return ge (Returnstate (num (status r d cap)) Kstop m')
    (Callstate (Internal f_pcre2_mini_convert) (api_args pat xs d cap u o) Kstop m)
```

The first conjunct is a **big step**. It has a finite derivation
describing the whole call. `E0` means no externally observable events,
not no memory writes. The second conjunct is about **small steps**:
what could the next instruction do? `Kstop` means we stop at the
return, rather than starting the caller's next instruction.

Look at the two constructors of [must_return](mini/semantics/clight/Determinism.v):

```coq
Inductive must_return (last : Clight.state) : Clight.state -> Prop :=
| arrived : nostep step2 g last -> must_return last last
| advance : forall s x, step2 g s E0 x ->
    (forall t y, step2 g s t y -> t = E0 /\ x = y) ->
    must_return last x -> must_return last s.
```

Try to use `advance` at a stuck state. You cannot supply the first
step. Try it at a fork. You cannot prove that every successor equals
`x`. Try to justify an infinite loop by using `advance` forever.
You cannot build an infinite proof with this **inductive** definition.
The only leaf is `arrived`, and we specify the exact return state.

CompCert gives us a finite path from the big step. Since the whole
trace is empty, each step's trace is empty. Our `silent_unique` compares
the exhibited step with **any** competing step, not just a second
silent one. For example, two evaluations of the same lvalue in the
same environment and memory have the same location. A write there
has the same resulting memory. The general argument also has to handle
external calls: CompCert's matching-traces property makes a trace
matching an empty trace empty too. Induction along the path now gives
`must_return`. This part of the proof knows nothing about globs.

The Lean [strategy proof](mini/semantics/proofcert/Strategy.lean)
uses the same idea. ProofCert's `DetStep` packages existence and
uniqueness. There is an extra complication: expression rules can
explicitly go to a stuck state. For postfix increment, for instance,
we show that the successful read, increment, cast and store contradict
the premises of the failing rule. A stuck intermediate state could
not support the already proved suffix to the return.

```text
Clight2 big step  ---> finite silent path ----> must return (Clight2)
                                         unique steps

Csyntax big step ----> finite silent path ----> must return (Cstrategy)
        |                                unique strategy steps
        +------------> first-return run ------> can return (Csem)
```

The bottom two lines concern **different relations**. Read the actual
[Lean conclusion](mini/semantics/proofcert/Public.lean):

```lean
theorem imported_converter (pre : Pre a m₀) :
    let v := Val.Vint (status a (measure a))
    let fd := CFundef.Internal fn_pcre2_mini_convert
    ∃ mf, Strategy.MustReturn closed globals v mf (.Callstate fd a.values .Kstop m₀) ∧
      (∀ k, isCallCont k = true → CallReturns closed program fd a.values k m₀ E0 v mf) ∧
      Result a m₀ mf (measure a) := by
```

`closed` supplies no opaque external functions or inline assembly. We
prove the environment conditions, not just assume them. The converter
calls only its own helpers. The selected left-to-right strategy must
return. Under the more permissive Csem rules we get, for **each**
valid call continuation `k`, **a** run to its first return with the
same value and memory. That is not a proof about every Csem evaluation
order. Nor does the Clight proof go backwards through normalization
and establish safety for every order in the original C.

## Why only three ProofCert layouts?

We tried preprocessing the 8-bit-unit specimen with `-m32` and running
the resulting declarations through the same ProofCert exporter. The
first typedef was indeed `typedef unsigned int size_t;`. In the
generated Lean module (named `Probe` for this experiment) we asked:

```lean
open CompCert
#eval Archi.ptr64                                                   -- true
#eval sizeof PTree.empty (Probe.fn_pcre2_mini_convert.fnParams[0]!).2 -- 8
#eval sizeof PTree.empty (Probe.fn_pcre2_mini_convert.fnParams[1]!).2 -- 4
```

An eight-byte pointer and a four-byte length! This is not ILP32. At
the [pinned revision](10-borrowed.md#replaying-this-chapter),
`compcert-port/CompCert/Lib/Archi.lean` sets `ptr64` to true,
`Lib/Integers.lean` defines `Ptrofs` as `Wrd 64`, and the Rust exporter's
`src/parser.rs` fixes pointer size and alignment at eight. Changing
the converter cannot fix that. Changing just the flag would not fix
the word operations, layouts or the proofs about them. A second target
would require a port of the semantics and exporter. We count **no**
32-bit-pointer ProofCert result. All three other routes check both
word sizes.

## Comparing the finished experiments

The [single replay command](13-total.md#replay) checks 21 configurations.
Each proof starts at the public entry with arbitrary arguments meeting
its contract. There is no test `main`, fixed maximum number of loop
iterations or assumption that a helper returns correctly.

| Route | Layouts | A: what must finish? | B: what memory does the caller get back? |
|---|---:|---|---|
| [Portable Rocq](mini/semantics/portable_rocq/) | 6 | List-backed machine, every sufficient budget | Pointwise equality of the four caller regions |
| [Portable Lean](mini/semantics/portable_lean/) | 6 | Same instruction design, tree lookup, every sufficient budget | Exact caller heap, hiding scratch |
| [Rocq / CompCert](mini/semantics/clight/) | 6 | Every maximal normalized Clight2 execution | Typed loads, concrete effects and a byte frame, including disjoint subregions |
| [Lean / ProofCert](mini/semantics/proofcert/) | 3 | Every maximal strategy execution; a returning Csem run | Typed loads and access rights, separate objects at offset zero |

**C and the agreed substitute for D** are common to all four. For
every legal call the status, error position, length and destination
agree with the recursive transformation, including the first failure
and the terminator. The four specifications were written separately;
there is no fifth proof equating them. None interprets the resulting
text with the production PCRE2 compiler or matcher.

As a check on the connection to C, we repeated the [changed punctuation
experiment](13-total.md#try-to-fool-it) with both borrowed semantics.
Their example suites also passed. The 32/8 Clight proof failed in the
short-circuit chain: it found 95 where the specification required 40.
The 64/8 ProofCert proof failed when applying `special_eval` to the
imported `fragment` body. Thus **all four** universal developments
detected a change the ten workloads missed. This is evidence about this
mutation, not proof of the importers.

### What did the extra work buy?

For scale, counting the hand-maintained `.v` or `.lean` files in each
new proof directory gives roughly 650 and 710 lines for portable Rocq
and Lean, versus 2,300 and 3,400 for Clight and ProofCert. This excludes
the machines, drivers, generated proofs and upstream libraries. It
isn't a measure of prover speed or author productivity. In particular
the portable Lean driver generates repetitive proof steps.

* **Portable:** easiest to follow from the grammar to the returned
  cells. Rocq's pointwise heap argument avoids a function equality
  axiom. Lean's `Edge` makes the cost of composing two runs explicit.
  Both pay for simplicity by trusting our Clang lowering, region model
  and instruction serialization. Both mention instruction positions;
  inserting even a harmless statement can move many proof boundaries.
* **Clight:** the extra work buys an established byte memory, both word
  sizes and the most flexible caller layout here. Normalization removes
  many expression-order details, but we trust the conversion to that
  normalized tree. Proofs selecting a subtree or a generated temporary
  can break when normalization changes.
* **ProofCert:** retaining Csyntax lets us inspect exactly what happened
  to `i++` and to a nested call expression. The price is more reasoning
  about intermediate states, casts and local blocks. The symbol numbers
  and environment layouts in `Link.lean` are also maintenance costs.
  This is the only route here with a first-return theorem for Csem.

For both borrowed routes we trust preprocessing, declaration filtering
and the relevant exporter. Inspect the assumption reports at replay:
portable Rocq reports a closed theorem; the Lean public proofs report
`propext`, `Classical.choice` and `Quot.sound`. Clight reports upstream
external-call semantics and properties as well as logical dependencies
including functional extensionality and classical reasoning. None of
these checks verifies the parser, the compiler or a binary.

**My choice for a larger C experiment is Rocq with Clight**, chiefly
because it covers both targets and lets us reason about subregions of
real objects without defining our own byte semantics. That is a choice
of semantic library and target support, not a verdict on the proof
languages. I would keep the portable model as a readable explanation
of the intended subset. Before relying on it alone, I would want a
simulation theorem: show that each accepted operation really implements
the promised C behaviour. Two provers agreeing about the same mistaken
lowering would not do that job.
