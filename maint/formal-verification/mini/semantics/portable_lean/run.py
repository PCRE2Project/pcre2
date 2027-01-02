"""Replay the universal proof on each actual Clang import."""

import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from lower import import_program


def compare(width, pc, char, miss, name):
    """One Clang promotion appears on either the variable or the constant."""
    prefix = ""
    if width < 32:
        prefix = f"""
  change pending (n+3) {pc+2} (.fits 2147483647) e [num c] cs h = _
  rw [fitStep (Nat.le_trans _hc (by decide : top ≤ 2147483647))]"""
    return f"""
theorem {name} (p : Block) (len : Nat) (b : Block) (l : Nat) (sz idx : Value)
    (c : Nat) (_hc : c ≤ top) (cs : List Frame) (h : Heap) :
    let e := S p len b l sz idx (num c) (num 4)
    Edge (st {pc} e [] cs h) (st (if c = {char} then {pc+5} else {miss}) e [] cs h) := by
  intro e
  refine ⟨5, ?_⟩
  intro n{prefix}
  change run code mx (n+1) (st {pc+4} e [flag (c == {char})] cs h) = _
  by_cases eq : c = {char}
  · subst c; rfl
  · rw [show flag (c == {char}) = num 0 by simp [flag, eq], ite_eq_right eq]
    rfl
"""


def literal_tests(width):
    # Proof skeleton for the short-circuited disjunction. These expected
    # characters are independent of the imported instructions.
    specials = [92, 63, 42, 43, 124, 46, 94, 36, 123, 125, 91, 93, 40, 41]
    for i in reversed(range(len(specials))):
        c = specials[i]
        pc = 101 if not i else 108 if i == 1 else 117 + (i-2)*9
        remaining = 5 if i == 0 else 7
        yield f"""
theorem tests{i} (c : Nat) (_hc : c ≤ top) (cs : List Frame) (h : Heap) :
    let e := F 4 c
    Edge (st {pc} e [] cs h)
      (st (if c ∈ {specials[i:]} then 223 else 235) e [] cs h) := by
  intro e
  by_cases yes : c = {c}
  · subst c
    exact ⟨{44 if not i else 46-3*i}, fun _ => rfl⟩
  · simp only [List.mem_cons, yes, false_or]"""
        if i < len(specials)-1:
            yield f"    have next := tests{i+1} c _hc cs h"
            yield "    simp only [List.mem_cons] at next"
            yield "    refine Edge.trans ?_ next"
        else:
            yield "    simp only [List.not_mem_nil, ↓reduceIte]"
        yield f"    refine ⟨{remaining}, ?_⟩"
        yield "    intro n"
        if width < 32:
            yield f"    change pending (n+{remaining-2}) {pc+2} (.fits 2147483647) e [num c] cs h = _"
            yield "    rw [fitStep (Nat.le_trans _hc (by decide : top ≤ 2147483647))]"
        yield f"    change run code mx (n+{remaining-4}) (st {pc+4} e [flag (c == {c})] cs h) = _"
        yield f"    rw [show flag (c == {c}) = num 0 by simp [flag, yes]]"
        yield "    rfl"


def fixed_fragments():
    # Trace the four fixed prefixes. Each store has a kernel-checked
    # precondition and a concrete, independently specified value.
    for k, pc, w in [(0, 6, [92, 65]), (1, 25, [92, 122]),
                     (2, 44, [91, 94, 47, 93]), (3, 73, [91, 94, 47, 93, 42])]:
        yield f"  · refine ⟨{6*(k+1) + 5*len(w) + 3}, ?_⟩"
        yield "    intro n"
        cells = "t"
        for j, c in enumerate(w):
            yield f"    change pending (n+{5*(len(w)-j-1)+3}) {pc+5*j+5} .store (F {k} c) [num {c},num {j},ptr temp] (r::cs) (mem g d u o {cells}) = _"
            yield "    rw [storeStep (saveTemp (by simp [ht]))]"
            cells = f"(List.set {cells} {j} (some {c}))"
        yield "    obtain ⟨_,_,_,_,_,rfl⟩ := five ht"
        yield "    rfl"


def generate(work, bits, width):
    flags = ["-std=c11", f"-m{bits}", f"-DPCRE2_CODE_UNIT_WIDTH={width}", "-I", work]
    source = import_program(bits, width, flags)
    entry, arity, slots = source.functions["pcre2_mini_convert"]
    if arity != 6:
        raise ValueError("unexpected public signature")
    # Balanced instruction lookup keeps kernel reduction logarithmic in
    # program size. Leaves are exactly the operations produced by Lower.
    def tree_at(lo, hi):
        if hi - lo == 1:
            return "some (." + " ".join(map(str, source.code[lo])) + ")"
        mid = (lo + hi) // 2
        return f"(if i < {mid} then {tree_at(lo, mid)}\n  else {tree_at(mid, hi)})"

    return f"""
namespace Total
def code (i : Nat) : Option Op :=
  if i < {len(source.code)} then {tree_at(0, len(source.code))} else none
abbrev run := Portable.runWith
abbrev mx : Nat := {2**bits - 1}
abbrev top : Nat := {2**width - 1}
abbrev unitBytes : Nat := {width // 8}
abbrev entry : Nat := {entry}
abbrev slots : Nat := {slots}
"""


def main():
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
        shutil.copy(HERE.parents[4] / "src/pcre2.h.generic", work / "pcre2.h")
        machine = (HERE.parent / "Machine.lean").read_text()
        for bits in [args.bits] if args.bits else (32, 64):
            for width in [args.width] if args.width else (8, 16, 32):
                file = work / f"Total{bits}x{width}.lean"
                proof = (HERE / "Total.lean").read_text()
                proof = proof.replace("-- LITERAL_TESTS", "\n".join(literal_tests(width)))
                proof = proof.replace("-- FIXED_FRAGMENTS", "\n".join(fixed_fragments()))
                file.write_text(machine + generate(work, bits, width) + proof +
                                (HERE / "Copy.lean").read_text() +
                                (HERE / "Transform.lean").read_text() +
                                compare(width, 335, 92, 351, "quoteTest") +
                                compare(width, 351, 63, 360, "oneTest") +
                                compare(width, 360, 42, 368, "manyTest") +
                                (HERE / "Scan.lean").read_text() +
                                (HERE / "Public.lean").read_text())
                subprocess.run(["lean", "-j1", "-DwarningAsError=true", file.name], cwd=work, check=True)
                print(f"Lean portable {bits}/{width}: proved", flush=True)


if __name__ == "__main__":
    main()
