"""Arithmetic a model writes, worked out by Simeon: never run as code.

The stepped build (steps.py) asks a local model how each figure of a model answer is worked out, as plain
arithmetic: `{"name": "PV", "expr": "1000 / 1.05**3"}`. Its step 5 is then what build-subject's `checks.py` is,
without the model's own code ever running: each expression is parsed, only numbers, the earlier figures' names,
+ − × ÷ and powers, brackets and a short list of a Casio fx-82EX's functions are allowed, and it's worked out here.

    evaluate("1000 / 1.05**3")                      → 863.837…
    evaluate("PV * 2", {"PV": 863.84})              → 1727.68
    evaluate("__import__('os')")                    → raises Bad
"""
from __future__ import annotations

import ast
import math
import re

# what a Casio fx-82EX has, by the names a model reaches for
FUNCS = {
    "sqrt": math.sqrt, "ln": math.log, "log": math.log10, "log10": math.log10, "exp": math.exp,
    "abs": abs, "min": min, "max": max, "round": round, "floor": math.floor, "ceil": math.ceil,
    "sin": math.sin, "cos": math.cos, "tan": math.tan, "asin": math.asin, "acos": math.acos, "atan": math.atan,
    "factorial": math.factorial, "comb": math.comb, "perm": math.perm,
}
CONSTS = {"pi": math.pi, "e": math.e}
MAX_POWER = 10_000          # 1.05**10000 is fine; 10**10**10 is not
MAX_ARG = 1000              # factorial, comb, perm: a calculator's own limits are far below this
MAX_LEN = 400               # one figure's arithmetic, not a program
BIG = 1e300


class Bad(ValueError):
    """An expression Simeon won't work out: not arithmetic, or too big."""


def _clean(expr: str) -> str:
    """As a model writes it, to Python's arithmetic: × ÷ − ^, a thousands space or comma, a % sign."""
    s = str(expr).strip()
    s = s.replace("×", "*").replace("·", "*").replace("÷", "/").replace("−", "-").replace("–", "-").replace("^", "**")
    s = s.replace("√", "sqrt")
    s = re.sub(r"(?<=\d)[  ](?=\d{3}\b)", "", s)            # 10 889 → 10889
    s = re.sub(r"(?<=\d),(?=\d{3}\b)", "", s)                     # 10,889 → 10889
    s = re.sub(r"(\d+(?:\.\d+)?)\s*%", r"(\1/100)", s)            # 5% → (5/100)
    return s


def numbers_in(expr: str) -> list[float]:
    """The numbers written in an expression (to see it was worked from the question's own figures)."""
    try:
        tree = ast.parse(_clean(expr), mode="eval")
    except SyntaxError:
        return []
    return [float(n.value) for n in ast.walk(tree) if isinstance(n, ast.Constant) and isinstance(n.value, (int, float))
            and not isinstance(n.value, bool)]


def is_literal(expr: str, names: dict | None = None) -> bool:
    """Just a number typed in, nothing worked out: "863.84", "(863.84)", "-12"."""
    try:
        tree = ast.parse(_clean(expr), mode="eval").body
    except SyntaxError:
        return False
    while isinstance(tree, ast.UnaryOp):
        tree = tree.operand
    return isinstance(tree, ast.Constant)


def evaluate(expr: str, names: dict | None = None) -> float:
    names = dict(names or {})
    if len(str(expr)) > MAX_LEN:
        raise Bad("too long for one figure's arithmetic")
    try:
        tree = ast.parse(_clean(expr), mode="eval")
    except SyntaxError as e:
        raise Bad(f"not arithmetic: {expr!r}") from e

    def ev(n):
        if isinstance(n, ast.Expression):
            return ev(n.body)
        if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)) and not isinstance(n.value, bool):
            return n.value
        if isinstance(n, ast.Name):
            if n.id in names:
                return names[n.id]
            if n.id in CONSTS:
                return CONSTS[n.id]
            raise Bad(f"{n.id} isn't a figure worked out before it")
        if isinstance(n, ast.UnaryOp) and isinstance(n.op, (ast.UAdd, ast.USub)):
            v = ev(n.operand)
            return v if isinstance(n.op, ast.UAdd) else -v
        if isinstance(n, ast.BinOp):
            a, b = ev(n.left), ev(n.right)
            for x in (a, b):
                if isinstance(x, int) and abs(x) > BIG:
                    raise Bad("too big to work out")
            if isinstance(n.op, ast.Add):
                return a + b
            if isinstance(n.op, ast.Sub):
                return a - b
            if isinstance(n.op, ast.Mult):
                return a * b
            if isinstance(n.op, ast.Div):
                if b == 0:
                    raise Bad("division by zero")
                return a / b
            if isinstance(n.op, ast.Pow):
                if abs(b) > MAX_POWER or (abs(a) > 1e6 and abs(b) > 100):
                    raise Bad("a power too big to work out")
                r = a ** b
                if isinstance(r, complex):
                    raise Bad("a power with no real result")
                return r
            if isinstance(n.op, ast.Mod) and b != 0:
                return a % b
            raise Bad("only + − × ÷ and powers")
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in FUNCS and not n.keywords:
            args = [ev(a) for a in n.args]
            if n.func.id in ("factorial", "comb", "perm") and any(abs(x) > MAX_ARG for x in args):
                raise Bad(f"{n.func.id} of numbers that big")
            try:
                return FUNCS[n.func.id](*[int(a) if n.func.id in ("factorial", "comb", "perm") else a for a in args])
            except (ValueError, TypeError, OverflowError) as e:
                raise Bad(f"{n.func.id}: {e}") from e
        raise Bad(f"not arithmetic: {ast.unparse(n) if hasattr(ast, 'unparse') else type(n).__name__}")

    try:
        v = ev(tree)
        if isinstance(v, bool) or not isinstance(v, (int, float)):
            raise Bad("not a number")
        if isinstance(v, int) and abs(v) > BIG:
            raise Bad("too big to work out")
        v = float(v)
    except (OverflowError, RecursionError, MemoryError) as e:
        raise Bad("too big to work out") from e
    if math.isnan(v) or math.isinf(v) or abs(v) > BIG:
        raise Bad("not a number")
    return v
