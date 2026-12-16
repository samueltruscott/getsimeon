r"""Every tr(english, swedish[, dutch]) call in Simeon's sources, found by reading their
string literals properly (JS: "…", '…', `…${…}…`; Swift: "…\(…)…"), so a line can be given
a third language beside the two it has, where it's written.

    python3 tools/i18n/trcalls.py list            the calls, as JSON: file, English, Swedish, Dutch
    python3 tools/i18n/trcalls.py missing         the English lines with no Dutch yet (unique)
    python3 tools/i18n/trcalls.py apply nl.json   write each Dutch line in, from {english source: dutch source}
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
JS_FILES = [ROOT / "src/build_app.py", ROOT / "src/squirrel.py"]
SWIFT_FILES = sorted((ROOT / "local/mac-app/Sources").glob("*.swift"))


def js_literal(s, i):
    """End index (exclusive) of the JS string literal starting at s[i], or -1."""
    q = s[i]
    if q not in "\"'`":
        return -1
    j = i + 1
    while j < len(s):
        c = s[j]
        if c == "\\":
            j += 2; continue
        if q == "`" and c == "$" and s[j + 1:j + 2] == "{":
            j = js_expr_end(s, j + 2)
            if j < 0: return -1
            continue
        if c == q:
            return j + 1
        if c == "\n" and q != "`":
            return -1
        j += 1
    return -1


def js_expr_end(s, j):
    """Inside ${…}: the index just past its closing brace."""
    depth = 1
    while j < len(s):
        c = s[j]
        if c in "\"'`":
            e = js_literal(s, j)
            if e < 0: return -1
            j = e; continue
        if c == "{": depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0: return j + 1
        j += 1
    return -1


def swift_literal(s, i):
    if s.startswith('"""', i):
        e = s.find('"""', i + 3)
        return -1 if e < 0 else e + 3
    if s[i] != '"':
        return -1
    j = i + 1
    while j < len(s):
        c = s[j]
        if c == "\\":
            if s[j + 1:j + 2] == "(":
                depth, j = 1, j + 2
                while j < len(s) and depth:
                    if s[j] == '"':
                        e = swift_literal(s, j)
                        if e < 0: return -1
                        j = e; continue
                    if s[j] == "(": depth += 1
                    elif s[j] == ")": depth -= 1
                    j += 1
                continue
            j += 2; continue
        if c == '"':
            return j + 1
        if c == "\n":
            return -1
        j += 1
    return -1


def calls(path, lit):
    s = path.read_text(encoding="utf-8")
    out = []
    for m in re.finditer(r"(?<![\w.$])tr\(", s):
        i = m.end()
        args = []
        while len(args) < 3:
            while i < len(s) and s[i] in " \t\r\n": i += 1
            e = lit(s, i)
            if e < 0: break
            args.append((i, e))
            i = e
            while i < len(s) and s[i] in " \t\r\n": i += 1
            if i < len(s) and s[i] == ",":
                i += 1; continue
            break
        if len(args) >= 2 and i < len(s) and s[i] == ")":
            out.append({"file": str(path.relative_to(ROOT)), "at": m.start(),
                        "en": s[args[0][0]:args[0][1]], "sv": s[args[1][0]:args[1][1]],
                        "nl": s[args[2][0]:args[2][1]] if len(args) > 2 else None,
                        "sv_end": args[1][1]})
    return out


def everything():
    return [c for f in JS_FILES for c in calls(f, js_literal)] + [c for f in SWIFT_FILES for c in calls(f, swift_literal)]


def unparsed(path):
    s = path.read_text(encoding="utf-8")
    n = len(re.findall(r"(?<![\w.$])tr\(", s))
    return n - len(calls(path, js_literal if path.suffix == ".py" else swift_literal))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "list":
        print(json.dumps(everything(), ensure_ascii=False, indent=1))
    elif cmd == "missing":
        seen = {}
        for c in everything():
            if c["nl"] is None:
                key = ("swift" if c["file"].endswith(".swift") else "js") + "\t" + c["en"]
                seen.setdefault(key, c["sv"])
        print(json.dumps([{"kind": k.split("\t")[0], "en": k.split("\t", 1)[1], "sv": v} for k, v in seen.items()], ensure_ascii=False, indent=1))
    elif cmd == "stats":
        for f in JS_FILES + SWIFT_FILES:
            u = unparsed(f)
            if u: print(f"{f.relative_to(ROOT)}: {u} tr( not in the usual form")
        a = everything()
        print(len(a), "calls;", sum(1 for c in a if c["nl"] is None), "without Dutch;",
              len({(c['file'].endswith('.swift'), c['en']) for c in a if c['nl'] is None}), "unique lines to translate")
    elif cmd == "apply":
        nl = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))    # {"js\t<en src>" or "swift\t<en src>": dutch src}
        done = 0
        for f in JS_FILES + SWIFT_FILES:
            kind = "swift" if f.suffix == ".swift" else "js"
            cs = [c for c in calls(f, js_literal if kind == "js" else swift_literal) if c["nl"] is None and f"{kind}\t{c['en']}" in nl]
            s = f.read_text(encoding="utf-8")
            for c in sorted(cs, key=lambda c: -c["sv_end"]):
                s = s[:c["sv_end"]] + ", " + nl[f"{kind}\t{c['en']}"] + s[c["sv_end"]:]
                done += 1
            f.write_text(s, encoding="utf-8")
        print(done, "Dutch lines written in")
