"""Replay the mini-converter experiments. See chapter 6 for the trust boundary."""

import argparse
import ast
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
PROOFS = {"lean": "Mini.lean", "rocq": "Mini.v", "isabelle": "Mini.thy"}


def run(*args, cwd, capture=False):
    result = subprocess.run(args, cwd=cwd, check=True, text=True,
                            stdout=subprocess.PIPE if capture else None)
    return result.stdout


def extract(source, bits, width):
    """Recognize the converter's restricted C productions, not arbitrary C."""
    if source.count("enum kind {") != 1:
        raise ValueError("expected one definition of enum kind")
    start = source.index("enum kind {")
    helpers = source[start:].replace(f"PCRE2_UCHAR{width}", "unit")
    helpers = helpers.replace(f"PCRE2_SPTR{width}", "input")
    # Only single ASCII punctuation/letters and the escaped backslash.
    char = r"'(?:[\x20-\x26\x28-\x5b\x5d-\x7e]|\\\\)'"
    tokens = re.findall(char + r"|\w+|==|!=|<=|\+=|\+\+|\|\||\S", helpers)
    pos = 0

    def take(expected):
        nonlocal pos
        wanted = expected.split()
        if tokens[pos:pos + len(wanted)] != wanted:
            raise ValueError(f"expected {expected}, got {tokens[pos:pos + len(wanted)]}")
        pos += len(wanted)

    def value():
        nonlocal pos
        t = tokens[pos]
        pos += 1
        if t == "c":
            return t
        if not re.fullmatch(char, t):
            raise ValueError(f"unsupported C unit {t}")
        return str(ord(ast.literal_eval(t)))

    def stores():
        units = []
        while tokens[pos] == "out":
            take(f"out [ {len(units)} ] =")
            units.append(value())
            take(";")
        if not 1 <= len(units) <= 5:
            raise ValueError("fragment exceeds scratch array or is empty")
        take(f"return {len(units)} ;")
        return units

    take("enum kind { START , STOP , ONE , MANY , LITERAL } ;")
    take("static size_t fragment ( enum kind k , unit c , unit * out ) {")
    fragments = {}
    for k in ("START", "STOP", "ONE", "MANY"):
        take(f"if ( k == {k} ) {{")
        fragments[k] = stores()
        if "c" in fragments[k]:
            raise ValueError("nonliteral spelling depends on c")
        take("}")
    take("if ( c ==")
    special = [value()]
    while tokens[pos] == "||":
        take("|| c ==")
        special.append(value())
    take(") {")
    fragments["SPECIAL"] = special
    fragments["QUOTED"] = stores()
    take("}")
    fragments["PLAIN"] = stores()
    take("}")
    # This fixed loop is lifted as a checked prefix extension in the proofs.
    take("static int append ( unit * buffer , size_t limit , size_t * used , input text , size_t n ) {")
    take("if ( n > limit - * used ) return 0 ;")
    take("if ( buffer != ( ( void * ) 0 ) ) {")
    take("for ( size_t i = 0 ; i < n ; i ++ ) buffer [ * used + i ] = text [ i ] ;")
    take("} * used += n ; return 1 ; }")
    # Recognize the scanner and lift the three syntax tests. A different
    # evaluation order or extra operation requires a translator review.
    take("static int scan ( input pattern , size_t length , unit * buffer , size_t limit ,")
    take("size_t * used , size_t * offset ) { unit text [ 5 ] ;")
    take("size_t n = fragment ( START , 0 , text ) ; * used = 0 ; * offset = 0 ;")
    guard = "if ( ! append ( buffer , limit , used , text , n ) ) return MINI_OVERFLOW ;"
    take(guard)
    take("size_t i = 0 ; while ( i < length ) { * offset = i ;")
    take("unit c = pattern [ i ++ ] ; enum kind k = LITERAL ; if ( c ==")
    fragments["ESC"] = value()
    take(") { if ( i == length ) return MINI_ESCAPE ; c = pattern [ i ++ ] ; }")
    for k in ("ONE", "MANY"):
        take("else if ( c ==")
        fragments[k + "_TEST"] = value()
        take(f") k = {k} ;")
    take("n = fragment ( k , c , text ) ;")
    take(guard)
    take("} * offset = length ; n = fragment ( STOP , 0 , text ) ;")
    take(guard)
    take("return MINI_OK ; }")
    take("int pcre2_mini_convert ( input pattern , size_t length , unit * buffer ,")
    take("size_t capacity , size_t * result_length , size_t * error_offset ) {")
    maximum = "4294967295U" if bits == 32 else "18446744073709551615UL"
    take(f"size_t limit = ( {maximum} ) / sizeof ( unit ) - 1 ;")
    take("int rc = scan ( pattern , length , ( ( void * ) 0 ) , limit , result_length , error_offset ) ;")
    take("if ( rc != MINI_OK ) { * result_length = 0 ; return rc ; }")
    take("if ( buffer == ( ( void * ) 0 ) ) return MINI_OK ;")
    take("if ( capacity <= * result_length ) return MINI_SHORT ;")
    take("rc = scan ( pattern , length , buffer , capacity - 1 , result_length , error_offset ) ;")
    take("if ( rc == MINI_OK ) buffer [ * result_length ] = 0 ; return rc ; }")
    if pos != len(tokens):
        raise ValueError("unrecognized helper code")
    return fragments


def native(work, build):
    (work / "pcre2.h").write_bytes((HERE.parents[2] / "src/pcre2.h.generic").read_bytes())
    common = None
    for bits in (32, 64):
        for width in (8, 16, 32):
            flags = [os.getenv("CC", "gcc"), "-std=c99", "-Wall", "-Wextra", "-Werror",
                     "-pedantic", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}",
                     f"-DSIZE_BITS={bits}", "-I", work]
            src = HERE / "pcre2_mini_convert.c"
            code = run(*flags, "-E", "-P", src, cwd=work, capture=True)
            data = extract(code, bits, width)
            if common is not None and data != common:
                raise ValueError("helper translation differs across targets")
            common = data
            libs = []
            if build and bits == 64:
                libs = ["-DWITH_MATCHER", build / f"libpcre2-{width}.a"]
            run(*flags, src, HERE / "test_mini_convert.c", *libs, "-o", "test", cwd=work)
            runner = [os.environ["RUN32"]] if bits == 32 and "RUN32" in os.environ else []
            run(*runner, "./test", cwd=work)
            print(f"{bits}/{width}: C examples and helper import OK", flush=True)
    return common


def prove(name, data, work, export):
    file = PROOFS[name]
    text = (HERE / file).read_text()
    sep = "; " if name == "rocq" else ", "
    for key, values in data.items():
        marker = f"@{key}@"
        if text.count(marker) != 1:
            raise ValueError(f"expected one {marker} in {file}")
        term = values if isinstance(values, str) else "[" + sep.join(values) + "]"
        text = text.replace(marker, term)
    if re.search(r"\b(sorry|oops|admit|Admitted|axiom|Axiom)\b", text):
        raise ValueError("unfinished proof or added axiom")
    for theorem in ("store_safe", "trailing", "overflow", "end_to_end", "buffer_correct"):
        if not re.search(rf"(?im)^(?:lemma|theorem) {theorem}\b", text):
            raise ValueError(f"missing {theorem} in {file}")
    (work / file).write_text(text)
    if name == "isabelle":
        (work / "ROOT").write_text('session Mini_Convert = HOL +\n  theories Mini\n')
    if export:
        (export / file).write_text(text)
        if name == "isabelle":
            (export / "ROOT").write_text((work / "ROOT").read_text())
    commands = {
        "rocq": ["rocq", "compile", "-w", "+default", file],
        "lean": ["lean", "-DwarningAsError=true", file],
        "isabelle": ["isabelle", "build", "-D", ".", "-o", "quick_and_dirty=false",
                     "-o", "threads=2", "Mini_Convert"],
    }
    start = time.monotonic()
    run(*commands[name], cwd=work)
    print(f"{name}: {time.monotonic() - start:.2f}s", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("system", choices=["all", "native", *PROOFS])
    parser.add_argument("--build", type=Path, help="64-bit CMake build with all three static libraries")
    parser.add_argument("--export", type=Path, help="write instantiated proofs to a new directory")
    args = parser.parse_args()
    if args.export:
        args.export.mkdir()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        data = native(work, args.build.resolve() if args.build else None)
        for name in PROOFS:
            if args.system in (name, "all"):
                prove(name, data, work, args.export)


if __name__ == "__main__":
    main()
