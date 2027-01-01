"""Generate Csyntax arithmetic probes and check experiments 1A, 1B and 1C."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent


def check(bits, keep):
    root = Path(os.environ[f"COMPCERT{bits}"]).resolve()
    model = "32sse2" if bits == 32 else "64"
    config = (root / "compcert.ini").read_text().splitlines()
    if "arch=x86" not in config or f"model={model}" not in config:
        raise ValueError(f"expected CompCert x86_{bits} in {root}")
    paths = (root / "_CoqProject").read_text().split()
    for i, flag in enumerate(paths):
        if flag in ("-R", "-Q", "-I"):
            paths[i + 1] = str(root / paths[i + 1])
    work = HERE / f"build{bits}"
    work.mkdir()
    try:
        # No headers or macros: pass the complete translation unit unchanged.
        for fixture, source in (("Canaries.c.in", "Source.i"), ("Scopes.c.in", "Scopes.i")):
            shutil.copyfile(HERE / fixture, work / source)
            subprocess.run([root / "clightgen", "-csyntax", source], cwd=work, check=True)
        for name in ("Source.v", "Checks.v", "Arithmetic.v", "Examples.v",
                     "Scopes.v", "Lifetime.v"):
            if name not in ("Source.v", "Scopes.v"):
                shutil.copyfile(HERE / name, work / name)
            subprocess.run(["rocq", "compile", *paths, "-Q", work, "", name],
                           cwd=work, check=True)
        print(f"Arithmetic 1A/1B/1C x86-{bits}: OK", flush=True)
    finally:
        if not keep:
            shutil.rmtree(work)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bits", type=int, choices=(32, 64))
    parser.add_argument("--keep", action="store_true", help="retain new buildBITS directories")
    args = parser.parse_args()
    for bits in ([args.bits] if args.bits else (32, 64)):
        check(bits, args.keep)
