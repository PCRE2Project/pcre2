"""Reconstruct Clight from Csyntax in Rocq and check the converter proofs."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
MINI = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from check import declarations, export_csyntax


MINI_PARTS = ("Base.v", "Fragment.v", "Memory.v", "Push.v", "Early.v")
SCAN_PARTS = (
    "S1Scan.v", "S2Memory.v", "S3Emit.v", "S4Token.v", "S5Loop.v",
    "S6Start.v", "S7Call.v", "S8Pass.v", "S9API.v", "S9Frame.v", "S9Result.v", "Objects.v",
)


def check(bits, width, keep):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        if keep:
            work = HERE / f"build{bits}x{width}"
            work.mkdir()
        compile_layout(work, bits, width)


def compile_layout(work, bits, width):
    root = Path(os.environ[f"COMPCERT{bits}"]).resolve()
    model = "32sse2" if bits == 32 else "64"
    config = (root / "compcert.ini").read_text().splitlines()
    if "arch=x86" not in config or f"model={model}" not in config:
        raise ValueError(f"expected CompCert x86_{bits} in {root}")
    shutil.copyfile(MINI.parents[2] / "src/pcre2.h.generic", work / "pcre2.h")
    flags = ["-std=c11", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
    (work / "Mini.i").write_text(declarations(flags))
    export_csyntax(root, work, "Source", width)
    with (work / "Mini.v").open("w") as out:
        word, val, ty = ("Int", "Vint", "tuint") if bits == 32 else ("Int64", "Vlong", "tulong")
        cty, chunk = {8: ("tuchar", "Mint8unsigned"), 16: ("tushort", "Mint16unsigned"),
                      32: ("tuint", "Mint32")}[width]
        out.write(f"""From Stdlib Require Import List ZArith Lia.
From compcert Require Import Coqlib Integers Floats AST Ctypes Cop Clight Clightdefs
  Maps Memory Values Events ClightBigstep.
Require Export Source.
Require Pipeline. Require Import Skips.
Local Open Scope Z_scope.
Module Word := Integers.{word}.
Local Abbreviation sizeVal := Values.{val}.
Local Abbreviation sizeChunk := Mint{bits}.
Local Abbreviation sizeType := {ty}.
Local Abbreviation unitChunk := {chunk}.
Local Abbreviation unitType := {cty}.
Definition stride : Z := {width // 8}.
Definition width : Z := {width}.
""")
        for i in range(1, 14):
            out.write(f"Definition _t'{i} : ident := {127+i}%positive.\n")
        for name in ("fragment", "append", "scan", "pcre2_mini_convert"):
            out.write(f"""
Definition f_{name} := Eval vm_compute in concise Pipeline.f_{name}.
Lemma body_{name} : compact (fn_body Pipeline.f_{name}) = fn_body f_{name}.
Proof. vm_compute. reflexivity. Qed.
""")
        for proof in MINI_PARTS:
            out.write("\n" + (HERE / proof).read_text() + "\n")
    paths = (root / "_CoqProject").read_text().split()
    for i, flag in enumerate(paths):
        if flag in ("-R", "-Q", "-I"):
            paths[i + 1] = str(root / paths[i + 1])
    paths += ["-Q", work, ""]
    for proof in ("Pipeline.v", "Skips.v", "Determinism.v", "Sites.v", "Bridge.v"):
        shutil.copyfile(HERE / proof, work / proof)
    for proof in ("Source.v", "Sites.v", "Pipeline.v", "Skips.v", "Mini.v", "Determinism.v"):
        subprocess.run(["rocq", "compile", *paths, proof], cwd=work, check=True)
    if width == 8:
        # Exercise the actual Csyntax policy independently of the Clang gate.
        shutil.copyfile(HERE.parent / "arithmetic/Canaries.c.in", work / "Operations.i")
        subprocess.run([root / "clightgen", "-csyntax", "Operations.i"], cwd=work, check=True)
        with (work / "Operations.v").open("a") as out:
            out.write("""
Require Sites.
Example sites_regression :
  Sites.stmt (fn_body f_overflow) = false /\\
  Sites.stmt (fn_body f_increment) = false /\\
  Sites.stmt (fn_body f_too_large) = false /\\
  Sites.stmt (fn_body f_wrap) = true.
Proof. vm_compute. repeat split. Qed.
""")
        subprocess.run(["rocq", "compile", *paths, "Operations.v"], cwd=work, check=True)
    with (work / "Scan.v").open("w") as out:
        out.write(f"""From Stdlib Require Import List ZArith Lia.
From compcert Require Import Coqlib Integers Floats AST Ctypes Cop Clight Clightdefs.
From compcert Require Import Globalenvs Memdata Maps Memory Values Events ClightBigstep.
Require Import Mini Determinism Skips.
Import ListNotations.
Local Open Scope Z_scope.
Local Abbreviation sizeVal := Values.{val}.
Local Abbreviation sizeChunk := Mint{bits}.
Local Abbreviation sizeType := {ty}.
Local Abbreviation unitChunk := {chunk}.
Local Abbreviation unitType := {cty}.
Local Abbreviation run := (exec_stmt function_entry2 ge).
Local Abbreviation call := (eval_funcall function_entry2 ge).
""")
        for proof in SCAN_PARTS:
            out.write("\n" + (HERE / proof).read_text() + "\n")
    subprocess.run(["rocq", "compile", *paths, work / "Scan.v"], cwd=work, check=True)
    subprocess.run(["rocq", "compile", *paths, "Bridge.v"], cwd=work, check=True)
    print(f"Clight {bits}/{width}: OK", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bits", type=int, choices=(32, 64))
    parser.add_argument("--width", type=int, choices=(8, 16, 32))
    parser.add_argument("--keep", action="store_true", help="retain new buildBITSxWIDTH directories")
    args = parser.parse_args()
    for bits in ([args.bits] if args.bits else (32, 64)):
        for width in ([args.width] if args.width else (8, 16, 32)):
            check(bits, width, args.keep)
