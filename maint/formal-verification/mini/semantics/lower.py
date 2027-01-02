"""Lower a small, deliberately strict Clang C11 subset to both stack machines."""

import json
import os
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent


def children(node):
    return node.get("inner", [])


def demand(condition, node):
    if not condition:
        raise ValueError(f"unsupported C: {node.get('kind')} {node.get('opcode', '')} "
                         f"{node.get('type', '')} at {node.get('range', {}).get('begin')}")


def pure(node):
    return (node["kind"] != "CallExpr" and node.get("opcode") != "++"
            and all(pure(a) for a in children(node)))


class Lower:
    """Slots are per invocation, assigned by declaration identity, not spelling."""

    def __init__(self, tree, bits, width, *, llp64=False):
        self.code = []
        self.functions = {}
        self.has_scratch = {}
        self.enums = {}
        self.unit = f"PCRE2_UCHAR{width}"
        self.pointer = f"PCRE2_SPTR{width}"
        self.bytes = width // 8
        self.maximum = 2**bits - 1
        self.size_type = "unsigned long long" if llp64 else (
            "unsigned long" if bits == 64 else "unsigned int")
        self.unit_type = {8: "unsigned char", 16: "unsigned short", 32: "unsigned int"}[width]
        self.entry = f"pcre2_mini_convert_{width}"
        for node in children(tree):
            body = children(node)
            if node["kind"] == "EnumDecl":
                for i, member in enumerate(body):
                    demand(not children(member), member)
                    self.enums[member["id"]] = i
            if node["kind"] == "FunctionDecl" and body and body[-1]["kind"] == "CompoundStmt":
                self.function(node, body[:-1], body[-1])
        if self.entry not in self.functions:
            raise ValueError(f"missing definition of {self.entry}")
        self.functions["pcre2_mini_convert"] = self.functions.pop(self.entry)

    def function(self, node, params, body):
        start = len(self.code)
        signature = node["type"]["qualType"]
        demand(signature.startswith(("int (", "size_t (")) and not node.get("variadic"), node)
        if node["name"] in (self.entry, "scan"):
            demand(signature == f"int ({self.pointer}, size_t, {self.unit} *, size_t, "
                   "size_t *, size_t *)", node)
        if node["name"] == "append":
            demand(signature == f"int ({self.unit} *, size_t, size_t *, {self.pointer}, size_t)", node)
        self.slots = {}
        self.has_array = False
        self.calls_scratch = False
        for p in params:
            demand(p["kind"] == "ParmVarDecl", p)
            self.local(p)
        self.stmt(body)
        # Fallthrough cannot silently start executing the next function.
        self.emit("trap")
        self.functions[node["name"]] = start, len(params), len(self.slots)
        self.has_scratch[node["name"]] = self.has_array or self.calls_scratch

    def local(self, node):
        ty = node["type"]["qualType"]
        demand(ty in ("int", "size_t", "enum kind", self.unit, self.pointer,
                      self.unit + " *", "size_t *", self.unit + "[5]"), node)
        demand(not node.get("storageClass"), node)
        # No local pointer cells. A scratch address can be borrowed by a
        # direct callee, but cannot be saved across a scope boundary.
        if node["kind"] == "VarDecl":
            demand(ty not in (self.pointer, self.unit + " *", "size_t *"), node)
        if ty == "size_t":
            demand(node["type"]["desugaredQualType"] == self.size_type, node)
        if ty == self.unit:
            demand(node["type"]["desugaredQualType"] == self.unit_type, node)
        idx = len(self.slots)
        self.slots[node["id"]] = idx
        return idx

    def slot(self, node):
        demand(node["kind"] == "DeclRefExpr", node)
        return self.slots[node["referencedDecl"]["id"]]

    def emit(self, name, *args):
        self.code.append((name, *args))
        return len(self.code) - 1

    def patch(self, index):
        self.code[index] = (self.code[index][0], len(self.code))

    def address(self, node):
        args = children(node)
        if node["kind"] == "ArraySubscriptExpr":
            demand(pure(args[0]), node)
            self.expr(args[0])
            self.expr(args[1])
        else:
            demand(node["kind"] == "UnaryOperator" and node["opcode"] == "*", node)
            self.expr(args[0])
            self.emit("push", 0)

    def expr(self, node):
        k = node["kind"]
        args = children(node)
        if k in ("IntegerLiteral", "CharacterLiteral"):
            n = int(node["value"])
            demand(0 <= n <= self.maximum, node)
            self.emit("push", n)
        elif k == "DeclRefExpr":
            ref = node["referencedDecl"]
            if ref["kind"] == "EnumConstantDecl":
                self.emit("push", self.enums[ref["id"]])
            else:
                self.emit("fetch", self.slot(node))
        elif k == "ParenExpr":
            self.expr(args[0])
        elif k == "CStyleCastExpr":
            demand(node["castKind"] == "NullToPointer" and
                   args[0]["kind"] == "IntegerLiteral" and args[0]["value"] == "0", node)
            self.emit("nilPtr")
        elif k == "ImplicitCastExpr":
            cast = node["castKind"]
            if cast in ("NullToPointer", "BitCast"):
                demand(args[0]["type"]["qualType"] == "void *", node)
            else:
                demand(cast in ("IntegralCast", "LValueToRValue", "ArrayToPointerDecay", "NoOp"), node)
            self.expr(args[0])
            if cast == "IntegralCast":
                ty = node["type"]["qualType"]
                bound = {self.unit: 2 ** (8 * self.bytes) - 1, "int": 2**31 - 1,
                         "unsigned int": 2**32 - 1, self.size_type: self.maximum,
                         "size_t": self.maximum, "enum kind": 2**31 - 1}
                self.emit("fits", bound[ty])
        elif k == "UnaryExprOrTypeTraitExpr":
            demand(node["name"] == "sizeof" and node["argType"]["qualType"] == self.unit, node)
            self.emit("push", self.bytes)
        elif k == "CallExpr":
            callee = args[0]
            demand(callee.get("castKind") == "FunctionToPointerDecay", node)
            name = children(callee)[0]["referencedDecl"]["name"]
            # Only direct calls to already translated functions. No recursion.
            pc, arity, slots = self.functions[name]
            demand(arity == len(args) - 1 and not (self.has_array and self.has_scratch[name]), node)
            self.calls_scratch |= self.has_scratch[name]
            for a in args[1:]:
                demand(pure(a), a)
                self.expr(a)
            self.emit("invoke", pc, arity, slots)
        elif k == "BinaryOperator":
            op = node["opcode"]
            self.expr(args[0])
            if op == "||":
                branch = self.emit("jz")
                self.emit("push", 1)
                done = self.emit("jump")
                self.patch(branch)
                self.expr(args[1])
                self.emit("negate")
                self.emit("negate")
                self.patch(done)
            else:
                demand(pure(args[0]) and pure(args[1]), node)
                self.expr(args[1])
                if op in ("+", "-", "/"):
                    demand(node["type"]["qualType"] in ("size_t", self.size_type), node)
                self.emit({"==": "same", "!=": "different", "<": "less", ">": "greater",
                           "<=": "atMost", "+": "plus", "-": "minus", "/": "divide"}[op])
        elif k == "UnaryOperator" and node["opcode"] == "!":
            self.expr(args[0])
            self.emit("negate")
        elif k == "UnaryOperator" and node["opcode"] == "++":
            demand(node["isPostfix"] and node["type"]["qualType"] == "size_t", node)
            self.emit("post", self.slot(args[0]))
        else:
            self.address(node)
            self.emit("load")

    def stmt(self, node):
        k = node["kind"]
        args = children(node)
        if k == "CompoundStmt":
            for a in args:
                self.stmt(a)
        elif k == "DeclStmt":
            for decl in args:
                demand(decl["kind"] == "VarDecl", decl)
                i = self.local(decl)
                if decl["type"]["qualType"].endswith("[5]"):
                    demand(not self.has_array and not self.calls_scratch and not children(decl), decl)
                    self.has_array = True
                    self.emit("scratch")
                else:
                    init, = children(decl)
                    self.expr(init)
                self.emit("put", i)
        elif k == "IfStmt":
            demand(len(args) in (2, 3), node)
            self.expr(args[0])
            branch = self.emit("jz")
            self.stmt(args[1])
            if len(args) == 3:
                done = self.emit("jump")
                self.patch(branch)
                self.stmt(args[2])
                self.patch(done)
            else:
                self.patch(branch)
        elif k in ("WhileStmt", "ForStmt"):
            if k == "ForStmt":
                init, unused, cond, step, body = args
                demand(not unused, node)
                self.stmt(init)
            else:
                cond, body = args
            start = len(self.code)
            self.expr(cond)
            done = self.emit("jz")
            self.stmt(body)
            if k == "ForStmt":
                self.stmt(step)
            self.emit("jump", start)
            self.patch(done)
        elif k == "ReturnStmt":
            self.expr(args[0])
            self.emit("ret")
        elif k == "UnaryOperator" and node["opcode"] == "++":
            self.expr(node)
            self.emit("discard")
        elif k in ("BinaryOperator", "CompoundAssignOperator"):
            lhs, rhs = args
            demand(node["opcode"] in ("=", "+="), node)
            demand(lhs["type"]["qualType"] in ("size_t", self.unit, "int", "enum kind"), lhs)
            local = lhs["kind"] == "DeclRefExpr"
            if not local:
                demand(pure(lhs) and pure(rhs), node)
                self.address(lhs)
            elif not pure(rhs):
                # Never lower i = i++ as if the update order were defined.
                demand(lhs["type"]["qualType"] != "size_t" or rhs["kind"] == "CallExpr", node)
            if node["opcode"] == "+=":
                demand(lhs["type"]["qualType"] == "size_t" and lhs.get("opcode") == "*" and
                       children(lhs)[0].get("castKind") == "LValueToRValue" and
                       children(children(lhs)[0])[0]["kind"] == "DeclRefExpr", node)
                self.expr(lhs)
            self.expr(rhs)
            if node["opcode"] == "+=":
                self.emit("plus")
            if local:
                self.emit("put", self.slot(lhs))
            else:
                self.emit("store")
        else:
            demand(False, node)


def parse(path, flags):
    return json.loads(subprocess.check_output(
        [os.getenv("CLANG", "clang"), *flags, "-DPCRE2_STATIC", "-Werror", "-fsyntax-only",
         "-Xclang", "-ast-dump=json", path]))


def import_program(bits, width, flags):
    from check import SOURCE
    return Lower(parse(SOURCE, flags), bits, width)


def portable(work, system, bits, width, flags, examples):
    program = import_program(bits, width, flags)
    lean = system == "lean"
    sep = ", " if lean else "; "

    def seq(items):
        return "[" + sep.join(map(str, items)) + "]"

    def instruction(ins):
        name, *operands = ins
        return ("." if lean else "") + " ".join(map(str, [name, *operands]))

    code = ("[" + (sep + "\n  ").join(map(instruction, program.code)) + "]")
    ext = "lean" if lean else "v"
    file = work / f"Run{bits}x{width}.{ext}"
    text = (HERE / f"Machine.{ext}").read_text()
    text += (f"\ndef program : List Op := {code}\n" if lean else
             f"\nDefinition program : list op := {code}.\n")
    start, params, size = program.functions["append"]
    if params != 5 or size != 6:
        raise ValueError("review append's frame in the rejection proof")
    text += (f"def appendPC : Nat := {start}\n" if lean else
             f"Definition appendPC : nat := {start}.\n")
    text += (HERE / f"Append.{ext}").read_text()
    for i, (fn, g, cap, rc, length, offset, cells) in enumerate(examples):
        pc, _, slots = program.functions[fn]
        cap_arg = ("none" if lean else "None") if cap is None else (
            f"(some {cap})" if lean else f"(Some {cap}%nat)")
        call = (f"checkRun program {pc} {slots} {program.maximum} {seq(g)} {cap_arg} "
                f"{rc} {length} {offset} {seq(cells)}")
        text += (f"#guard {call}\n" if lean else
                 f"Example run{i} : {call} = true. Proof. vm_compute. reflexivity. Qed.\n")
    file.write_text(text)
    cmd = ["lean", "-DwarningAsError=true"] if lean else ["rocq", "compile", "-w", "+default"]
    subprocess.run([*cmd, file.name], cwd=work, check=True, timeout=180)
