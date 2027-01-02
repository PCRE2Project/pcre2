# 9. Importing operations, not spellings

[Contents](README.md) · [Previous: Results](08-results.md) · [Next: Borrowing C semantics](10-borrowed.md)

Rename the loop variable in `append` from `i` to `j`, including its
uses. Did we change the result of the function? No. Can we still prove
the result? With the chapter 6 importer we cannot even **ask**. It
expects the next tokens to be `for ( size_t i`.

Now change `return 0` on overflow to `return 1`. This time we want a
proof to break. Ideally it breaks because the result is **wrong**, not
because a character in the source changed.

That distinction motivated the next experiment. The request was to
concentrate on Rocq and Lean 4; try an existing C semantics and a small
one of our own in each; reuse a parser; prefer a disciplined, portable C
subset when practical. Keep [the same C](../../src/pcre2_mini_convert.c)
as the input. No rewriting the algorithm in a verification language
and then switching the project to maintain that instead. No need to
prove anything about a compiler back end.

The preference for portable C is substantive. If we can prove the
function using only the identity, extent and contents of each object,
we learn something useful about its portability. Proving that it works
because a pointer happens to be a particular integer would teach us
something quite different. But an abstraction can also hide an error.
So we want the concrete and abstract approaches **side by side**.

## The new experiment

```text
                pcre2_mini_convert.c + pcre2.h.generic
                        /                     \
           GCC preprocessing             Clang -ast-dump=json
           type slice + main                      |
             /           \                  lower.py (ours)
       CompCert        ProofCert             /          \
       C interpreter   Rust exporter     list op       List Op
       + Clight        + Lean Csem       Rocq VM       Lean VM
             \            |                  |            /
               same examples, different proof obligations
```

Here "VM" means a small mathematical machine, not the Rocq evaluator
that we sometimes use to compute its answers. Each arrow deserves a
question: **who checks that this translation preserves the meaning
of its input?** A parser and a type checker eliminate much drudgery,
but don't, by themselves, answer that question.

We chose one established semantics per prover, not two unrelated
semantics per prover. Neither prover specifies C officially. CompCert
gives us Rocq definitions for values, memory, expressions and whole
programs, plus an interpreter and a Clight exporter. VST is an
excellent candidate for reasoning about ownership on top of Clight;
it would not supply a second independent account of what a Clight
load does. ProofCert provides a working Lean port of CompCert Csem
with an executable strategy. That common ancestry makes comparisons
more controlled, but agreement less independent. The other pair
shares a front end **we** can change, and deliberately does less.

## Start with the portable pair

Use the [chapter 6 prover installations](06-import.md), Python 3,
Clang with headers for both `-m32` and `-m64`, and Linux x86 multilib
development headers. We used Clang 18.1.3, GCC 13.3, Rocq 9.3.1 with
Stdlib 9.2.0, and Lean 4.37.1. No 32-bit executable has to run here.
From the repository root:

```sh
check=maint/formal-verification/mini/semantics/check.py
export CLANG=/usr/bin/clang
python3 "$check" rocq
python3 "$check" lean --export /tmp/mini-lean
```

Use a **new** directory for `--export`; omit it for automatic cleanup.
`CLANG` defaults to `clang`. Be careful: putting a Lean distribution
first on `PATH` can select its bundled Clang instead of the system
compiler. Here that produced a missing `limits.h` on the 32-bit import.
Check `clang -print-resource-dir` before debugging your proof!

The [driver](mini/semantics/check.py) runs a fresh front end and
checker for every layout. A nonzero exit, unsupported operation,
unproved theorem or failed example stops the run. In the exported
`Run32x8.lean`, look for `def program`, `def appendPC`, and the
`#guard` commands. Try changing a number in the expected output and
running `lean Run32x8.lean` there. Then regenerate from source.
Generated files are for inspection, not a second copy to maintain.
[Chapter 10](10-borrowed.md) gives the additional setup for `compcert`,
`proofcert` and `all`.

## What exactly is compared?

`examples` is a little independent table, **not** another converter.
For example, one row expects

```python
yield "pcre2_mini_convert", [63], 8, 3, 8, 1, [99] * 8
```

Read it aloud. Question mark becomes `\A[^/]\z`, eight units. A
capacity of eight is **too small**: we owe a terminator. Return
`PCRE2_MINI_SHORT` (3), report eight units and input offset one, and leave
all eight old values alone. This catches the difference between `<`
and `<=` even when no test ever reads outside an allocated array.

| Input, as glob text unless in brackets | Mode | What we expect |
|---|---|---|
| empty | write | `\A\z`, zero, untouched spare cell |
| `a?.` | write | `\Aa[^/]\.\z`, zero, spare cell |
| `\**` | write | `\A\*[^/]*\z`, zero, spare cell |
| `+` | write | `\A\+\z`, zero, spare cell |
| `[0, largest unit]` | exact fit | both data units preserved between anchors, then zero |
| `?` | null buffer | length 8, no output access required |
| empty | non-null, capacity 0 | short, length 4, offset 0 |
| `?` | capacity 8 | short, length 8, offset 1 |
| star then backslash | capacity 1 | escape error **before** short, length 0, offset 1 |
| empty, **call `scan` directly** | null buffer, limit 0 | overflow at opening anchor, used 0, offset 0 |

The last row is different on purpose. A realistic `SIZE_MAX` makes
overflow hard to reach with a tiny input. We don't change `SIZE_MAX`
or pretend that inputs billions of units long were tested. The helper
already takes a limit. Use it. [Chapter 12](12-comparison.md) records
the mistake that led us to add this row.

The stock routes get a generated, self-checking C `main` with these
calls, ordinary arrays and no library calls. Each failure returns the
one-based row number. The portable machines start at the selected
function with an equivalent argument frame. Both check status, both
size cells, input contents and the output including any spare cell.
There are differences worth knowing: C needs a real object for the
non-null zero-capacity case, so the harness provides one sentinel
cell; the portable destination has extent zero. Comparing final
values cannot by itself rule out a temporary write and restoration.

This is already a better experiment than replaying a set of token
checks. It is still finite. In the next two chapters we'll take
**one branch**, leave the input numbers unspecified, and see what
it takes to get a theorem instead.
