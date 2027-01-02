# C11 verification of PCRE2

Verified source: `src/pcre2_mini_convert.c`

This is the live allowlist, **not** a claim that the whole library is
verified. The [source gate](formal-verification/mini/semantics/scopes.py)
checks this line against the actual input to the proof driver. To add a
file, extend the driver, its contracts, the checks below and this list
together. An empty list, an extra entry or a stale generic header fails.
The [tutorial](formal-verification/README.md) records how we got here;
this document takes precedence over the historical experiments.

The [converter](../src/pcre2_mini_convert.c) is now built and exported
by the library, not copied into the proofs. Its experimental, undocumented
entry point uses [pcre2.h](../src/pcre2.h.in) and the normal width suffixes.
It is not the production `pcre2_pattern_convert`. Its contract and grammar
are in the C file. We want the exact recursive transformation, including
quoting, error precedence, lengths, offsets, termination and the caller's
untouched memory. We do **not** claim a proof about executing the resulting
regex, compiler output or binaries.

## What to run

From the repository root, after [building the two CompCert trees and
their proof libraries](formal-verification/16-pipeline.md#replay):

```sh
export COMPCERT32=/absolute/path/to/compcert-x86-32
export COMPCERT64=/absolute/path/to/compcert-x86-64
sem=maint/formal-verification/mini/semantics
python3 -B "$sem/check.py" compcert --source
```

This is the **formal replay**. It needs Rocq, GCC with multilib headers
and Clang (`CLANG` overrides `clang`). The reference setup uses Rocq
9.3.1, Stdlib 9.2.0 and CompCert tag `v3.18`. A fresh import is mandatory.
There is no hand-maintained list of arithmetic sites or cached C tree.
Never run the deliberately invalid `.c.in` proof fixtures as native C.

The `ibis` job in [dev.yml](../.github/workflows/dev.yml) builds with GCC
diagnostics, runs CTest, links the native API examples against all three
static libraries and runs the source gate and Eva. To reproduce the latter
steps on Ubuntu 24.04 with `gcc-multilib`, `qemu-user`, `clang` and
`frama-c-base`, using an all-width native static build in `build`:

```sh
RUN32=qemu-i386 python3 -B maint/formal-verification/mini/check.py native --build build
python3 -B "$sem/scopes.py"
python3 -B "$sem/check.py" eva
```

The 32-bit native examples compile the implementation directly. The 64-bit
examples use the built libraries, including matching the generated text.
Eva analyzes the generated, self-checking example `main` on x86-32 and
x86-64 for each unit width. Alarms and escaping-local warnings are fatal;
we also require the sole inferred return to be zero. These are **finite
examples**, not the universal proof. The CI job does not install Rocq.

## Four profiles, three code-unit widths

These names describe data models, not operating systems or entire ABIs.
All have eight-bit bytes, ASCII syntax, two's-complement integers, 16-bit
`short`, 32-bit `int`, 64-bit `long long`, pointer-sized `size_t` and
`ptrdiff_t`, and unsigned 8/16/32-bit PCRE2 units. No UTF decoding.
The 32-bit Linux convention is **ILP32**; LP32 can mean a 16-bit `int`.

| Profile | Clang target | `long` | Pointer | Byte order | Plain `char` | Evidence |
|---|---|---:|---:|---|---|---|
| Linux ILP32 | `i686-linux-gnu` | 32 | 32 | little | signed | Portable + x86 Clight |
| Linux LP64 | `x86_64-linux-gnu` | 64 | 64 | little | signed | Portable + x86 Clight |
| Windows LLP64 | `x86_64-w64-windows-gnu` | 32 | 64 | little | signed | Portable |
| Alternative LP64 | `powerpc64-linux-gnu` | 64 | 64 | big | unsigned | Portable |

For each target Clang checks `_Static_assert`s and parses the actual
translation unit. The freestanding probes supply just `<stddef.h>` and
`<stdint.h>` as the portions of `<stdlib.h>` and `<inttypes.h>` needed by
the public header. This avoids inventing a foreign sysroot. The gate
compares every instruction and function frame of the strict portable
translation with the GCC-preprocessed input to CompCert and the native
Clang input to the [portable proof](formal-verification/mini/semantics/portable_rocq/Proof.v).
For example, LLP64 uses `unsigned long long`, not `unsigned long`, for
`size_t`. Both lower to the same checked 64-bit operations here.

Thus twelve imports share six portable machine proofs. The portable machine
works in units, not byte representations. Equality here is **not** a
Clight proof for Windows or PowerPC. Byte inspection, unions, layout,
alignment and calling conventions can invalidate this reduction. Add the
relevant models *before* admitting such code. Neither EBCDIC nor a foreign
libc is covered.

### Why C11, not C99?

[CMake](../CMakeLists.txt) prefers C11 and retains a C99 fallback. We
haven't raised the library's minimum. The proof policy is C11, including
6.5p2 and 6.5.2.2p10: distinguish unsequenced conflicting accesses from
indeterminately sequenced function executions. We require harmless choices
even when the standard permits order-dependent results.

There are real edition differences. In `consume(make_struct().array)`,
where `make_struct` returns a structure by value, C11 6.2.4p8 can keep the
array alive for a read by `consume` until the end of the full expression.
C99 6.5.2.2p5 has a sequence-point restriction; see
[EXP35-C](https://cmu-sei.github.io/secure-coding-standards/sei-cert-c-coding-standard/rules/expressions-exp/exp35-c/).
Prefer a named local if that idiom arises. The converter uses no such
temporaries, atomics or thread-local storage. GCC 13.3 and Clang 23.1.8
each produced identical converter bodies in C99 and C11 modes for all six
x86 configurations. That rules out a preprocessing difference in this
sample, **not** an optimizer difference. We have no demonstrated historical
compiler dependency here. Revisit on concrete evidence rather than claiming
a C99 proof or banning ordinary C in anticipation.

## Where each guarantee comes from

```text
       maintained C + public header + profile
             |                         |
       Clang typed AST            GCC preprocessor
             |                         |
       scope, typed subset        header slice -> Csyntax
             |                         |       |        |
       portable machine           Sites.v   effects   SimplExpr
             |                                          |
       Rocq functional proof                        Clight1
                                                        |
                                                   SimplLocals
                                                        |
                                           Clight2 + region proofs
```

The branches are complementary. A compiler proof need only implement
*one* permitted choice on defined input. We want the same observations
on *every* permitted choice and no undefined input execution under our
contract. Running several green checks does not prove they compose.

| Decision | Current result | Alternative and reason |
|---|---|---|
| 0. Proof language | Compute Clight2 inside Rocq; use [the exact program](formal-verification/mini/semantics/clight/Pipeline.v). | Csem retains orders; Cstrategy retains intermediate expressions; Clight1 retains stack slots. Useful for local lemmas but expensive for all functional reasoning. No optional normalization. |
| 1. Arithmetic | Mandatory typed source inventory now; favour 1B, side conditions on the same symbolic values as the loop proof. | 1A's executable checked plan is good for diagnostics. 1C's certified witnesses are worthwhile for costly search, not recomputing one bound. [Canaries](formal-verification/17-arithmetic.md) are not a general instrumentation pass. |
| 2. Ordering | Run 2A read/write summaries and 2B shared/exclusive resource inference. Start with 2A for diagnostics. | 2B gives reusable contracts and framing when expansion gets costly. Both prove properties of [projected schedules](formal-verification/18-order.md), not yet their adequacy for all Csem reductions. |
| 3. Objects | 3A logical regions over CompCert memory, 3B declared types where size and alignment alone would be misleading. | Reuse the memory proofs. A complete [typed-object model](formal-verification/19-objects.md) including changing effective types and unions is not yet justified. |
| 4. Early checks | Reject unsupported source flows before scope lifting. | GCC, Clang and Eva are useful diagnostics. None is the missing proof of general C lifetime safety. |

### The automatic obligation rule

Suppose someone adds `x + 1;` where `x` is an `int`. The value is
discarded. A proof about output bytes alone cannot notice the change.

1. [The importer](formal-verification/mini/semantics/check.py) checks the
   exact preprocessed public-header prefix, retains the needed typedefs
   and **all** subsequent definitions, not a slice beginning at a familiar
   helper. The gate compares static and generic `HAVE_CONFIG_H` imports;
   it does not quantify over arbitrary build flags. It keeps the actual
   suffixed symbol; Rocq aliases that symbol.
2. [Sites.inventory](formal-verification/mini/semantics/clight/Sites.v)
   computes a predicate over **all** internal Csyntax bodies, before
   proving the lowered program. It descends into expression statements,
   operands, call arguments, branches and loops. Unknown forms fail.
   `Sites.arithmetic_site` also covers reachable redexes introduced by
   increment and compound assignment. A signed addition fails even if its
   result is unused. The separate portable importer can reject it earlier.
3. The [replay](formal-verification/mini/semantics/clight/run.py) also
   checks the policy on fresh imports of discarded overflow, a symbolic
   increment, promoted narrow multiplication and defined unsigned wrap.
   The first three must be rejected, the last accepted. This runs even
   though none of the negative functions is called by the converter.

Today this is a conservative **ban**, not automatic proof of arbitrary
safe signed operations. For example `1 + 2` at a surviving signed site
also fails. The next extension must replace rejection by a *generated*
goal, never a Boolean exemption or a hand-maintained list of operations:

```text
for each reachable evaluation of signed add(a,b) in its promoted type T:
    min(T) <= mathematical_value(a) + mathematical_value(b) <= max(T)
```

Generate it for the operation's actual path, including short circuiting,
not for every syntactic branch unconditionally. Reuse the functional
invariant to prove it. For 1A the equivalent requirement is that the
translation inserts a checked operation and proves it cannot abort.
Both need a coverage theorem like `arithmetic_site`. An operation erased
even before Csyntax requires an earlier check. CompCert's `Vundef` is
not permission to evaluate an ISO-invalid expression and discard it.

### What makes a local pointer safe here?

The [lifetime pair](formal-verification/mini/semantics/arithmetic/Scopes.c.in)
differs only in whether `local` is declared inside a block. Its two
exported Csyntax bodies are definitionally equal. No later checker seeing
only those bodies can distinguish them.

For the small admitted fragment there is a simpler argument than general
escape analysis. The scratch array lives for the whole `scan` call. No
explicit `&`, inner array decay, local pointer cell, pointer assignment,
pointer return, global store, indirect call or call to an unknown body is
needed. [The typed reader](formal-verification/mini/semantics/lower.py)
admits scalar stores and direct calls to already translated functions.
The scratch address can be lent to `fragment` and `append`, but they
have no place to retain it. Negative edits try saving it in a pointer
parameter and a local pointer. This is a **trusted, restrictive source
check**, not a verified general-purpose escape analyser. The actual
dereferences still require bounds, initialization and lifetime proofs;
see `pass_lifetime`, `scan_objects` and `convert_objects` in
[Objects.v](formal-verification/mini/semantics/clight/Objects.v).

For larger functions infer `captures`, `returns-alias-of`, reads and
writes for each pointer parameter. Propagate origins through assignments,
joins, loop iterations and stores into longer-lived objects. Track lifetime
on each scope exit, including `goto` and `return`. Reject an unknown
callee, unproved use or lost origin unless a checked contract supplies the
missing fact. A scope-preserving Clang checker or certified summaries
checked in Rocq are both candidates. Don't ban `f() + g()` as a policy:
inspect the bodies, separate argument evaluation from execution, and
require disjointness or a commutation proof. The current portable reader
is deliberately narrower than this proposed policy.

### What is still conditional?

* [convert_correct](formal-verification/mini/semantics/clight/S9Result.v)
  gives total Clight2 execution, exact status, written prefix, counters,
  offsets and frame for all legal callers. The region and declaration
  refinements have stronger premises. These are not arbitrary raw pointers.
* [Bridge.v](formal-verification/mini/semantics/clight/Bridge.v) proves
  strategy nondivergence and correct status **if it returns**. A stuck
  execution is finite too. Source progress, reflection of caller memory
  through the injection and all-orders coverage are open. Next connect
  the concrete `pattern[i++]` reduction to its access schedule, array
  bounds and initialized input, then carry that relation through calls.
* Trust includes preprocessing, header selection, frontends, target
  descriptions, Python translation and correspondence checks, the Rocq
  kernel and imported assumptions. The upstream locals simulation uses
  `Compopts.debug tt = false`. No proof here verifies a preprocessor,
  another compiler or the correspondence of ISO prose with Csem.

## Evidence for the subset and for independent tools

A lexical survey of the 46 `src/pcre2_*.c` and `src/pcre2_*.h` files at
introduction (line splices removed, comments and literals skipped, **all**
conditional arms retained) found the following. Counts are identifier
occurrences, not necessarily calls. This includes test and JIT sources
but not dependencies, generated public headers or OS headers. This is
planning evidence, not a proof about another library file.

| Constructs | Findings and policy |
|---|---|
| `restrict`, `volatile`, `_Atomic`, `_Thread_local`, `_Generic`, `_Complex`, `_Imaginary`, `_Noreturn`, `_Alignas`, `_Alignof`, `asm`, `__asm__`, `setjmp`, `longjmp`, `intptr_t`, `va_arg` | Zero exact tokens. Good initial exclusions in verified bodies. Recheck expanded macros and typedefs before widening scope. |
| `uintptr_t` | Two alignment assertions in [xclass](../src/pcre2_xclass.c#L323). Prefer logical alignment; no numeric pointer operations in the current subset. |
| `va_start` | Two, in frame debug tracing and fuzz support. Keep outside the verified core. |
| `union` | Seven across the JIT and [match frames](../src/pcre2_intmodedep.h#L943). Exclude here, not a credible permanent project-wide ban. |
| `goto`, `switch` | 453 in ten files and 240 in 22 files respectively. Support rather than rewrite: use Clight small steps for jumps. |
| `sizeof`, `char` | 419 and 216. Model the profile and promotions; do not infer signedness from the host. |
| `memcpy`, `memmove`, `malloc`, `free` | 70, 18, 35 and 74. Need external contracts, not blanket bans. `calloc` and `realloc` had no exact tokens in this sample. |

The [production converter](../src/pcre2_convert.c#L1156) alone needs
pointer differences, byte-count multiplication, copying, a custom
allocator, a prefix header and casts between byte and typed pointers.
Its `convert_glob_write(out, *start++)` is another reason to analyse
effects, not impose a general prohibition on nested effects.

| Probe | Observation | Consequence |
|---|---|---|
| `live` / `expired` | GCC 13.3 `-Wdangling-pointer=2` distinguished them at `-O0` and `-O2`. Eva 25.0-beta identified the block escape and invalid use. | Useful separate checks. `-eva-warn-key alarm=abort,locals-escaping=abort` made the negative case exit nonzero. |
| Same pair, LLVM 23.1.8 | Neither `clang-23 -std=c11 -x c -fsyntax-only -Wall -Wextra -Wlifetime-safety-all` nor `--analyze` diagnosed the expired block. The analyzer did diagnose directly returning `&local`. | Don't infer coverage from a warning's name or from newer development documentation. |
| Discarded signed overflow | GCC and Clang diagnosed the constant. The installed Eva frontend removed the expression before analysis. The Clight result alone was unchanged. | Keep the early inventory regardless of analyzer results. |
| `i++ + i`, `f() + g()`, counter calls `a() - b()` | Eva with `-unspecified-access` diagnosed the first, obtained 8 for the second, but showed only -1 for the third. Our order model also admits +1. | Absence of UB is weaker than order independence. |

The `dragon` builds add `-Wcast-function-type-strict -Wpointer-arith`.
`ibis` uses `-Wdangling-pointer=2 -Wuse-after-free=3 -Warray-bounds=2`
with optimization. Some lower warning levels are already in `-Wall`.
See [GCC](https://gcc.gnu.org/onlinedocs/gcc/Warning-Options.html),
[Clang](https://clang.llvm.org/docs/LifetimeSafety.html) and
[Eva](https://www.frama-c.com/download/frama-c-eva-manual.pdf). The
separate Clang Static Analyzer workflow remains a diagnostic, not an
acceptance theorem.

## C11 portability ledger

This is a **disposition for every entry in Annex J**, not a theorem that
Annex J characterizes all C11 UB. The reference is [WG14 N1570](https://www.open-std.org/jtc1/sc22/wg14/www/docs/n1570.pdf),
printed pages 554 onward. To make the survey auditable without copying the
standard, number the dashes from one within J.1, J.2 and J.4, and restart
within each subsection of J.3. J.5 uses the actual subsection numbers.
Ranges are inclusive. The numbers are our index, **not ISO paragraph
numbers**. The [text transcription](https://github.com/rui314/c-standard/blob/master/n1570.txt)
is convenient for counting. The normative clauses, not the index, decide
an issue. In particular J.2 item 1 is itself an open-ended rule.

Read each row as a choice of enforcement mechanism for this translation
unit. **Absent** means the current program does not need the feature,
not that every future use is mechanically excluded. **Gate** means a
trusted syntactic or typed restriction; **proof** names a result in a
particular model; **assume** is an explicit precondition on the caller,
implementation or translation. **Open** means no adequate general check.
These labels are deliberately different from "no compiler warning".

### J.1: unspecified behaviour (58)

| Items | Issue | Disposition |
|---|---|---|
| 1-7 | Initialization, `main`, signals, display | Absent from the library call; assume no asynchronous interference. |
| 8-15 | Significant identifiers, object bytes, padding, negative zero, literal identity | ASCII and integer profiles; no reliance on padding, literal addresses or multiple representations. |
| 16-19 | Subexpressions, calls, compound literals, assignments | Effects and resources on projected orders; compound literals absent. Concrete all-orders proof open. |
| 20-24 | Bit-field layout, inline substitution, VLA size evaluation, initializer ordering, parameter placement | No bit-fields, inline alternatives, VLAs or effectful initializer lists; never depend on adjacency of locals. |
| 25-26 | Macro rescanning and substitution order | Trusted preprocessing. Check the resulting API name and types, not a proof of all expansions. |
| 27-36 | FP environment, maths, jumps, varargs | Absent; gate calls to known bodies. |
| 37-41 | Formatted I/O, file position, numeric parsing | Absent. |
| 42-43 | Allocation order and zero-size allocations | Absent; require fresh regions and a zero-size policy for future allocators. |
| 44-51 | Exit handlers, search/sort ties, time and encodings | Absent. |
| 52-58 | IEC floating and complex results | Absent. |

### J.2: undefined behaviour (203)

| Items | Rule or family | Disposition and evidence still needed |
|---|---|---|
| 1 | Non-constraint `shall` requirements (4) | Open beyond this index. Also check constraints and diagnostics under 5.1.1.3; successful translation is not proof of conformance. |
| 2-4 | Translation units, token pasting, hosted entry (5.1) | Assume ordinary text and preprocessing; no hosted entry in the theorem. |
| 5 | Data races (5.1.2.4) | Assume stable input and exclusive writable regions for the call. No concurrent semantics. |
| 6-8 | Source characters, multibyte state, conflicting linkage | ASCII source, trusted frontend and linker; external symbol manifests. |
| 9-10 | Object and pointer lifetime (6.2.4) | Caller contract, source gate and scratch allocation/free proof. General lifetime changes open. |
| 11-14 | Indeterminate values, traps, negative zero (6.2.4, 6.2.6, 6.7.9) | Initialized input and scratch-prefix proof; integer profile. Do not infer initialization from allocated bytes. All source reads open. |
| 15-18 | Compatible declarations, variably modified types, floating conversions | Public prototype checked by C frontend; no VLA or FP operations. Cross-unit compatibility trusted. |
| 19-23 | Lvalue designation, incomplete types, uninitialized reads, register arrays, void values (6.3.2) | Gate ordinary typed variables and array decay; region and initialization proofs in Clight. General source lvalue progress open. |
| 24-26 | Pointer conversions, alignment, incompatible calls (6.3.2.3) | Gate numeric/reinterpreting casts and indirect calls. Assume correctly aligned caller objects, including for typed conversions. |
| 27-34 | Tokens, identifiers, string literal mutation, header names (6.4) | ASCII, ordinary identifiers and includes; trust lexical translation. No writes through literals. |
| 35 | Unsequenced scalar conflict (6.5p2) | Not ruled out by Csem alone. Projected ordering proof; concrete adequacy open. |
| 36 | Exceptional arithmetic (6.5p5) | `Sites` excludes signed arithmetic; CompCert itself wraps add/subtract/multiply/negate. Use mathematical bounds after promotions, before narrowing. |
| 37 | Access type (6.5p6-7) | Typed caller schema and restricted accesses. No general effective-type, union, provenance or character-aliasing proof. |
| 38-42 | Prototypes, function compatibility, atomic aggregate members | Direct calls with prototypes only; atomic members absent. |
| 43-45 | Invalid indirection, pointer casts, division and remainder | Region proofs, cast gate, nonzero `sizeof` divisor. `Cop` rejects zero divisors and signed minimum divided by -1; still need source progress. |
| 46-47 | Arithmetic formation and one-past use (6.5.6) | Require index in `[0,n]` for formation and `[0,n)` for evaluated access. Modular pointer offsets are insufficient. Per-reduction proof open. |
| 48-50 | Same-array difference, subscripts, `ptrdiff_t` | No pointer subtraction here. Prove bounds per array, including each row/member, not just enclosing block. See displacement example below. |
| 51-52 | Shifts (6.5.7) | Gate excludes shifts. `Cop` checks count, not ISO signed-left-shift conditions. Prove nonnegative left operand and representable result when adding them. |
| 53-54 | Pointer relational comparisons and overlapping assignment | Only null tests on pointers here. Regions disjoint; no aggregate copies. Do not ban harmless operand aliasing categorically. |
| 55-60 | Constant expressions, completeness and storage classes | Trust frontend constraints; fixed five-element array, ordinary block locals and file-scope functions. |
| 61-63 | Structs, unions, flexible arrays and tags | Absent. A flexible member needs actual extent, not `sizeof` alone. |
| 64-69 | `const`, `volatile`, compatible qualifiers and `restrict` | Read-only input, no qualifying casts or restricted pointers needed. Check before lowering; [Ctypes attributes](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Ctypes.v#L52-L61) do not retain general `const`/`restrict` obligations. |
| 70-74 | Inline, `_Noreturn`, alignment and type consistency | No inline alternatives or special alignments. Trust declarations across units; assume aligned storage. |
| 75-79 | Array sizes, `static` parameters and function types | No variably modified types or array-minimum syntax. Caller extents are explicit contract premises. |
| 80-83 | Unnamed members and initializer forms | Ordinary scalar initializers, scratch uninitialized until written. Trust frontend constraints. |
| 84-87 | External definitions, old-style and variadic functions | Library build and export checks, prototype-only direct calls. No proof about an arbitrary final link. |
| 88 | Falling off the end (6.9.1) | `Sites.return_defined` for successful strategy return; Clight total call proof. Don't infer a defined integer merely from a memory injection. |
| 89-99 | Tentative definitions, includes, preprocessing, pragmas | No tentative data. Trusted preprocessor and header selection; check changed configurations explicitly. |
| 100 | Library copy overlap | No external calls here. Future `memcpy` needs disjointness; `memmove` needs a different contract. |
| 101-107 | Header environment and reserved names | Trust build/include paths and conforming headers. The freestanding probe is a model, not a hosted deployment. |
| 108-109 | Library argument domains and extents | Absent. Specify preconditions even for count zero before introducing calls. |
| 110-114 | Assertions, complex/FP pragmas, character domains, `errno` | Absent. Future `ctype` arguments must be `EOF` or representable as `unsigned char`. |
| 115-123 | FP environment, integer library, locale and maths | Absent. Ordinary integer operators are covered separately above. |
| 124-135 | Nonlocal jumps and signal handling | Absent; assume no asynchronous changes to live storage. |
| 136-145 | Varargs, `offsetof`, integer constant macros | Absent from bodies; trust standard definitions used by the header. |
| 146-152 | Stream orientation, lifetime, buffering and modes | Absent. |
| 153-169 | Formatted I/O, conversions and argument lists | Absent. |
| 170-175 | Stream errors, partial reads and positions | Absent. |
| 176-181 | Dynamic allocation, invalidation and initialization | Absent. Future contracts must cover zero, failure, alignment, old aliases after `realloc`, and newly uninitialized bytes. |
| 182-189 | Termination, environment, commands and search/sort | Absent. |
| 190-194 | Multibyte state, string domains and tokenization | Absent. Length-delimited units include zero; no C-string interpretation. |
| 195-203 | Generic maths, time, wide I/O, conversion and classification | Absent. A 32-bit code unit is not a `wint_t` library contract. |

### J.3: implementation-defined choices (120)

| Subsection and items | Disposition |
|---|---|
| 3.1: 1-2 | Diagnostics and whitespace: trusted C11 frontend. |
| 3.2: 1-12 | Source mapping fixed to ASCII. Startup, signals, environment and commands outside contract; assume no interference. |
| 3.3: 1-2 | Ordinary source identifiers, sufficient significance to distinguish width suffixes. |
| 3.4: 1-13 | Eight-bit bytes, ASCII syntax and stated plain `char` choice. No multicharacter, wide or locale-dependent literals. |
| 3.5: 1-5 | No extended integers required. Two's complement, ordinary ranks. Require in-range signed narrowing; don't silently adopt a particular signal/conversion result. Negative signed right shift needs a profile choice or proof of nonnegative operand. |
| 3.6: 1-11 | Floating formats, rounding, evaluation and contraction absent. |
| 3.7: 1-2 | Gate pointer/integer casts; pointer-sized signed `ptrdiff_t`. |
| 3.8: 1-2 | No dependence on `register` or `inline` hints. |
| 3.9: 1-7 | No bit-fields or aggregate layout dependencies. `enum kind` uses only small nonnegative constants; no serialized representation or external enum ABI. |
| 3.10: 1 | Volatile access absent. |
| 3.11: 1-11 | Trust preprocessing and include paths. No dependence on date/time macros or pragmas in the algorithm. |
| 3.12: 1-14 | Freestanding facilities, diagnostics, locale, maths and signals not used by the algorithm. |
| 3.12: 15 | `NULL` used as a null pointer constant. Importers check the selected spelling/typing; no assumption about all-zero pointer bytes. |
| 3.12: 16-36 | Streams, filenames, formats, conversions and numeric parsing absent. |
| 3.12: 37-46 | Zero-size allocation, termination, commands, time and FP facilities absent. |
| 3.13: 1-6 | Limits, byte order and sizes from profiles; natural alignment and no cross-thread automatic storage assumed. Extended alignment absent. |

### J.4 and J.5

J.4 items 1-4: ASCII and no display or shift-state dependence. Items
5-15: no decimal conversion, classification, collation, locale, error
strings, dates or wide mappings. J.5.1-5.5: no nonstandard `main`, special
identifier rules or writable literals. J.5.6-5.11: no extra arithmetic
types, function pointer conversions, extended bit-fields, Fortran, assembly
or multiple definitions. J.5.12-5.17: toolchain macros belong to profile
probes, not algorithm semantics; no FP status, signal or stream extensions.
These **17 extension categories** are not a checklist of UB; a compiler
may support more. DLL visibility and calling conventions belong to the
build, not the static proof profile.

### Reverse check: start from operations, not Annex J

The relevant [CompCert operations](https://github.com/AbsInt/CompCert/blob/v3.18/cfrontend/Cop.v)
show why a second direction is necessary:

* `sizeof`, conversions and constants: validate actual types, promotions
  and selected branches. `limit = SIZE_MAX / sizeof(unit) - 1` reserves
  the terminator in units. An unsigned wrap is defined but could compute
  the wrong length. `append` proves `n <= limit - used` before adding.
* Indexing, loads and stores: `pattern[i++]` reads the old index. Require
  live, typed, initialized input at that index, a representable increment
  and no conflicting access. Do not read the fifth scratch cell after a
  four-unit fragment. `Mem.valid_block` alone doesn't imply live storage.
* Comparisons, short circuit and branches: null checks precede writes;
  prove the actual branch, including early returns. The typed policy
  for comparisons is not by itself a proof that two pointers are comparable.
* Loops, calls and returns: prove helper contracts, decreases and frame
  conditions, plus the ordering and progress obligations above. C11
  6.8.5p6 permits some loop termination assumptions; we prove termination
  instead. This is one reason the annex alone is not enough.

For a future pointer difference, `Cop.sem_sub` subtracts byte offsets
in a machine word **before** signed division by the element size. On the
32-bit model offsets `0x80000000` and `0` at stride four gave
`-536870912`, not the mathematical `536870912`. This is an operator
probe, not a claim about an allocatable array. Require the same array,
valid endpoints and a representable **byte displacement** as a sufficient
condition for correspondence, in addition to C11's element-result bound.

When changing a policy, add a positive and a negative example, say which
representation still contains the distinction, and identify the theorem,
trusted gate or explicit hypothesis that checks it. If none does, mark it
open. In particular, don't close a row just because an analyzer is silent.
