# 16. Rebuilding Clight inside Rocq

[Contents](README.md) · [Previous: Where does C enter Rocq?](15-compcert.md) · [Next: Discarded arithmetic](17-arithmetic.md)

Imagine a patch that adds one expression statement at the beginning of
[the converter](../../src/pcre2_mini_convert.c):

```c
2147483647 + 1;
```

The result isn't used. On our platforms it overflows a signed `int`.
Would the proof of the **entire public function**, including all its
stores and every possible loop length, still go through?

**Yes.** We tried it. The proof isn't wrong. It describes a program
in which the addition is no longer evaluated. We need access to an
earlier program too. By the end of this chapter we'll have a second
theorem that fails on precisely this edit.

## Replay

Use the two x86 CompCert trees from [chapter 10](10-borrowed.md#replaying-this-chapter)
with Rocq 9.3.1 and Stdlib 9.2.0 on `PATH`. We used tag `v3.18`
(`14d6160`, exporter version string 3.17). Build the **proofs** of the
two passes too; compiling just an extracted executable isn't enough.
With absolute paths in `COMPCERT32` and `COMPCERT64`, from the PCRE2 root:

```sh
for cc in "$COMPCERT32" "$COMPCERT64"; do
  make -C "$cc" -j2 cfrontend/ClightBigstep.vo \
    cfrontend/SimplExprproof.vo cfrontend/SimplLocalsproof.vo || exit 1
done
export CLANG=/usr/bin/clang
sem=maint/formal-verification/mini/semantics
python3 -B "$sem/check.py" compcert --source
```

This is the combined command for chapters 16–20. It needs Python 3,
GCC with both sets of headers, Clang for the source and profile checks,
and no Lean installation. It now also replays portable Rocq. It stops
on a failed subprocess. To do just this chapter
and the object proofs, and to keep one layout for inspection:

```sh
python3 -B "$sem/clight/run.py" --bits 64 --width 8 --keep
work="$PWD/$sem/clight/build64x8"
cd "$COMPCERT64"
rocq repl -quiet $(cat _CoqProject) -Q "$work" ''
```

`--keep` requires a **new** directory. Without it the driver uses a
temporary directory. At the Rocq prompt try:

```coq
From Stdlib Require Import List.
From compcert Require Import Ctypes Clight.
Require Import Mini Scan.
Require Pipeline Sites Bridge.
Eval vm_compute in
  (map (fun f => length (fn_temps f))
    (Pipeline.f_fragment :: Pipeline.f_append :: Pipeline.f_scan ::
     Pipeline.f_pcre2_mini_convert :: nil)).
Check Early.before_expressions.
Check Early.before_locals.
Check convert_correct.
Check Objects.convert_objects.
Check Sites.arithmetic_site.
Check Bridge.converter_with_progress.
Print Assumptions Bridge.converter_strategy.
```

The counts are 13, 1, 12 and 4. These are **after** moving scalar
locals into temporaries. They're not counts of local variables in C.
The `Check` commands print theorem types. You don't have to believe a
description of a theorem in a tutorial: look for yourself at what is
to the left of each implication, and at which memory occurs on the right.

## Why not just use the compiler?

We are using the compiler, but we're stopping early. Here's the new
[driver](mini/semantics/clight/run.py). Boxes on the same row are
different things we can do with **one** tree.

```text
ordinary C + headers, target flags
        | GCC -E, select declarations, clightgen -csyntax
        |                     trusted import
--------+---------------------------------------------------------
        v                     Rocq terms and proofs
  Source.prog  ---- Csem: arbitrary permitted expression reductions
        |      ---- Cstrategy: one strategy on the same states
        | first (SimplExpr)                |             |
        v                                  |         Sites.v
  Pipeline.one ---- Clight1                |             |
        | second (SimplLocals)             +---- Bridge.v
        v                                             ^
  Pipeline.two ---- Clight2 ---- convert_correct -----+
                                     |
                             regions and objects
```

There is no invocation of `clightgen -normalize` here. No assembly,
binary, startup code or invented `main` is needed. The old
`check.py compcert` **without a mode flag** still demonstrates the
different experiment in chapter 10.

There are three execution relations because there are three useful
questions. What can the source do? What does the strategy selected by
the compiler do? What does the program with effects made explicit do?
Historically Clight was itself CompCert's source language. The release
history records the move to small steps and `goto` in
[1.5](https://github.com/AbsInt/CompCert/blob/v3.18/Changelog.md#L1877-L1881)
and the verified simplification of CompCert C expressions in
[1.8](https://github.com/AbsInt/CompCert/blob/v3.18/Changelog.md#L1747-L1754).
Old results about the simpler language
didn't have to be thrown away. We can do the same thing on our scale.

You don't run `Csem` and feed a state dump to `Cstrategy` to get
Clight. `SimplExpr` is a **function on syntax**. `Cstrategy` is the
source execution relation in its simulation proof. `Cstrategy.step_simulation`
also tells us that each strategy step can be realized by one or more
`Csem` steps. Notice which way that arrow points.

### Where did the new names come from?

Look at [Pipeline.v](mini/semantics/clight/Pipeline.v). The installed
pass expects an initial fresh name supplied at extraction time. We
can call its statement translator ourselves:

```coq
transl_stmt ce (Csyntax.fn_body f) (mkgenerator 128%positive [])
```

`ce` supplies composite layouts. The generator carries the next
identifier and a trail of generated temporaries. We start a fresh
generator per function. Why is 128 safe? **It needn't be.** `lower`
checks the resulting trail for disjointness from the actual parameters
and locals. A collision fails the translation. Then `lower_ok` uses
[`transl_stmt_meets_spec`](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/SimplExprspec.v)
to obtain the upstream relation `tr_fundef`. `first_ok` lifts this
from individual definitions to programs. The key result isn't an
informal assertion that our wrapper resembles CompCert:

```coq
Theorem source_match : SimplExprproof.match_prog Source.prog one.
Proof. apply first_ok. vm_compute. reflexivity. Qed.
```

`vm_compute` evaluates Gallina terms. `reflexivity` closes an equality
whose sides now agree. This proves a relation **for this import** by
using a generic theorem. It does not inspect all possible input strings.

The second pass has another external parameter, the debug switch.
`second` abstracts that switch out of the installed definitions and
instantiates it with a function returning `false`. We don't maintain a
copy of `SimplLocals`. There is a price: the proof script knows which
definitions to unfold. And to use the *upstream* simulation, whose
statement mentions the abstract switch, we must show the settings agree:

```coq
Theorem locals_match :
  Compopts.debug tt = false -> SimplLocalsproof.match_prog one two.
```

This is a premise, not a new axiom. The direct functional proof on
`two` doesn't need it. `checked r` requires a proof that `r` is `OK`;
the argument `I` (the proof of `True`) type-checks only when computation
establishes success. An error can't silently become an empty program.
The four function definitions are looked up in `two` by identifier,
and the global environment of **all** calls is `globalenv Pipeline.two`.

### Why not compare with the ordinary printed Clight?

We tried. Even **without** `-normalize`, the printer isn't an identity
function on trees. [ExportClight.ml](https://github.com/AbsInt/CompCert/blob/v3.18/export/ExportClight.ml#L104-L115)
omits sequences with a `skip` child. There was a second surprise in
the chain of fourteen comparisons in `fragment`. After removing skips
the thirteen Boolean conversions still didn't agree structurally:

```coq
(* Ctypes.type_bool, used by the pass *) Tint IBool Signed   noattr
(* exported shorthand tbool          *) Tint IBool Unsigned noattr
```

Compare [Ctypes.v](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Ctypes.v#L259-L260)
with [Ctypesdefs.v](https://github.com/AbsInt/CompCert/blob/v3.18/export/Ctypesdefs.v#L31).
This isn't evidence of a different answer for a Boolean. It is
evidence against using equality with printed syntax as the proof.
We now use `type_bool` and never reimport printed Clight.

Repetitive skips still make for tedious proofs. [Skips.v](mini/semantics/clight/Skips.v)
introduces a *view* `compact s` and proves `restore`: if we can
execute that view, we can execute `s` in the **same** environment
with the same trace, memory, temporaries and outcome. For `s; skip`
there are two cases. Normal exit takes the extra step. A return,
break or continue bypasses it. The loop case is induction on the
execution derivation, not just on the loop's finite source syntax.
We don't replace the program or claim identical step counts.

## One guard at three levels

```c
if (n > limit - *used)
  return 0;
```

Take `limit = SIZE_MAX`, `*used = SIZE_MAX - 2`, `n = 3`.
There are two slots left. Testing `*used + n > limit` instead would
test `0 > SIZE_MAX`, **defined but wrong**. In the proof,
`lim < used+n` is an inequality over unbounded mathematical integers.
The executed subtraction is on machine words. `0 <= used <= lim`
and `fits lim` justify converting the word difference back to `lim-used`.
We need `fits n` but **not** `fits (used+n)`.

[Early.v](mini/semantics/clight/Early.v) proves rejection for every
such triple, not just our example. It assumes we are inside the body
with the slots bound. There are four loads: `n`, `limit`, the pointer
in the `used` slot, and the counter it points at. Nobody reads `text`
or `buffer`. The very same `difference` and `too_big` operator lemmas
work with both composite environments.

| Proof | What is left to execute? | What must be supplied? |
|---|---|---|
| `Early.before_expressions` | Cstrategy on the source body | The slots and their loads. First obtain a residual expression, then evaluate its simple reads. |
| `Early.before_locals` | Clight1 on the computed body | The same slots. Execute the administrative skips and one explicit conditional. |
| `append_failure` in [Push.v](mini/semantics/clight/Push.v) | The entire Clight2 call | Arguments and one counter load. Entry binds the scalar parameters to temporaries. |

For instance, compare these proof steps (abridged):

```coq
eapply Cstrategy.esr_binop with (v1:=sz n) (v2:=sz (lim-used)).
(* ... prove n and the nested subtraction ... *)
apply too_big.

eapply eval_Ebinop with (v1:=sz n) (v2:=sz (lim-used)).
(* ... different load rules, same two values ... *)
apply too_big.
```

We didn't redo every loop three times. The [token proof](mini/semantics/clight/S4Token.v)
now loads directly inside a possible narrowing cast; the copy loop
reads `*used` inside the address computation. Fewer temporary bindings
survive. The proof of the second pass, error precedence, terminated
text, byte frame and forced small steps still ends with
[`convert_correct`](mini/semantics/clight/S9Result.v). This is still
the recursive text specification from chapter 14, not a theorem about
the production regex engine.

## A property that really does cover all Csem orders

Go back to the extra addition. We can ask about **every expression
that can be exposed**, rather than trying to reconstruct what was
removed. [Sites.v](mini/semantics/clight/Sites.v) uses a particularly
cheap sufficient condition for this converter. There's no need for
signed arithmetic at all. This doesn't mean “all variables unsigned”.
There are signed comparisons, constants and status values. We classify
the *operation after conversions*, using `Cop.classify_add` and
`classify_binarith`. Pointer addition is a separate case. The only
division has an unsigned operation and a known nonzero divisor:
`sizeof(PCRE2_UCHAR)` is 1, 2 or 4.

The initial check is computed over all definitions, including discarded
expressions, both branches, actual arguments, `+=` and `++`. It rejects
unsupported forms, even unreachable ones. That alone isn't the theorem.
For example `Csem.red_postincr` **creates** an addition during execution.
We must check that addition too.

1. `right` proves that a head reduction preserves the expression check,
   its type and any evidence that it was a nonzero divisor. When
   `sizeof` reduces, the evidence must now be about the computed word.
2. `plug` proves that replacing such a subexpression inside any `Csem`
   evaluation context preserves the check. Its companion `inside`
   extracts the property of the hole. These are mutual inductions:
   a hole can be in the arguments of a call, which are themselves a list.
3. `rest` checks what the continuation remembers. For example a suspended
   call must allow **any** result of the given type to be plugged in.
   `preserved` covers expressions and statements; `reachable` inducts
   over paths of arbitrary finite length.

So `arithmetic_site` says, suppressing the state bookkeeping:

```text
API call  -- Csem, zero or more steps -->  C[ x op y ]
    ==> operator op (typeof x) (typeof y) = true
        and denominator op y = true
```

There is no legal-input premise. This is a restriction on **what
operation can be reached**, not a prediction of what its operands
will contain. It doesn't guarantee a good pointer, a defined load,
or even a next step. `invariant Stuckstate` is deliberately `True`.
For the mutation, `Scan.vo` including `convert_correct` still built
on 64/8. `Sites.inventory` failed: `Unable to unify "true" with "false"`.
Even replacing the addition by a harmless signed addition would be too
much for this particular filter. [Chapter 17](17-arithmetic.md) shows
how to discharge such cases rather than outlaw them.

## Can we carry termination back?

[Bridge.v](mini/semantics/clight/Bridge.v) uses both upstream simulations
on an open library call. The caller must now also satisfy `world`.
Its blocks follow the globals, the initial memory admits the specified
neutral injection, and the six arguments inject into themselves. A
pointer into a nonexistent block isn't good enough even if the associated
length is zero. `strategy_caller` constructs a witness from global
initialization, one new 64-byte allocation and a store of `?`. This
rules out an accidentally impossible memory premise.

Suppose we know a silent Clight2 path of exactly `n` steps to the
specified return. `starN` records that length. The first source step
can have three quite different consequences:

```text
strategy        s ---------> s'
                :             :        SimplExprproof.simulation
Clight1         x -- 0..k --> x'
                :             :        SimplLocalsproof.step_simulation
Clight2         y -- 0..l --> y' ------> known final return
                |<----------- n -------->|
```

If Clight1 takes a step, Clight2 takes at least one. `consume` uses
chapter 14's `silent_unique`: this can't be a different path wandering
away from the known return. We have strictly fewer target steps left.
If Clight1 takes **no** steps, the SimplExpr proof supplies a strict
decrease of its source measure. Thus the pair
`(remaining Clight2 steps, SimplExprproof.measure s)` decreases in
lexicographic order. Two nested inductions suffice. There is no guessed
fuel constant or limit on pattern length.

`converter_strategy` concludes, under `legal`, `world` and debug off:

* The strategy tree is inductively finite and silent. **No infinite
  strategy execution** is possible.
* **If** the source returns, its status is exactly the specified status.
  Its final memory injects into a Clight2 memory satisfying the counter,
  text, effect and frame assertions.

Two traps are worth pausing over. `Val.inject` permits `Vundef` to
inject to a perfectly good integer. We proved `Sites.return_defined`
separately: the outer frame has a pending value return, cannot fall
off the end, and its successful conversion to `int` doesn't produce
`Vundef`. And `Mem.inject j mf mt` isn't equality. We have *not* obtained
the output loads in `mf` merely by establishing them in `mt`.

Finally, a tree consisting of one stuck state is finite too.
`SimplExprproof.match_stuckstate` can relate it to any target state.
The additional premise of `converter_with_progress` is precise:

```coq
Definition progress s :=
  forall t x, path s t x ->
    (exists v m, x = Csem.Returnstate v Csem.Kstop m) \/
    exists u y, chosen x u y.
```

With that premise the proof forces **every** strategy path to return
the right status. We haven't established the premise for the whole
converter. This is where reversing the compiler proof would have given
us a false sense of success. The direct Clight2 proof needs no such
premise. The next three chapters try different ways to pay for source
obligations and show exactly how far each gets.
