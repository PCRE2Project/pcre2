"""Run examples or prove the mini converter contract in each C model."""

import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
MINI = HERE.parent
SOURCE = MINI / "pcre2_mini_convert.c"


def units(s):
    return list(map(ord, s))


def examples(width):
    """Function, input, capacity (None means query), status, length, offset, final cells."""
    for g, w in [("", r"\A\z"), ("a?.", r"\Aa[^/]\.\z"),
                 (r"\**", r"\A\*[^/]*\z"), ("+", r"\A\+\z")]:
        yield "pcre2_mini_convert", units(g), len(w) + 2, 0, len(w), len(g), units(w) + [0, 99]
    top = 2**width - 1
    yield "pcre2_mini_convert", [0, top], 7, 0, 6, 2, [92, 65, 0, top, 92, 122, 0]
    yield "pcre2_mini_convert", [63], None, 0, 8, 1, []
    yield "pcre2_mini_convert", [], 0, 3, 4, 0, []
    yield "pcre2_mini_convert", [63], 8, 3, 8, 1, [99] * 8
    yield "pcre2_mini_convert", [42, 92], 1, 1, 0, 1, [99]
    # Force overflow on the opening anchor without constructing a huge pattern.
    yield "scan", [], None, 2, 0, 0, []


def harness(width):
    """One self-checking freestanding main, with no library calls."""
    unit = f"PCRE2_UCHAR{width}"
    yield "int main(void) {"
    for i, (fn, g, cap, rc, length, offset, cells) in enumerate(examples(width), 1):
        yield "{"
        yield f"{unit} g[{max(1, len(g))}], b[{cap or 1}]; size_t n, off;"
        for j, x in enumerate(g):
            yield f"g[{j}] = {x}U;"
        for j in range(cap or 1):
            yield f"b[{j}] = 99;"
        output = "b" if cap is not None else "((void *)0)"
        yield f"if ({fn}(g,{len(g)},{output},{cap or 0},&n,&off) != {rc}) return {i};"
        yield f"if (n != {length} || off != {offset}) return {i};"
        for j, x in enumerate(cells or [99]):
            yield f"if (b[{j}] != {x}U) return {i};"
        for j, x in enumerate(g):
            yield f"if (g[{j}] != {x}U) return {i};"
        yield "}"
    yield "return 0; }"


def command(*args, cwd=None, capture=False):
    return subprocess.run(args, cwd=cwd, text=True, check=True, timeout=180,
                          stdout=subprocess.PIPE if capture else None).stdout


def declarations(flags):
    # Keep the preprocessed bodies intact. The unrelated libc declarations
    # include long double, which the ProofCert exporter does not support.
    text = command("gcc", *flags, "-E", "-P", SOURCE, capture=True)
    start = text.index("enum { MINI_OK,")
    types = re.findall(r"^typedef [^;\n]+ (?:size_t|(?:__)?uint(?:8|16|32)_t|"
                       r"\*?PCRE2_(?:UCHAR|SPTR)(?:8|16|32));$", text[:start], re.M)
    return "\n".join([*types, text[start:]])


def existing(work, system, bits, width, flags):
    path = work / f"mini{bits}x{width}.i"
    path.write_text("\n".join([declarations(flags), *harness(width)]) + "\n")
    if system == "compcert":
        root = Path(os.environ[f"COMPCERT{bits}"]).resolve()
        config = (root / "compcert.ini").read_text().splitlines()
        model = "32sse2" if bits == 32 else "64"
        if "arch=x86" not in config or f"model={model}" not in config:
            raise ValueError(f"expected a CompCert x86_{bits} build in {root}")
        trace = command(root / "ccomp", "-interp", path.name, cwd=work, capture=True)
        if "program terminated (exit code = 0)" not in trace:
            raise RuntimeError(f"no successful CompCert main return: {trace}")
        command(root / "clightgen", "-normalize", path.name, cwd=work)
        proof = path.with_suffix(".v")
        with proof.open("a") as out:
            word = "Int64" if bits == 64 else "Int"
            val = "Vlong" if bits == 64 else "Vint"
            out.write(f"\nModule Word := {word}.\n")
            out.write(f"Local Abbreviation sizeVal := Values.{val}.\n")
            out.write(f"Local Abbreviation sizeChunk := Mint{bits}.\n")
            out.write((HERE / "ClightReject.v").read_text())
        paths = (root / "_CoqProject").read_text().split()
        command("rocq", "compile", *paths, proof, cwd=root)
    else:
        root = Path(os.environ["PROOFCERT"]).resolve()
        exporter = root / "compcert-port/tools/csyntax2sexp-rs/target/release/csyntax2sexp-rs"
        sexp = path.with_suffix(".sexp")
        command(exporter, path, "-o", sexp, cwd=work)
        command("lake", "env", "lean", "--run", HERE / "ProofCert.lean", sexp,
                cwd=root / "verifier")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    systems = {"compcert": "clight", "proofcert": "proofcert",
               "rocq": "portable_rocq", "lean": "portable_lean"}
    parser.add_argument("system", choices=(*systems, "all"))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--export", type=Path, help="retain the example inputs in a new directory")
    mode.add_argument("--proofs", action="store_true",
                      help="run the universal proof developments instead of the example matrix")
    mode.add_argument("--source", action="store_true",
                      help="run the CompCert source, Clight, arithmetic and order experiments")
    args = parser.parse_args()
    if args.source:
        if args.system != "compcert":
            parser.error("--source requires compcert")
        subprocess.run([sys.executable, "-B", HERE / "scopes.py"], check=True)
        for experiment in ("clight", "arithmetic", "order"):
            subprocess.run([sys.executable, "-B", HERE / experiment / "run.py"], check=True)
        print("All CompCert experiments passed.")
        return
    selected = systems if args.system == "all" else [args.system]
    if args.proofs:
        for system in selected:
            subprocess.run([sys.executable, "-B", HERE / systems[system] / "run.py"], check=True)
        print("All selected public converter proofs passed.")
        return
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        if args.export:
            work = args.export.resolve()
            work.mkdir()
        (work / "pcre2.h").write_bytes((MINI.parents[2] / "src/pcre2.h.generic").read_bytes())
        for system in selected:
            for bits in ([64] if system == "proofcert" else [32, 64]):
                for width in (8, 16, 32):
                    flags = ["-std=c99", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
                    if system in ("compcert", "proofcert"):
                        existing(work, system, bits, width, flags)
                    else:
                        from lower import portable
                        portable(work, system, bits, width, flags, examples(width))
                    print(f"{system} {bits}/{width}: OK", flush=True)


if __name__ == "__main__":
    main()
