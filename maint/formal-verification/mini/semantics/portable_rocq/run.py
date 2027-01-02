"""Check the portable mini converter proof with fresh Clang imports."""

import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
SEM = HERE.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(SEM))
from lower import import_program


def generate(work, bits, width):
    flags = ["-std=c11", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
    p = import_program(bits, width, flags)
    pc, arity, slots = p.functions["pcre2_mini_convert"]
    if arity != 6 or slots != 8:
        raise ValueError("review converter call frame")
    ops = ";\n  ".join(" ".join(map(str, op)) for op in p.code)
    return f"""
Definition program : list op := [{ops}].
Definition entry : nat := {pc}.
Definition mx : N := {p.maximum}.
Definition unitMax : N := {2**width-1}.
Definition bytes : N := {width//8}.
Definition limit := mx / bytes - 1.
"""


def check(work, args):
    shutil.copyfile(SEM.parents[3] / "src/pcre2.h.generic", work / "pcre2.h")
    for bits in [args.bits] if args.bits else (32, 64):
        for width in [args.width] if args.width else (8, 16, 32):
            f = work / f"Convert{bits}x{width}.v"
            f.write_text((SEM / "Machine.v").read_text() + generate(work, bits, width)
                         + (HERE / "Proof.v").read_text())
            subprocess.run(["rocq", "compile", "-w", "+default", f.name],
                           cwd=work, check=True)
            print(f"portable Rocq {bits}/{width}: OK", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", type=Path)
    parser.add_argument("--bits", type=int, choices=(32, 64))
    parser.add_argument("--width", type=int, choices=(8, 16, 32))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        if args.export:
            work = args.export.resolve()
            work.mkdir()
        check(work, args)
