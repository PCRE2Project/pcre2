# Total correctness of the imported mini converter

From the repository root, with Python 3, Clang, 32- and 64-bit development
headers, and Rocq with Stdlib on `PATH`, run:

```sh
CLANG=/usr/bin/clang python3 maint/formal-verification/mini/semantics/portable_rocq/run.py
```

For each `-m32`/`-m64` and `PCRE2_CODE_UNIT_WIDTH=8/16/32`, the driver
copies `src/pcre2.h.generic` as `pcre2.h`, parses the unchanged
`pcre2_mini_convert.c` including its headers, and calls the existing
[Clang importer](../lower.py). Add `--export build` (a new directory) and
inspect `build/Convert<bits>x<width>.v` for
the exact input to `rocq compile`: [Machine.v](../Machine.v), the generated
instruction list, entry point and target constants, then [Proof.v](Proof.v).
Each compilation ends with `Print Assumptions imported_converter` (expected:
`Closed under the global context`). By default the build is temporary.

## Statement

`imported_converter` quantifies over every list `g` of representable units
whose length fits `size_t`. `src` is the initialized region of that length;
the input pointer may instead be null for the empty list. Capacity is any
`size_t`. Output is either null (query), or `dst` with at least that many
cells. `d` includes arbitrary old cell values, including `None` for
uninitialized cells and any suffix beyond capacity. The two distinct size
cells and private scratch have arbitrary initial contents.

* **A.** There exist a finite number of steps and a final heap such that
  every sufficient fuel runs the generated program from the public entry to
  `Some (status, heap)`. No input-independent fuel cutoff is assumed. In
  particular, no failing cast, checked arithmetic, out-of-bounds access,
  uninitialized load or other VM failure occurs.
* **B.** `spec` specifies status, both size cells and the entire destination.
  `pass` tests each fragment against `SIZE_MAX / sizeof(unit) - 1` before
  recursing; the opening anchor always fits (`bounds`). The first failing
  fragment gives overflow (2) at its start, including the end anchor at the
  input length. An unpaired final backslash reached first gives escape (1)
  at that backslash. Both return length zero. Otherwise the offset is the
  input length and the result length excludes the terminator. A query
  succeeds (0) regardless of capacity. Writing with capacity at most the
  result length gives short (3). All errors and queries preserve `d`.
  A successful write replaces just the output prefix and the subsequent
  zero cell (`fill` uses `skipn` on the original destination). In every case
  the source is unchanged.
* **C/D.** `convert`, `pass`, `ordinary` and `spell` define the recursive
  text transformation independently of VM execution: `\A`, then `?` as
  `[^/]`, `*` as `[^/]*`, backslash plus a unit as that literal, all
  other units literal, then `\z`. `special` enumerates exactly which
  literals get a protective backslash. Units including zero are data.
  `replay` proves the successful first result is unchanged at any limit
  accommodating it. The second scan and final terminator are proved, not
  assumed.

## Proof and boundary

`walked` connects finite instruction segments to the existing `run`.
`link` composes these proofs with the actual caller stack and shared heap;
`normalize` uses pointwise simulation rather than a function-extensionality
axiom. `fragment` checks every short-circuit arm. `copy_loop` inducts on
the uncopied suffix, `scan_loop` on the unconsumed glob. The PC numbers
and segment lengths are proof hints, not a replacement program: all
dispatches use `program`. Changes to the lowering or control flow may
require updating the proof.

This is a theorem for the [portable machine](../../../11-portable.md),
not a verified translation from ISO C. Clang, preprocessing, target type
choices, Python lowering and serialization remain trusted. Disjoint live,
aligned regions are represented by separate typed blocks; this does not
prove callers supply such regions, address-space feasibility, arbitrary C
evaluation orders, or compiler correctness. Only the modeled regions are
observable; private scratch is not part of the API result. No claim is
made about regex matching semantics or the production PCRE2 converter.
