"""Check the C11 source subset and compare the four portable imports."""

from pathlib import Path
import re
import shutil
import tempfile

from check import HERE, ROOT, SOURCE, declarations
from lower import Lower, children, demand, parse


PROFILES = (
    ("i686-linux-gnu", 32, 32, "LITTLE", "signed"),
    ("x86_64-linux-gnu", 64, 64, "LITTLE", "signed"),
    ("x86_64-w64-windows-gnu", 64, 32, "LITTLE", "signed"),
    ("powerpc64-linux-gnu", 64, 64, "BIG", "unsigned"),
)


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


def checked(tree, bits, width, llp64=False):
    findings = list(review(tree))
    if findings:
        raise ValueError(f"inner-scope address (function, variable, byte offset): {findings}")
    # Check the entire definition set, not just helpers reachable in a test.
    for node in children(tree):
        if node["kind"] == "VarDecl":
            raise ValueError(f"global storage: {node['name']}")
        if node["kind"] != "FunctionDecl":
            continue
        for item in descendants(node):
            if item.get("kind") == "UnaryOperator" and item["opcode"] == "&":
                raise ValueError("explicit address-taking needs an escape proof")
            if item.get("castKind") == "ArrayToPointerDecay":
                array, = children(item)
                demand(array["kind"] == "DeclRefExpr" and
                       array["referencedDecl"]["kind"] == "VarDecl", array)
    program = Lower(tree, bits, width, llp64=llp64)
    if set(program.functions) != {"fragment", "append", "scan", "pcre2_mini_convert"}:
        raise ValueError(f"review changed call graph: {program.functions.keys()}")
    return program.functions, program.code


def pointer_canaries(work):
    # A decay into a pointer parameter or a local pointer would pass the
    # old scope-only test: text lives in the outer block of scan.
    marker = "PCRE2_UCHAR text[5];"
    source = SOURCE.read_text()
    if source.count(marker) != 1:
        raise ValueError("review scratch lifetime canaries")
    path = work / "Capture.c"
    for save in ("buffer = text;", "PCRE2_UCHAR *saved = text;"):
        path.write_text(source.replace(marker, marker + "\n  " + save))
        tree = parse(path, ["-std=c11", "-m64", "-DPCRE2_CODE_UNIT_WIDTH=8",
                            "-I", work, "-I", SOURCE.parent])
        try:
            checked(tree, 64, 8)
        except ValueError as e:
            if "PCRE2_UCHAR8 *" not in str(e):
                raise
        else:
            raise ValueError(f"accepted unsupported scratch capture: {save}")


def profiles(work):
    # Only the standard typedefs/macros used by pcre2.h; no foreign libc.
    headers = work / "freestanding"
    headers.mkdir()
    (headers / "stdlib.h").write_text("#include <stddef.h>\n")
    (headers / "inttypes.h").write_text("#include <stdint.h>\n")
    references = {}
    for target, bits, long_bits, endian, char in PROFILES:
        probe = headers / "profile.h"
        probe.write_text(f"""
#include <limits.h>
#include <stddef.h>
#include <stdint.h>
_Static_assert(CHAR_BIT == 8 && 'A' == 65 && '\\\\' == 92, "ASCII bytes");
_Static_assert(sizeof(short) == 2 && sizeof(int) == 4 && sizeof(long long) == 8, "integers");
_Static_assert(sizeof(long) == {long_bits // 8} && sizeof(void *) == {bits // 8}, "data model");
_Static_assert(sizeof(size_t) == sizeof(void *) && sizeof(ptrdiff_t) == sizeof(void *), "sizes");
_Static_assert(__BYTE_ORDER__ == __ORDER_{endian}_ENDIAN__, "endian");
_Static_assert((char)-1 == ({char} char)-1, "char");
""")
        for width in (8, 16, 32):
            flags = ["-std=c11", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
            if (bits, width) not in references:
                path = work / "Mini.i"
                native_flags = [*flags, f"-m{bits}"]
                source = declarations(native_flags)
                if source != declarations(native_flags, configured=True):
                    raise ValueError(f"{bits}/{width}: config.h changes the proof input")
                path.write_text(source)
                reference = checked(parse(path, ["-std=c11", f"-m{bits}"]), bits, width)
                native = Lower(parse(SOURCE, native_flags), bits, width)
                if (native.functions, native.code) != reference:
                    raise ValueError(f"{bits}/{width}: portable proof differs from GCC import")
                references[bits, width] = reference
            tree = parse(SOURCE, [*flags, "-target", target, "-ffreestanding",
                                  "-I", headers, "-include", probe])
            if checked(tree, bits, width, bits != long_bits) != references[bits, width]:
                raise ValueError(f"{target}/{width}: different portable program")
        print(f"{target}: portable source check for 8/16/32 OK", flush=True)


def check():
    doc = (ROOT / "maint/Verification.md").read_text()
    if re.findall(r"^Verified source: `([^`]+)`$", doc, re.M) != [str(SOURCE.relative_to(ROOT))]:
        raise ValueError("verification allowlist disagrees with maint/Verification.md")
    header = ROOT / "src/pcre2.h.generic"
    template = (ROOT / "src/pcre2.h.in").read_text()
    version = r"^#define PCRE2_(?:MAJOR|MINOR|PRERELEASE|DATE) .*"
    if re.sub(version, "", template, flags=re.M) != re.sub(version, "", header.read_text(), flags=re.M):
        raise ValueError("regenerate src/pcre2.h.generic")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        shutil.copyfile(header, work / "pcre2.h")
        shutil.copyfile(ROOT / "src/config.h.generic", work / "config.h")
        fixture = work / "Scopes.i"
        fixture.write_bytes((HERE / "arithmetic/Scopes.c.in").read_bytes())
        for bits in (32, 64):
            tree = parse(fixture, ["-std=c11", f"-m{bits}"])
            if [(f, v) for f, v, _ in review(tree)] != [("expired", "local")]:
                raise ValueError(f"scope canary did not distinguish both lifetimes on x86-{bits}")
        profiles(work)
        pointer_canaries(work)


if __name__ == "__main__":
    check()
