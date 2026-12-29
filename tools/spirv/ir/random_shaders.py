#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Random GLSL programs with loops, switches and early exits. This file also interprets each program itself and writes the results
into the shader, which then checks itself (tools/spirv/ir/run.fi).

usage: random_shaders.py <out dir> <count> <seed>"""
import random
import sys

LANES = 8
VARS = "abcd"
MAX_STEPS = 4000


class Break(Exception):
    pass


class Continue(Exception):
    pass


class Return(Exception):
    pass


class TooLong(Exception):
    pass


def wrap(v):
    return (v + 0x80000000) % 0x100000000 - 0x80000000


OPS = {
    "+": lambda a, b: wrap(a + b), "-": lambda a, b: wrap(a - b), "*": lambda a, b: wrap(a * b),
    "&": lambda a, b: a & b, "^": lambda a, b: a ^ b, "|": lambda a, b: a | b,
}
COMPARE = {
    "<": lambda a, b: a < b, "<=": lambda a, b: a <= b, "==": lambda a, b: a == b, "!=": lambda a, b: a != b,
    ">": lambda a, b: a > b, ">=": lambda a, b: a >= b,
}


class Generator:
    """Statements are tuples; text() prints them as GLSL, run() executes them."""

    def __init__(self, rng):
        self.rng = rng
        self.functions = []
        self.loops = 0

    def expr(self, depth=2):
        r = self.rng
        if depth == 0 or r.random() < 0.3:
            return ("var", r.choice(VARS)) if r.random() < 0.7 else ("lit", r.randint(-9, 9))
        if r.random() < 0.15:
            return ("pick", self.cond(1), self.expr(depth - 1), self.expr(depth - 1))
        if self.functions and r.random() < 0.1:
            return ("call", r.randrange(len(self.functions)), self.expr(1), self.expr(1))
        return ("op", r.choice(list(OPS)), self.expr(depth - 1), self.expr(depth - 1))

    def cond(self, depth=1):
        r = self.rng
        if depth and r.random() < 0.25:
            return (r.choice(["and", "or"]), self.cond(0), self.cond(0))
        return ("cmp", r.choice(list(COMPARE)), ("op", "&", self.expr(1), ("lit", r.choice([1, 3, 7]))), ("lit", r.randint(0, 5)))

    def body(self, depth, in_loop, in_switch):
        return [self.statement(depth, in_loop, in_switch) for _ in range(self.rng.randint(1, 3))]

    def statement(self, depth, in_loop, in_switch):
        r = self.rng
        pick = r.random()
        if pick < 0.12 and (in_loop or in_switch):
            return ("if", self.cond(), [("break",)], [])
        if pick < 0.22 and in_loop:
            return ("if", self.cond(), [("continue",)], [])
        if pick < 0.27:
            return ("if", self.cond(), [("return", self.expr())], [])
        if depth == 0 or pick < 0.5:
            return ("set", r.choice(VARS), self.expr())
        if pick < 0.7:
            return ("if", self.cond(), self.body(depth - 1, in_loop, in_switch), self.body(depth - 1, in_loop, in_switch) if r.random() < 0.5 else [])
        if pick < 0.85:
            self.loops += 1
            return (r.choice(["for", "do"]), self.loops, r.randint(1, 5), self.body(depth - 1, True, False))
        cases = [(v, self.body(depth - 1, in_loop, True), r.random() < 0.7) for v in r.sample(range(6), r.randint(1, 4))]
        return ("switch", ("op", "&", self.expr(1), ("lit", 7)), cases, self.body(depth - 1, in_loop, True) if r.random() < 0.7 else None)


def expr_text(e):
    kind = e[0]
    if kind == "var":
        return e[1]
    if kind == "lit":
        return f"({e[1]})"
    if kind == "op":
        return f"({expr_text(e[2])} {e[1]} {expr_text(e[3])})"
    if kind == "pick":
        return f"({cond_text(e[1])} ? {expr_text(e[2])} : {expr_text(e[3])})"
    return f"f{e[1]}({expr_text(e[2])}, {expr_text(e[3])})"


def cond_text(c):
    if c[0] == "cmp":
        return f"({expr_text(c[2])} {c[1]} {expr_text(c[3])})"
    return f"({cond_text(c[1])} {'&&' if c[0] == 'and' else '||'} {cond_text(c[2])})"


def text(stmts, pad):
    out = []
    for s in stmts:
        kind = s[0]
        if kind == "set":
            out.append(f"{pad}{s[1]} = {expr_text(s[2])};")
        elif kind in ("break", "continue"):
            out.append(f"{pad}{kind};")
        elif kind == "return":
            out.append(f"{pad}return {expr_text(s[1])};")
        elif kind == "if":
            out.append(f"{pad}if {cond_text(s[1])} {{")
            out += text(s[2], pad + " ")
            if s[3]:
                out.append(f"{pad}}} else {{")
                out += text(s[3], pad + " ")
            out.append(f"{pad}}}")
        elif kind == "for":
            out.append(f"{pad}for (int i{s[1]} = 0; i{s[1]} < {s[2]}; i{s[1]}++) {{")
            out += text(s[3], pad + " ")
            out.append(f"{pad}}}")
        elif kind == "do":
            out.append(f"{pad}int i{s[1]} = 0; do {{")
            out += text(s[3], pad + " ")
            out.append(f"{pad}}} while (++i{s[1]} < {s[2]});")
        else:
            out.append(f"{pad}switch {expr_text(s[1])} {{")
            for value, body, leaves in s[2]:
                out.append(f"{pad}case {value}:")
                out += text(body, pad + " ")
                if leaves:
                    out.append(f"{pad} break;")
            if s[3] is not None:
                out.append(f"{pad}default:")
                out += text(s[3], pad + " ")
            else:
                out.append(f"{pad}default: break;")
            out.append(f"{pad}}}")
    return out


class Machine:
    def __init__(self, functions):
        self.functions = functions
        self.steps = 0

    def expr(self, e, v):
        kind = e[0]
        if kind == "var":
            return v[e[1]]
        if kind == "lit":
            return e[1]
        if kind == "op":
            return OPS[e[1]](self.expr(e[2], v), self.expr(e[3], v))
        if kind == "pick":
            return self.expr(e[2] if self.cond(e[1], v) else e[3], v)
        return self.call(self.functions[e[1]], self.expr(e[2], v), self.expr(e[3], v))

    def cond(self, c, v):
        if c[0] == "cmp":
            return COMPARE[c[1]](self.expr(c[2], v), self.expr(c[3], v))
        if c[0] == "and":
            return self.cond(c[1], v) and self.cond(c[2], v)
        return self.cond(c[1], v) or self.cond(c[2], v)

    def call(self, body, a, b):
        v = {"a": a, "b": b, "c": 0, "d": 1}
        try:
            self.run(body, v)
        except Return as r:
            return r.args[0]
        return wrap(v["a"] + v["b"] + v["c"] + v["d"])

    def run(self, stmts, v):
        for s in stmts:
            self.steps += 1
            if self.steps > MAX_STEPS:
                raise TooLong
            kind = s[0]
            if kind == "set":
                v[s[1]] = self.expr(s[2], v)
            elif kind == "break":
                raise Break
            elif kind == "continue":
                raise Continue
            elif kind == "return":
                raise Return(self.expr(s[1], v))
            elif kind == "if":
                self.run(s[2] if self.cond(s[1], v) else s[3], v)
            elif kind in ("for", "do"):
                self.loop(s, v)
            else:
                self.switch(s, v)

    def loop(self, s, v):
        for _ in range(s[2]):
            try:
                self.run(s[3], v)
            except Continue:
                pass
            except Break:
                return

    def switch(self, s, v):
        value = self.expr(s[1], v)
        bodies = [(c[1], c[2]) for c in s[2]] + [(s[3] or [], True)]
        start = next((i for i, c in enumerate(s[2]) if c[0] == value), len(s[2]))
        try:
            for body, leaves in bodies[start:]:
                self.run(body, v)
                if leaves:
                    return
        except Break:
            return


def shader(rng):
    g = Generator(rng)
    for _ in range(rng.randint(1, 3)):
        g.functions = g.functions + [g.body(3, False, False)]
    want = [Machine(g.functions).call(g.functions[-1], lane, lane * lane) for lane in range(LANES)]
    lines = ["#version 450", "layout(location = 1) flat in ivec4 k;", "layout(location = 0) out uvec4 r;"]
    for i, body in enumerate(g.functions):
        lines.append(f"int f{i}(int a, int b) {{\n int c = 0, d = 1;")
        lines += text(body, " ")
        lines.append(" return a + b + c + d;\n}")
    values = ", ".join(f"int(0x{w & 0xFFFFFFFF:08X}u)" for w in want)
    lines.append(f"const int want[{LANES}] = int[{LANES}]({values});")
    lines.append(f"void main() {{ r = uvec4(f{len(g.functions) - 1}(k.x, k.y) == want[k.x] ? 0u : 1u, 1u, 0u, 0u); }}")
    return "\n".join(lines) + "\n"


def main():
    out, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    rng = random.Random(seed)
    made = 0
    while made < count:
        try:
            source = shader(rng)
        except TooLong:
            continue
        with open(f"{out}/random_{made:04d}.frag", "w", encoding="utf-8") as f:
            f.write(source)
        made += 1


if __name__ == "__main__":
    main()
