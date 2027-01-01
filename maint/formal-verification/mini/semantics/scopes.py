"""Flag addresses of inner-scope variables before CompCert lifts declarations."""

import json
import os
from pathlib import Path
import subprocess
import tempfile

from check import HERE, MINI, declarations
from lower import children


def descendants(node):
    yield node
    for child in children(node):
        yield from descendants(child)


def review(tree):
    for fn in children(tree):
        if fn.get("kind") != "FunctionDecl":
            continue
        for body in children(fn):
            if body.get("kind") != "CompoundStmt":
                continue
            # Only direct declarations in the function's outer compound
            # statement have the lifetime we want to rely on here.
            outer = {var["id"] for stmt in children(body) if stmt.get("kind") == "DeclStmt"
                     for var in children(stmt) if var.get("kind") == "VarDecl"}
            inner = {v["id"] for v in descendants(body) if v.get("kind") == "VarDecl"} - outer
            for op in descendants(body):
                if not ((op.get("kind") == "UnaryOperator" and op["opcode"] == "&")
                        or op.get("castKind") == "ArrayToPointerDecay"):
                    continue
                for ref in descendants(op):
                    decl = ref.get("referencedDecl")
                    if decl and decl["id"] in inner:
                        yield fn["name"], decl["name"], op["range"]["begin"]["offset"]


def inspect(path, bits):
    tree = json.loads(subprocess.check_output([
        os.getenv("CLANG", "clang"), "-std=c99", f"-m{bits}", "-fsyntax-only",
        "-Xclang", "-ast-dump=json", path]))
    return list(review(tree))


def check():
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "pcre2.h").write_bytes((MINI.parents[2] / "src/pcre2.h.generic").read_bytes())
        fixture = work / "Scopes.i"
        fixture.write_bytes((HERE / "arithmetic/Scopes.c.in").read_bytes())
        for bits in (32, 64):
            if [(f, v) for f, v, _ in inspect(fixture, bits)] != [("expired", "local")]:
                raise ValueError(f"scope canary did not distinguish both lifetimes on x86-{bits}")
            for width in (8, 16, 32):
                source = work / "Mini.i"
                flags = ["-std=c99", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
                source.write_text(declarations(flags))
                findings = inspect(source, bits)
                if findings:
                    raise ValueError(f"{bits}/{width}: review inner-scope addresses "
                                     f"(function, variable, Mini.i byte offset): {findings}")
    print("Scope canaries and six converter layouts: OK", flush=True)


if __name__ == "__main__":
    check()
