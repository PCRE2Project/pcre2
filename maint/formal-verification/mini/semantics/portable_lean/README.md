# Total correctness on the portable Lean machine

From the repository root, with Lean 4, Python 3, Clang and development
headers for both data models (see [setup](../../../09-operations.md)):

```sh
proof=maint/formal-verification/mini/semantics/portable_lean/run.py
CLANG=/usr/bin/clang python3 -B "$proof"
CLANG=/usr/bin/clang python3 -B "$proof" --bits 32 --width 8 --export inspect
```

The first command checks all six layouts. The second leaves a single
`inspect/Total32x8.lean` in a new directory. Read that file in the editor:
the files here are sections, not standalone modules. Each build joins
[Machine.lean](../Machine.lean), the freshly [imported](../lower.py)
instruction fetch function and the following proofs:

* [Total](Total.lean): compose finite instruction segments, relate
  stores to functional updates and prove `fragment`. The driver expands
  the repeated disjunction and store proofs. The expected literals and
  spells are specified separately from the C import.
* [Copy](Copy.lean): a single iteration, the copy loop and `appendAll`,
  including null destination, insufficient limit and successful write.
* [Transform](Transform.lean): `transform`, `measure`, `spec` and `replay`.
  No instruction, memory or fuel appears in those definitions.
* [Scan](Scan.lean): two possible reads, dispatch, both calls, escape,
  overflow, the induction on the remaining input, and the two anchors.
* [Public](Public.lean): `expected` is the API result; `Done` is execution
  of the imported program. `Total.Mini.imported_converter` connects them.

The theorem takes arbitrary representable input units and length, capacity
fitting the size word, and initialized `src` (or null for the empty input).
Output is null or a distinct `dst` of at least the given capacity. Its
initial contents and those of the two writable size cells can be unknown.
Only private scratch is hidden in the final heap. The result includes all
old destination cells beyond the precise write footprint. The theorem
provides a finite sufficient budget, **not** a budget supplied by the
caller. `#print axioms` reports `propext`, `Classical.choice`, `Quot.sound`;
there are no converter axioms.

Pointers name disjoint typed regions, not addresses. This proof concerns
the deterministic [portable semantics](../../../11-portable.md), not all
ISO C implementations. Trust includes the headers, Clang and the Python
translation to these instructions. Lookup uses a balanced decision tree
instead of list traversal to reduce kernel work. Program counters and
segment lengths are proof hints; a different control flow can require
new hints. See [the worked derivation](../../../13-total.md).
