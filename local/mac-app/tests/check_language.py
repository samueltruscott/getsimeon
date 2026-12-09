"""Every line the Mac app shows is in English, Swedish and Dutch (Sources/Language.swift).

Fails when
- text is put on screen straight from an English literal (Text("…"), Button("…"), a
  step title, an error message…) instead of through tr(English, Swedish, Dutch), or
- a tr() line has no Dutch, or
- its languages don't carry the same values: every \\(…) in the English must be in the
  Swedish and the Dutch, or they would say less than the English does.

    python3 tests/check_language.py
"""
import pathlib
import re
import sys

SOURCES = pathlib.Path(__file__).resolve().parent.parent / "Sources"
# Names and words that are the same in both
SAME = {"Simeon", "BETA", "Claude Code", "Codex", "Auto", "English", "Svenska", "Nederlands", "Python", "OK", ""}
# Where a literal on these goes on screen
SHOWN = re.compile(r'(?:\bText|\bButton|\bLabel|\.help|\bTextField|\bSection|\bPicker|\bsegButton|\bdropCaption'
                   r'|\bsettingField|\bsettingText|\blabeledMenu|\bstep\(\s*[^,()]+,|title:|blurb:|action:'
                   r'|errorMessage\s*=|lastError\s*=|stageLabel\s*=|restoreNote\s*=|progress\s*=|\.failed|\.missing'
                   r'|panel\.message\s*=|"error":(?:[^"\n\]]*\?)?|\bDeskProblem\(|\.why\s*\?\?|\.failure\(|Refused\(message:'
                   r'|problems\.append\()\s*\(?\s*"')


def string_at(src, i):
    """The literal starting at src[i] == '"': (its text, the index after it). Nested \\( ) are
    skipped whole, strings inside them too."""
    assert src[i] == '"'
    j, out = i + 1, []
    while j < len(src):
        c = src[j]
        if c == "\\" and src[j + 1] == "(":
            depth, k = 1, j + 2
            while depth:
                if src[k] == '"':
                    _, k = string_at(src, k)
                    continue
                depth += {"(": 1, ")": -1}.get(src[k], 0)
                k += 1
            out.append(src[j:k]); j = k
        elif c == "\\":
            out.append(src[j:j + 2]); j += 2
        elif c == '"':
            return "".join(out), j + 1
        else:
            out.append(c); j += 1
    raise ValueError("unterminated string")


def tr_args(src, i):
    """The two arguments of the tr( at src[i:], each as its literals joined."""
    j, depth, args, cur = i + 3, 1, [], []
    while depth:
        c = src[j]
        if c == '"':
            s, j = string_at(src, j); cur.append(s); continue
        if c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
            if depth == 0:
                break
        elif c == "," and depth == 1:
            args.append("".join(cur)); cur = []
        j += 1
    args.append("".join(cur))
    return args


def interpolations(s):
    """Every \\(…) in a literal's text, however deeply its parentheses nest."""
    out, i = [], 0
    while (i := s.find("\\(", i)) >= 0:
        depth, k = 1, i + 2
        while depth and k < len(s):
            depth += {"(": 1, ")": -1}.get(s[k], 0); k += 1
        out.append(s[i:k]); i = k
    return out


problems = []
pairs = 0
for f in sorted(SOURCES.glob("*.swift")):
    src = f.read_text(encoding="utf-8")
    code = re.sub(r"//[^\n]*", lambda m: " " * len(m.group()), src)   # comments out, same offsets
    line = lambda k: src.count("\n", 0, k) + 1
    for m in re.finditer(r"\btr\(", code):
        if f.name == "Language.swift" and "func tr" in code[max(0, m.start() - 10):m.start()]:
            continue
        a = tr_args(code, m.start())
        if len(a) == 2:
            problems.append(f"{f.name}:{line(m.start())}: no Dutch: \"{a[0][:70]}\"")
            continue
        if len(a) != 3:
            continue
        pairs += 1
        # the values, not words quoted inside them (" (version …)" is " (versie …)" in Dutch)
        vals = lambda x: sorted(re.sub(r'"[^"]*"', '""', v) for v in interpolations(x))
        for other, name in ((a[1], "Swedish"), (a[2], "Dutch")):
            if vals(a[0]) != vals(other):
                problems.append(f"{f.name}:{line(m.start())}: the {name} doesn't carry the same values: "
                                f"{interpolations(a[0])} vs {interpolations(other)}")
    for m in SHOWN.finditer(code):
        q = m.end() - 1
        text, _ = string_at(code, q)
        plain = text
        for v in interpolations(text):
            plain = plain.replace(v, "")
        if plain.strip() in SAME or not re.search(r"[A-Za-z]{2}", plain):
            continue
        problems.append(f"{f.name}:{line(q)}: English only: \"{text[:70]}\"")

for p in problems:
    print("  " + p)
print(f"{pairs} lines in all three languages; " + (f"{len(problems)} problem(s)" if problems else "none English-only."))
sys.exit(1 if problems else 0)
