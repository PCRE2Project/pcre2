# Mini converter: normalized Clight

With Rocq, multilib GCC and built CompCert x86 trees (including `clightgen`
and `.vo` files), run:

```sh
COMPCERT32=/path/to/x86_32 COMPCERT64=/path/to/x86_64 python3 -B run.py
```

This checks 32- and 64-bit `size_t` with 8-, 16- and 32-bit units. To inspect
one generated proof use `--bits 32 --width 8 --keep` (creates a **new**
`build32x8/`). `Mini.v` contains the normalized program and helper proofs;
`Scan.v` imports it and [Determinism.v](Determinism.v) and checks the scan
and public API proofs. There is no test `main`. A separate `packed_caller`
example proves that the caller conditions admit a real writing call.

`Scan.convert_correct` proves a terminating, empty-trace CompCert
`eval_funcall function_entry2` for the public function for **every** `legal`
caller memory and input. `S7Call.v` specifies permissions, alignment,
non-wrapping byte ranges, disjointness, unit values and representable lengths.
A non-null buffer must be weakly valid even at zero capacity. A null pattern
is allowed only for empty input. The second conjunct, `must_return`,
strengthens the big-step witness to termination of every Clight2 execution
from this call with an empty continuation, with the very same final
memory. It does not quantify over evaluation orders before normalization.

`first_pass` / `walk` (`S5Loop.v`, `S8Pass.v`) define the recursive transform:
anchors, one- and two-unit tokens, exact literal escaping, and the first
fragment overflow or dangling escape at its starting index. `status`,
`reported` and `stored` specify sizing, errors, short buffers and terminated
output. The theorem gives final loads of both cells and the written units,
`Mem.unchanged_on` outside those bytes, and the concrete pass effects,
including scratch allocation and release. It also proves successful replay
under the writing limit. No regex-engine semantics are claimed.

The proof starts at the generated Clight AST. GCC preprocessing, retaining
the needed typedefs and converter declarations/definitions, and
`clightgen -normalize` are trusted translation steps. No proof holes or added axioms:
`Print Assumptions convert_correct` reports the upstream CompCert and Rocq
dependencies (including external-call parameters of the semantics).
