# 15. Where does C enter Rocq?

[Contents](README.md) · [Previous: What counts as execution?](14-execution.md) · [Next: Rebuilding Clight inside Rocq](16-pipeline.md)

We have decided to concentrate on Rocq. Lean proved much the same things
in the experiment; the attraction of Rocq is the body of work on C that
we can reuse. But what exactly have we acquired? Suppose I show you
this line of [our scanner](../../src/pcre2_mini_convert.c):

```c
PCRE2_UCHAR c = pattern[i++];
```

Who knows that the old value of `i` selects the character? Who knows
how many bytes to fetch? Who decided when to increment `i`? And who
checked that this was the line we gave the prover?

Those are four different jobs. **Rocq knows none of the answers about
C by default.** CompCert supplies several representations of programs,
rules for executing them, and proofs relating some of the rules. We
choose which representation to prove something about. That choice
determines which of the questions we must answer ourselves.

## What is installed on top of what?

Rocq is a proof assistant, not just a programming language. Its
specification language, Gallina, lets us define data, functions and
propositions. A proof is itself a term. Tactics such as `apply` and
`lia` help construct terms; the kernel checks their types. A successful
check means *this term proves this proposition, relative to these
definitions and assumptions*. It says nothing about whether we chose
the right proposition.

The Rocq standard library supplies lists, mathematical integers (`Z`),
induction principles and arithmetic lemmas. It doesn't tell us whether
`i + 1` can overflow. For that we need to know what sort of thing `i` is.

**CompCert** is a verified compiler project. We use it as a collection
of libraries and tools, stopping well before assembly. `Csem` and
`Clight` are modules **inside** CompCert, not two more packages to
install. A `.v` file contains Rocq source; `rocq compile` checks it and
produces a `.vo` library. `From compcert Require Import Clight.` loads
one such library and brings names into scope. `clightgen`, on the
other hand, is a separate executable. It can **write** a `.v` file.

**VST** (Verified Software Toolchain) is another project. It supplies,
among other things, a program logic called Verifiable C for reasoning
about Clight. It lets us work with assertions such as “I own this array
containing these values” and rules for updating them, rather than
reconstruct every load and store. Its soundness theorems connect that
reasoning to operational semantics. We did **not** use VST in chapter
14. We worked directly with CompCert's execution rules. A VST proof
of safety and partial correctness would not by itself replace our
termination argument.

## Two maps, not one pipeline

First draw the path of the **data**. Each vertical arrow actually
constructs a new representation. The labels on the right are the
tools or functions doing the work in our [pinned build](10-borrowed.md#replaying-this-chapter).

```text
pcre2_mini_convert.c + headers + target flags
              |  GCC preprocessing, then our declaration selection
              v
            Mini.i
              |  CompCert parser, elaboration, front-end rewrites, C2C
              v
       Csyntax.program  ---------------------------> Source.v  (-csyntax)
              |  SimplExpr.transl_program
              v
       Clight.program     (Clight1 convention)
              |  SimplLocals.transf_program
              v
       Clight.program     (Clight2 convention) ----> Plain.v   (default)
              |  Clightnorm.norm_program
              v
       Clight.program     (still Clight2) ---------> Normal.v  (-normalize)
```

The names on the right are for the exercise below. Our actual
[driver](mini/semantics/clight/run.py) calls the last file `Mini.v`.
The two instances of `Clight.program` before and after `SimplLocals`
have the **same Rocq type**. The intended interpretation of function
entry changes.

Now draw the **meaning** of the data:

```text
                         +-- Csem.step          permitted reductions
one Csyntax tree --------+
                         +-- Cstrategy.step     a particular strategy

                         +-- Clight.step1       parameters in memory
a Clight tree -----------+-- Clight.step2       parameters in temporaries
                         +-- ClightBigstep      whole derivations, either convention
```

`Csem` is **not** a transformation that `clightgen` runs on the way
to `Clight`. It is one way to state what a Csyntax tree does. We can
ask two different questions about the very same tree without converting
it at all. Conversely, `Clight.v` defines **both** a tree type and rules
for executing it. That asymmetry in the names is a source of confusion.

## The journey to the first tree

Even before parsing, we have made choices. On our Linux x86-64 build
with 8-bit units, `PCRE2_SIZE` resolves through `size_t` to an unsigned
64-bit type and `PCRE2_UCHAR` to an unsigned 8-bit type. The other five
layouts are separate translations. A proof of one translation doesn't
quantify over the branches removed by `#if`.

Our [declarations function](mini/semantics/check.py) keeps the required
typedef chains and all text after the public header prefix. The
universal proof doesn't add a test `main`. We trust the selection not
to discard anything relevant. A pragma can matter without introducing
a name that appears in the function body.

CompCert's [front end](https://github.com/AbsInt/CompCert/blob/v3.18/driver/Frontend.ml)
then does several distinct jobs:

1. **Parse.** Recognize tokens and grammatical structure. For instance,
   the `++` applies to `i`, not to the result of the subscript.
2. **Elaborate.** Resolve which declaration a name denotes, work out
   types and conversions, and diagnose errors. Knowing that `pattern`
   is a pointer rather than a number will change the meaning of `+`.
3. **Simplify and convert.** Among other things, reorganize block-local
   declarations and give names unambiguous identities. The
   [C2C converter](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/C2C.ml)
   constructs a typed CompCert C program, using helpers from `Ctyping`.

There is a subtlety to the word *verified* here. The Menhir-generated
parser has a Rocq theorem `translation_unit_file_correct`: a successful
parse corresponds to a parse tree of its grammar for the consumed
tokens. This doesn't prove that the preprocessor selected the intended
headers, the lexer produced the right tokens, the grammar is ISO C,
or the elaborator and exporter preserved meaning. Our proof doesn't
take the bytes of the `.c` file as its argument.

## Watch an expression change shape

Use the [chapter 10 environment](10-borrowed.md#replaying-this-chapter)
from the repository root. This creates a new `build64x8` directory;
if you already kept that build, start at `cd "$work"` instead.

```sh
proof=maint/formal-verification/mini/semantics/clight
work="$PWD/$proof/build64x8"
python3 -B "$proof/run.py" --bits 64 --width 8 --keep
cd "$work"
"$COMPCERT64/clightgen" -csyntax -dc -o Source.v Mini.i
"$COMPCERT64/clightgen" -dclight -o Plain.v Mini.i
mv Mini.light.c Plain.c
"$COMPCERT64/clightgen" -normalize -dclight -o Normal.v Mini.i
```

The `.v` files are the formal trees. The `.c` dumps are human-readable
renderings, not new source files to maintain. Look for the first write
to `*offset` inside the loop. Here is the progression on this build:

```text
Mini.compcert.c               Plain.c                    Mini.light.c
*offset = i;                  *$offset = $i;             *$offset = $i;
                              $130 = $i;                 $130 = $i;
                              $i = $130 + 1;             $i = $130 + 1;
                                                         $137 = *($pattern + $130);
c = *(pattern + i++);         $c = (unsigned char)       $c = (unsigned char) $137;
                                   *($pattern + $130);
```

The `$` names are the printer's notation for temporaries. Read **down**
each column. At loop index 6, all three versions must fetch character
6. In the last two, `i` is already 7 when the load happens, but the
load uses the saved 6. The pointer addition counts elements, not bytes.

**Csyntax.** `Source.v` still contains `Epostincr`. A variable used as a
location is distinguished from a read of its value. In slightly
abbreviated tree notation, the right-hand side is:

```text
Evalof                         read the value at ...
  Ederef                       the location addressed by ...
    Ebinop Oadd
      Evalof (Evar _pattern)   read the pointer variable
      Epostincr Incr (Evar _i) use the old index and update the variable
```

We omitted type annotations. The real tree has them on every expression.
The subscript has gone already: `a[b]` has become `*(a + b)`. An
abstract syntax tree (AST) retains structure needed by later passes,
not the original spelling, macro invocations or comments. Nor does
merely constructing an AST certify that it is well typed or safe.

**SimplExpr** moves side effects such as increments, assignments and
calls out of expressions into statements. The result is Clight. Its
expressions are *pure*: evaluating one doesn't update memory or
perform a call. Pure does **not** mean “independent of memory”, or
even “guaranteed to have a value”. `*p` can read memory and can fail.

**SimplLocals** moves eligible scalar locals whose addresses aren't
taken into a separate table of temporaries. Clight1 binds formal
parameters in memory. Clight2 binds the arguments to temporaries;
the transformation arranges memory copies where necessary. In our
scanner `i` is a temporary but `text[5]` still needs an allocated
block. The `2` is neither a C standard version nor the number of
passes through the glob.

**`-normalize`** is a further, optional rewrite. It gives nested loads
names. In the example, `$137` holds the loaded character before the
cast. This is useful for symbolic execution: prove the load works,
then reason about the cast. It is **not** the pass that removed `i++`.
In this revision [the exporter](https://github.com/AbsInt/CompCert/blob/v3.18/export/ExportDriver.ml)
calls [an OCaml normalizer](https://github.com/AbsInt/CompCert/blob/v3.18/export/Clightnorm.ml)
after the two Rocq-defined transformations. That last rewrite isn't
covered by their correctness theorems. We trust it in chapter 14.

## Who decides what an expression means?

Suppose the expression is `x + y`. We need more than an `Oadd` node.
These are the parts shared by CompCert C and Clight:

| Question | Where to look in CompCert | Example |
|---|---|---|
| What target are we modelling? | Target `Archi.v` | Pointer width, endianness, alignment choices |
| What is a word? | [Integers](https://github.com/AbsInt/CompCert/blob/v3.18/lib/Integers.v) | `Int`, `Int64`, `Ptrofs` and conversions to and from `Z` |
| What is a C type? | [Ctypes](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Ctypes.v) | Signedness, pointer target, composite layout, `sizeof`, access mode |
| What can an expression produce? | [Values](https://github.com/AbsInt/CompCert/blob/v3.18/common/Values.v) | `Vint`, `Vlong`, `Vptr b ofs`, `Vundef` |
| What does the operator do on these types? | [Cop](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Cop.v) | Casts, usual arithmetic conversions, pointer scaling, comparisons |
| Can we access that location? | [Memory](https://github.com/AbsInt/CompCert/blob/v3.18/common/Memory.v), [Memdata](https://github.com/AbsInt/CompCert/blob/v3.18/common/Memdata.v) | Permissions, alignment, chunks, encoding and decoding |
| Which function will be called? | [Globalenvs](https://github.com/AbsInt/CompCert/blob/v3.18/common/Globalenvs.v) | Resolve a symbol to a block and a function pointer to its definition |
| What can the outside world observe? | [Events](https://github.com/AbsInt/CompCert/blob/v3.18/common/Events.v) | External calls and volatile events; `E0` is the empty trace |

`Vint` doesn't say signed or unsigned. The **same bits** can mean
`-1` or `4294967295` in a comparison. It is the operand types and
`Cop` that determine which comparison to perform. Likewise `pattern + 6`
adds 6, 12 or 24 bytes according to the pointed-to type, not the
width of the pointer.

CompCert is closer to our original wish for opaque pointers than the
word *compiler* might suggest. A `Vptr` contains a block identity and
a machine-sized byte offset. A block number isn't a physical address.
Memory cells can even hold fragments of an opaque value, not just
numbers from 0 to 255. But this doesn't give us all the restrictions
we wanted. Pointer addition can calculate a modular offset without
checking that it stays in the original array. Later dereferencing it
requires a valid access. ISO C also restricts **forming** out-of-array
pointers, even when never dereferenced. That is a different obligation.

## Is any of this neutral ISO C?

**No.** There are several different things we might mean by neutral.
Consider these four questions separately:

* **Can we represent the spelling?** A parse tree is close to the
  grammar. It offers no execution theorem. Even Csyntax represents an
  already elaborated, selected dialect, not arbitrary ISO C text.
* **Can we leave a choice open?** Yes. `Csem` leaves important
  evaluation orders open. It still fixes types, operators and a memory
  model. `Cstrategy` resolves more choices.
* **Can we vary the implementation?** Yes, within the targets CompCert
  models. Checking x86-32 and x86-64 does not quantify over all legal
  implementations of C.
* **Does every ISO violation cause a failed proof?** No. A model can
  give a specific answer where ISO C imposes no requirement. Conversely,
  a strictly portable program may use a feature outside a tool's subset.

Here are two small experiments to make the last point tangible. Continue
from the shell above. `_CoqProject` supplies the load paths of **one**
CompCert build; its paths are relative to its own directory.

```sh
cd "$COMPCERT64"
rocq compile $(cat _CoqProject) -Q "$work" '' "$work/Normal.v"
rocq top -quiet $(cat _CoqProject) -Q "$work" ''
```

At the Rocq prompt (type `Quit.` when you have finished the chapter):

```coq
From Stdlib Require Import ZArith Lia.
From compcert Require Import Integers AST Values Memory Events Ctypes Cop Clight Clightdefs ClightBigstep.
Local Open Scope Z_scope.

Definition sample (op : binary_operation) (x y : Z) :=
  sem_binary_operation (Maps.PTree.empty composite) op
    (Vint (Int.repr x)) tint (Vint (Int.repr y)) tint Mem.empty.

Eval vm_compute in
  (match sample Oadd 2147483647 1 with
   | Some (Vint w) => Some (Int.signed w)
   | _ => None
   end).
Eval vm_compute in sample Odiv 1 0.
```

The results are `Some (-2147483648)` and `None`. Both operands have
type `tint`, signed 32-bit `int`. CompCert's integer addition wraps
here; division by zero has no result. ISO C does **not** promise the
first answer either. Consequently a proof that execution succeeds in
this model cannot be used as a blanket proof of no signed overflow.
We can separately prove range inequalities in `Z`, or require them
as part of a stricter semantics.

Now allocate just one byte. What is the difference between reading
offset zero and offset one? Here is a proof for **any** prior memory:

```coq
Example one_byte m m' b (A : Mem.alloc m 0 1 = (m', b)) :
    Mem.load Mint8unsigned m' b 0 = Some Vundef /\
    Mem.load Mint8unsigned m' b 1 = None.
Proof.
  split.
  - eapply Mem.load_alloc_same'; [exact A | lia | simpl; lia | exists 0; reflexivity].
  - destruct (Mem.load Mint8unsigned m' b 1) as [v|] eqn:L; [|reflexivity].
    pose proof (Mem.load_valid_access _ _ _ _ _ L) as V.
    pose proof (Mem.valid_access_alloc_inv _ _ _ _ _ A _ _ _ _ V) as H.
    destruct (eq_block b b); [simpl in H; lia | contradiction].
Qed.
```

The first half uses the library's theorem for a fresh, aligned,
in-bounds load. For the second, suppose the load succeeded. Then it
was a valid access, and the allocation bound would imply `1 + 1 <= 1`.
`lia` discharges the contradiction. **`Some Vundef` is not `None`.**
There was permission to read the first byte but no initialized value.
What happens next depends on how the value is used. Our small portable
machine deliberately rejects an uninitialized read immediately. In
CompCert we can demand a particular initialized value in a load lemma;
if we want a global policy forbidding even discarded uninitialized
reads, we should state and prove that policy too.

## Csem and Cstrategy: who gets to go first?

Imagine two functions, `a()` and `b()`, each returning the next number
from the same counter, initially zero. Each increments the counter
inside its function body. Now consider `a() - b()`. If `a` runs first
we obtain `0 - 1`. If `b` runs first we obtain `1 - 0`. The operands
have not swapped places in the tree. The **order of evaluation** changed.
This example uses separate function executions, not two unsequenced
increments in a single expression.

[Csem](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Csem.v)
defines a proposition, schematically:

```coq
Csem.step ge before trace after
```

It says one transition is allowed. There may be several possible
`after`s. One mechanism is an *evaluation context*, an expression with
a hole. For subtraction both `[] - b()` and `a() - []` can expose the
next piece of work. For `a() && b()` we cannot just start with `b()`:
short-circuiting might prevent that call entirely. There is also an
explicit transition to `Stuckstate` for an exposed unsafe subexpression.
Finding one way forward is not enough to rule that out.

[Cstrategy](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Cstrategy.v)
uses the **same Csyntax and state type**. It works on effectful
subexpressions first, in leftmost-innermost order, then evaluates the
remaining simple expression. “Left to right” is shorthand; it doesn't
mean “read every variable in the order it is printed”. External events
are a separate source of possible choice.

Try these commands in the same session:

```coq
From compcert Require Csem Cstrategy.
Check Csem.step.
Check Cstrategy.step_simulation.
Check Cstrategy.eval_funcall_to_steps.
```

The middle theorem says that **one strategy step** corresponds to
**one or more Csem steps**, with the same trace and endpoints.
`Smallstep.plus` means one or more; `Smallstep.star` means zero or more.
The last theorem connects a terminating strategy call to a finite
path. These are Rocq results in CompCert itself. Chapter 14 used their
Lean relatives in ProofCert. We don't need Lean to ask a Csem question.

There is also [Cexec](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Cexec.v).
It computes possible steps with a model of the external world. The
`ccomp -interp` driver can select successors and show an execution.
Selecting the first available successor isn't the definition of
`Cstrategy`. Nor does executing a test driver establish a theorem
about every legal call.

## Prove one real statement yourself

Back to **our** proof path. We have a file `Normal.v` containing a
definition `prog : Clight.program`. The function `f_append` is a
record in that program. It isn't a Gallina function that we can apply
to the five C arguments. Its `fn_body` field is **data**. Select its first load:

```coq
Require Import Normal.
Definition first_load :=
  match fn_body f_append with
  | Ssequence (Ssequence s _) _ => s
  | _ => Sskip
  end.
Eval cbn [first_load f_append fn_body] in first_load.
```

The result is `Sset _t'4 (Ederef (Etempvar _used (tptr tulong)) tulong)`.
In English, read the pointer from the temporary named `used`, fetch
the unsigned 64-bit value it points to and put that value in `_t'4`.
This came from `if (n > limit - *used)`; it is why the subtraction in
the normalized tree no longer contains `*used`.

```coq
Example first_load_runs ge e le m b ofs u :
  Maps.PTree.get _used le = Some (Vptr b ofs) ->
  Mem.loadv Mint64 m (Vptr b ofs) = Some (Vlong u) ->
  exec_stmt function_entry2 ge e le m first_load E0
    (Maps.PTree.set _t'4 (Vlong u) le) m Out_normal.
Proof.
  intros Hptr Hload.
  cbn [first_load f_append fn_body].
  apply exec_Sset with (v := Vlong u).
  eapply eval_Elvalue.
  - apply eval_Ederef. apply eval_Etempvar. exact Hptr.
  - eapply deref_loc_value; [reflexivity | exact Hload].
Qed.
Print Assumptions first_load_runs.
```

`ge` is the global environment, `e` locates memory-resident locals,
`le` holds temporaries, `m` is memory. `Maps.PTree` implements a table
indexed by identifiers. `Hptr` tells us where to read; `Hload` tells
us that we can read a definite word there. The conclusion mentions
**the same `m` twice**. Only the temporary table changes. `E0` means
no events, `Out_normal` means control continues to the next statement.

Read this proof backwards from the goal, as the tactics do:

```text
execute the Sset                                    exec_Sset
  show the expression has value Vlong u              eval_Elvalue
    show the dereference designates (b,ofs)          eval_Ederef
      show the pointer temporary contains Vptr b ofs eval_Etempvar, Hptr
    show this location yields Vlong u                deref_loc_value
      check the type selects Mint64                  reflexivity
      show the actual memory load succeeds           Hload
```

`apply` uses a rule whose conclusion matches the current goal and
turns its premises into new goals. `eapply` allows some details, such
as the intermediate location, to be filled in later. `exact` supplies
a proof we already have. `reflexivity` works here because the access
mode computes to the required one. None is a special command for C.
The rules come from [Clight](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Clight.v)
and [ClightBigstep](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/ClightBigstep.v).
If the selected subtree were `Sskip`, the `exec_Sset` proof would fail.

## Where the library stops and our proof begins

Who supplies `Hload`? In a helper lemma it can be a premise. At the
public boundary it **cannot** be a requirement that the caller
initialized `*result_length`. The scanner writes zero to it before
the first `append`. We use a store/load theorem for that first value,
then preserve the known count through the loop. That is the difference
between proving a statement in isolation and proving the API.

Here is the chain of results to follow in our files:

1. [append_reject](mini/semantics/ClightReject.v) uses the load above
   to prove the early return. [Push.v](mini/semantics/clight/Push.v)
   handles success, including the copy loop.
2. [S3Emit.v](mini/semantics/clight/S3Emit.v) connects `fragment`'s
   stores to `append`'s reads. [S4Token.v](mini/semantics/clight/S4Token.v)
   proves the saved-index calculation we saw in the three dumps.
3. [S5Loop.v](mini/semantics/clight/S5Loop.v) defines the recursive
   answer independently of execution. Induction on the remaining
   input connects it to the loop. [S7Call.v](mini/semantics/clight/S7Call.v)
   handles entry, scratch allocation, return and release.
4. [convert_correct](mini/semantics/clight/S9Result.v) connects the
   two passes and the final store to the public contract. CompCert's
   `eval_funcall_steps` supplies a finite path. Our
   [Determinism.v](mini/semantics/clight/Determinism.v) proves that
   every step on this silent path is forced.

This is a **function-call theorem**. We start at `Callstate` with the
arguments and memory of an arbitrary legal caller, and stop at
`Returnstate`. A whole-program theorem normally starts by initializing
globals and calling `main`. For a library, controlling what an arbitrary
caller can observe in memory matters much more than an exit status.

### A difference that matters for the real converter

Look for `goto ESCAPE_LITERAL` in [pcre2_convert.c](../../src/pcre2_convert.c).
Can Clight handle it? Yes. Can we simply repeat the big-step proof from
chapter 14 on a path that takes that jump? **No.**

The Clight tree has `Sgoto` and `Slabel`. The small-step rule
`step_goto` searches the current function body for the label and
reconstructs the **continuation**: what to execute after the labelled
statement. This matters if the label is inside a loop, for instance.
The `exec_stmt` relation in this version of `ClightBigstep` has no
rule for `Sgoto` or `Slabel`. Its outcome can say “break”, “continue”,
“return” or “finished normally”, but not “resume at this label”.

This is a good example of why the distinction between a language and
a particular set of proof rules is useful. We needn't remove jumps
from maintained C just to keep using Clight. We could prove small-step
paths between control points and state the required invariant at each
label. For a backward jump we would also need an argument that we can't
keep going round forever.

## Can't we just run the compiler proof backwards?

Here is the tempting argument: “CompCert proved its transformations
correct. We proved the final Clight tree correct. So the C file is
correct.” There are three gaps.

**Which trees?** The verified compiler starts with CompCert C, not our
`.c` bytes. Its [pipeline](https://github.com/AbsInt/CompCert/blob/v3.18/driver/Compiler.v)
uses `SimplExpr` and `SimplLocals`, not the exporter's additional
`-normalize` pass. Our chapter 14 checker imported the printed result;
it didn't ask the Rocq kernel to reconstruct that chain from a Csyntax
input. [The replacement](16-pipeline.md) does.

**Which direction?** The [SimplExpr proof](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/SimplExprproof.v)
gives a forward simulation from Cstrategy to Clight1 for related
programs. The [SimplLocals proof](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/SimplLocalsproof.v)
gives one from Clight1 to Clight2. A simulation relates executions,
not necessarily one step for one step. It isn't an equivalence.
In particular, if the source gets stuck there may be no next source
step to simulate. A successful target step doesn't prove the missing
source step existed. And resolving a choice can't tell us that the
discarded alternative was safe.

**Which observation?** Compiler theorems about whole-program behaviours
relate things like event traces, termination, divergence and going
wrong. They need not identify the same stack blocks in two memories.
Moving locals out of memory is precisely a reason **not** to require
that. To transport a library contract we must relate the arguments,
caller-owned storage and returned results across the two representations.

`Print Assumptions` is valuable here, but it only reports dependencies
of the formal proof. An erroneous exporter could give Rocq a perfectly
well-formed tree for the wrong program. That mistake would not show up
as an axiom.

## Choosing the next theorem

If the question is **“What did this normalized function do to the
caller's objects?”**, Clight2 remains an attractive place to work.
If the question is **“Could another evaluation order go wrong?”**, put
`Csem.step` in the statement. A natural proof plan is to show that
every exposed reduction is safe, independent reductions commute, and
every possible path makes progress towards the same answer. That is
additional work, not a different flag to `clightgen`.

If the question is **“Have we stayed inside our own portable C
discipline?”**, spell out that discipline too. For instance, require
integer results to fit before conversion to words, pointer formation
to stay within the relevant array or one past, and reads to come from
initialized storage. Those conditions can be stronger than CompCert's.
The useful distinction is between **choosing a model in which an
operation has an answer** and **proving we never rely on the choice**.
