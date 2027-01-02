# 10. Borrowing C semantics

[Contents](README.md) · [Previous: Operations](09-operations.md) · [Next: A portable machine](11-portable.md)

Consider just the first two lines of the body of `append`:

```c
if (n > limit - *used)
  return 0;
```

On paper this is a comparison of three numbers. In C, before the
comparison can make sense we must read a pointer, dereference it,
obtain a suitably typed value, subtract at the right width and use
an **unsigned** comparison. Then the return must prevent the rest
of the function from running. What would it mean to prove *that*?

We'll use two related, existing semantics. The runnable files are
[check.py](mini/semantics/check.py), [ClightReject.v](mini/semantics/ClightReject.v)
and [ProofCert.lean](mini/semantics/ProofCert.lean). The external
projects are not copied into PCRE2.

## Replaying this chapter

Start with [chapter 9](09-operations.md)'s environment. The following
is a Linux example; choose a fresh directory outside PCRE2. Use the
upstream prover binaries on `PATH`, including `lake` from the same
Lean release. Have GCC multilib, make, OCaml, findlib, Menhir and its
OCaml development library, and Rust/Cargo available. The first build,
especially the Rocq one, is much more work than a replay.

Check the [CompCert licence](https://github.com/AbsInt/CompCert/blob/v3.18/LICENSE)
before using it. This is an educational evaluation. The distribution
has non-commercial restrictions; the list of dual-licensed files is
not the whole distribution. [ProofCert's licensing](https://github.com/facebookresearch/proofcert/tree/554a8664e47b9158d5d90c620e6452575683d1b0#license)
is different (LGPL and Apache components).

```sh
base=$(mktemp -d)
export COMPCERT32="$base/cc32" COMPCERT64="$base/cc64"
export PROOFCERT="$base/proofcert"
export CLANG=/usr/bin/clang
check=maint/formal-verification/mini/semantics/check.py

git clone --depth 1 --branch v3.18 https://github.com/AbsInt/CompCert.git "$COMPCERT64"
git clone --local "$COMPCERT64" "$COMPCERT32"
build_cc () (
  cd "$1" &&
  ./configure -ignore-rocq-version -clightgen "$2" &&
  make -j2 depend &&
  make -j2 ccomp clightgen cfrontend/ClightBigstep.vo
)
build_cc "$COMPCERT64" x86_64-linux
build_cc "$COMPCERT32" x86_32-linux
python3 "$check" compcert
```

The tag resolves to `14d616046360a0b2611ebdfc2f98368af402e1f7`.
Confusingly its `VERSION` file and `ccomp -version` say **3.17**.
Record the commit. We tried the experimental version override this
time: the configure script's supported range stops at Rocq 9.2.
The tool sources needed no local changes on 9.3.1. Expect deprecation
warnings, including `From Coq` in generated files. The two builds
have different Rocq definitions, not just different command-line
switches at replay time. Keep their load paths separate. We run
`ccomp` only as an interpreter, not as a producer of machine code.
The explicit `ClightBigstep.vo` target is for [chapter 14](14-execution.md).

```sh
git clone https://github.com/facebookresearch/proofcert.git "$PROOFCERT"
git -C "$PROOFCERT" checkout --detach 554a8664e47b9158d5d90c620e6452575683d1b0
(cd "$PROOFCERT/compcert-port/tools/csyntax2sexp-rs" && cargo build --locked --release)
(cd "$PROOFCERT/verifier" &&
  LEAN_NUM_THREADS=2 lake build SafeCompCert.CsemDirect.Exec.Run CompCert.Driver.Load)
python3 "$check" proofcert
python3 "$check" all --export "$base/replay"
```

ProofCert pins Lean 4.35.0. We put the standalone 4.37.1 distribution
before any Elan shims and built the modules above, **not** the entire
verification suite. Check `lake env lean --version` from `verifier`
if results differ. This path targets Linux x86-64 only. Asking GCC
for 32-bit `size_t` while loading those declarations into an LP64
semantics would not give a valid second experiment.

## First obstacle: a declaration we never use

The Rust exporter rejected our first `.i` file: `unsupported type
'long double'`. There is no floating point in the converter. There
*is* a system header brought in by `pcre2.h` with unrelated declarations.

The runner preprocesses with GCC `-std=c11 -E -P -DPCRE2_STATIC`, the selected
`-m32` or `-m64` and the real code-unit-width macro. It retains
`size_t`, the unsigned fixed-width typedef chains and PCRE2 character
and pointer aliases, then **everything** after the exact preprocessed
public header prefix, including all four definitions. Finally
it appends `main`. For example, inspect `mini64x8.i`:

```c
typedef long unsigned int size_t;
/* ... unsigned character typedefs ... */
typedef uint8_t PCRE2_UCHAR8;
/* ... */
typedef const PCRE2_UCHAR8 *PCRE2_SPTR8;
```

Neither stock tool is asked to parse just a handwritten substitute
for `append`. But this is a Linux/GCC-specific **trusted slice**, not
a verified dependency analysis. Inspect it on a new system. A future
pragma affecting layout, for example, could matter even though no
function mentions its name. The Clang route reads the full headers.

## Rocq: two different ways to use CompCert

`ccomp -interp` uses the extracted
[Cexec](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Cexec.v)
interpreter. The [driver](https://github.com/AbsInt/CompCert/blob/v3.18/driver/Interp.ml)
defaults to taking the first successor. We require termination with
exit code zero. This runs the caller, two passes, array accesses,
argument passing and the checks on the results. It is **not** a
Rocq proof term for each run, nor a search of every evaluation order.

`clightgen -normalize` gives a second, quite different artifact:
Rocq definitions. Clight separates side effects from expressions.
Here is the start of `fn_body` in the generated 64-bit `f_append`,
with the outer sequence omitted:

```coq
Ssequence
  (Sset _t'4 (Ederef (Etempvar _used (tptr tulong)) tulong))
  (Sifthenelse (Ebinop Ogt (Etempvar _n tulong)
      (Ebinop Osub (Etempvar _limit tulong)
        (Etempvar _t'4 tulong) tulong) tint)
    (Sreturn (Some (Econst_int (Int.repr 0) tint)))
    Sskip)
```

`_t'4` holds the value fetched through `used`. The load is now
visible as a separate statement. We append our theorem to this
file, then `rocq compile` it using that build's `_CoqProject`.
The conclusion refers to **`fn_body f_append`**, not a second
definition copied from this page.

Write `u`, `lim`, `n` for machine words and `U` for their unsigned
mathematical values. The hypotheses say:

1. The temporary environment binds `_used` to a block and offset,
   `_limit` and `_n` to the given words.
2. `Mem.loadv sizeChunk m (Vptr b ofs) = Some (sizeVal u)`. This is
   stronger than saying the address is non-null. It requires a
   successful load of the right value, not an undefined value.
3. `U(u) <= U(lim)` and `U(lim) < U(u) + U(n)`. That last addition
   takes place in mathematics, **not** in a wrapping C word.

The conclusion, slightly reformatted:

```coq
exec_stmt function_entry2 ge e le m (fn_body f_append)
  E0 (PTree.set _t'4 (sizeVal u) le) m
  (Out_return (Some (Vint Int.zero, tint)))
```

Read left to right: start in local environments `e`, `le` and memory
`m`; execute this statement; obtain an empty event trace, a changed
temporary environment, **the same memory `m`**, and an explicit return
of integer zero. `function_entry2` selects parameters-as-temporaries.
This is a terminating **body derivation** under those bindings, not
a proof that every caller establishes them. We need no premise about
reading `text` or writing `buffer`: the derivation never does either.

How do we construct it? The arithmetic heart is

```coq
assert (Hcmp : Word.ltu (Word.sub lim u) n = true).
{ unfold Word.ltu, Word.sub.
  rewrite Word.unsigned_repr; [destruct (zlt _ _); lia |].
  pose proof (Word.unsigned_range_2 lim).
  pose proof (Word.unsigned_range_2 u). lia. }
```

`Word` is `Int` or `Int64`; the load is `Mint32` or `Mint64`.
`unsigned_repr` cancels converting a mathematical difference into a
word and back **only after** we prove the difference lies in range.
The precondition rules out a negative result; the word bounds rule
out too large a result. `lia` solves the resulting linear inequalities.
If `u` were larger than the limit, the tempting cancellation would
be wrong.

The rest uses [Clight's expression rules](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Clight.v)
and [terminating statement rules](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/ClightBigstep.v).
`exec_Sseq_1` connects the load to the test. `exec_Sifthenelse`
selects the return. `exec_Sseq_2` propagates that non-normal outcome
past the **entire remaining loop and update**. This is how a proof
can cover the body without proving anything about the copy loop on
this path. It also explains why we have not proved the success path.

## Lean: from a successful computation to a trace

ProofCert's Rust front end exports Csyntax as an s-expression.
`CompCert.Load.loadString` turns this into a program. Instead of
calling a native version of our function, [the driver](mini/semantics/ProofCert.lean)
asks an executable strategy to reduce that program:

```lean
def zeroStatus : Val → Bool
  | .Vint x => x == 0
  | _ => false

-- In main, after loading:
let ok := checkMainReturns noExt loaded.prog 100000 zeroStatus
```

`noExt` never supplies an external result. The 100,000 is **fuel**:
a budget for searching for a return, not a theorem about running time.
An unsupported call, an exhausted budget and a wrong return can all
prevent success. Do not diagnose undefined behavior merely from `false`.

Why choose this operation instead of writing an evaluator for their
syntax? Because [the upstream theorem](https://github.com/facebookresearch/proofcert/blob/554a8664e47b9158d5d90c620e6452575683d1b0/verifier/SafeCompCert/CsemDirect/Exec/Run.lean)
already connects the computation to Csem. Our `checkedTrace`
specializes `mainReturns_of_check (noExt_sound S) ok`. It says:

```text
if the check of program p is true,
there exist an initial state, trace, return value and final memory
such that Csem reaches a return to Kstop and zeroStatus holds.
```

Lean checks this implication for any `p`. The **premise** for our
particular file is evaluated by `lean --run`, not supplied as a
kernel-checked proof of a closed equality. And the conclusion is
existential. One returning evaluation cannot tell us that every
allowed evaluation is safe, still less that every input terminates.
We didn't use ProofCert's full weakest-precondition machinery here.
These are limitations of this experiment, not impossibility results
about Lean.

Neither stock route proves that the characters on disk were parsed
correctly. Nor are the Clight theorem and the interpreter log two
halves of a single composed proof. They answer different questions
about related representations of the same input.
