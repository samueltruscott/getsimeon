# -*- coding: utf-8 -*-
"""Formatting helpers for the maths-heavy BE601 content.

Two kinds of field, handled differently because the app renders them differently:

  HTML fields (prompt, answer, method, working, trap) are inserted raw. Here caret
  exponents become <sup>, Unicode subscript letters become <sub>, and every bare
  < or > that is not one of our own tags is escaped — "x < 4" must not open a tag.

  Plain fields (points, note, title, …) are passed through esc() by the app, so they
  must contain no HTML at all. Subscript letters, which most fonts draw badly, are
  flattened to ordinary letters (f′ᵧ → f′y, as the official sheets write it).
"""
import re

_TAG = re.compile(r"</?(?:b|i|u|br|sup|sub|div|ol|ul|li|span|table|tr|td|th)\b[^<>]*>")
_EXP = re.compile(r"\^(\((?:[^()]|\([^()]*\))*\)|[−\-]?\d+(?:\.\d+)?|[−\-]?[A-Za-z])")
_SUBS = [("ₓₓ", "xx"), ("ₓᵧ", "xy"), ("ᵧₓ", "yx"), ("ᵧᵧ", "yy"), ("ₓ", "x"), ("ᵧ", "y")]


def _wraps(e):
    """True when the first "(" is closed by the very last ")"."""
    depth = 0
    for i, ch in enumerate(e):
        depth += (ch == "(") - (ch == ")")
        if depth == 0 and i < len(e) - 1:
            return False
    return True


def _sup(m):
    e = m.group(1)
    if e.startswith("(") and e.endswith(")") and _wraps(e):
        e = e[1:-1]                                   # x^(−2/3) → x<sup>−2/3</sup>
    return f"<sup>{e}</sup>"


def html(s):
    if not isinstance(s, str):
        return s
    for a, b in _SUBS:
        s = s.replace(a, f"<sub>{b}</sub>")
    s = _EXP.sub(_sup, s)
    keep = []
    def stash(m):
        keep.append(m.group(0))
        return f"\x00{len(keep)-1}\x00"
    out = _TAG.sub(stash, s).replace("<", "&lt;").replace(">", "&gt;")
    return re.sub(r"\x00(\d+)\x00", lambda m: keep[int(m.group(1))], out)


def plain(s):
    if isinstance(s, list):
        return [plain(v) for v in s]
    if not isinstance(s, str):
        return s
    s = re.sub(r"</?[a-z]+[^<>]*>", "", s)            # no tags in escaped fields
    for a, b in _SUBS:
        s = s.replace(a, b)
    return s


HTML_KEYS = {"prompt", "answer", "method", "working", "trap"}


def fields(items):
    out = []
    for d in items:
        e = {}
        for k, v in d.items():
            if k in HTML_KEYS:
                e[k] = [html(x) for x in v] if isinstance(v, list) else html(v)
            else:
                e[k] = plain(v)
        out.append(e)
    return out
