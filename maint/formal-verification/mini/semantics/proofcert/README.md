# Mini converter: ProofCert on x86-64

Run from here with the [chapter 10](../../../10-borrowed.md)
ProofCert prerequisites (commit `554a8664e47b9158d5d90c620e6452575683d1b0`,
Rust release exporter and `SafeCompCert.CsemDirect.Exec.Run` and
`CompCert.Driver.Load` built using the same Lean 4.37.1 binary):

```sh
export PROOFCERT=/path/to/proofcert
python3 -B run.py
```

The default checks 8-, 16- and 32-bit units with 64-bit `size_t`. Pass
one or more widths to select a subset. `--keep` retains the local
`.replay` directory (remove it before rerunning). The script uses the
same trusted GCC header slice as `../check.py` but no harness. It runs
the Rust exporter and ProofCert's `tests/csyntax2lean.lean` on the
unchanged definitions. `Program.lean` is regenerated for each width,
with no replacement of function bodies. Lean checks pointer, size and
unit types against the requested target. The C-to-Csyntax front end,
header filtering and Csyntax-to-Lean printer are trusted. Missing Lean
dependencies are compiled under `.replay`, not in the toolchain.

## Kernel-checked statements

The public theorem quantifies over memories, not a list of concrete executions.
An example after it constructs a caller satisfying `Pre` for `?` and
nine writable units, with only the input initialized.
`ExecStmt` and `EvalFuncall` are ProofCert's terminating big-step
relations; `Bigstep.ToSteps` supplies their connection to CompCert's
left-to-right strategy. `E0` is an empty external-event trace.

Start at **`Mini.Public.imported_converter`** in [Public.lean](Public.lean).
Its only hypothesis is `Pre a m₀`, where `a.limit` is public capacity.
The theorem supplies one final memory with all three properties:

1. `Strategy.MustReturn`: from this call at `Kstop`, every step of the
   ProofCert **strategy** is forced, until the prescribed return.
2. `CallReturns`: for any call continuation there exists a first-return
   execution under **Csem**. This is not an all-evaluation-orders theorem.
3. `Result`: exact size cells, emitted units including the terminating
   zero when writing, and the `External` frame described below.

`public_call` constructs the big step even for an arbitrary external
specification. The final theorem uses `closed`, with no opaque external
calls, and proves the required environment properties. [Strategy.lean](Strategy.lean)
combines ProofCert's deterministic step lemmas, expression inversion and
silent-trace uniqueness. No termination or safety premise is handed to
the main proof. See [chapter 14](../../../14-execution.md).

## Reading order for the supporting proofs

* `MiniProof.lean`: `append_reject` executes the imported `fn_append.fnBody`
  on overflow with exactly unchanged memory. `append_query` executes the
  fitting NULL-buffer case and proves exactly one 64-bit counter store,
  its readback, and mathematical addition without wraparound. `Count`
  supplies the local loads, counter and `used ≤ limit`.
* `Copy.lean`: `append_write` handles the fitting non-NULL case, including
  the complete `for` loop by induction on the remaining count. `Copies`
  describes the ordered stores, one destination unit then a local index
  increment per iteration, followed by the counter update. `append_memory`
  proves readback of the entire copied range and preservation of every
  successful load disjoint from that range and outside the index and
  counter blocks. `CopyState` states the post-binding memory and
  separation requirements. Source and
  destination start at block offset zero, with aligned accesses, normalized
  input units, sufficient writable space and a byte-representable limit;
  the non-NULL comparison requires a weakly valid destination. There is
  no five-unit restriction on this theorem. `App.lean` lifts these body
  proofs to `append_call`, including entry, parameter binding, return,
  deallocation, and the caller-visible effects in `AppPost`.
* `Fragment.lean`: `fragment_body` handles every token and every
  representable unsigned unit, including the whole short-circuit chain.
  It proves the returned prefix length and exact ordered scratch writes
  (`Writes`, with `readback` and `preserves` lemmas in `MiniProof.lean`).
  `Calls.lean` lifts this to `fragment_call`, a full `EvalFuncall` including
  allocation, binding, return cast to `size_t`, and freeing all three
  parameter blocks. It requires a live positive scratch block with five
  writable unit slots at offset zero. `Frame` records preservation of
  caller access checks and successful loads across setup and teardown.
* `Continuations.lean`: `api_limit` executes the actual limit initializer.
  From states **after** the first scan assignment, `api_error`, `api_query`
  and `api_short` prove the corresponding imported statement suffixes,
  including the sole counter reset on error and unchanged memory on query
  and short returns. From a successful second-scan state, `api_terminate`
  proves the sole terminating-zero store and its readback. `dangling`
  proves the imported scanner's in-loop return of 1. `scan_escape` starts
  at the `while` head for an arbitrary final index with one remaining
  backslash. It proves the test, offset store, `pattern[i++]`, local
  assignments, early return, exact ordered stores and offset readback.
  These intermediate results alone don't show that the states are
  reached. `Public` derives the states and uses a common `capacity`
  lemma for both outcomes of the short-buffer comparison.
* `Link.lean`: `imported` identifies `program` with the result of
  `makeProgram` on the generated definitions. The four `link...` lemmas
  resolve the function symbols and definitions in its global environment.
  `Stack.lean` proves allocation, parameter binding, framing, and freeing.
  `Invoke.lean` connects actual argument evaluation and casts to the nested
  function calls, their return values, and assignment or branching.
* `Scan.lean`: `scan_call : ScanTheorem` proves the **entire imported C
  scanner**, including function entry and exit. `Invariant.lean` tracks
  the initialized prefix, caller permissions and stack ownership. `Emit`
  connects the two nested C calls through the scratch array and local
  length. `Decode` handles the reads with postincrement, quoting and token
  selection. `Mini.runLoop` in `Loop.lean` proves
  the `while` loop and epilogue by induction on the remaining units, not
  by bounded evaluation. A quoted pair consumes two units; an ordinary
  token consumes one.

`ScanSpec.lean` defines `scanSpec` and `scanRest` by recursive spelling,
independently of the C execution. In both query and writing modes, `Post`
gives the length of the accepted prefix and exact offset. A dangling
escape returns 1 at the backslash. The first non-fitting fragment returns
2 at its starting index (0 for the opening anchor, input length for the
closing anchor). Success returns 0 at input length. `second_pass` proves
that a successful scan gives the same result with any limit large enough
for its text.

`Pre` requires representable lengths and limits, separate writable
counter blocks, and normalized readable input at each unit index, with
representable byte offsets. A nonempty input must be separate from the
destination and both counters. A non-NULL destination must be separate
from both counters, weakly valid and writable up to the limit, with byte
extent at most 2⁶⁴. Pointers start at block offset zero. `External` gives
readback for every written unit and preserves caller permissions and
successful loads in other old blocks and at or beyond the written prefix
in the destination. The frame excludes the two counter blocks as a whole;
their values at offset zero are proved separately.

The main theorems print their axiom dependencies. No evaluator budget,
`native_decide`, proof holes or external solver assumptions are used.
No regex matching semantics are claimed.
