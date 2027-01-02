# 6. From C to a checkable model

[Contents](README.md) · [Previous: The experiment](05-experiment.md) · [Next: Three proofs](07-proofs.md)

There are two kinds of failure we want. If we introduce a C construct
whose meaning our importer does not know, **translation should stop**.
If we write a perfectly comprehensible but incorrect character test,
**translation should succeed and a theorem should fail**. These failures
tell a maintainer to do different things.

## Replay first

On Linux x86-64 with Python 3, GCC with multilib and the provers below
on `PATH`, run from the repository root:

```sh
python3 maint/formal-verification/mini/check.py all
```

Use `native`, `lean`, `rocq` or `isabelle` instead of `all` to run just
the C step or the C step and one prover. If the kernel cannot execute
32-bit binaries, install the user-mode emulator and set
`export RUN32=qemu-i386` first. That is how the three 32-bit runs were
executed here. The script does not silently skip missing targets.

For a first read with an editor, create a **new** directory of
instantiated files. Edit the originals in `mini/`, not these copies.

```sh
python3 maint/formal-verification/mini/check.py all --export /tmp/mini-read
cd /tmp/mini-read
rocq compile -w +default Mini.v
lean -DwarningAsError=true Mini.lean
isabelle build -D . -o quick_and_dirty=false -o threads=2 Mini_Convert
```

`--export` writes the generated inputs before checking them so even a
failed proof can be inspected. By default the driver uses a temporary
directory. Isabelle maintains a separate session cache. To force that
session to rebuild, add `-c` to the `isabelle build` command.

For a comparison with the real matcher, from the repository root:

```sh
cmake -S . -B /tmp/mini-build -DPCRE2_BUILD_PCRE2_16=ON \
  -DPCRE2_BUILD_PCRE2_32=ON -DPCRE2_SUPPORT_JIT=OFF \
  -DPCRE2_BUILD_TESTS=OFF -DPCRE2_BUILD_PCRE2GREP=OFF
cmake --build /tmp/mini-build --target pcre2-8-static pcre2-16-static pcre2-32-static
python3 maint/formal-verification/mini/check.py all --build /tmp/mini-build
```

The optional libraries are linked only in the 64-bit runs. The
[native harness](mini/test_mini_convert.c) checks the size and pointer
widths, explicit expected spellings, capacity boundaries, untouched
storage, a syntax error, zero and high units. With the libraries it
also compiles and matches examples, including a newline and a slash.
It is not a proof by testing.

## Reconstructing the tools

These were the latest stable upstream prover releases we found on
28 December 2026. Pin them for replay; "latest" is not reproducible.
The older Coq package used in chapter 2 was not used for this study.

| Tool | Upstream installation used | Check |
|---|---|---|
| Rocq 9.3.1, Stdlib 9.2.0 | [Rocq release](https://github.com/rocq-prover/rocq/releases/tag/V9.3.1), built with opam 2.6.1, OCaml 4.14.1 and Dune 3.25.0 | `rocq --version` |
| Lean 4.37.1 | [Linux x86-64 distribution](https://github.com/leanprover/lean4/releases/tag/v4.37.1), `Init` only; no Mathlib | `lean --version` |
| Isabelle2026 | [Isabelle distribution](https://isabelle.in.tum.de/), HOL heap, no AFP | `isabelle version` |

For Rocq, in an initialized opam installation with a supported OCaml
compiler, install both packages. A core-only install lacks the list
library used here. Stdlib has its own release numbering.

```sh
opam switch create mini ocaml-system
opam install --switch=mini rocq-core.9.3.1 rocq-stdlib.9.2.0
opam exec --switch=mini -- rocq --version
```

Run the driver under `opam exec --switch=mini -- python3 ...` or put the
switch's `bin` first on `PATH`. The opam index host was unavailable
here, so we initialized a local repository from
[opam-repository at 615049cf](https://github.com/ocaml/opam-repository/tree/615049cf461cc4a82f1bd518e335095e927923ac).
For Lean, extract `lean-4.37.1-linux.tar.zst` and add its `bin`. The
archive SHA-256 was
`dd354d8f12414de3ca9c53290c70c38f4272bd6d6c9b659da24fd3438873bea1`.
Do not discard the interpreter's `.ir` files even for a proof-only build.

For Isabelle, add the extracted Linux distribution's `bin` to `PATH`
and check `isabelle build -n HOL`. With the distribution servers
unreachable from this host, we used the Linux installation from the
publisher's `makarius/isabelle:Isabelle2026` image, amd64 manifest
`sha256:1391fd09d21c64073707bb2ed372c48b9d9b5f04c073e8620d7d565d10866fd1`.
No GUI is needed. Use the complete distribution if space allows: even
batch startup looks for Scala sources and bundled components.

## What does the command check?

```text
 pcre2_mini_convert.c + real pcre2.h.generic + GCC (six preprocessings)
            |                                     |
            | restricted recognition              | compile and run
            v                                     v
     one common set of numbers                C examples
            |
     +------+------+       fixed model definitions, specifications
     |      |      |       and proofs in three handwritten templates
     v      v      v
  Mini.v Mini.lean Mini.thy
     |      |      |
   Rocq   Lean   Isabelle
```

[check.py](mini/check.py) is short enough to audit. It copies the real
generic header into the temporary include directory as `pcre2.h`. For
each width it runs the preprocessor with `-m32` or `-m64`, `-std=c11`
and the chosen `PCRE2_CODE_UNIT_WIDTH`. It then recognizes one very
restricted family of programs. This is **not a general C parser**.
The exact spelling of GCC's `NULL` and `SIZE_MAX` expansions matters.
Another toolchain may be rejected despite compiling correct C.

### What varies automatically

Take the `ONE` arm of `fragment`:

```c
if (k == ONE)
{
  out[0] = '[';
  out[1] = '^';
  out[2] = '/';
  out[3] = ']';
  return 4;
}
```

The reader consumes stores in increasing order starting at zero.
It accepts only a nonempty prefix of at most five cells, demands the
matching return count, and converts supported character constants to
numbers. The resulting substitutions in the three languages are:

```text
Rocq:      | One => [91; 94; 47; 93]
Lean:      | .one => [91, 94, 47, 93]
Isabelle:  "fragment One = [91, 94, 47, 93]"
```

These numbers come from C. The **other** occurrence of `[91,94,c,93]`
in each proof's `spell` function is written by hand. That separation
is essential. Deriving both sides from the same C initializer would
turn `fragment_ok` into little more than a consistency check on our
generator.

The importer also extracts the literal escape set, both possible
literal spellings and the three syntax tests in `scan`. In particular
the backslash value in the grammar is **not** substituted from the
scanner. Changing the scanner does not change what the grammar requires.

### What is manually lifted

The recognizer accepts exactly the supported control-flow shapes for
the scratch writes, copy loop, cursor updates, scanner and wrapper.
For example, this C operation:

```c
if (n > limit - *used)
  return 0;
if (buffer != NULL)
{
  for (PCRE2_SIZE i = 0; i < n; i++)
    buffer[*used + i] = text[i];
}
*used += n;
```

is represented by a fit test, prefix concatenation and an updated
natural-number cursor. The translation of that **fixed shape** is
handwritten in the proof files. The reader checks that the shape is
still present; it does not derive a simulation theorem for it.
Changing `>` to `>=` makes the importer complain, not the arithmetic
prover. A reviewer must reconsider the interpretation before extending
the recognizer.

In particular, `pass` returns the requested text even for a sizing
pass. This is ghost information: the C implementation stores only its
length. `copy` applies the resulting writes to a list of optional cells
in one operation rather than interleaving them with the scanner.
This abstracts away observable intermediate states. It depends on
stable, separate input, output and control objects, and on the second
pass not failing after a successful fit check. The same transformation
would be suspect for a converter with callbacks or overlapping buffers.

## What has to be trusted?

1. The selected header, ABI, preprocessing, compiler for the examples,
   and ordinary meaning of the small C subset. In particular the
   recognizer starts at `enum kind`, not at the definitions of the
   PCRE2 types or of the result codes.
2. The Python reader and the human correspondence between its accepted
   syntax and the fixed model in each language. No proof kernel has
   checked that correspondence. There is no Clight, ProofCert or
   AutoCorres2 import hidden in the command.
3. The specification itself, including the interpretation of the
   emitted regex fragment. All three proofs could share a mistaken
   reading of the manual.
4. The installed proof systems and libraries. The driver requires
   named results, rejects common unfinished-proof markers and propagates
   checker failures. These are engineering checks, not an adversarial
   audit of theorem statements. Read the statements too.

The six C runs must produce identical extracted equations. Then each
prover runs **once**, not six times: its natural-number results are
parametric in the limit and unit values. This is not six machine-model
proofs. For example the C result of `limit - *used` agrees with natural
subtraction only if `*used <= limit`. The next chapter shows why the
induction hypothesis needs exactly that premise.
