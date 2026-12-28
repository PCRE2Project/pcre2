# 11. A portable C machine

[Contents](README.md) · [Previous: Borrowing C semantics](10-borrowed.md) · [Next: Comparison](12-comparison.md)

What is the address of `text[3]`? Our answer is **cell 3 of the
scratch object**. There is no number you can add to the address of
`pattern` to get there. There isn't even a question of which array
comes first in memory.

This chapter defines a small language for computations we are willing
to write in C. It is not a proposal to define ISO C from scratch. We
want to find out what we would have to maintain if we took that
responsibility for a deliberately limited subset.

## From a Clang tree to a program

Open [lower.py](mini/semantics/lower.py). The front end asks Clang
to parse and type-check the real translation unit, including headers,
with `-fsyntax-only -Xclang -ast-dump=json`. It does not examine
assembly or optimized LLVM IR. Looking at source operations matters:
we don't want an optimizer to have assumed away the very behavior
we want to check.

For example, the essential shape of `pattern[i++]` is:

```text
ImplicitCastExpr LValueToRValue       read the selected cell
  ArraySubscriptExpr
    ImplicitCastExpr LValueToRValue   read the pointer parameter
      DeclRefExpr pattern
    UnaryOperator ++ postfix
      DeclRefExpr i
```

Clang gives references the identity of their **declaration**. `i`
in `scan` and `i` in `append` have different identities. The Python
code assigns consecutive local slots to the parameters and local
declarations of each function. The identities need not be stable
from one Clang run to the next. Only the links within a run matter.

Our intermediate language is a list of stack instructions. The
translator emits `fetch` for the pointer, `post` for the index and
`load` for the read. Follow the state with `i = 1` and input `a?.`:

| Instruction | Operand stack, top at left | Local `i` |
|---|---|---:|
| before | empty | 1 |
| `fetch` the pattern slot | `ptr src` | 1 |
| `post` the index slot | `num 1`, `ptr src` | 2 |
| `load` | `num 63` | 2 |

The updated index and the index used for the load are different.
The machine checks the increment and the access separately. A
translation that incremented first and used 2 would see a dot.

A `while` records the current instruction index, emits its condition
and a conditional jump, translates its body, jumps back and patches
the exit address. A `for` adds initialization and a step. `||` must
jump over its right operand when the left is true. An ordinary binary
instruction that evaluated both operands could introduce an invalid
read, even if it produced the right Boolean answer on all defined
operands. Direct calls go only to already translated definitions.
`invoke` takes the arguments off the stack, reverses them into
parameter order and saves the caller's locals, remaining stack and
return address. A nested `ret` restores those and pushes the result.
The **heap is shared**. Restoring it too would quietly undo every
store made by the helper.

With the Clang version used here there are 473 instructions. The
entry points are 0 (`fragment`), 243 (`append`), 288 (`scan`) and
408 (`pcre2_mini_convert`). These numbers are observations, not an
input to the importer. A symbolic proof does care about the steps
*within* `append`; we'll see the cost of that decision shortly.

## What does it mean to execute an instruction?

Compare [Machine.lean](mini/semantics/Machine.lean) and
[Machine.v](mini/semantics/Machine.v). These are two implementations,
not one extracted from the other. Here is the essence of the Lean
types, with derivations omitted:

```lean
inductive Block where
  | src | dst | count | offset | temp | null
inductive Value where
  | num (n : Nat) | ptr (b : Block) | unset
abbrev Heap := Block → List (Option Nat)
```

```text
    wrapper               scan                     append
   result_length ---->   used ------------------> used -----+
   buffer ----------->   buffer (or null) ------> buffer    |
                         text ------------------> text      |
                           |                                |
                           v                                v
  heap:  src      dst     temp                          count    offset
         input    output  [92,65,?, ?, ?]                 [0]      [0]
```

Here `?` means **not initialized**, not zero. `fragment(START,...)`
writes two cells, not five. Copying the third cell before it has ever
been written fails. If it still holds an initialized value from an
earlier token, reading it need not fail! An initialization theorem
cannot replace the theorem that we copy the **right prefix**.

Blocks are opaque names; an access supplies a separate index in
units. Only base pointers are values. The specimen never has to save
an interior or one-past pointer. A size cell is a one-element list.
The initial heap supplies disjoint blocks, not a proof that real
callers respect the C contract. `null` has no accessible cell, and
`src` is read-only. Storage for locals is in a separate frame, since
we never take the address of a scalar local in these four functions.
The only local array has five elements. Entering its declaration
resets `temp` to five uninitialized cells, including on the second
call to `scan`. Lowering rejects nested scratch owners; this is not
a general allocator or a model of escaping stack addresses.

Here is the actual Lean write operation:

```lean
def writeCell (h : Heap) (b : Block) (i x : Nat) : Option Heap :=
  if b = .src ∨ b = .null ∨ i ≥ (h b).length then none
  else some (fun a => if a = b then (h b).set i (some x) else h a)
```

The outer `Option` answers "was the operation allowed?" The inner
`some x` answers "is this cell now initialized, and to what?" The
function expression builds a *new* heap. It maps every other block
to exactly its old contents. Rocq uses `N` (binary naturals) for
data including `SIZE_MAX`, `nat` for list positions and fuel, and a
recursive `replaceAt` for list update.

Both `write_law` proofs say, for **any** successful such write:

```text
b is neither src nor null, and i was in bounds;
reading (b,i) now gives x;
for every a,j with a != b OR j != i, reading (a,j) is unchanged.
```

The last line is a *frame property*. The `OR` matters: cells of the
same array at a different index must be protected too. In Rocq we
prove the list lemma by induction and then split on block equality.
Lean already has library facts for looking up an updated list; we
split on block equality and simplify. Neither theorem says a
particular program always manages to make a successful write.

## The part of C we deliberately made stricter

There are three different kinds of bounds:

* `fits` checks that a nonnegative value fits its conversion target.
  Clang exposes promotions and conversions as implicit casts. The
  importer checks the desugared unit and size types of the specimen,
  and translates `sizeof(PCRE2_UCHAR)` to 1, 2 or 4. No UTF decoding.
* `plus` and `post` check against the selected `SIZE_MAX`, `minus`
  rejects underflow and division rejects a zero divisor. For example,
  32-bit `4294967295 + 1` fails instead of producing zero. ISO C
  **defines** unsigned wrap; we don't want to rely on it. On a path
  that does not wrap the mathematical and unsigned answers agree.
* Loads and stores check object bounds separately. A perfectly
  representable index need not be valid for this object.

This is why `num` alone is not a machine integer type. Its meaning
depends on the checks inserted by the translator and the input
contract. Memory holds *values*, not byte representations. No model
of padding, endianness, alignment faults, overlapping byte stores,
effective type or pointer-to-integer casts is hiding in `writeCell`.
It would be incorrect to import arbitrary C by simply erasing all
those distinctions.

We also choose an evaluation order. The translator restricts effects
in ordinary binary operands, call arguments and stores; the specimen's
side-effecting subscript has a simple pointer base. We haven't proved
an order-independence theorem or built a complete C undefined-behavior
detector. Clang diagnostics, AST shape checks and inspection of this
subset are part of the trust boundary. A new feature such as a
pointer-valued return needs a design review, not another case saying
"ignore this cast".

## From examples to symbolic execution

`run` looks up the next instruction, advances the program counter
and calls `step`. A top-level `ret` with a numeric result and no
caller finishes. Invalid instructions, bad accesses, a fallthrough
trap or exhausted fuel do **not** give a successful answer.
`checkRun` gives each example 10,000 steps. Rocq checks a closed
equality with `vm_compute; reflexivity`. Lean's `#guard` evaluates
a Boolean; it isn't a saved theorem about that run.

What if we leave the input numbers as variables? Here are the first
ten generated instructions of `append` (PCs relative to its entry):

```text
 0  fetch 4       n
 1  fetch 1       limit
 2  fetch 2       pointer to count
 3  push 0        cell index
 4  load          u = *used
 5  minus         limit - u
 6  greater       n > limit - u
 7  jz +10        if false, go to instruction 10, skipping the return
 8  push 0
 9  ret
```

`+10` denotes entry plus ten, **not** a relative displacement from
the jump. The actual instruction contains an absolute index. The
proofs in [Append.lean](mini/semantics/Append.lean) and
[Append.v](mini/semantics/Append.v) use `program`, the **whole
generated instruction list**, and the generated entry position.
`atAppend` supplies the five parameters and one unset loop local.
`counted rest u` gives `count` the single initialized cell `u` and
uses the arbitrary heap `rest` everywhere else.

The trick is to compute until computation gets stuck for a good
reason. After five instructions we have `u`, `lim`, `n` on the
stack. Can we subtract? With variables we can't compute the answer.
We can **prove** it. In Lean:

```lean
have sub : step mx .minus (here 6 [.num u, .num lim, .num n]) =
    some (here 6 [.num (lim-u), .num n]) := by
  simp [here, atAppend, step, binary, valid]
```

`here 6` because dispatch already advanced the counter. `valid` is
`u ≤ lim`. In Rocq, `apply N.leb_le in valid` turns the inequality
into an equality of Booleans. `rewrite valid` then unlocks the same
stalled computation. In both, `change` asks the prover to confirm
that the original goal reduces to this point. It does **not** assert
an unproved correspondence to a manually copied prefix.

`append_guard` packages the first seven steps for arbitrary remaining
fuel. We use it twice:

| Hypotheses | Consequence for this program |
|---|---|
| `u ≤ lim` and `lim < u+n` | With 10 steps, return 0 and leave the entire heap unchanged. Buffer block arbitrary. |
| `u+n ≤ lim ≤ mx`, null buffer | With 22 steps, return 1 and replace only `count` with `u+n`. |

The second proof skips the copy loop, proves the checked addition
succeeds and reduces the actual store. Rocq expresses the new heap
as `counted (counted rest u) (u+n)`; Lean simplifies the overwritten
cell by function extensionality. Look up any block and these say the
same thing. There is no assumption about the contents of `text`:
neither path reads it.

These are genuine termination results **for these paths**. The
budgets are witnesses, not bounds on the input numbers. Put
`u = lim = mx` and `n = 1`: the rejection theorem still works; at
no point does the program compute the unrepresentable sum. Put
`u = mx-1` and `n = 1` with the same limit: the query theorem permits
the exact fit. Both answers follow without allocating a giant buffer.

One can see the maintenance problem too. Insert a harmless statement
in the middle of this proof and instruction counts can change. The
next improvement is to prove a rule for a basic block ending in a
branch, with a symbolic continuation, rather than carrying offsets
through the whole proof. A more general importer has exposed the
next bottleneck instead of magically removing it.
