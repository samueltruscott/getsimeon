"""Where a model answer's numbers come from: the calculations behind them, for the study page.

A build's `checks.py` (step 5) already recomputes every answer. While it does, it records each figure it
works out with what went into it:

    from course_context.traces import Traces
    T = Traces(WORK)                                   # the build's work folder
    T.add("M24-1.1", ebie / ce * 100, "EBIE ÷ CE × 100", {"EBIE": ebie, "CE": ce}, source="Formula sheet: ROCE")
    T.save()                                           # → traces_raw.json in the work folder

Then `python -m course_context traces <id> --work <folder>` keeps only what holds up against the plan as
written, and writes it beside the plan as `traces.json`:

- a trace is kept only if its result is a figure the model answer actually shows (to the answer's own
  rounding, or as a percentage of it); anything else is dropped, never shown
- each input is matched to the figure the question or the answer shows for it, if any (`on`), so the page
  can light it up; an input shown nowhere is still named in the calculation, unlit
- the plan itself (questions, answers, marking points) is never read for writing, only for checking

So traces can't change a plan, and can't show a number the plan doesn't. The page uses them when a number
in a model answer is tapped: "11.7 = EBIE 5 567 ÷ CE 47 418 × 100", with the inputs lit where they are.
"""
from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# the same numbers the page finds (build_app.py's NUM_RE and numNorm), so what's matched here is what's tapped there
NUM_RE = re.compile(r"(?<![\w.,/])[-−]?\d{1,3}(?:[    ]\d{3})+(?:[.,]\d+)?(?!\w)|(?<![\w.,/])[-−]?\d+(?:[.,]\d+)?(?!\w)")


def _separators(s: str) -> str:
    """Which mark is the decimal point (as build_app.py's numSep): with both '.' and ',' the last one is ('1.234,56',
    '1,234.56'); a comma after a leading 0 is one ('0,125'); a lone ',ddd' or more than one of a mark groups thousands."""
    dot, comma = s.rfind("."), s.rfind(",")
    if dot >= 0 and comma >= 0:
        return s.replace(".", "").replace(",", ".") if comma > dot else s.replace(",", "")
    if comma >= 0:
        if s.count(",") > 1 or (re.search(r",\d{3}$", s) and not re.match(r"^-?0,", s)):
            return s.replace(",", "")
        return s.replace(",", ".")
    if s.count(".") > 1:
        return s.replace(".", "")
    return s


def norm(raw: str) -> str:
    """A written number as the page compares it: '47 418' and '47,418' → '47418'; '0,5' → '0.5'."""
    s = str(raw).replace("−", "-")
    s = re.sub(r"[    ]", "", s)
    s = _separators(s)
    try:
        n = float(s)
    except ValueError:
        return ""
    if not math.isfinite(n):
        return ""
    # as JavaScript's String(Number(...)) writes it: no trailing .0
    return str(int(n)) if n == int(n) and abs(n) < 1e15 else repr(n).rstrip("0").rstrip(".")


def _text(html: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", html or "")).replace("&nbsp;", " ")


def _shown(text: str) -> list[tuple[str, float, int, bool]]:
    """Every number written in a text: (as written, its value, its decimals, whether a % follows it)."""
    out = []
    for m in NUM_RE.finditer(text):
        v = norm(m.group(0))
        if not v:
            continue
        dec = len(v.split(".")[1]) if "." in v else 0
        pct = re.match(r"\s?(?:%|procent\b|percent\b|per cent\b)", text[m.end():], re.I) is not None
        out.append((m.group(0), float(v), dec, pct))
    return out


def _find(value: float, shown: list[tuple[str, float, int, bool]]) -> str | None:
    """The written figure that is this value, to that figure's own rounding, or the value as a percentage where a %
    is written after it (0.5 is "50%", not a cost of 50). An exact match wins over a rounded one."""
    for cand, pct_only in ((value, False), (value * 100, True)):
        for exact in (True, False):
            for raw, v, dec, pct in shown:
                if pct_only and not pct:
                    continue
                tol = 1e-9 if exact else 0.5 * 10 ** (-dec) + 1e-9
                # a figure written to fewer decimals than it has (12 for 11.7?) isn't a match unless it's that rounding
                if abs(cand - v) <= tol and not (dec == 0 and abs(cand) < 10 and abs(cand - v) > 1e-9):
                    return norm(raw)
    return None


class Traces:
    """What checks.py records as it recomputes the answers."""

    def __init__(self, work):
        self.work = Path(work)
        self.items: list[dict] = []

    def add(self, qid: str, value, formula: str, inputs: dict | None = None, source: str | None = None):
        """Record one figure: the question, its value, how it's worked out, what went in, and where the method is from."""
        try:
            v = float(value)
        except (TypeError, ValueError):
            return value
        ins = []
        for k, x in (inputs or {}).items():
            try:
                ins.append({"k": str(k)[:60], "x": float(x)})
            except (TypeError, ValueError):
                continue
        self.items.append({"q": str(qid), "x": v, "f": str(formula)[:200], "in": ins[:8], **({"src": str(source)[:120]} if source else {})})
        return value

    def save(self):
        (self.work / "traces_raw.json").write_text(json.dumps({"v": 1, "traces": self.items}, ensure_ascii=False, indent=1), encoding="utf-8")


def build(plan: dict, raw: list[dict]) -> tuple[dict, dict]:
    """Keep what holds up against the plan: {qid: [trace]}, and the counts."""
    qs = {q["id"]: q for q in plan.get("questions", []) + plan.get("twins", [])}   # twins too (kept apart by the loader)
    out: dict[str, list] = {}
    kept = dropped = unknown = 0
    for t in raw:
        q = qs.get(t.get("q"))
        if not q:
            unknown += 1
            continue
        ans, prompt = _shown(_text(q.get("answer", ""))), _shown(_text(q.get("prompt", "")))
        v = _find(float(t.get("x", float("nan"))), ans) if isinstance(t.get("x"), (int, float)) else None
        if v is None:
            dropped += 1
            continue
        ins = []
        for i in t.get("in", []):
            w = _find(i["x"], prompt) or _find(i["x"], ans)
            ins.append({"k": i["k"], "v": w or norm(repr(round(i["x"], 6))), "on": bool(w)})
        item = {"v": v, "f": t.get("f", ""), "in": ins}
        if t.get("src"):
            item["src"] = t["src"]
        lst = out.setdefault(q["id"], [])
        if not any(x["v"] == v for x in lst):                  # one trace per figure shown
            lst.append(item)
            kept += 1
    return out, {"kept": kept, "dropped": dropped, "unknown": unknown, "questions": len(out)}


def keep(path: Path, plan: dict, skip: set) -> dict:
    """The traces already beside a plan, for the questions not recorded again, still matching their answers."""
    try:
        old = json.loads(path.read_text(encoding="utf-8")).get("questions") or {}
    except (OSError, ValueError):
        return {}
    qs = {q["id"]: q for q in plan.get("questions", []) + plan.get("twins", [])}   # twins too (kept apart by the loader)
    out = {}
    for qid, lst in old.items():
        q = qs.get(qid)
        if qid in skip or not q or not isinstance(lst, list):
            continue
        figs = {norm(raw) for raw, *_ in _shown(_text(q.get("answer", "")))}
        good = [t for t in lst if isinstance(t, dict) and norm(str(t.get("v", ""))) in figs]
        if good:
            out[qid] = good
    return out


def run(subject: str, work: str) -> int:
    from .plancheck import _plan
    w = Path(work)
    rawf = w / "traces_raw.json"
    if not rawf.exists():
        print(f"traces: no traces_raw.json in {w} (checks.py records them with course_context.traces.Traces)")
        return 1
    raw = json.loads(rawf.read_text(encoding="utf-8")).get("traces", [])
    plan = _plan(subject)
    traces, n = build(plan, raw)
    sys.path.insert(0, str(ROOT / "src"))
    from versions import Plans                                  # the plan's folder, by folder name or id
    folder = Path(Plans().folder(subject))
    # an update records only what it touched: the plan's other traces stay, if their figures are still in the answer
    kept_old = keep(folder / "traces.json", plan, skip={t.get("q") for t in raw})
    for qid, lst in kept_old.items():
        traces.setdefault(qid, lst)
    (folder / "traces.json").write_text(json.dumps({"v": 1, "questions": traces}, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"Traces: {n['kept']} figures on {n['questions']} questions"
          + (f" ({n['dropped']} dropped: not a figure the answer shows)" if n["dropped"] else "")
          + (f" ({n['unknown']} for questions not in the plan)" if n["unknown"] else ""), flush=True)
    return 0
