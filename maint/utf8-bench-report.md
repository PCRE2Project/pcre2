# UTF-8 decoder benchmark: observations

Measured on 2026-10-23. This is a comparison of **these scalar implementations
and consuming loops**, not a universal ranking of UTF-8 libraries.

For the subsequent profiling-guided optimization and best-versus-best
comparison, see [the follow-up report](utf8-bench-optimization.md).
The measurements below remain the original, unoptimized experiment.

## Main findings

1. **Matching the decoder to the consumer matters, and the winner can reverse.**
   With GCC 14 `-O3` on three-byte input, explicit trusted decoding is 1.81x
   faster than the DFA when summing scalars, but the DFA is 2.14x faster when
   counting them. The out-of-line consumer favors explicit again, by 1.18x.
2. **The cost of checking is not one percentage.** For example, GCC `-O3`
   explicit decoding on four-byte input has a paired checking overhead of
   259% for the sum consumer: trusting the input saves about 72% of that
   implementation's checked time. Its DFA counterpart adds only 21%, but starts
   from a slower trusted decoder.
3. **Compare the best implementations for each contract as well as matched
   pairs.** In that same four-byte sum case, the best checked implementation is
   the DFA and the best trusted implementation is explicit. Changing both
   implementation and contract saves 57%, not 72%.
4. **The consumer can hide much of the decoder difference.** The largest
   same-contract family mismatch across the entire matrix is 6.18x for sum and
   3.29x for count, but only 1.30x for the out-of-line consumer. The latter is
   deliberately substantial work, including a branch and integer division.
5. **Compiler decisions are large enough to reverse intuitive conclusions.**
   GCC's trusted explicit three-byte count is slower than its checked count.
   This survived a separate repeat. Clang's corresponding trusted count is
   much faster than GCC's. Fewer source operations do not guarantee a shorter
   machine-code dependency chain.

There is **no assumed validation/non-validation reuse ratio**, and no combined
validate-once/consume score.

## What was measured

- [Standalone C implementation](utf8-bench.c).
- [Python runner and plotting](RunUtf8Benchmark.py).
- GCC 14.2.0 and Clang 20.1.2, the newest versioned GCC/Clang packages available
  in this machine's stock Ubuntu 24.04 repositories. Clang 19.1.1 was also
  measured and is retained as an additional compiler-generation comparison.
  Packages were extracted locally, without changing system packages.
- Each compiler at `-O2`, `-O3`, and `-Os`; C99, warnings as errors, no LTO,
  PGO, or `-march=native`.
- Intel Core i5-13500 as reported by WSL2; pinned to guest logical CPU 0.
  Guest affinity does not establish exclusive physical-core ownership.
- Approximately 8 MiB per corpus, eleven corpora, four implementations, three
  consumers. Unchecked implementations run only on the five valid corpora.
- **96 eligible cases per build, 864 cases overall, 12,960 timed samples.**
- Two warmup passes per case, additional calibration passes, then 15 sampled
  batches. Calibration targets 30 ms; actual sample durations were
  24.39-73.69 ms, with a median of 40.12 ms.
- Implementations and consumers are deterministically shuffled within each
  corpus's sampling round. Compiler builds run serially. Input generation and
  correctness checks are outside timing.
- Monotonic elapsed nanoseconds. Hardware `cycles`/`instructions` events were
  unavailable in this WSL environment, so no cycle or branch-miss claims are
  inferred from the wall-clock measurements.
- SplitMix64 seed `0x123456789abcdef0`, unbiased bounded draws, and FNV-1a input
  fingerprints. All nine builds used byte-identical corpora.

The complete results, including every sample, input statistics, compiler
commands, versions, source/binary hashes, means, medians, percentiles, and
bootstrap intervals, are in [results.json](../build-utf8-bench/combined/results.json).
This combines the initial GCC 14 / Clang 19 run and the subsequent Clang 20
run, retaining both commands, timestamps and environments under `runs`.
Source and runner hashes match across the two runs. No measured cases or
outliers were removed.

### Implementation and consumer contracts

Both explicit and DFA decoders have an ASCII fast path. The DFA uses
byte classes and premultiplied transition states, following
[Hoehrmann's design](https://bjoern.hoehrmann.de/utf-8/decoder/dfa/), with shared
tables between its checked and unchecked forms. It is not a musl benchmark:
musl's distinct bit-packed implementation was not added as a fifth decoder.

The checked decoders reject overlong forms, surrogates, values above U+10FFFF,
invalid starters/continuations, and incomplete sequences. They accept NUL and
noncharacters. Both recover by consuming the maximal potentially valid prefix,
or one byte for an invalid starter, and return `UINT32_MAX`.

A failed length check is not permission to consume the remainder. For
example, `E2 41` at end of input consumes one byte and leaves ASCII `41`;
`E2 82` at end consumes both bytes. In a byte-walking DFA, retry a byte that
rejects an in-progress sequence as a possible next starter; consume a rejected
starter itself so the next call makes progress.

The consumers are:

- **sum:** unsigned sum of all returned values, including error sentinels.
- **count:** count successfully decoded scalars, continuing after errors.
  This is **not boolean validation**. On trusted input every result counts,
  so the sentinel comparison is deliberately absent.
- **call:** pass every result to a `noinline` function using the proposed
  odd/even arithmetic. The accumulator starts at one and the function adds
  one to its result, avoiding the original arithmetic's absorbing zero state.
  Errors also reach this function.

There are twelve independently specialized loops. A compiler memory barrier
prevents reuse of an earlier scan, and an observable sink is updated once per
pass, not per character. Assembly inspection confirmed that trusted counting
does not construct scalar values and that the heavy consumer retains its call
and division. No claim of absolute hardware "non-pipelineability" is made.

### What changed from the original draft

The draft's explicit unchecked macro was only the multibyte part of a reader.
It lacked the ASCII guard supplied by the outer PCRE2 reader. The original
probe returned U+0042 and advanced two bytes on `AB`; ASan also reported a
read past an exact-size one-byte `A` buffer. Being able to read the first
byte was not a sufficient precondition: the trusted reader needs a complete,
valid encoding at a scalar boundary. Both baseline families now check ASCII
before taking the multibyte path.

The draft called the successful-scalar counter "validity only" and had no
observable result for it. The implemented benchmark keeps it as a recovering
count, gives all consumers a sink, and avoids the proposed `fwrite` sink with
reversed arguments. It also replaces the draft's unspecified FNV-1a-based
random generation with SplitMix64 (FNV-1a is used only for fingerprints) and
its five fixed timing runs with calibrated, interleaved samples.

In the draft's mixture, the percentages are by scalar: the expected width is
1.38 bytes, so 75% ASCII scalars are only about 54.3% of the bytes. A 1-in-8
noise choice per generation event adds about 6.7% random bytes on a two-byte
background or 3.4% on a four-byte background. Neither figure is an error rate:
some random bytes are ASCII or participate in valid encodings.

The first review also proposed timing validation followed by a fixed number
of trusted passes. That was deliberately deferred: the interpreter's actual
reuse is the unknown, and separate timings need not add exactly because one
pass can change the next pass's cache state. See the [candidate and interpreter
follow-up](utf8-decoder-survey.md) for experiments that do not assume a reuse
ratio.

## 1. Matching the implementation to the task

The following are median **ns/input byte**, lower being better. These examples
use identical three-byte input and differ only in compiler or consumer.

| Compiler | Trusted consumer | Explicit | DFA | Faster choice |
|---|---|---:|---:|---|
| GCC 14 `-O3` | sum | 0.257 | 0.466 | Explicit, 1.81x |
| GCC 14 `-O3` | count | 0.691 | 0.323 | DFA, 2.14x |
| GCC 14 `-O3` | call | 1.583 | 1.862 | Explicit, 1.18x |
| Clang 19 `-O3` | sum | 0.235 | 0.479 | Explicit, 2.04x |
| Clang 19 `-O3` | count | 0.154 | 0.346 | Explicit, 2.25x |
| Clang 19 `-O3` | call | 1.478 | 1.812 | Explicit, 1.23x |
| Clang 20 `-O3` | sum | 0.246 | 0.455 | Explicit, 1.85x |
| Clang 20 `-O3` | count | 0.156 | 0.344 | Explicit, 2.21x |
| Clang 20 `-O3` | call | 1.452 | 1.791 | Explicit, 1.23x |

Thus selecting the GCC sum winner and reusing it for counting incurs a 2.14x
cost. Selecting the GCC count winner and reusing it for summing incurs a 1.81x
cost. Neither Clang version exhibits that reversal on this corpus.

For checked GCC `-O3` three-byte input there is a smaller reversal: the DFA wins
sum, 0.547 versus 0.616 ns/byte, while explicit wins count, 0.526 versus 0.612.
Reusing the sum winner for count costs about 16%.

On mixed input, explicit wins every sum/count family comparison. The checked
call consumer can become a near tie or reverse: Clang 20 `-Os` favors the DFA,
4.698 versus 5.025 ns/byte.

| Consumer | Trusted: DFA / explicit across nine builds | Checked: DFA / explicit |
|---|---:|---:|
| sum | 1.24-1.54x | 1.10-1.42x |
| count | 1.14-1.45x | 1.08-1.55x |
| call | 1.11-1.19x | 0.93-1.16x |

Small differences, especially around 1%, should not be treated as durable
rankings. The full matrix below includes all corpora, not just these examples.
Values below one favor explicit; values above one favor the DFA.

![All task/family ratios](../build-utf8-bench/combined/task-matching.png)

### The large size-optimization effect

Clang `-Os`, trusted four-byte sum:

- Explicit: **0.204 ns/byte**.
- DFA: **1.262 ns/byte**, or **6.18x** the time.
- A separate seven-sample run measured **6.00x**, so this was not just a single
  anomalous batch.

For that same compiler/corpus, the trusted count ratio is 3.26x, but the trusted
call ratio is only 1.25x. The checked sum ratio is 2.42x.
Clang 20 `-Os` also has a large four-byte count mismatch: 3.29x trusted and
3.22x checked.

The `-Os` DFA sum has a compact byte-at-a-time loop with dependent table loads
and byte-register state updates. This establishes that a different loop was
generated, not a complete microarchitectural explanation of the slowdown.
Do not generalize this outlier to every DFA or compiler.

## 2. How much does trusting input save?

Two different comparisons are useful:

1. Matched family: paired per-round `checked / trusted` ratios.
   Checking overhead is `100 * (ratio - 1)`; time saved by trusting is
   `100 * (1 - 1 / ratio)`.
2. Best available contract: compare the minimum checked median with the
   minimum trusted median for the same compiler, corpus, and consumer.

The second comparison answers what can be saved by choosing the better of the
two implementations for each contract. It does not claim these are the best
possible UTF-8 implementations.

### Best-contract time savings at `-O3`

Percent of checked time saved by using the faster trusted implementation.
These are ratios of medians, not medians of paired ratios.

| Compiler | Corpus | sum | count | call |
|---|---|---:|---:|---:|
| GCC 14 | ASCII | 0.4% | 0.3% | -2.2% |
| GCC 14 | two-byte | 45.7% | 49.1% | 9.1% |
| GCC 14 | three-byte | 52.9% | 38.6% | 16.8% |
| GCC 14 | four-byte | 57.2% | 42.2% | 26.4% |
| GCC 14 | mixed | 0.1% | 22.9% | 1.6% |
| Clang 19 | ASCII | -0.8% | 25.8% | 6.5% |
| Clang 19 | two-byte | 53.9% | 58.3% | 19.3% |
| Clang 19 | three-byte | 55.6% | 72.9% | 22.1% |
| Clang 19 | four-byte | 60.5% | 76.2% | 22.9% |
| Clang 19 | mixed | 18.0% | -0.6% | 13.7% |
| Clang 20 | ASCII | -1.6% | 0.8% | 0.9% |
| Clang 20 | two-byte | 49.7% | 54.6% | 19.7% |
| Clang 20 | three-byte | 53.3% | 72.4% | 18.8% |
| Clang 20 | four-byte | 55.2% | 73.8% | 22.3% |
| Clang 20 | mixed | 19.7% | -1.3% | 11.6% |

The homogeneous multibyte corpora expose large savings that do not carry over
uniformly to mixed input. The expensive consumer reduces the relative benefit,
but does not eliminate it.

### Matched-family overheads

The graph retains negative results rather than clipping them to zero. Bars
are medians of per-round ratios; whiskers are deterministic percentile-bootstrap
95% intervals from 2,000 resamples of the 15 rounds.

![Matched checking overhead](../build-utf8-bench/combined/validation-overhead.png)

Notable cases:

- GCC `-O3`, explicit four-byte sum: **+259%** checking overhead, approximately
  **72%** time saved by trusting.
- Clang `-O3`, explicit four-byte count: **+320%**, approximately **76%** saved.
- GCC `-O3`, explicit mixed sum: **+0.22%**, interval **-0.68% to +0.55%**;
  no resolved gain in this run.
- GCC `-O3`, explicit mixed count: **+29.71%**, interval **+28.25% to +30.67%**.
- Clang `-O3`, explicit mixed sum: **+21.78%**, interval **+20.86% to +22.97%**.
- Clang `-O3`, explicit mixed count: **+0.03%**, interval **-1.99% to +0.89%**.

Those Clang examples are version 19. The latest stock Clang 20 `-O3` gives
**+24.55%** for explicit mixed sum (interval **+23.36% to +24.85%**), but
**-1.22%** for explicit mixed count (interval **-2.42% to +0.57%**).
It likewise resolves a substantial sum benefit but not a count benefit on
mixed input, despite the very large count benefit on homogeneous multibyte input.

These compiler/consumer interactions are too large to replace with a single
"validation costs X%" statement.

### Why can checking appear to help?

GCC `-O3` explicit three-byte count measured **0.691 ns/byte trusted** versus
**0.526 checked**, a paired checking overhead of **-23.07%**. The separate repeat
measured **-24.46%**, interval **-26.54% to -20.62%**.

Assembly shows that the trusted counter does not assemble code points, but
selects its three/four-byte pointer advance through a `setne`/`lea` data
dependency. The checked counter follows separate branches with constant
three/four-byte advances. That is a plausible explanation for a longer
loop-carried dependency despite fewer operations; hardware counters were not
available to prove the precise cause.

This is a real comparison of generated programs, **not negative intrinsic
cost for checking UTF-8**. The matched-pair result includes code-generation
effects. Similarly, the unchecked DFA retains validity-encoding transition
machinery: a small checked/unchecked difference does not mean all validation
work has disappeared from the trusted variant.

## 3. Absolute performance on mixed input

Median ns/input byte. The mixture is 75/15/7/3 percent by generated scalar
width, not by bytes; this corpus contains 6,079,879 scalars in 8,388,605 bytes.

| Compiler | Consumer | Explicit trusted | Explicit checked | DFA trusted | DFA checked |
|---|---|---:|---:|---:|---:|
| GCC `-O2` | sum | 1.968 | 2.166 | 2.464 | 2.813 |
| GCC `-O2` | count | 1.687 | 1.850 | 2.409 | 2.876 |
| GCC `-O2` | call | 4.079 | 4.204 | 4.619 | 4.869 |
| GCC `-O3` | sum | 2.068 | 2.070 | 2.573 | 2.934 |
| GCC `-O3` | count | 1.749 | 2.268 | 2.511 | 2.920 |
| GCC `-O3` | call | 4.273 | 4.344 | 4.801 | 5.042 |
| GCC `-Os` | sum | 1.890 | 2.209 | 2.725 | 2.773 |
| GCC `-Os` | count | 2.167 | 2.272 | 2.699 | 2.622 |
| GCC `-Os` | call | 4.308 | 4.816 | 4.845 | 4.977 |
| Clang 19 `-O2` | sum | 2.070 | 2.085 | 2.712 | 2.740 |
| Clang 19 `-O2` | count | 2.077 | 2.404 | 2.568 | 2.651 |
| Clang 19 `-O2` | call | 4.224 | 4.674 | 4.692 | 4.775 |
| Clang 19 `-O3` | sum | 1.824 | 2.223 | 2.558 | 2.501 |
| Clang 19 `-O3` | count | 2.159 | 2.147 | 2.461 | 2.637 |
| Clang 19 `-O3` | call | 4.104 | 4.755 | 4.617 | 4.809 |
| Clang 19 `-Os` | sum | 2.083 | 2.365 | 2.834 | 2.655 |
| Clang 19 `-Os` | count | 1.928 | 2.367 | 2.533 | 2.899 |
| Clang 19 `-Os` | call | 4.341 | 4.814 | 4.874 | 4.930 |
| Clang 20 `-O2` | sum | 1.815 | 2.353 | 2.576 | 2.583 |
| Clang 20 `-O2` | count | 2.069 | 2.054 | 2.476 | 2.497 |
| Clang 20 `-O2` | call | 3.986 | 4.624 | 4.671 | 4.629 |
| Clang 20 `-O3` | sum | 1.798 | 2.239 | 2.541 | 2.552 |
| Clang 20 `-O3` | count | 2.069 | 2.043 | 2.429 | 2.477 |
| Clang 20 `-O3` | call | 3.941 | 4.457 | 4.510 | 4.525 |
| Clang 20 `-Os` | sum | 1.798 | 2.123 | 2.761 | 2.623 |
| Clang 20 `-Os` | count | 1.838 | 2.473 | 2.663 | 2.669 |
| Clang 20 `-Os` | call | 4.231 | 5.025 | 5.013 | 4.698 |

Neither `-O3` nor `-Os` is a consistent winner.
See the [compiler comparison](../build-utf8-bench/combined/compiler-comparison.png).

The homogeneous trusted sum cases are often around 0.2-0.5 ns/byte, whereas
mixed input is around 1.8-2.8. Sequence ordering and width distribution matter
substantially even without validation. This is consistent with branch and
dependency effects, but these timings alone cannot assign the difference
specifically to mispredictions.

## 4. Malformed input and recovery

The five noisy workloads choose a uniform random byte with probability 1/8
per generation event, otherwise emitting a valid scalar. This is not 12.5%
corrupted bytes or a specified percentage of invalid scalars.

| Corpus | Bytes | Valid scalars | Error events | Randomly generated bytes |
|---|---:|---:|---:|---:|
| ASCII + noise | 8,388,608 | 7,867,868 | 514,389 | 1,048,478 |
| two-byte + noise | 8,388,607 | 4,196,319 | 274,290 | 559,411 |
| three-byte + noise | 8,388,608 | 2,861,546 | 187,118 | 382,073 |
| four-byte + noise | 8,388,605 | 2,170,361 | 141,499 | 288,629 |
| mixed + noise | 8,388,608 | 5,905,086 | 385,341 | 786,480 |
| binary | 8,388,608 | 4,471,062 | 3,474,901 | 8,388,608 |

The noisy corpora produce about 6.1% error events; binary produces 43.7%.
Different numbers of consumer calls are therefore part of these workloads.

There is no uniform recovery winner. For example, GCC `-O3` binary sum favors
explicit (4.864 versus 5.220 ns/byte), while Clang 19 `-O3` favors the DFA
(4.864 versus 5.535 for explicit). GCC's four-byte noisy sum favors the DFA,
whereas its mixed noisy sum favors explicit.

These are recovery comparisons, not measurements of the incremental checking
cost on valid input. Unchecked decoders were never given these corpora.

## Correctness and validation

- Reproduced the original missing-ASCII-guard failure before changing it:
  `"AB"` returned U+0042 and consumed two bytes on the first call.
- Every optimized build passed **4,548,393 self-test sequences**, including all
  **1,112,064 Unicode scalars**, every nonempty truncation of their encodings,
  all one/two-byte strings, explicit recovery-boundary cases, empty input,
  and 100,000 deterministic random strings.
- The independent oracle decides validity from possible scalar completion
  intervals, not the implementation tables or the explicit decoder's tests.
- Tests compare decoded values, consumed lengths, and all consumer results.
  Exact-size allocations expose end overreads under ASan.
- The standalone tests passed ASan, UBSan, integer sanitizers, and Valgrind.
  Intentional unsigned modular arithmetic is excluded from overflow diagnostics.
- Five Python unit tests cover the 96-case matrix, missing/duplicate/unsafe
  cases, normalization, invalid measurements, and percentage denominators.
- End-to-end compiler/JSON/plot smoke runs passed.
- All four canonical PCRE2 configurations were configured, built, and tested.
  The ASan configuration initially exhausted the default 8 MiB stack in
  pre-existing deep-pattern tests; its failed CTest target passed with a
  64 MiB stack. No library source was changed.
- Explicit non-ASan `RunTest -valgrind` passed.

## Uncertainty and scope

- One CPU environment, one 8 MiB size, one seed, and synthetic independent
  character-width choices. No natural-language, clustered, short-string,
  cold-cache, alternate-ISA, or multiple-seed performance claims.
- The 8 MiB buffer is smaller than the reported 24 MiB shared L3 cache;
  this is a repeated-scan workload, not a guaranteed DRAM-bandwidth test.
- Median per-case p90/p10 timing ratios were 1.034-1.048 across builds.
  The worst individual ratio was 1.466. Bootstrap intervals describe
  within-run variation, not independent-host or cross-run uncertainty.
- Raw data retain that variation. The independent repeats of GCC `-O3` and
  Clang `-Os` preserve all 96 cases with seven samples each:
  [GCC repeat](../build-utf8-bench/results/repeat-gcc-O3.jsonl),
  [Clang repeat](../build-utf8-bench/results/repeat-clang-Os.jsonl).
- The count consumer is not a specialized non-continuation-byte counter or a
  boolean validator. No SIMD validator, bulk transcoder, or musl implementation
  was included. These would answer a broader "best possible task kernel"
  question, beyond the requested four implementations.
- No validation/reuse ratio or application-wide speedup is assumed.

## Reproduction and all plots

With the versioned compilers installed on `PATH`, measure all three compiler
versions in one invocation:

```sh
python3 -m venv build-utf8-bench/venv
build-utf8-bench/venv/bin/pip install matplotlib
build-utf8-bench/venv/bin/python maint/RunUtf8Benchmark.py \
  --cc gcc-14 clang-19 clang-20 --cpu 0 --samples 15 --sample-ms 30
```

This machine instead used the locally extracted compiler paths recorded in
the JSON's `runs` entries, with `LD_LIBRARY_PATH` pointing at
`build-utf8-bench/toolchains/root/usr/lib/x86_64-linux-gnu`.
The runner defaults to `gcc clang`, 15 samples, a 50 ms calibration target, and
the first CPU in the process's allowed affinity.

To regenerate plots without measuring again:

```sh
build-utf8-bench/venv/bin/python maint/RunUtf8Benchmark.py \
  --plot-only build-utf8-bench/combined/results.json \
  --output build-utf8-bench/combined
```

All workload/consumer timing plots:

- [GCC -O2](../build-utf8-bench/combined/0-gcc-14-O2-throughput.png)
- [GCC -O3](../build-utf8-bench/combined/0-gcc-14-O3-throughput.png)
- [GCC -Os](../build-utf8-bench/combined/0-gcc-14-Os-throughput.png)
- [Clang 19 -O2](../build-utf8-bench/combined/1-clang-19-O2-throughput.png)
- [Clang 19 -O3](../build-utf8-bench/combined/1-clang-19-O3-throughput.png)
- [Clang 19 -Os](../build-utf8-bench/combined/1-clang-19-Os-throughput.png)
- [Clang 20 -O2](../build-utf8-bench/combined/0-clang-20-O2-throughput.png)
- [Clang 20 -O3](../build-utf8-bench/combined/0-clang-20-O3-throughput.png)
- [Clang 20 -Os](../build-utf8-bench/combined/0-clang-20-Os-throughput.png)

The generated data and plots live in the ignored build directory; this report
is in `maint/`. Preserve the linked results directory alongside the report when
archiving or sharing the measurements. The historical JSON and figures were
not committed to the exploration branch. A clean checkout contains the
reported summaries and the runner, not those files. The command above reruns
the four baseline implementations using the saved harness; it does not
recreate the original timing samples or their binaries.
