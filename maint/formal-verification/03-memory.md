# 3. From lists to C memory

[Contents](README.md) · [Previous: Translation](02-translation.md) · [Next: Strategy](04-strategy.md)

The list printer has unlimited paper. The C printer has a cursor, an
end pointer and a counter. Why keep all three? Consider the last two
writes of `a?.` when we have only 15 slots.

```text
                    slot 13   slot 14   one past
before 'z'             \        ?           |     count 14
                                ^
after 'z'              \        z           |     count 15
                                            ^
after attempted zero   \        z           |     count 16
                                            ^
```

The cursor cannot distinguish the last two states. The count can.
Here is the whole body of `convert_glob_write`:

```c
out->output_size++;

if (out->output < out->output_end)
  *out->output++ = chr;
```

We will model these lines three ways. First forget the addresses, then
restore machine-sized arithmetic, then restore C objects.

## 1. An invariant for an arbitrary stream

Imagine an extra variable `E` recording **every requested unit**,
even those not stored. This is a *ghost variable*: a proof device,
not additional work for the library. Let `C` be the capacity, `k` the
counter, `p` the cursor's index and `B` the array. Write `take(C,E)`
for the first at most `C` elements of `E`.

```text
I(E, k, p, B) :=
    k = |E|
    p = min(k, C)
    B[0:p] = take(C, E)
    slots p through C-1 have not been changed
```

The last line does not require reading uninitialized storage. It says
which locations have not been written. Initially `E` is empty and both
numbers are zero. Suppose `I` holds and append `x` to `E`:

* If `p < C`, then `k = p`. The store at `p` extends exactly the
  prefix we need, the cursor advances and both numbers become `k+1`.
* Otherwise `p = C` and `k ≥ C`. Adding `x` does not change `take(C,E)`.
  No store is needed. Incrementing only the count restores `I`.

That is an induction on the number of requests, independent of which
glob caused them. At the end `E = T(g) ++ [0]` **if** the converter
issued the right requests. Thus `k = p` iff `C ≥ L+1`. This explains
both the real pass's subtraction and why the dummy pass ignores it.
The frame and prefix clauses matter: a writer storing `!` for every
unit would pass the numerical test.

### Ask a solver to check the numerical step

An SMT solver decides satisfiability of logical constraints using
theories such as integers and arrays. Rather than invent a particular
input, ask whether there **exists** a state satisfying the invariant
before the step and violating it afterwards. Save as `step.smt2` and run
`z3 step.smt2` (Z3 4.8.12).

```smt2
(set-logic QF_LIA)
(declare-const C Int)
(declare-const k Int)
(declare-const p Int)
(define-fun smaller ((a Int) (b Int)) Int (ite (< a b) a b))
(assert (and (>= C 0) (>= k 0) (= p (smaller k C))))
(define-fun next () Int (ite (< p C) (+ p 1) p))
(check-sat)
(push)
(assert (not (= next (smaller (+ k 1) C))))
(check-sat)
(pop)
(assert (not (= (= k p) (>= C k))))
(check-sat)
```

Expect `sat`, `unsat`, `unsat`. The first check guards against an
impossible starting condition: from a contradiction we could "prove"
anything. `push` and `pop` isolate the step from the final equivalence.
`ite` means if-then-else. There is no bound on `k`. We supplied the
induction argument and the initial state; Z3 checked two implications,
not the induction, memory contents or C code. `unknown` or a timeout
would prove neither side.

### Now change the arithmetic

Use eight bits **for the count**, purely to make the arithmetic easy to
see. This is not what the 8-bit PCRE2 library means: its `PCRE2_SIZE`
is `size_t`, not `uint8_t`. Save as `wrap.smt2` and run `z3 wrap.smt2`.

```smt2
(set-logic QF_BV)
(declare-const k (_ BitVec 8))
(define-fun next () (_ BitVec 8) (bvadd k #x01))
(assert (not (bvugt next k)))
(check-sat)
(get-value (k next))
(assert (bvult k #xff))
(check-sat)
```

The first answer is `sat`: `k = #xff` and `next = #x00`. With the extra
precondition the answer is `unsat`. Unsigned wrap is defined C behavior
here, but the mathematical postcondition is false. This is an example
of why "no undefined behavior" is not the same as "computes the answer".

For our fragment let `M = SIZE_MAX`. A sufficient precondition from
chapter 2 is `n ≤ (M - 9) / 4`, using integer division. This form can
itself be evaluated without first multiplying a possibly huge length.
It bounds **every** count because requests only accumulate. It does
not settle pointer subtraction: even within one array, the difference
used by the success check must fit `ptrdiff_t`. Require that separately,
for example by bounding the number of stored units by `PTRDIFF_MAX`.

## 2. The less obvious writer

`convert_glob_write_str` caches the fields in locals. Its core is:

```c
do
{
  output_size++;

  if (output < output_end)
    *output++ = *out_str++;
} while (--length != 0);
```

Is it equivalent to requesting each unit of a fixed string `S` in
turn? The source pointer advances only on a successful store. For the
`[^` part of `[^/]`, give it one free slot. It stores `[`, leaves
`out_str` pointing at `^`, and finishes without reading `^`.

Let `m` be the initial length, `f` the initial free space and `i` the
iterations completed. At entry to the body use:

```text
0 ≤ i < m,   length = m - i,   output_size = initial_count + i
output  = initial_output + min(i, f)
out_str = initial_source + min(i, f)
newly stored sequence = take(min(i, f), S)
```

If a store is possible, `i < f`, so the source really is at `S[i]`.
Otherwise no future iteration can store either. This proves the same
observable effect as `m` single requests, despite different source
pointer behavior. Use `length` as a **variant**: a natural number
strictly decreasing on each trip back to the body. The entry condition
`1 ≤ m ≤ 8` matters because this is a `do` loop and the scratch array
has eight elements. Require its first `m` elements initialized, storage
disjoint from the destination, and room in the counter for `m` more.

For `a?.` the calls use lengths 4 (`(?s)`), 2 (`\A`), 2 (`[^`) and
2 (`\z`).
The wildcard's separator and closing bracket go through single writes.
At larger scope, `convert_glob_print_commit` fills all eight scratch
slots and emits its closing parenthesis separately. A proof for length
strictly less than eight would not compose with that caller.

## 3. Put the C objects back

Now use **abstract interpretation**. Instead of executing the program
once for each possible byte, Frama-C's Eva can represent a set of byte
values by an interval. The approximation must include all possible
executions under the harness assumptions. A proven assertion holds for
the whole set. An alarm may indicate lost precision; it is not by itself
a concrete failing execution.

Save the next two blocks as `types.h` and `driver.h`. We use a small
8-bit translation environment, not all the headers and macros of a
configured build. The struct and function themselves will come directly
from [the source](../../src/pcre2_convert.c).

```c
#include <stddef.h>
#include <stdint.h>
#include "__fc_builtin.h"
typedef uint8_t PCRE2_UCHAR;
typedef const PCRE2_UCHAR *PCRE2_SPTR;
typedef size_t PCRE2_SIZE;
```

```c
int main(void)
{
  PCRE2_UCHAR b[15] = {0};
  pcre2_output_context w = {b + 14, b + 15, 14, {0}};
  PCRE2_UCHAR x = Frama_C_interval(0, 255);
  convert_glob_write(&w, 122);
  //@ assert w.output == b + 15 && w.output_size == 15;
  //@ assert b[14] == 122;
  convert_glob_write(&w, x);
  //@ assert w.output == b + 15 && w.output_size == 16;
  //@ assert b[14] == 122 && b[13] == 0;
  return 0;
}
```

From the repository root, set `work` to the directory with these
files. The extraction stops at the closing brace of the first writer.
Inspect `writer.c` before analysis, especially after a source change.

```sh
{
  cat "$work/types.h"
  sed -n '/^typedef struct pcre2_output_context {/,/^}/p;
          /^convert_glob_write(/,/^}/p' src/pcre2_convert.c |
    sed '/^convert_glob_write(/i static void'
  cat "$work/driver.h"
} > "$work/writer.c"
frama-c -eva -machdep x86_64 "$work/writer.c"
```

With Frama-C 25.0-beta (Manganese), look for four valid assertions and
no Eva alarms. Do not rely on the exit status alone. The first store
is a fixed `z`. The **second**, attempted when full, ranges over all
bytes including zero. The zeros before slot 14 deliberately stand in
for an arbitrary-looking but **fixed** prefix. We have not proved that
the helper preserves every prefix or works for all capacities. Nor have
we checked the caller that constructs `w`. Compare this with the SMT
proof: it covered all capacities but could not even express `b[14]`.

### Beyond a harness: a deductive contract

For an arbitrary caller, use **weakest preconditions**. Work backwards
from what must be true after a statement. For `count++` to establish
`count ≤ M` *without wrapping*, the old count must be strictly below
`M`. For `*p++ = x`, we need permission to store at the old `p` and
permission to form its successor, but not to dereference the successor.

Here is an ACSL contract sketch for the **non-full case only**, to place
before `static void convert_glob_write(...)`. It is an exercise, not a
reported Frama-C WP result. `\old` reads the entry state; `assigns` is
the frame. In a configured proof supply the appropriate `SIZE_MAX`.

```acsl
/*@
  requires \valid(out);
  requires out->output_size < SIZE_MAX;
  requires \valid(out->output);
  requires \separated(out, out->output);
  requires \base_addr(out->output) == \base_addr(out->output_end);
  requires out->output < out->output_end;
  assigns out->output_size, out->output, *out->output;
  ensures out->output_size == \old(out->output_size) + 1;
  ensures out->output == \old(out->output) + 1;
  ensures *\old(out->output) == chr;
*/
```

For a full proof, make the object assumptions precise: initialized
fields, one live array with valid bounds and `output_end` at its
advertised limit (possibly one past), and the entire destination
separated from the context. Equal allocation bases alone are not an
ISO C proof about subarrays. Add a second behavior for equality with
the end, permitting **only** the count to change. Do not require
`\valid(out->output)` there: that would exclude exactly the one-past
case. Ask WP for runtime-error obligations as well as postconditions
(`-wp -wp-rte`), inspect which checks are generated, and account
separately for arithmetic requirements such as no unsigned wrap.

**Exercise.** Why not require `out->output_size <= capacity` on every
helper entry?

**Solution.** A full buffer still accepts logical requests. After one
such request the counter exceeds capacity, and the next call would
violate the proposed precondition. A useful invariant must be true
initially **and preserved** by every step.
