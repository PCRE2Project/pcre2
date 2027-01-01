# 17. What if nobody uses the answer?

[Contents](README.md) · [Previous: Rebuilding Clight inside Rocq](16-pipeline.md) · [Next: Operand order](18-order.md)

Consider three of our [arithmetic canaries](mini/semantics/arithmetic/Canaries.c.in).
A canary is a small program chosen to tell us whether a proposed proof
would notice a particular mistake.

```c
int discarded(void) { 2147483646 + 1; return 7; }
int overflow(void)  { 2147483647 + 1; return 7; }
int divide(void)    { 4 / 0; return 7; }
```

Suppose our specification just says “returns 7”. The first addition is
fine on our targets. The second exceeds `INT_MAX`. But **we can prove
that the second function returns 7** in CompCert's source semantics.
See `raw_overflow` in [Examples.v](mini/semantics/arithmetic/Examples.v).
The proof evaluates the addition, discards its modular result and
continues. It doesn't rely on an optimizer deleting the expression.
Division by zero is different: `Cop.sem_div` itself gives no result.
`raw_division` proves there is **no** `Cstrategy.eval_funcall` derivation
for `divide`, whatever trace, memory or result we ask for.

We want the first proof and neither of the others. Where should we put
the extra requirement? We tried three places, keeping the source and
the criterion fixed.

## Replay

Use Rocq and the two CompCert builds from
[chapter 10](10-borrowed.md#replaying-this-chapter). From the repository root:

```sh
proof=maint/formal-verification/mini/semantics/arithmetic
python3 -B "$proof/run.py"
```

This checks x86-32 and x86-64. Use `--bits 32` or `--bits 64` to select
one. Add `--keep` to inspect a fresh `build32` or `build64` directory;
move or remove it before repeating that run. The [driver](mini/semantics/arithmetic/run.py)
copies the entire header-free, macro-free `.c.in` file to `Source.i`,
runs `clightgen -csyntax`, then compiles `Source.v` and the three proof
files against that target's `_CoqProject`. The same driver separately
imports `Scopes.c.in` for the [lifetime experiment](20-portability.md).
We never run the negative examples as native C.

Open `Source.v` and find `f_discarded`. The interesting part is
`Ssequence (Sdo (Ebinop Oadd ...)) (Sreturn ...)`. `Sdo` means
**evaluate and discard**, not **skip**. This is why we started with
Csyntax, before `SimplExpr` can lose a pure discarded expression.
There is no comparison with a saved export, hash or list of permitted
function bodies. The examples refer to the freshly generated definitions.

## Which arithmetic?

`int` is 32 bits on **both** targets. The policy concerns the type
**at the operation**, not the containing function's result type.
Consider these two multiplications:

```c
unsigned too_large(void) { return (unsigned short)65535 * (unsigned short)32769; }
unsigned widened(void)   { return (unsigned)65535 * (unsigned short)32769; }
```

Both factors in the first product fit in an unsigned 16-bit short.
Every such short fits in `int`, so both operands promote to signed
`int`. The mathematical product is 2,147,516,415. Converting it to
`unsigned` **afterwards** cannot repair the overflow. Giving one
operand type `unsigned int` **beforehand** changes the computation.
In `promoted`, reducing 32769 to 32768 also works: the signed product
is 2,147,450,880. `sign_extend` checks a negative signed character too.

We use `Cop.classify_binarith` on the two operand types. For signed
addition, subtraction and multiplication we calculate in mathematical
integers (`Z`) and require the result to fit. For division, CompCert
already rejects zero divisors and signed `INT_MIN / -1`.
`quotient_range` proves why that suffices: division by 1 preserves
the operand, negation has just one troublesome input, and division
by a number of magnitude at least 2 makes the quotient small enough.

`exact_result` in [Arithmetic.v](mini/semantics/arithmetic/Arithmetic.v)
connects this rule to `Cop.sem_binary_operation`. Given a successful
supported integer operation satisfying its side condition, the signed
answer is exact, including division truncated towards zero. The
unsigned answer is the corresponding calculation modulo `Int.modulus`.
The proof checks the operand conversions, not just the result bits.
`checked_binary` applies this specification to every successfully
translated binary computation, including the values of both operands.
`wrap` therefore returns zero for `4294967295u + 1u`. This **differs**
from [chapter 11](11-portable.md)'s policy of also forbidding unsigned
wrap in size calculations. A defined operation can still be a bug in
a particular algorithm.

## 1A. Instrument the translation

Read `translate` and `body` alongside
[Checks.v](mini/semantics/arithmetic/Checks.v). Our target is a tiny
Gallina computation called a `plan`, not a patch to the compiler and
not C code to insert in the library. Translation specializes the plan
to the supplied values and memory. `Give` produces a value, `Stop`
has no answer, and `CheckSigned z next` requires `z` to fit before
the run can succeed. The two discarded additions give, schematically:

```text
CheckSigned 2147483647 (Give 7)
CheckSigned 2147483648 (Give 7)
```

The important line is in `bind`: sequencing past a check preserves
the check, even if the continuation ignores the value. Likewise
`hidden` cannot cancel its way out of `(2147483647 + 1) - 1`.
The intermediate result matters.

Now compare `0 && 4 / 0` with `1 && 4 / 0`. The first returns zero;
the second is rejected. The rule for `Eseqand` uses `Cop.bool_val`
on the left result and only demands the right computation when true.
`Econdition` similarly chooses one arm and applies the conditional's
result conversion. `selected` returns 4 despite the overflow in its
unselected arm. Checking every node indiscriminately would get these
examples wrong.

## 1B. Keep the tree; prove side conditions

`safe a v` is an inductive proposition on **Csyntax expressions**.
For a binary operation we need derivations for both operands, the
mathematical condition `side`, and the actual CompCert operator
equation. For a false `&&` we need the left derivation and its truth
test, not a derivation for the right operand. `returns_after` requires
a safe value even for an `Sdo` whose result nobody uses. We can build
these proofs directly, without constructing a plan.

For example, follow `guarded_correct` for `gated`:

```c
int gated(int x) { return x ? 12 / x : 0; }
```

Split on `Int.eq x Int.zero`. At zero, prove the
literal-zero case. Otherwise prove the division succeeds; its numerator
isn't `INT_MIN`. This is a proof for **every** argument word, not a
test at two values. `one_argument` allocates the actual stack slot,
binds the parameter, justifies its load and frees the slot. The final
memory is existential: allocation followed by release need not restore
the allocator's original state.

`increment_exact` goes the other way, computing with a symbolic argument.
The checked plan for `x + 1` succeeds with result `v` **iff**
`Int.signed x < Int.max_signed` and `v` is the expected machine sum.
`increment_correct` uses the bound to prove a CompCert function call
whose answer, read as signed, is mathematically `x + 1`.

## 1C. Validate a certificate

What could an untrusted producer send us instead of an inequality
proof? For each signed check it sends **one 32-bit word**. The
validator interprets the word as signed and compares it with the
required mathematical integer. It does **not** truncate the requirement
and compare two words. If the comparison succeeds, `Int.signed_range`
proves the bound. Conversely `Int.signed_repr` supplies a witness for
every in-range integer.

For `(4 + 2) * 3` the certificate is `[6; 18]`. Reversing it fails.
So does omitting the word for the discarded addition, adding a word
for the skipped division, or asking `suggest` to truncate the overflowing
sum and then presenting that word as evidence. `validate` consumes the
entire list. It verifies range claims, **not** a unique source identity:
different programs with the same obligations may use the same words.
The checker still computes the path and the arithmetic itself.

## Which implications did we prove?

For an arbitrary statement `s`, result type `t`, value `v`, environment
of argument words and CompCert memory, suppressing common arguments:

```text
run (body t s) = Some v                       (1A)
          iff    body_correct
returns t s v                                 (1B)
          iff    certificate_correct
exists c, validate (body t s) c = Some v      (1C)
```

`translate_correct` gives the expression-level equivalence.
`validator_correct` quantifies over **all plans**, not just the examples.
The equivalence with 1C says *some* certificate exists; a bad certificate
can fail for a perfectly good program.

The next arrow is **one way**. Given `realized` (the argument words are
actually present in the specified local slots), `residual` constructs
`Cstrategy.eval_expr` followed by `eval_simple_rvalue`. It proves that
the residual tree still has the original type, so surrounding operators
use the right conversions. `safe_execution` packages this as
`eval_expression`; `returns_execution` constructs `exec_stmt` with a
silent trace, unchanged body memory and the required return conversion.
`closed_call` and `one_argument` reach `Cstrategy.eval_funcall` for our
two function shapes. `raw_overflow` disproves the tempting converse:
successful CompCert execution does not imply our stricter property.

The `rejected` theorems show failure of 1A, impossibility of **any**
1C witness, and absence of a 1B derivation for **any** result.
Try changing `2147483646` to `2147483647` in `discarded` in a working
copy and replaying. The old `Example discarded` fails at the certificate
check even though `return 7` hasn't changed. The companion `overflow`
theorem checks the negative result on every ordinary replay. As a
control, replace the original sum with `2147483645 + 2` instead: the
tree changes but the same proof and certificate succeed. We checked
the first edit on x86-64 and the control on x86-32.

## What did each approach cost?

| Approach | Work per use | What must be maintained? |
|---|---|---|
| 1A | Construct the selected computation and compare two bounds per signed check. No certificate. | Translation, sequencing and their proof against the source rules. The simple `bind` can copy a long prefix repeatedly. |
| 1B | Prove the relevant cases and bounds. A symbolic lemma can cover all inputs without replaying a trace per call. | Source rules and proofs about paths, conversions and caller preconditions. |
| 1C | Same plan construction, plus a word per signed check and one signed equality per word. | A witness format and validator proof. No need to trust the producer. |

These are costs of **verification**, not runtime overhead in PCRE2.
For these local inequalities 1C doesn't save much: we already know how
to compare two bounds. Its advantage is the small, separate proof about
arbitrary evidence. For a loop invariant we'd first try 1B; a list of
words for one execution isn't a proof for every length.

Finally, this is a fragment: integer literals and casts, ordinary local
`int` reads, the four binary operations above, `&&`, `?:`, discarded
expressions and a final value return. Unsupported evaluated forms can
also fail. Rejection alone doesn't diagnose ISO C undefined behavior.
We rely on the typed export and CompCert's conversion choices; we don't
verify the parser/exporter, all casts for portability, 64-bit integer
arithmetic, all `Csem` evaluation orders, lowering to Clight, or the
converter by testing these functions. There are no new proof axioms
or admissions. `Print Assumptions` on the call theorems still includes
imported library assumptions and CompCert's abstract external-call
semantics, even though these calls make no external calls.
