"""Does a built plan hold what the course has, as the course has it? Checked with no AI, before a build ends.

    python -m course_context check-plan <subject id> --work "<work folder>"

Three things, from the work folder's files (step 2's inventory, step 5's checks):
- **Coverage.** `papers.json` lists every past paper and every question in it. Each must be in the plan
  (on a day, or in the mock), or listed in that paper's `left_out` with why. A question nobody accounted
  for is a problem.
- **Checked numbers.** `checks.json`, written by the build's `checks.py`, says which questions' numbers it
  recomputed and which failed. A question with working in its answer that isn't checked, or that failed,
  is a problem.
- **Kinds.** Every past-paper question in the plan has a `kind` (recall, apply, explain, compare, evaluate,
  essay), from the verb its paper uses (`verb` in papers.json): What this exam rewards is worked out from them.
  One without is a problem (for an update, only its new and corrected questions).
- **Twins.** A twin (same idea, new numbers: `year="Variant"`, `twin` naming the original) must name a question of
  the plan, an apply, explain or compare one; its answer is held to checks.py like any other.
- **Unlisted papers and marks** (to look at, never to fix: kinds are guesses, old papers may print no marks).
  An exam in the export's `course.json` that `papers.json` doesn't name; a paper whose questions' marks (less
  what's left out) don't add up to its questions' marks in the plan.
- **Faithful wording.** Every figure in a question (three digits or more, or with a decimal point) should be
  in its paper's own text. One that isn't is listed to look at: a typo, or a figure the paper only has
  as a picture.

Prints what it found and a summary line for the report, writes `check.md` in the work folder, and exits
1 while there are problems (coverage or checks), so the build fixes them and runs it again.

papers.json:
  {"papers": [{"file": "BE302 Retake January 2026.pdf", "label": "Retake Jan 2026",
               "solution": "BE302 Retake January 2026 Solution.pdf",
               "questions": [{"num": "1a", "marks": 3, "verb": "calculate"}, …],
               "left_out": [{"num": "4b", "why": "…"}]}]}
  `label` is the plan's `year` for that paper's questions; `num` as the paper numbers them; `verb` the word the
  question asks with (calculate, explain, discuss…), which the question's `kind` is set from.
checks.json:
  {"checked": ["<question id>", …], "failed": ["<question id>", …]}
  and, for an update, "new": [the ids of the questions it added or corrected]: only those are held to it.
"""
from __future__ import annotations

import glob
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]          # the Simeon folder
KINDS = ("recall", "apply", "explain", "compare", "evaluate", "essay")   # src/subjects/README.md, "Its kind"


def _tokens(num) -> list[str]:
    """A question number as its parts: "Q1.1(a)", "1.1a" and "1 1 a" are all ["1", "1", "a"]."""
    s = re.sub(r"^(question|fråga|vraag|q)\s*", "", str(num or "").strip().lower())
    return re.findall(r"\d+|[a-z]+", s)


def _covers(plan_num, paper_num) -> bool:
    """A plan question covers a paper's question when one number is the start of the other: the paper's
    1 by the plan's 1.1 and 1.2, or the paper's 1a and 1b by the plan's 1."""
    a, b = _tokens(plan_num), _tokens(paper_num)
    if not a or not b:
        return False
    n = min(len(a), len(b))
    return a[:n] == b[:n]


def _label(s) -> str:
    return re.sub(r"[^a-z0-9]", "", str(s or "").lower())


def _figures(text: str) -> set[str]:
    """The figures in a text, written as the paper might: 10 889, 10,889, 10889 and 1.050 as 1.05."""
    t = re.sub(r"<[^>]+>", " ", text or "")
    t = re.sub(r"(?<=\d)[    ](?=\d{3}\b)", "", t)
    t = re.sub(r"(?<=\d),(?=\d{3}\b)", "", t)
    out = set()
    for m in re.findall(r"\d+(?:[.,]\d+)?", t):
        m = m.replace(",", ".")
        if "." in m:
            m = m.rstrip("0").rstrip(".")
        if re.fullmatch(r"(19|20)\d\d", m):              # a year, not a figure
            continue
        if len(m.replace(".", "")) >= 3 or "." in m:
            out.add(m)
    return out


def _results(answer: str) -> set[str]:
    """The figures an answer works out: what comes after an "=" whose other side is a calculation
    ("D = 1 147 + 13 328 = 14 475" gives 14475; "Sales = 4 678.9" gives nothing: that's a figure restated)."""
    t = re.sub(r"<br\s*/?>|</(p|div|li|tr)>", "\n", answer or "", flags=re.I)
    t = re.sub(r"<[^>]+>", " ", t)
    t = re.sub(r"(?<=\d)[ \u00a0\u2009\u202f](?=\d{3}\b)", "", t)
    out = set()
    for line in t.split("\n"):
        parts = line.split("=")
        for k in range(1, len(parts)):
            if re.search(r"\d\s*\)?\s*[+\-−×*/÷]\s*\(?\s*\d", parts[k - 1]):
                m = re.match(r"\s*[−\-]?\s*[(€$£]?\s*(\d[\d,]*(?:\.\d+)?)", parts[k])
                if m:
                    out |= _figures(m.group(1))
    return out


def _front(text: str) -> dict:
    """A note's YAML front matter, or {}."""
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        return {}
    try:
        import yaml
        meta = yaml.safe_load(m.group(1))
        return meta if isinstance(meta, dict) else {}
    except Exception:  # noqa: BLE001
        return {}


def _paper_text(work: Path, name: str) -> str | None:
    """A paper's own text: its extracted note in the work folder (the engine's file-extract note for that very
    file, whole and read), else the PDF itself, else a note that was cut short. Names are matched as written:
    brackets in a name are letters, not a pattern."""
    if not name:
        return None
    fname = Path(name).name
    stem = Path(name).stem
    partial = None
    for p in sorted(work.rglob(glob.escape(stem) + ".md")):
        text = p.read_text(encoding="utf-8", errors="replace")
        meta = _front(text)
        if meta.get("type") != "file-extract" or not str(meta.get("source", "")).endswith(fname):
            continue                                    # a Canvas page or note that only shares the name
        if meta.get("truncated") or meta.get("extract_status") != "ok":
            partial = partial or (text if meta.get("extract_status") == "ok" else None)
            continue                                    # cut short or unread: the PDF itself, if it's here
        return text
    for p in work.rglob(glob.escape(fname)):
        if p.suffix.lower() == ".pdf":
            try:
                import fitz
                with fitz.open(p) as doc:
                    return "\n".join(pg.get_text() for pg in doc)
            except Exception:  # noqa: BLE001
                break
    return partial


def _num(x) -> bool:
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def _unlisted_papers(w: Path, inv: dict, update: bool) -> list[str]:
    """The export's course.json calls these files exams, and papers.json lists none of them (as a file or a
    solution). For an update, only files changes.json says were added or changed. Kinds are guesses: to look at."""
    cj = next(iter(sorted(w.rglob("course.json"), key=lambda p: len(p.parts))), None)
    if cj is None:
        return []
    try:
        files = json.loads(cj.read_text(encoding="utf-8")).get("files") or []
    except (OSError, ValueError, AttributeError):
        return []
    only = None
    if update:
        ch = next(iter(sorted(w.rglob("changes.json"), key=lambda p: len(p.parts))), None)
        if ch is None:
            return []
        try:
            c = json.loads(ch.read_text(encoding="utf-8"))
            only = {Path(str(p)).name.casefold() for p in (c.get("added") or []) + (c.get("changed") or [])}
        except (OSError, ValueError, AttributeError):
            return []
    listed = {Path(str(p.get(k))).name.casefold() for p in inv.get("papers", []) for k in ("file", "solution") if p.get(k)}
    out = []
    for f in files:
        if not isinstance(f, dict) or f.get("kind") != "exam" or f.get("duplicate_of") or f.get("older_version_of"):
            continue
        name = Path(str(f.get("path") or f.get("name") or "")).name
        if not name or name.casefold() in listed or (only is not None and name.casefold() not in only):
            continue
        out.append(f"{name} looks like a past paper (course.json) but isn't in papers.json: add it with its "
                   "questions, or it isn't one.")
    return out


def _plan(subject: str) -> dict:
    with tempfile.TemporaryDirectory() as t:
        out = Path(t) / "p.html"
        r = subprocess.run([sys.executable, str(ROOT / "src" / "build_app.py"), "--subjects", subject, "--out", str(out)],
                           capture_output=True, text=True)
        if r.returncode != 0 or not out.exists():
            raise SystemExit(f"check: Simeon wouldn't build {subject}: {(r.stderr or r.stdout).strip()[-400:]}")
        h = out.read_text(encoding="utf-8")
    i = h.index("const DATA = ") + len("const DATA = ")
    j = h.index(";\n", i)
    courses = json.loads(h[i:j].replace("<\\/", "</"))["courses"]
    for c in courses:
        if c.get("id") == subject:
            return c
    if len(courses) == 1:                              # a folder whose id differs from its name
        return courses[0]
    raise SystemExit(f"check: no plan with the id {subject}")


def _numeric(q: dict) -> bool:
    """An answer with working: an equals sign beside a figure, or a block of working."""
    a = q.get("answer") or ""
    return "class='eq'" in a or 'class="eq"' in a or bool(re.search(r"=\s*[−\-]?\(?\d", re.sub(r"<[^>]+>", " ", a)))


def check(subject: str, work: str) -> dict:
    w = Path(work)
    c = _plan(subject)
    qs = c.get("questions") or []
    twins = c.get("twins") or []                    # same idea, new numbers: kept apart by the loader
    problems, look = [], []

    # coverage: every question of every past paper, or a reason
    inv_path = w / "papers.json"
    covered = total = left = 0
    past_ids: set[str] = set()                      # the plan's questions from a past paper
    if not inv_path.exists():
        problems.append("No papers.json: step 2's inventory of the past papers and their questions is missing.")
        inv = {"papers": []}
    else:
        inv = json.loads(inv_path.read_text(encoding="utf-8"))
    marks_off = 0
    for paper in inv.get("papers", []):
        lab = _label(paper.get("label"))
        mine = [q for q in qs if _label(q.get("year")) == lab]
        past_ids.update(str(q.get("id")) for q in mine)
        out = {_label(x.get("num")): x.get("why", "") for x in paper.get("left_out", [])}
        # marks that don't add up: the inventory's (less what's left out) against the plan's questions'
        pqs = paper.get("questions", [])
        if mine and pqs and all(_num(pq.get("marks")) for pq in pqs):
            inv_marks = sum(pq["marks"] for pq in pqs if not out.get(_label(pq.get("num")), "").strip())
            plan_marks = sum(q["marks"] for q in mine if _num(q.get("marks")))
            if abs(inv_marks - plan_marks) > 1e-9:
                marks_off += 1
                look.append(f"{paper.get('label')}: its questions carry {inv_marks:g} marks in papers.json, "
                            f"the plan's carry {plan_marks:g}.")
        all_left_out = all(out.get(_label(pq.get("num")), "").strip()
                           for pq in paper.get("questions", []))
        if not mine and paper.get("questions") and not all_left_out:
            near = sorted({str(q.get("year")) for q in qs})
            problems.append(f"{paper.get('label')}: no question in the plan has this year label (the plan's are: {', '.join(near)}).")
        for pq in paper.get("questions", []):
            total += 1
            if any(_covers(q.get("num"), pq.get("num")) for q in mine):
                covered += 1
            elif _label(pq.get("num")) in out and out[_label(pq.get("num"))].strip():
                left += 1
            else:
                problems.append(f"{paper.get('label')} question {pq.get('num')} is not in the plan, and not in left_out with a reason.")
        # faithful figures, against the paper's own text
        text = _paper_text(w, paper.get("file", ""))
        if text is None:
            look.append(f"{paper.get('label')}: couldn't read {paper.get('file')} to compare figures.")
            continue
        have = _figures(text)
        for q in mine:
            miss = _figures(q.get("prompt", "")) - have
            if not miss:
                continue
            # a figure the paper doesn't print that the question's own answer works out (after an "="):
            # likely given away. Figures the answer only uses (a picture's table) aren't flagged this way.
            given = sorted(miss & _results(q.get("answer", "")))
            rest = sorted(miss - set(given))
            if given:
                look.insert(0, f"{q.get('id')} ({paper.get('label')} {q.get('num')}): {', '.join(given[:6])} may give its answer away "
                               "(in the question and its answer, not in the paper's text).")
            if rest:
                look.append(f"{q.get('id')} ({paper.get('label')} {q.get('num')}): {', '.join(rest[:6])} not in the paper's text.")

    # checked numbers
    numeric = [q for q in qs + twins if _numeric(q)]
    ck_path = w / "checks.json"
    checked = failed = set()
    if not ck_path.exists():
        if numeric:
            problems.append(f"No checks.json: step 5's checks.py must recompute the {len(numeric)} answers with working, and write which it checked.")
    else:
        ck = json.loads(ck_path.read_text(encoding="utf-8"))
        checked, failed = set(ck.get("checked", [])), set(ck.get("failed", []))
        if isinstance(ck.get("new"), list):          # an update: only its new and corrected questions
            new = set(ck["new"])
            numeric = [q for q in numeric if q.get("id") in new]
        for qid in sorted(failed):
            problems.append(f"{qid}: checks.py says its numbers don't match.")
        unchecked = [q.get("id") for q in numeric if q.get("id") not in checked and q.get("id") not in failed]
        if unchecked:
            problems.append(f"{len(unchecked)} answers with working aren't checked by checks.py: {', '.join(unchecked[:20])}"
                            + (" …" if len(unchecked) > 20 else ""))

    # kinds: every past-paper question has one (an update: its new and corrected ones)
    new_ids = None
    if ck_path.exists():
        ck = json.loads(ck_path.read_text(encoding="utf-8"))
        if isinstance(ck.get("new"), list):
            new_ids = {str(x) for x in ck["new"]}
    held = [q for q in qs if str(q.get("id")) in past_ids and (new_ids is None or str(q.get("id")) in new_ids)]
    no_kind = [str(q.get("id")) for q in held if q.get("kind") not in KINDS]
    if no_kind:
        problems.append(f"{len(no_kind)} past-paper questions have no kind (recall, apply, explain, compare, evaluate or essay, "
                        f"from the paper's verb): {', '.join(no_kind[:20])}" + (" …" if len(no_kind) > 20 else ""))

    # twins: each names a question of the plan, one that applies, explains or compares
    by_id = {str(q.get("id")): q for q in qs}
    for t in twins:
        o = by_id.get(str(t.get("twin")))
        if o is None:
            problems.append(f"{t.get('id')}: a twin of {t.get('twin')}, which isn't a question of the plan.")
        elif o.get("kind") is not None and o.get("kind") not in ("apply", "explain", "compare"):
            problems.append(f"{t.get('id')}: a twin of {t.get('twin')}, a {o.get('kind')} question (twins are for apply, explain and compare).")

    # a past paper nobody listed: course.json's exams that papers.json doesn't name, at the front
    update = new_ids is not None
    unlisted = _unlisted_papers(w, inv, update)
    look[:0] = unlisted

    n_papers = len(inv.get("papers", []))
    ok_numeric = len([q for q in numeric if q.get("id") in checked and q.get("id") not in failed])
    summary = (f"Past papers: {n_papers}; their questions in the plan: {covered} of {total}"
               + (f" ({left} left out, with reasons)" if left else "")
               + f"; answers with working checked by computation: {ok_numeric} of {len(numeric)}"
               + f"; past-paper questions with a kind: {len(held) - len(no_kind)} of {len(held)}"
               + (f"; twins (same idea, new numbers): {len(twins)}" if twins else "")
               + (f"; {len(unlisted)} possible past papers not in the inventory" if unlisted else "")
               + (f"; {marks_off} papers whose marks don't add up" if marks_off else "") + ".")
    return {"problems": problems, "look": look, "summary": summary, "unlisted": len(unlisted), "marks_off": marks_off,
            "covered": covered, "total": total, "left_out": left, "numeric": len(numeric), "checked": ok_numeric,
            "kinds": len(held) - len(no_kind), "kinds_of": len(held), "twins": len(twins)}


def run(subject: str, work: str) -> int:
    r = check(subject, work)
    lines = [f"# Checking {subject}", "", r["summary"], ""]
    if r["problems"]:
        lines += ["## To fix", ""] + [f"- {p}" for p in r["problems"]] + [""]
    if r["look"]:
        lines += ["## To look at (a past paper not in the inventory, marks that don't add up, a typo, or a figure the "
                  "paper only has as a picture)", ""] + [f"- {p}" for p in r["look"][:60]] + [""]
    if not r["problems"]:
        lines += ["Nothing to fix."]
    text = "\n".join(lines)
    (Path(work) / "check.md").write_text(text + "\n", encoding="utf-8")
    print(text, flush=True)
    return 1 if r["problems"] else 0
