"""Check both order analyses on freshly exported CompCert Csyntax."""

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
from check import declarations


def check(work, bits, width):
    root = Path(os.environ[f"COMPCERT{bits}"]).resolve()
    config = (root / "compcert.ini").read_text().splitlines()
    model = "32sse2" if bits == 32 else "64"
    if "arch=x86" not in config or f"model={model}" not in config:
        raise ValueError(f"expected CompCert x86_{bits} in {root}")
    shutil.copyfile(MINI.parents[2] / "src/pcre2.h.generic", work / "pcre2.h")
    flags = ["-std=c99", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
    (work / "Mini.i").write_text(declarations(flags))
    shutil.copyfile(HERE / "canaries.c.in", work / "Canary.i")
    for name in ("Mini", "Canary"):
        subprocess.run([root / "clightgen", "-csyntax", name + ".i"],
                       cwd=work, check=True)
    chunk = {8: "Mint8unsigned", 16: "Mint16unsigned", 32: "Mint32"}[width]
    with (work / "Mini.v").open("a") as out:
        out.write(f"\nDefinition unitChunk := {chunk}.\n")
        out.write(f"Definition sizeChunk := Mint{bits}.\n")
    paths = (root / "_CoqProject").read_text().split()
    paths += ["-Q", work, ""]
    for name in ("Mini", "Canary", "Calls", "Orders", "Projection", "Scalar",
                 "Effects", "Resources", "Check"):
        proof = work / (name + ".v")
        if name not in ("Mini", "Canary"):
            shutil.copyfile(HERE / proof.name, proof)
        subprocess.run(["rocq", "compile", *paths, proof], cwd=root, check=True)
    print(f"Order {bits}/{width}: 2A and 2B OK", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bits", type=int, choices=(32, 64))
    parser.add_argument("--width", type=int, choices=(8, 16, 32))
    parser.add_argument("--keep", action="store_true", help="retain new buildBITSxWIDTH directories")
    args = parser.parse_args()
    for bits in ([args.bits] if args.bits else (32, 64)):
        for width in ([args.width] if args.width else (8, 16, 32)):
            if args.keep:
                work = HERE / f"build{bits}x{width}"
                work.mkdir()
                check(work, bits, width)
            else:
                with tempfile.TemporaryDirectory(dir=HERE) as work:
                    check(Path(work), bits, width)
