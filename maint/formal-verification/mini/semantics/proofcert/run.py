"""Check the mini converter against ProofCert's imported Csyntax on LP64."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


HERE = Path(__file__).resolve().parent
MINI = HERE.parents[1]
ROOT = Path(os.environ["PROOFCERT"]).resolve()
VERIFIER = ROOT / "verifier"
PORT = ROOT / "compcert-port"
BUILD = HERE / ".replay"
sys.path.insert(0, str(HERE.parent))
from check import declarations


def command(*args, capture=False):
    return subprocess.run(args, cwd=BUILD, text=True, check=True,
                          stdout=subprocess.PIPE if capture else None).stdout


def module(name):
    """Build additional ProofCert dependencies locally, not in the checkout."""
    path = Path(*name.split("."))
    target = BUILD / path.with_suffix(".olean")
    if target.exists():
        return
    root = PORT if name.startswith("CompCert.") else VERIFIER
    src = root / path.with_suffix(".lean")
    for dep in re.findall(r"^import ((?:SafeCompCert|CompCert)\.[\w.]+)", src.read_text(), re.M):
        module(dep)
    print("Building", name, flush=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    try:
        command("lean", "-R", root, "-o", target, src, capture=True)
    except subprocess.CalledProcessError as error:
        print(error.stdout)
        raise


def export(width):
    path = BUILD / f"mini{width}.i"
    flags = ["-std=c11", "-m64", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", BUILD]
    path.write_text(declarations(flags))
    sexp = path.with_suffix(".sexp")
    command(PORT / "tools/csyntax2sexp-rs/target/release/csyntax2sexp-rs", path, "-o", sexp)
    source = command("lean", "--run", VERIFIER / "tests/csyntax2lean.lean",
                     sexp, "Mini", "CompCert.Driver.Load", capture=True)
    # Fail if the importer silently selected a different target or unit type.
    checks = f"""
open CompCert
abbrev Mini.fn_pcre2_mini_convert := Mini.fn_pcre2_mini_convert_{width}
example : Archi.ptr64 = true := rfl
example : Mini.fn_fragment.fnReturn = .Tlong .Unsigned noattr := rfl
example : (Mini.fn_fragment.fnParams[1]!).2 = .Tint .I{width} .Unsigned noattr := rfl
"""
    (BUILD / "Program.lean").write_text(source + checks)
    command("lean", "-o", "Program.olean", "Program.lean")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("width", type=int, nargs="*", help="8, 16 or 32 (default: all)")
    parser.add_argument("--keep", action="store_true", help="retain .replay for inspection")
    args = parser.parse_args()
    BUILD.mkdir()
    os.environ.update(TMPDIR=str(BUILD), LEAN_PATH=str(BUILD))
    try:
        for root, namespace in ((PORT, "CompCert"), (VERIFIER, "SafeCompCert")):
            library = root / ".lake/build/lib/lean"
            for obj in (library / namespace).rglob("*.olean"):
                local = BUILD / obj.relative_to(library)
                local.parent.mkdir(parents=True, exist_ok=True)
                local.symlink_to(obj)
        (BUILD / "pcre2.h").write_bytes((MINI.parents[2] / "src/pcre2.h.generic").read_bytes())
        module("SafeCompCert.CsemDirect.Bigstep.Returns")
        module("SafeCompCert.CsemDirect.WP.Steps")
        module("CompCert.Common.EventsDeterminacy")
        module("CompCert.Common.MemoryAllocProof")
        command("lean", "-DwarningAsError=true", "-R", HERE, "-o", "Strategy.olean",
                HERE / "Strategy.lean")
        for width in args.width or (8, 16, 32):
            if width not in (8, 16, 32):
                parser.error("expected 8, 16 or 32")
            print(f"ProofCert LP64/{width}", flush=True)
            export(width)
            for name in ("MiniProof", "Fragment", "Copy", "Calls", "Continuations",
                         "Stack", "Link", "App", "Invoke", "Invariant", "ScanSpec", "Emit",
                         "Decode", "Loop", "Scan", "Public"):
                command("lean", "-DwarningAsError=true", "-R", HERE, "-o", name + ".olean",
                        HERE / (name + ".lean"))
            print(f"ProofCert LP64/{width}: proved", flush=True)
    finally:
        if not args.keep:
            shutil.rmtree(BUILD)


if __name__ == "__main__":
    main()
