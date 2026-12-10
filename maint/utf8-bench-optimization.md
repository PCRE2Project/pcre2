# UTF-8 decoder optimization: best versus best

Measured 2026-10-24. Follow-up to the [original report](utf8-bench-report.md).

For the wider implementation landscape and the pre-validation versus checked
matching question, see the [source-backed survey](utf8-decoder-survey.md).

**Yes: all four implementation families can be accelerated on some tasks.
No single replacement wins everywhere.** The important gains came from
shortening dependencies and specializing the valid-input path, not simply
minimizing the number of source-level branches.

The [benchmark](utf8-bench.c) preserves the four original implementations.
The [runner](RunUtf8Benchmark.py) enables ten additional candidates with
`--variants`. Baselines and candidates run in the same binary and are
interleaved within sampling rounds. The default still runs only the original
four implementations; no PCRE2 library code was changed.

## Main results

These are paired baseline/candidate speedups at `-O3`: greater than one is
faster. Each confirmation uses a different input-generation seed and the
**same candidate**, without choosing a new winner.

| Candidate and task | GCC 14 speedup | GCC confirmation | Clang 20 speedup | Clang confirmation |
|---|---:|---:|---:|---:|
| Explicit trusted `switch`, three-byte count | **3.54x** | 3.41x | **0.15x** | 0.14x |
| Explicit trusted `shift`, mixed count | 1.09x | 1.09x | **1.43x** | 1.44x |
| Explicit checked `scalar`, four-byte sum | **2.00x** | 1.97x | **1.29x** | 1.32x |
| Machine trusted `specialized`, mixed sum | **1.19x** | 1.20x | **1.41x** | 1.40x |
| Machine checked `unrolled`, four-byte count | **2.07x** | 2.11x | **1.79x** | 1.82x |

The large Clang regression in the first row is intentional evidence, not a
typo. It is why these remain explicit alternatives rather than silently
replacing the baseline.

Some absolute GCC `-O3` measurements, in ns/input byte:

- Trusted explicit three-byte count: **0.697 -> 0.198**.
- Checked explicit four-byte sum: **0.830 -> 0.408**.
- Trusted machine mixed sum: **2.505 -> 2.135**.
- Checked machine four-byte count: **0.584 -> 0.284**.
- Checked machine mixed count: **2.933 -> 1.864**, a paired **1.58x** speedup.

For context, the different-seed 95% bootstrap interval is **3.33-3.56x** for
the GCC trusted three-byte counter, **1.95-2.07x** for the GCC checked
four-byte sum, and **2.04-2.23x** for the GCC checked machine four-byte count.
These are within-run sample intervals, not guarantees across processors.

## 1. Profiling: what actually looked expensive?

Hardware `cycles`, `instructions`, `branches`, and `branch-misses` events are
unavailable under this WSL2 environment. However, **`perf record -e task-clock`
works**. I used software sampling, disassembly, and Callgrind; I did not treat
Callgrind's simulated branch/cache results as hardware measurements.

### Trusted explicit counting: the pointer dependency

Software sampling of GCC's original three-byte counter concentrated in the
load/test and pointer-update loop. Approximately 45% of samples landed on the
test immediately following the next input-byte load. Sampling is not precise
retirement attribution, but disassembly shows the relevant dependency:

```text
load lead byte -> select 3/4-byte length with setcc -> lea next pointer
              -> load next lead byte
```

The `switch` candidate causes GCC to keep separate constant `+3` and `+4`
branches. It eliminates that length-selection dependency on the predictable
homogeneous corpora.

The same C source has the opposite effect with Clang: it turns the switch into
a **lookup of the pointer increment**, followed by a dependent pointer update
and the next input load. The measured three-byte count becomes about seven
times slower than Clang's baseline. This is a concrete example of why looking
only at the C branches or instruction count is insufficient.

The `shift` candidate instead extracts the length from a small bitfield
constant. It removes width branches from counting and helps mixed input, but
the extra dependent shifts are very expensive on homogeneous multibyte input.

### Checked explicit decoding: branch merging helps, but the details matter

I tried the proposed transformation directly:

1. Check that the nominal encoding length is available.
2. Read the needed bytes.
3. Combine continuation/range failures using non-short-circuiting OR.
4. Branch once to a slow recovery path.

The direct `combined` implementation is only **1.014x** as fast on GCC
four-byte sum and **0.946x** on Clang in the final `-O3` comparison. The
confirmation gives 1.025x and 0.944x respectively. It is not the big win by
itself.

The improved `scalar` version additionally:

- forms the scalar with whole-byte arithmetic, subtracting the fixed UTF-8
  prefix contribution;
- checks overlong/range/surrogate restrictions in the scalar domain;
- combines continuation-bit failures into a single mask;
- passes the input pointer **by value** to the slow recovery helper, which
  returns the number of bytes to consume.

That last point matters: Clang's first `combined` version stored and reloaded
the cursor through the stack on the ASCII loop because its address escaped to
the recovery helper. The `scalar` version keeps the cursor in a register.

For example, after a successful four-byte length check:

```c
bad = ((b1 ^ 0x80u) | (b2 ^ 0x80u) | (b3 ^ 0x80u)) & 0xc0u;
if (bad | (value - 0x10000u > 0xfffff))
  goto INVALID;
```

This accepts exactly U+10000 through U+10FFFF with correctly formed
continuations. Three-byte decoding separately excludes overlong values and
surrogates. All size checks precede the potentially out-of-bounds loads.

**Recovery semantics were not relaxed.** On failure the slow path finds the
same maximal potentially valid prefix as before. It does not consume the
entire nominal encoding length or swallow the next starter.

### Machine decoding: fewer lookups and a bounded accepting path

The `direct` DFA expands the byte-class/transition combination into a direct
transition table, indexed by state and raw byte. That removes one lookup for
every continuation byte. It costs **4,608 additional bytes of table storage**;
initialization is outside timing.

The `unrolled` checked decoder uses the lead byte to choose the nominal length,
checks that length once, performs the DFA transitions without per-byte loop
control, and tests the final accepting state once. The rejecting state is
absorbing, so intermediate failures cannot be forgotten. Error recovery uses
the same slow prefix-length helper.

Unrolling also allows the compiler to eliminate scalar construction from
checked counting. The original loop's arbitrary iteration count prevented
some of that reasoning.

Selected Callgrind results, **per scalar**, for 64 KiB of four-byte input,
GCC `-O3`. Counts include the outer consumer loop:

| Implementation / consumer | Instructions | Conditional branches |
|---|---:|---:|
| Explicit checked baseline / sum | 56.43 | 11 |
| Explicit checked combined / sum | 51.62 | 8 |
| Explicit checked scalar / sum | 45.00 | 7 |
| Machine trusted baseline / sum | 49.00 | 5 |
| Machine trusted direct / sum | 44.00 | 5 |
| Machine trusted unrolled / sum | 35.00 | 4 |
| Machine checked baseline / count | 68.00 | 12 |
| Machine checked direct / count | 64.00 | 12 |
| Machine checked unrolled / count | 31.00 | 7 |
| Explicit trusted baseline / count | 14.00 | 3 |
| Explicit trusted switch / count | 14.00 | 4 |

The final two rows are particularly instructive: **the faster GCC counter
executes more branches and approximately the same number of instructions**.

The [complete Callgrind data](../build-utf8-bench/optimization/profile/callgrind-results.json)
retain all 52 profiled combinations: thirteen initial implementations,
four-byte/mixed input, and sum/count consumers. These counts are explanatory
evidence; all reported speedups come from native execution.

## 2. Going beyond a mechanically unchecked DFA

The initial best-versus-best results exposed an awkward case: on mixed input,
the optimized checked DFA could beat every unchecked DFA variant. Its
lead-directed control flow was better than the unchecked state-walking loop.

I therefore did another experiment rather than calling that the final answer.
With validity guaranteed, the lead byte already determines the complete
accepting path. The `machine_novalid_specialized` candidate removes
**all continuation transitions**, retaining the table-based initial payload
mask and decoding the known number of bytes directly.

This is an important scope distinction: **the specialized variant is a
table-assisted decoder, no longer a byte-walking DFA**. It remains in the
machine-derived family to show how much of that implementation can disappear
when input is trusted. It is not evidence that the original DFA loop became
branchless or somehow stopped needing dependent state transitions.

On mixed sum it improves the original machine decoder by **19% in GCC** and
**41% in Clang**, and those gains reproduce. On four-byte sum the speedups are
**1.70x and 1.73x**. It is not uniformly good for counting: the expanded-table
or earlier unrolled versions remain better on some homogeneous corpora.

The existing explicit code already specializes these paths quite well.
Best-versus-best comparisons therefore shrink many of the original large
family gaps.

## 3. Best versus best, after optimization

These are minima of each family's measured **medians**, for the same compiler,
corpus, consumer and contract. Baselines remain eligible. No runtime
workload detector was added. This is a per-cell performance envelope, not a
claim that a single implementation obtains all these results.

Median ns/input byte:

| Compiler | Input | Consumer | Checked explicit | Checked machine | Trusted explicit | Trusted machine-derived |
|---|---|---|---:|---:|---:|---:|
| GCC `-O3` | three-byte | sum | 0.522 | 0.499 | 0.238 | 0.311 |
| GCC `-O3` | three-byte | count | 0.489 | 0.318 | 0.198 | 0.226 |
| GCC `-O3` | three-byte | call | 1.741 | 1.739 | 1.494 | 1.630 |
| GCC `-O3` | four-byte | sum | 0.408 | 0.442 | 0.218 | 0.267 |
| GCC `-O3` | four-byte | count | 0.375 | 0.284 | 0.150 | 0.178 |
| GCC `-O3` | four-byte | call | 1.431 | 1.440 | 1.223 | 1.220 |
| GCC `-O3` | mixed | sum | 1.908 | 1.967 | 1.914 | 2.135 |
| GCC `-O3` | mixed | count | 1.912 | 1.864 | 1.589 | 1.777 |
| GCC `-O3` | mixed | call | 4.304 | 4.332 | 4.190 | 4.254 |
| Clang `-O3` | three-byte | sum | 0.479 | 0.465 | 0.250 | 0.315 |
| Clang `-O3` | three-byte | count | 0.509 | 0.389 | 0.157 | 0.273 |
| Clang `-O3` | three-byte | call | 1.756 | 1.798 | 1.510 | 1.655 |
| Clang `-O3` | four-byte | sum | 0.388 | 0.417 | 0.217 | 0.262 |
| Clang `-O3` | four-byte | count | 0.418 | 0.337 | 0.121 | 0.281 |
| Clang `-O3` | four-byte | call | 1.510 | 1.492 | 1.206 | 1.310 |
| Clang `-O3` | mixed | sum | 2.167 | 2.152 | 1.855 | 1.894 |
| Clang `-O3` | mixed | count | 2.127 | 2.134 | 1.501 | 2.237 |
| Clang `-O3` | mixed | call | 4.294 | 4.378 | 4.092 | 4.225 |

For GCC three-byte counting, the original trusted-family ranking has reversed:
explicit is now about **1.14x faster** than the best trusted machine-derived
variant. But for **checked** counting of the same bytes, the machine family is
still **1.54x faster**. Task and contract matching still matter.

Clang's best trusted explicit four-byte count remains **2.31x faster** than
the best trusted machine-derived alternative. In contrast, mixed sum is
nearly tied between families with Clang after specialization.

![Final best-versus-best matrix](../build-utf8-bench/optimization/specialized/best-vs-best.png)

In this plot, "DFA" on the trusted side includes the explicitly labelled
table-assisted specialization discussed above.

### Compare fixed candidates as well as family minima

The original-versus-variant code walkthrough can be followed directly in
the benchmark:

| Contract | Original | Candidate | What the comparison isolates |
|---|---|---|---|
| Explicit, trusted | [`explicit_trusted`](utf8-bench.c#L90) | [`explicit_trusted_switch`](utf8-bench.c#L310) | Constant cursor increments by width in GCC; Clang instead loads the increment from a table. |
| Explicit, checked | [`explicit_checked`](utf8-bench.c#L129) | [`explicit_checked_scalar`](utf8-bench.c#L400) | Upfront length and combined scalar checks; recovery returns a length without taking the hot cursor's address. |
| Machine, trusted | [`machine_trusted`](utf8-bench.c#L215) | [`machine_trusted_specialized`](utf8-bench.c#L550) | Width dispatch replaces the transition walk; the payload-mask lookup remains. |
| Machine, checked | [`machine_checked`](utf8-bench.c#L237) | [`machine_checked_unrolled`](utf8-bench.c#L576) | Unrolled direct transitions and a final accept test separate validation from scalar assembly. |

For the two **fixed checked candidates** above, the following are medians in
ns/input byte from the final `-O3` run. These are not the best-per-family
minima shown earlier.

| Input / consumer | GCC explicit scalar | GCC unrolled DFA | Clang explicit scalar | Clang unrolled DFA |
|---|---:|---:|---:|---:|
| three-byte / count | 0.5487 | **0.3178** | 0.5087 | **0.3892** |
| four-byte / sum | **0.4078** | 0.4422 | **0.3875** | 0.4173 |
| four-byte / count | 0.3745 | **0.2842** | 0.4184 | **0.3370** |

The counting result is useful for primitive selection: the DFA can drop
scalar assembly, whereas the explicit candidate still needs the scalar for
its range checks. Conversely, the explicit candidate does not need the
expanded table and wins this four-byte sum on both compilers.

Some tradeoffs are large even with a fixed compiler. In the final run the
trusted machine specialization was **0.477x on GCC and 0.542x on Clang** for
three-byte counting versus its baseline (confirmation: 0.464x and 0.539x).
The [trusted unrolled DFA](utf8-bench.c#L517) on four-byte counting was
**1.976x on GCC and 0.226x on Clang** (confirmation: 1.889x and 0.231x).
The non-unrolled direct-table candidates are controls for separating the table
expansion from unrolling. None of these comparisons obliges the interpreter
to use one decoder for every task.

### The remaining benefit of trusting input

Here the comparison uses the best checked implementation **across both
families** and the best unchecked implementation across both families.
Values are percent of checked time saved. "Before" uses the four original
implementations rerun in the same final binary, not yesterday's timings.

| Compiler | Input | Consumer | Before optimization | Best after optimization |
|---|---|---|---:|---:|
| GCC `-O3` | four-byte | sum | 56.6% | **46.6%** |
| GCC `-O3` | four-byte | count | 40.2% | **47.3%** |
| GCC `-O3` | four-byte | call | 25.8% | **14.7%** |
| GCC `-O3` | mixed | sum | -0.6% | -0.3% |
| GCC `-O3` | mixed | count | 23.2% | **14.8%** |
| GCC `-O3` | mixed | call | 1.7% | 2.7% |
| Clang `-O3` | four-byte | sum | 56.6% | **44.0%** |
| Clang `-O3` | four-byte | count | 73.7% | **64.0%** |
| Clang `-O3` | four-byte | call | 21.0% | **19.2%** |
| Clang `-O3` | mixed | sum | 23.6% | **13.8%** |
| Clang `-O3` | mixed | count | -0.8% | **29.4%** |
| Clang `-O3` | mixed | call | 12.9% | **4.7%** |

Optimizing validation shrinks some previously measured benefits; optimizing
trusted counting increases others. The answer still is not one percentage.
Small negative results are retained, not interpreted as negative intrinsic
validation cost. A caller with trusted data can always retain a faster checked
implementation instead of choosing a slower unchecked one.

## 4. What failed, and how robust are the winners?

All candidates and all regressions are retained. The first complete matrix
covered GCC 14 and Clang 20 at `-O2`, `-O3`, and `-Os`, with thirteen
implementations. For every candidate, the following counts include **all**
eligible cells across those six builds. "Faster/slower" means the paired
bootstrap interval lies wholly above/below one; these are exploratory,
unadjusted intervals, not multiple-comparison-corrected hypothesis tests.

| Candidate | Cells | Faster | Slower | Unresolved | Full speedup range |
|---|---:|---:|---:|---:|---:|
| explicit trusted branch | 90 | 24 | 27 | 39 | 0.23-5.06x |
| explicit trusted shift | 90 | 8 | 70 | 12 | 0.15-1.43x |
| explicit trusted switch | 90 | 22 | 44 | 24 | 0.11-4.24x |
| explicit checked combined | 198 | 64 | 88 | 46 | 0.39-1.54x |
| explicit checked scalar | 198 | 150 | 28 | 20 | 0.80-2.33x |
| machine trusted direct | 90 | 54 | 12 | 24 | 0.94-3.04x |
| machine trusted unrolled | 90 | 57 | 14 | 19 | 0.17-3.57x |
| machine checked direct | 198 | 133 | 12 | 53 | 0.93-2.66x |
| machine checked unrolled | 198 | 140 | 42 | 16 | 0.77-4.25x |

The additional trusted specialization was tested at `-O3` in both compilers:
**22 faster, 4 slower, 4 unresolved** cells, range **0.48-1.87x**.
It was not performance-tested at `-O2` or `-Os`; those configurations for
this last candidate remain unmeasured.

The `scalar` checked variant is the strongest broadly useful explicit
candidate, but its recovery-heavy GCC cases can lose. The direct-table DFA
is a relatively conservative improvement. The unrolled checked DFA is strong
on multibyte and mixed counting, but can lose on ASCII or binary input.
None justifies an unconditional production replacement on these data alone.

### Held-out confirmation, without selecting new winners

For the final fourteen-implementation `-O3` matrix, I froze all **192**
per-family/corpus/consumer choices and evaluated those exact choices on another
seed:

- 33 choices retained the original baseline.
- Of 159 candidate choices, **143** had an interval wholly faster than baseline,
  **15** were unresolved, and **one** was slower.
- The one slower choice was Clang's trusted explicit two-byte counter:
  `branch` won the selection run by only 0.8%, then measured **0.968x** baseline
  on confirmation, interval **0.937-0.997x**.

This illustrates why tiny per-cell wins should not drive implementation
selection. The several-fold gains and the important 20-40% gains reproduced.
The [complete frozen-choice results](../build-utf8-bench/optimization/specialized-holdout/frozen-selection.csv)
include baseline choices and the failure.

## 5. Experiment coverage, correctness and limitations

- **Six-build initial matrix:** 1,818 cases, 19,998 samples.
- **Initial different-seed `-O3` confirmation:** 606 cases, 4,242 samples.
- **Final specialized `-O3` matrix:** 636 cases, 6,996 samples.
- **Final different-seed confirmation:** 636 cases, 4,452 samples.
- Two smaller pilot matrices and the Callgrind runs are separate from these
  native timing totals. The pilots used both `-O3` compilers, five samples
  and a 10 ms calibration target: first with five extra candidates, then nine.
  The checked DFA's optimized results motivated the final trusted specialization;
  that tenth candidate was not in the earlier six-build matrix.
- Eleven original corpora; about 8 MiB each; all three original consumers.
  No SIMD, byte-counting replacement, extra input padding or assumed
  validate-once/reuse ratio.
- The scalar counter still counts successful results and recovers after
  errors; it is not boolean validation.
- Every build passed **4,556,585 self-test sequences**, including every scalar
  and its truncations, all one/two-byte strings, random malformed strings,
  explicit recovery cases, and new every-byte mutations of boundary encodings
  followed by ASCII. Values, consumed lengths and all consumers are checked
  against the independent interval oracle.
- Final candidates passed ASan, UBSan, integer sanitizers and Valgrind.
  The profiling CLI rejects malformed corpora for unchecked implementations.
- Seven Python tests check matrix coverage, normalization, comparison
  denominators, variant eligibility and best-versus-best selection.
- The four canonical PCRE2 CMake configurations and explicit non-ASan
  `RunTest -valgrind` passed during this work. The inherited 64 MiB stack
  allowance was used for the existing ASan deep-pattern tests.

Native measurements were serial, CPU-pinned to guest CPU 0 on the same
WSL2/i5-13500 environment as the original report. There are two warmups,
calibration to 20 ms, eleven main samples or seven confirmation samples, and
deterministically shuffled implementation/consumer order per round.
The first full matrix's median p90/p10 ratio was 1.034-1.038 per build; its worst
cell was 1.289. Inputs, samples, metadata and source hashes are preserved.

The bigger DFA is not automatically best when L1 cache is under pressure.
These are repeated scans of 8 MiB, on one CPU environment, with two seeds and
no representative application surrounding the decoder. Software sampling is
not a substitute for hardware cycle/branch counters. Best-per-cell envelopes
are not single deployable algorithms, and the best available scalar
implementations outside this experiment may be faster.

## Reproduce and inspect

With GCC 14, Clang 20 and matplotlib available:

```sh
python3 maint/RunUtf8Benchmark.py --variants --cc gcc-14 clang-20 \
  --samples 11 --sample-ms 20 --cpu 0 \
  --output build-utf8-bench/my-optimization-run
```

The command measures all fourteen current implementations at all three
optimization levels. Add `--opt O3` to reproduce the scope of the final
specialization experiment, and
`--seed 0x3141592653589793 --samples 7` for the confirmation seed.
This environment used the local virtualenv and extracted compiler paths
recorded in each JSON's commands.

Focused profiling requires no new C dependency:

```sh
gcc-14 -std=c99 -O3 -g -DUTF8_BENCH_VARIANTS \
  maint/utf8-bench.c -o build-utf8-bench/utf8-profile

perf record -e task-clock -F 997 -- \
  build-utf8-bench/utf8-profile --profile three explicit_novalid count 300

valgrind --tool=callgrind --collect-atstart=no \
  --toggle-collect=explicit_checked_scalar_sum \
  --cache-sim=yes --branch-sim=yes \
  build-utf8-bench/utf8-profile --profile four explicit_valid_scalar sum 1 65536
```

Results and plots:

- **[Final specialized results JSON](../build-utf8-bench/optimization/specialized/results.json)**
- [Final best-versus-best CSV](../build-utf8-bench/optimization/specialized/best_vs_best.csv)
- [Every final candidate comparison and interval](../build-utf8-bench/optimization/specialized/optimization.csv)
- [GCC candidates, including regressions](../build-utf8-bench/optimization/specialized/0-gcc-14-O3-candidates.png)
- [Clang candidates, including regressions](../build-utf8-bench/optimization/specialized/1-clang-20-O3-candidates.png)
- [Final best-family checking overhead](../build-utf8-bench/optimization/specialized/best-validation-overhead.png)
- [Final different-seed raw results](../build-utf8-bench/optimization/specialized-holdout/results.json)
- [Initial full six-build results](../build-utf8-bench/optimization/final/results.json)
- [Every initial candidate comparison and interval](../build-utf8-bench/optimization/final/optimization.csv)
- [Initial full best-versus-best graph](../build-utf8-bench/optimization/final/best-vs-best.png)
- [Initial confirmation](../build-utf8-bench/optimization/holdout/results.json)

The initial full matrix's exact C and Python sources are archived alongside
its JSON. Current sources match the final specialization JSON hashes.
Generated measurements live in the ignored build directory; preserve those
directories when archiving the report.

### What was saved in Git

The exploration branch saved the final benchmark, runner and written results,
not the historical JSON, figures, native binaries, profiles or the earlier
source snapshots. The file links above refer to the original local analysis
directories; `--plot-only` requires an actual results JSON. A fresh run
produces new data, not a reconstruction of the earlier samples. Running the
current code at all three optimization levels expands the experiment to
fourteen implementations at each level, rather than rerunning the earlier
thirteen-implementation survey exactly.

The saved files in `c014b6e5` match the SHA-256 fingerprints verified against
both final fourteen-implementation result sets in the original session:

| File | SHA-256 |
|---|---|
| [`utf8-bench.c`](utf8-bench.c) | `0a7d1fb8e493f0fe0c543c2dc64cdec00027fb4a4718801b3ca78cac08ddfe45` |
| [`RunUtf8Benchmark.py`](RunUtf8Benchmark.py) | `13450871d2606e049639c7d577a923696e7fb68994285f0be101134fe6078cfa` |

The selection seed was `0x123456789abcdef0`; the confirmation seed was
`0x3141592653589793`. Within each compiler, the binaries had matching
fingerprints between those two runs. To repeat the confirmation method,
freeze each choice from the new selection run and evaluate that same choice
against its baseline in the new confirmation data; do not compare two sets
of independently selected winners.
