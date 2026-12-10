# UTF-8 primitives for pre-validation versus checked matching

Source survey, 2026-10-24. This supports the interpreter architecture decision;
it does **not** attempt to select one universal decoder.

## Executive summary

**We have not exhausted the useful implementation families.** The existing
[benchmark](utf8-bench.c) explores explicit decoding and a byte-class DFA,
including substantial optimizations of each. Important missing candidates are:

1. **ICU's inline, small-bitset decoder:** validate the lead/first-continuation
   pair with two tiny tables, without a byte-by-byte DFA.
2. **Go's lead-descriptor/range decoder:** one lead table describes both length
   and the acceptable range of the second byte.
3. **musl's packed arithmetic state:** encode payload, remaining length and
   continuation restrictions in one integer, not a transition-table walk.
4. **.NET's partial-scalar validation:** detect restricted prefixes using an
   arithmetic accumulator before reading all continuation bytes.
5. **Dedicated Boolean validators:** word-at-a-time ASCII scanning and SIMD
   validation are missing from the current measurements. Counting successfully
   decoded scalars is not a substitute.
6. **Checked reverse decoding:** forward throughput does not establish the
   cost of lookbehind or backwards traversal of malformed input.

The low checking overhead in the heavy-consumer measurements is genuinely
encouraging. It is evidence for investigating checked matching, not yet a
measurement of that architecture in PCRE2. Neither side of the architectural
comparison should be represented by an unnecessarily weak primitive.

All external performance implications below are **hypotheses to benchmark**.
No new implementation was timed for this survey. Sources are pinned to inspected
commits where available; the bibliography also identifies the relevant entry
points. This is an implementation/contract survey, not an independent
correctness audit of those libraries or an exhaustive census of UTF-8 code.
UTF-16/32 optimization is deliberately outside scope.

## 1. What the existing numbers actually support

Using the final [fourteen-implementation results][results], the following is
the additional time of the best measured checked implementation over the best
measured trusted implementation:

```text
checking overhead = 100 * (checked time / trusted time - 1)
```

Both sides may select a different implementation for each cell, as appropriate
for a portfolio of primitives. These are selected median ratios, not
post-selection-corrected confidence intervals or a single deployable decoder.

| Corpus | Consumer | GCC 14 -O3 overhead | Clang 20 -O3 overhead |
|---|---|---:|---:|
| ASCII | sum | 0.8% | -0.1% |
| ASCII | count | 1.0% | 1.5% |
| ASCII | call | -0.2% | 0.2% |
| two-byte | sum | 73.9% | 76.7% |
| two-byte | count | 102.1% | 123.5% |
| two-byte | call | 10.3% | 13.1% |
| three-byte | sum | 109.6% | 85.7% |
| three-byte | count | 60.7% | 147.8% |
| three-byte | call | 16.4% | 16.3% |
| mixed | sum | -0.3% | 16.0% |
| mixed | count | 17.3% | 41.7% |
| mixed | call | **2.7%** | **4.9%** |

The mixed heavy-consumer result is better than a general 5-10% expectation.
But the same mixed corpus is not uniformly cheap to check: the tight counting
loop has materially larger differences. Tiny negative results reflect the
enumerated implementations, code generation and measurement variation; they
are not negative intrinsic validation costs.

The `call` consumer is a dependent arithmetic function with an out-of-line
call. It is a useful proxy for heavier per-character work, not a guarantee of
zero CPU overlap and not a model of interpreter dispatch, opcode specialization,
backtracking, case folding or character-property lookup.

The current `count` consumer counts successful scalars and continues after
errors. A Boolean validator can avoid scalar production, use different
traversal, and choose a different error-checking frequency. In particular,
the benchmark does **not yet give us a best available pre-validation cost**.

### Representative input

Keep ASCII and two-byte-heavy text prominent, and add natural or realistically
clustered mixtures rather than relying solely on independently randomized
widths. Script runs, punctuation and ASCII spans affect prediction and batching.

Keep a three-byte-heavy Chinese-like workload too: common Chinese ideographs
and much CJK punctuation use three UTF-8 bytes. The current mixed generator
chooses 75% ASCII, 15% two-byte, 7% three-byte and 3% four-byte scalars; it is
not a Chinese-text model. Four-byte cases remain necessary for correctness and
a smaller supplementary-character/emoji component, without determining the
representative workload weighting.

## 2. Survey at a glance

"Missing" means missing as an identified implementation in our benchmark,
not a claim that none of its individual instructions appears there.

| Source/API | Principal approach | Existing coverage | Most relevant task |
|---|---|---|---|
| [ICU `U8_NEXT`][icu] | Inline width dispatch plus small validity bitsets | Missing | Checked next scalar, light or heavy consumer |
| [Go `utf8.DecodeRune`][go] | Lead descriptor plus second-byte acceptance range | Missing | Checked next scalar |
| [musl `mbrtowc` core][musl] | Packed payload/validation/length state | Missing | Compact checked scalar or incremental core |
| [.NET `Rune.DecodeFromUtf8`][dotnet] | Partial-scalar arithmetic and signed continuation tests | Related ideas, different implementation missing | Checked scalar with precise malformed-prefix length |
| [utf8proc `utf8proc_iterate`][utf8proc] | Explicit width dispatch, continuation and scalar checks | Closely related to current explicit candidates | Library/API reference and control |
| [GLib `g_utf8_get_char_validated`][glib] | Length classification and accumulation loop, final scalar check | Different API, related explicit family | Contract/reference control |
| [Hoehrmann DFA][dfa] | Byte classes and premultiplied transition states | Substantially represented, not every variation | Checked scalar or state-only validation |
| [Rust core validation/iteration][rust] | Separate word-ASCII validator and trusted scalar iterator | Trusted family partly represented; validator missing | Pre-validation versus trusted iteration |
| [Go Boolean validation][go-valid], [GLib validation][glib-valid] | Word-at-a-time ASCII plus scalar multibyte checks | Missing | Whole-buffer validation, especially ASCII runs |
| [simdutf][simd-api] | SIMD byte classification and local sequence constraints | Missing | Boolean or error-reporting pre-validation |
| [Wellons branchless decoder][branchless] | Fixed four-byte reads and length-selected bit arithmetic | Missing | Bounded branchless experiment, with tail/recovery adaptation |

### 2.1 ICU: the highest-priority scalar addition

The current [ICU header][icu] defines:

- `U8_NEXT_UNSAFE`: trusted forward decode-and-advance;
- `U8_NEXT`: checked forward decode-and-advance, negative error sentinel;
- `U8_NEXT_OR_FFFD`: the same checked mechanism with replacement-character
  output on error;
- `U8_PREV`: checked reverse decoding, with a non-ASCII helper.

The current checked forward macro expands into `U8_INTERNAL_NEXT_OR_SUB`.
**Its forward path is inline, not a mandatory call to the older
`utf8_nextCharSafeBody` helper.** Benchmarking that helper alone would not
represent the current macro.

The distinctive mechanism is two 16-entry byte bitsets:

- For a three-byte lead, its low nibble selects a byte; the high bits of the
  first continuation select an admissibility bit.
- For a four-byte sequence, the first continuation selects a byte, and the
  lead selects an admissibility bit.

These encode the exceptional `E0`, `ED`, `F0` and `F4` restrictions together
with continuation legality. There is no serial transition lookup for each
remaining byte. This differs from both our expanded DFA and our full-scalar
range-checking candidate.

The actual macro still uses short-circuit control flow and progressive bounds
checks. It is **not branchless**, and should not be described as already
implementing the proposed one-length-check/combined-failure arrangement.
Its progressive cursor updates also encode how much of an invalid prefix
to consume.

Two useful experiments are therefore:

1. the native macro with explicit nonnegative length, retaining its real
   inlining and index-based calling shape;
2. an explicitly labelled adaptation combining ICU-style prefix bitsets with
   upfront bounds checks and the benchmark's pointer/recovery contract.

Do not substitute `U8_NEXT_OR_FFFD` when the caller must distinguish malformed
input from a genuine encoded U+FFFD. The sentinel form supplies that distinction.
ICU's `int32_t` indices also differ from PCRE2's size-based pointer interface;
an adapted core and a native API measurement should be labelled separately.

### 2.2 Go: descriptor lookup instead of a transition machine

At the inspected revision, [the public decoder][go] has an inlineable ASCII
fast path and a non-ASCII `decodeRuneSlow` function. The slow function uses:

- a 256-byte lead descriptor table;
- a small range table selecting allowable second-byte bounds;
- one sufficient-length test after determining the nominal width;
- explicit continuation checks and scalar assembly.

Length and second-byte restrictions come from the first lookup. Subsequent
continuations do not need DFA transitions. This is a distinct table-driven
candidate even though it ultimately uses width-specific scalar expressions.

The public API returns `(RuneError, 1)` for malformed nonempty input, including
an incomplete sequence. That is **not** our maximal-prefix recovery contract.
For example, on `E1 80 41`, the benchmark consumes the two-byte potentially
valid prefix before reporting an error, while Go's first call reports width
one. A C adaptation needs explicit recovery normalization.

Go's inline/slow split is itself worth noting, but Go compiler inlining and
bounds-check elimination are not predictions about GCC or Clang. Compare the
algorithm ported into the common C harness before making primitive-level claims.

### 2.3 musl: a genuinely different packed-state design

The UTF-8 core of [musl's decoder][musl] initializes an integer from a
51-entry `uint32_t` table: 204 bytes. The [table construction][musl-table]
and [range-test macro][musl-internal] encode continuation restrictions and
remaining progress in high bits while accumulating the scalar in low bits.

Shifts and continuation-byte arithmetic update this packed state. An
out-of-bounds test handles the restricted first continuation; ordinary
continuation checks and the high state bit drive completion. Unlike the
Hoehrmann-style decoder, it does not perform a class/transition-table walk
for every continuation.

This is an important missing implementation family, not another name for the
DFA we already measured.

The full `mbrtowc` API also handles locale, persistent `mbstate_t`, null arguments,
NUL return conventions and `errno`. Timing that API directly against an
always-inline next-character primitive would confound the UTF-8 algorithm
with unrelated responsibilities. A benchmark candidate should isolate the
UTF-8 arithmetic core and deliberately supply our completion/recovery contract.
Signed shifts and integer-representation assumptions need attention in a C99
port; the core must not be copied mechanically under new types.

### 2.4 .NET: validate the partially constructed scalar

[`.NET Rune.DecodeFromUtf8`][dotnet] is a useful additional arithmetic design:

- it validates the lead, then consumes a signed continuation byte;
- continuation membership is expressed as a signed comparison;
- after the first two bytes, arithmetic ranges reject overlong prefixes,
  surrogates and values above the Unicode maximum;
- the remaining bytes need only continuation checks;
- cursor progress is retained for maximal-subpart error reporting.

This differs from our candidate that loads a complete nominal encoding and
checks the final scalar. It may change the dependency structure and how much
work can disappear in a specialized consumer. There is no measured speed
claim for the C equivalent yet.

The API returns both status (`Done`, `InvalidData`, `NeedMoreData`) and a
consumed length. Its U+FFFD output on failure does not lose the distinction
between a literal replacement character and an error, provided status is used.
An adaptation must decide how incomplete final input maps to the benchmark's
error sentinel and preserve the prefix length.

### 2.5 utf8proc and GLib: useful controls, not interchangeable contracts

[utf8proc][utf8proc] is close to the conventional explicit design: ASCII,
lead-range validation, width-specific continuation checks, and a mixture of
prefix/scalar restrictions. Its public result is a byte count or an error
code, with the scalar in an output parameter. It does not itself give a
maximal-prefix recovery length on failure. It is worth including as a
recognizable reference, without treating its family as wholly unexplored.

[GLib's checked character getter][glib] classifies length, accumulates in a
loop, checks overlong encodings and then checks Unicode scalar validity.
The internal extended decoder still has five-/six-byte branches, but the
public checked wrapper rejects their completed out-of-range values. It is
not an example of a current public API accepting those as Unicode scalars.

GLib also has a material string convention mismatch: with positive length,
NUL in the first character sequence gives an incomplete indication;
length-bounded whole-string validation rejects embedded NUL. PCRE2 and our
benchmark accept U+0000. Its getter does not advance the caller's cursor.
Measure native behavior separately or explicitly adapt these differences.

### 2.6 DFA variants: explored substantially, not exhausted

[Hoehrmann's discussion][dfa] explicitly distinguishes consumers that need
scalar values from those that need only state transitions. It describes
inlining, ASCII special-casing and premultiplied states. Our benchmark already
includes much of that design space, plus expanded transitions and unrolling.

Nevertheless, a **state-only Boolean validator** is not the same kernel as
our recovering scalar counter. Table packing, per-byte versus per-block error
checks, and consumer integration remain separate choices.

There is less reason to keep making minor DFA spelling changes before testing
the missing ICU, Go, musl and partial-scalar families.

### 2.7 Rust and word-at-a-time ASCII: separate validation from iteration

[Rust's inspected core source][rust] separates a trusted scalar iterator from
a validator. The validator skips aligned pairs of machine words through ASCII
data, then checks non-ASCII sequences without constructing Unicode scalar
values. It returns the valid prefix and distinguishes incomplete input from
malformed subsequences.

The internal trusted iterator uses unchecked continuation reads under its
UTF-8-like input precondition; it is not a checked decoder in disguise. For
ordinary Rust strings, the string validity invariant is supplied by the caller.
The helper also serves WTF-8 internally, so its implementation alone is not a
strict UTF-8 validator.

[Go's `Valid`][go-valid] similarly has a dedicated word-at-a-time ASCII path,
followed by lead-range checks without scalar construction. At this revision
it progressively batches one, two and four machine words.

[GLib's current validator][glib-valid] also uses word-at-a-time ASCII scanning.
Despite an inherited comment describing SIMD origins, the inspected path is
word operations plus scalar multibyte checks, not the simdutf multibyte vector
algorithm.

This is a major omission in a comparison concerned with ASCII-rich subjects.
An ASCII-only region needs neither code-point reconstruction nor per-character
validation branches when the consumer permits scanning it as a run.

### 2.8 simdutf: the necessary bulk-validation comparator

[simdutf's generic lookup algorithm][simd-lookup] validates many adjacent bytes
in parallel using small in-register nibble lookups, masks and neighboring-byte
relationships. State across blocks handles incomplete sequences and boundary
continuations. It does not first produce a Unicode scalar for every character.
The associated [paper][simd-paper] explains the approach; its title/throughput
results are not a speed prediction for this machine or for one-character calls.

The [public API][simd-api] distinguishes:

- `validate_utf8`: Boolean result;
- `validate_utf8_with_errors`: error type and position, stopping on error.

The inspected [generic driver][simd-driver] makes a subtle but important
distinction: its Boolean loop accumulates errors and checks at the end;
the error-reporting loop checks blocks and invokes scalar recovery on failure.
Thus Boolean validation need not be the best API for a buffer with an error
near the beginning.

The driver handles the tail with an in-bounds overlapping window or a copied,
zero-initialized local block. The public input does not need the caller-added
padding required by the branchless decoder below.

This is relevant to the pre-validation side even though UTF-16/32 performance
is shelved: it is **UTF-8 validation**, not a proposal to transcode subjects.
Measure short-buffer overhead, the actual selected CPU implementation, and
error-position behavior as well as long valid-buffer throughput.

It does not directly replace a next-scalar primitive at arbitrary backtracking
positions. Using it to validate/cache regions lazily is a possible separate
design, not a cost-free consequence of choosing checked decoding.

### 2.9 Fixed-width branchless decoding: worth a bounded experiment

[Wellons' decoder][branchless] determines length from the lead, reads four
bytes, constructs a scalar with length-dependent masks/shifts, and accumulates
error bits. It computes the next cursor early to shorten the inter-character
dependency.

The published implementation requires three zero-padding bytes after the
buffer. This is not a valid assumption for our bounded subject interface.
Its nominal-width advancement on malformed sequences also differs from the
benchmark's recovery contract.

A fair candidate would need an in-bounds four-byte fast path, a short-tail
fallback and normalized error recovery. Those costs must remain in the
measurement. For checked matching, errors must be acted on before treating
the result as a matchable scalar; ORing errors until the end of the scan
changes the task.

The author explicitly warns that uniform random encoded lengths favor this
design, and reports compiler-dependent rankings. That is a reason to include
it as a candidate, not evidence it will beat branchy decoding on natural text.

## 3. Contracts must stay visible

The same valid-string throughput can hide very different malformed behavior.

| API/design | Result/progress on error | Benchmark or interpreter implication |
|---|---|---|
| ICU `U8_NEXT` | Negative sentinel; cursor advances through the valid prefix | Close candidate; verify every boundary against our oracle |
| ICU replacement form | U+FFFD without a separate error result | Not suitable by itself for invalid-data barriers |
| Go decoder | U+FFFD and width one for nonempty malformed input | Normalize recovery before comparing recovering consumers |
| musl public API | `-1` with `errno`, or `-2` with saved incomplete state | Isolate core; stateful API is not the same operation |
| .NET Rune | Status, scalar/replacement, and prefix length | Map status explicitly; keep literal U+FFFD distinct |
| utf8proc | Negative error, no recovery width | Caller needs a defined advancement policy |
| GLib checked getter | Invalid/incomplete sentinels; NUL convention; no cursor advancement | Adapt NUL and recovery semantics |
| simdutf Boolean | Valid/invalid buffer, no per-scalar progress | Separate pre-validation benchmark |
| Fixed-read branchless | Error bits and nominal-width progress | Include bounds/tail/recovery adapter cost |

Also keep decoding from a known scalar boundary distinct from locating one.
No unchecked candidate is entitled to assume padding, skip Unicode scalar
restrictions or swallow the next valid starter to improve its timing.

Before importing source, retain the relevant licenses/notices. Native library
wrappers and C algorithm adaptations should be labelled separately: language
runtime, ABI, compiler inlining, length types and error interfaces can otherwise
dominate the comparison.

## 4. Architectural implications, without selecting the architecture

### The unread suffix is a semantic decision

The current [PCRE2 API contract](../doc/pcre2api.adoc) checks the applicable
subject region before matching and reports a UTF error on failure. With
nonzero starting offsets, that region is adjusted for possible lookbehind;
it is not necessarily every byte before the start offset.

At offset zero, consider an anchored match for `ok` at the beginning of a large
buffer with an invalid byte much later. Eager checking reports an error.
Purely local checked decoding can finish the match without encountering it.

No faster primitive makes those two behaviors equivalent. Preserving global
error reporting requires examining the applicable unread region, or an
existing validity guarantee. Avoiding that work entails a deliberately
different validation policy. This is an architectural/API constraint, not a
reason to reject the local-checking option.

### Invalid-data matching is not replacement-character matching

[PCRE2's invalid-UTF mode](../doc/pcre2unicode.adoc)
treats malformed sequences as barriers: even dot and negative classes cannot
cross them, and lookbehind fails when it encounters one. It also specifies
starting-offset and word-boundary behavior around invalid fragments.

A checked decoder gives the interpreter the information needed to implement
that behavior locally. It does not implement it merely by returning U+FFFD.
Error status, progress, reverse traversal and fast-forward paths all remain
part of the matching design.

### Backtracking needs more than a forward decoder benchmark

Measure actual repeated character inspection, not just a count of backtracking
steps: restoring a saved pointer does not necessarily decode a character.
Where backward decoding is required, [ICU's checked reverse macro/helper][icu-prev]
and [Go's bounded reverse decoder][go-prev] are relevant candidates.
Go explicitly bounds the backward search to avoid quadratic scanning through
long runs of malformed continuation bytes.

A cached or block-lazy validation strategy is also conceivable, but needs
bookkeeping, byte-range/boundary rules and invalid-region handling. This survey
does not assume it is simpler or faster than either basic architecture.

No validation/reuse ratio is assumed, and no synthetic combined
"validate once plus N consumes" score is proposed. Measure the primitives
separately; actual interpreter traces can later supply the visitation pattern.

## 5. Most useful next measurements

This is a candidate-testing priority, not a selection of an overall winner.

| Priority | Addition | Question it answers |
|---|---|---|
| 1 | ICU checked macro and clearly labelled pointer/bitset adaptation | Can small prefix bitsets improve checked decoding in our consumers? |
| 1 | Dedicated scalar Boolean validator with word-ASCII scanning | What is the portable scalar pre-validation baseline? |
| 1 | simdutf Boolean and error-reporting validation | How strong can whole-buffer pre-validation actually be? |
| 2 | Go lead/range-table C core | Is a compact descriptor approach better than explicit tests or a DFA? |
| 2 | musl packed-state C core | Does arithmetic state avoid expensive dependent transition loads? |
| 2 | .NET-style partial-scalar C core | Is checking restrictions after two bytes better than final-scalar checks? |
| 2 | Checked reverse primitive and boundary/location operations | What costs are absent from forward-only measurements? |
| 3 | utf8proc and GLib controls | How do recognizable APIs compare after making contract/ABI costs explicit? |
| 3 | Bounded fixed-read branchless candidate | Do fewer width branches repay the extra loads, dependencies and tail handling? |

For scalar candidates, retain the current sum, count and heavy-consumer tests
and the paired trusted comparisons. Two controls from the original test-plan
review are still unmeasured:

- **Count trusted scalars by counting non-continuation bytes.** This is a
  count-only baseline, not a next-character primitive. It needs no scalar
  assembly or cursor dependency between adjacent characters. It is valid
  only for a complete, already-valid UTF-8 span.
- **Add a cheap inline dependent consumer.** A rolling scalar-dependent
  calculation can test the middle ground between a cheap sum and a call
  dominated by dependent arithmetic, division and the call interface.
  Keep the result observable and inspect code generation. A bulk
  UTF-32-output test was also discussed, but would measure a different,
  store-heavy task and is not needed for this decision.

For validators, report Boolean and error-position contracts separately,
including early, middle, late and
incomplete-tail errors. A validator's ns/input-byte figure for an early error
must not pretend it scanned the entire buffer; report call latency and the
tested error position as well. If a valid-input guarantee already exists,
asking whether it is valid takes no scan; that is a different contract from
verifying an untrusted buffer.

For all of them, keep ASCII, two-byte-heavy, three-byte-heavy and realistic
mixed corpora, plus short buffers, varied alignment and all tail lengths.
Use the same GCC/Clang harness for C cores, inspect generated code, retain
regressions, and normalize recovery before timing malformed inputs. Include
small hot inputs and buffers larger than the last-level cache as separate
regimes, not substitutes for the repeatable 8 MiB control.

**Bottom line:** the heavy-consumer evidence makes checked matching worth
serious investigation. ICU, musl, Go and partial-scalar arithmetic give us
credible unmeasured scalar candidates, while dedicated word/SIMD validation
could strengthen the pre-validation side. Filling both gaps is the right
next step; none of this requires choosing one best decoder.

### Interpreter follow-up: measure what matching actually visits

The October benchmark and survey left the architecture open. The next
comparison should be 8-bit interpreter-only (exclude JIT and DFA matching
from the timing comparison); let UTF-16 and UTF-32 follow the eventual
structure rather than using their timings to choose it. Compare current
eager validation plus trusted matching with a checked-matching prototype on
the same valid subjects. Use current invalid-UTF matching and its documented
semantics as the reference for malformed subjects, not the ordinary eager
path, which rejects them.

| Match scenario | Evidence to collect |
|---|---|
| Anchored match at the start of a large valid subject | End-to-end latency as the unused suffix grows; actual bytes inspected by each phase. |
| Long scan, match near the end, or no match | Cost when most of the subject is visited, including literal/start scanning as well as operations that decode a scalar. |
| Bounded backtracking with repeated inspection | Forward and reverse reads, unique subject offsets and repeat reads; count cursor restores separately from decodes. |
| Nonzero start offset, lookbehind and word boundaries | Which prefix is visited and how reverse checks and boundary tests affect time and semantics. |
| Invalid fragments or an unread invalid suffix | Result, error/offset and barrier behavior under each policy; distinguish early success or failure from strict rejection of the suffix. |

Use the same patterns and subjects on both sides and collect traversal
counters separately from native timings if instrumentation affects the hot
paths. Record time spent validating and matching as well as total latency;
actual visitation replaces any assumed number of full decode passes.
Forward scalar decoding alone cannot account for byte-oriented literal
paths, skip loops or restored cursors. Check the matching and error results
before interpreting performance differences, and label deliberate policy
differences rather than treating them as speedups under the same contract.

## Sources and revisions

GitHub sources below are pinned snapshots of development branches inspected
on 2026-10-24, not claims about the latest stable package versions.

| Project | Inspected revision | Principal source |
|---|---|---|
| ICU | `ad110a2381f1` | [Forward macros/bitsets][icu], [reverse helper][icu-prev] |
| Go | `1fce9bafb058` | [Decoder][go], [Boolean validator][go-valid], [reverse decoder][go-prev] |
| musl | `7813e9119eb5` | [Decoder][musl], [packed-state definitions][musl-internal], [table][musl-table] |
| .NET runtime | `f0c7a08c8dea` | [Rune decoder][dotnet], [range helpers][dotnet-helpers] |
| Rust | `df87fa6604e3` | [Trusted iteration and validator][rust] |
| utf8proc | `f72a4023617e` | [Scalar decoder][utf8proc] |
| GLib | `4b1a2f7b650c` | [Scalar decoder][glib], [whole-buffer validation][glib-valid] |
| simdutf | `e2a9551e0dde` | [API][simd-api], [lookup algorithm][simd-lookup], [generic driver][simd-driver] |
| Hoehrmann | Web page, retrieved 2026-10-24 | [DFA and implementation variations][dfa] |
| Wellons | 2017 article with later updates, retrieved 2026-10-24 | [Branchless decoder and limitations][branchless] |

[results]: ../build-utf8-bench/optimization/specialized/results.json
[icu]: https://github.com/unicode-org/icu/blob/ad110a2381f1b75bfb875fb0b672b7c38dce4e4b/icu4c/source/common/unicode/utf8.h#L75
[icu-prev]: https://github.com/unicode-org/icu/blob/ad110a2381f1b75bfb875fb0b672b7c38dce4e4b/icu4c/source/common/utf_impl.cpp#L233
[go]: https://github.com/golang/go/blob/1fce9bafb0581a5d894b80d91674659854104012/src/unicode/utf8/utf8.go#L149
[go-valid]: https://github.com/golang/go/blob/1fce9bafb0581a5d894b80d91674659854104012/src/unicode/utf8/utf8.go#L470
[go-prev]: https://github.com/golang/go/blob/1fce9bafb0581a5d894b80d91674659854104012/src/unicode/utf8/utf8.go#L279
[musl]: https://git.musl-libc.org/cgit/musl/tree/src/multibyte/mbrtowc.c?id=7813e9119eb5fe681b6750b8a033a0490bca0941
[musl-internal]: https://git.musl-libc.org/cgit/musl/tree/src/multibyte/internal.h?id=7813e9119eb5fe681b6750b8a033a0490bca0941
[musl-table]: https://git.musl-libc.org/cgit/musl/tree/src/multibyte/internal.c?id=7813e9119eb5fe681b6750b8a033a0490bca0941
[dotnet]: https://github.com/dotnet/runtime/blob/f0c7a08c8dea85b0271b5ed128530169b9ad79ff/src/libraries/System.Private.CoreLib/src/System/Text/Rune.cs#L393
[dotnet-helpers]: https://github.com/dotnet/runtime/blob/f0c7a08c8dea85b0271b5ed128530169b9ad79ff/src/libraries/System.Private.CoreLib/src/System/Text/UnicodeUtility.cs#L141
[rust]: https://github.com/rust-lang/rust/blob/df87fa6604e33760d4703cccc777a2281bf15a2d/library/core/src/str/validations.rs
[utf8proc]: https://github.com/JuliaStrings/utf8proc/blob/f72a4023617e2d879f2ca93086fd02bc7e3149fe/utf8proc.c#L125
[glib]: https://github.com/GNOME/glib/blob/4b1a2f7b650c57b8a28af134eaf3229bf7c52013/glib/gutf8.c#L658
[glib-valid]: https://github.com/GNOME/glib/blob/4b1a2f7b650c57b8a28af134eaf3229bf7c52013/glib/gutf8.c#L1975
[dfa]: https://bjoern.hoehrmann.de/utf-8/decoder/dfa/
[branchless]: https://nullprogram.com/blog/2017/10/06/
[simd-api]: https://github.com/simdutf/simdutf/blob/e2a9551e0dde9b60d566e8e50937e5afc194d94c/include/simdutf/implementation.h#L254
[simd-lookup]: https://github.com/simdutf/simdutf/blob/e2a9551e0dde9b60d566e8e50937e5afc194d94c/src/generic/utf8_validation/utf8_lookup4_algorithm.h
[simd-driver]: https://github.com/simdutf/simdutf/blob/e2a9551e0dde9b60d566e8e50937e5afc194d94c/src/generic/utf8_validation/utf8_validator.h
[simd-paper]: https://arxiv.org/abs/2010.03090
