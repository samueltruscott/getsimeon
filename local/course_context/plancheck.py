"""Does a built plan hold what the course has, as the course has it? Checked with no AI, before a build ends.

    python -m course_context check-plan <subject id> --work "<work folder>"

Three things, from the work folder's files (step 2's inventory, step 5's checks):
- **Papers.** The export's past papers are counted from the export itself (course.json's exams, then any file
  named like one): each must be in `papers.json`, or in its `not_papers` with why. A build's inventory with no
  paper at all is a problem unless `no_papers` says why the course has none.
- **Coverage.** `papers.json` lists every past paper and every question in it. Each must be in the plan
  (on a day, or in the mock), or listed in that paper's `left_out` with why. A question nobody accounted
  for is a problem. A plan question covers only what it holds: its own number; a paper's parts (1a–1d) only
  when its marks add up to theirs, or, with no marks, its prompt names each part. A plan question under a
  paper's label that the paper doesn't have is a problem, and so are marks short of the paper's.
- **Checked numbers.** `checks.json`, written by the build's `checks.py`, says which questions' numbers it
  recomputed and which failed. A question counts as checked only when one of the figures checks.py recorded
  for it (`traces_raw.json`) is a figure its answer shows now. Every answer with a figure its question doesn't
  give (working, "= €863.84", "≈ 12%", a table) is held to it, unless `no_figures` says why not. A question
  that isn't checked, or that failed, is a problem. check-plan doesn't run checks.py (it is the model's own
  code): that its figures were computed, not copied, is taken on trust, and check.md says so.
- **Kinds.** Every past-paper question in the plan has a `kind` (recall, apply, explain, compare, evaluate,
  essay), from the verb its paper uses (`verb` in papers.json): What this exam rewards is worked out from them.
  One without is a problem (for an update, only its new and corrected questions).
- **Twins.** A twin (same idea, new numbers: `year="Variant"`, `twin` naming the original) must name a question of
  the plan, an apply, explain or compare one; its answer is held to checks.py like any other.
- **Faithful wording.** Every figure in a question (three digits or more, a decimal, a percentage or an
  amount) must be in its paper's own text, unless the paper's `pictured` names the question (a figure the
  paper only has as a picture; `true` for a scan). One that isn't, or one its own answer works out, is a problem.

Prints what it found and a summary line for the report, writes `check.md` in the work folder, and exits
1 while there are problems, so the build fixes them and runs it again, and 2 when it couldn't check at all
(a plan that won't build, a file that isn't JSON).

papers.json:
  {"papers": [{"file": "BE302 Retake January 2026.pdf", "label": "Retake Jan 2026",
               "solution": "BE302 Retake January 2026 Solution.pdf",
               "questions": [{"num": "1a", "marks": 3, "verb": "calculate"}, …],
               "left_out": [{"num": "4b", "why": "…"}], "pictured": ["2c"]}],
   "not_papers": [{"file": "Exam rules.pdf", "why": "the exam's rules, no questions"}]}
  (a course with no past papers: {"papers": [], "no_papers": "why"})
  `label` is the plan's `year` for that paper's questions; `num` as the paper numbers them; `verb` the word the
  question asks with (calculate, explain, discuss…), which the question's `kind` is set from.
checks.json:
  {"checked": ["<question id>", …], "failed": ["<question id>", …],
   "no_figures": [{"id": "<question id>", "why": "the figures are the question's own, restated"}]}
  and, for an update (the plan's latest version in history.json is an update), "new": [the ids of the questions it added or corrected]: only those are held to it.
"""
from __future__ import annotations

import glob
import json
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]          # the Simeon folder
KINDS = ("recall", "apply", "explain", "compare", "evaluate", "essay")   # src/subjects/README.md, "Its kind"


# words around a question's number, in English, Swedish and Dutch: "Question 1 part a", "Section A Q1", "Uppgift 3"
_FILLER = re.compile(r"\b(?:questions?|fr[åa]ga|uppgift|deluppgift|vraag|opgave|opdracht|part|del|deel|onderdeel|"
                     r"section|sektion|avsnitt|sectie)\b|(?<![a-z])q(?=\s*\d)")


def _tokens(num) -> list[str]:
    """A question number as its parts: "Q1.1(a)", "1.1a", "Question 1 part 1 a" are all ["1", "1", "a"]."""
    s = _FILLER.sub(" ", str(num or "").strip().lower())
    return re.findall(r"\d+|[a-zåäö]+", s)


def _covers(plan_num, paper_num) -> bool:
    """One number is the start of the other (the paper's 1 and the plan's 1.1, or the reverse): the two are
    about the same question. Whether the plan holds the whole of the paper's is `_holds`'s to say."""
    a, b = _tokens(plan_num), _tokens(paper_num)
    if not a or not b:
        return False
    n = min(len(a), len(b))
    return a[:n] == b[:n]


def _shows_part(prompt: str, part: str) -> bool:
    """The prompt names this part: "(b)", "b)" or "b." at a word's start."""
    t = re.sub(r"<[^>]+>", " ", prompt or "").lower()
    p = re.escape(part)
    return bool(re.search(rf"\(\s*{p}\s*\)|(?<![\w(]){p}\)|(?<![\w.]){p}\.\s", t))


def _holds(pq: dict, mine: list[dict], pqs: list[dict], out: dict) -> bool:
    """Does the plan hold this paper question whole?
    - a plan question with the same number does
    - a plan question numbered above it (the plan's 1 for the paper's 1b) does when its marks add up to all the
      paper's parts under that number (less what's left out), or, with no marks to go by, its prompt names the part
    - plan questions numbered below it (the plan's 1a and 1b for the paper's 1) do when their marks add up to the
      paper's, or, with no marks to go by, when there are at least two of them"""
    t = _tokens(pq.get("num"))
    if not t:
        return False
    for q in mine:
        qt = _tokens(q.get("num"))
        if qt == t:
            return True
        if qt and len(qt) < len(t) and t[:len(qt)] == qt:
            under = [x for x in pqs if _tokens(x.get("num"))[:len(qt)] == qt
                     and not out.get(_label(x.get("num")), "").strip()]
            if _num(q.get("marks")) and under and all(_num(x.get("marks")) for x in under):
                if q["marks"] + 1e-9 >= sum(x["marks"] for x in under):
                    return True
            elif _shows_part(q.get("prompt", ""), t[len(qt)]):
                return True
    below = [q for q in mine if len(_tokens(q.get("num"))) > len(t) and _tokens(q.get("num"))[:len(t)] == t]
    if below:
        if _num(pq.get("marks")) and all(_num(q.get("marks")) for q in below):
            return sum(q["marks"] for q in below) + 1e-9 >= pq["marks"]
        return len(below) >= 2
    return False


def _label(s) -> str:
    return re.sub(r"[^a-z0-9]", "", str(s or "").lower())


_SEP = r"[    ]"
_CUR = r"(?:[€$£¥]|\b(?:SEK|EUR|USD|GBP|kr|DKK|NOK)\b)"
# a number as written: grouped in thousands (10 889, 10,889, 1.000.000), or plain, with a decimal point or comma
_NUMBER = re.compile(rf"(?<![\d.,])(\d{{1,3}}(?:{_SEP}\d{{3}})+(?:[.,]\d+)?|\d{{1,3}}(?:,\d{{3}})+(?:\.\d+)?|"
                     rf"\d{{1,3}}(?:\.\d{{3}}){{2,}}(?:,\d+)?|\d+(?:[.,]\d+)?)(?![\d])")


def _value(raw: str) -> str:
    """A written number as one string: '10 889', '10,889' and '10889' → '10889'; '1.050' → '1.05';
    '0,125' → '0.125'; '1.000.000' → '1000000'."""
    m = re.sub(_SEP, "", raw)
    if re.fullmatch(r"\d{1,3}(?:\.\d{3}){2,}(?:,\d+)?", m):         # Dutch: dots for thousands, a comma for the decimals
        m = m.replace(".", "").replace(",", ".")
    elif re.fullmatch(r"\d{1,3}(?:,\d{3})+(?:\.\d+)?", m) and not m.startswith("0,"):
        m = m.replace(",", "")
    else:
        m = m.replace(",", ".")
    if "." in m:
        m = m.rstrip("0").rstrip(".")
    return m


def _all_figures(text: str) -> set[str]:
    """Every number in a text, however small: what a paper's text has, to look figures up in."""
    t = re.sub(r"<[^>]+>", " ", text or "")
    return {_value(m.group(1)) for m in _NUMBER.finditer(t)}


def _figures(text: str) -> set[str]:
    """The figures in a text that matter, written as the paper might: three digits or more, a decimal, or any
    number with a % or a currency beside it (5% and €50 too). A year (2024) isn't one, unless it was grouped in
    thousands or carries a currency (€2 050 is an amount)."""
    t = re.sub(r"<[^>]+>", " ", text or "")
    out = set()
    for m in _NUMBER.finditer(t):
        raw, v = m.group(1), _value(m.group(1))
        before, after = t[max(0, m.start() - 5):m.start()], t[m.end():m.end() + 9]
        money = bool(re.search(rf"{_CUR}\s*$", before) or re.match(rf"\s*{_CUR}", after))
        pct = bool(re.match(r"\s*(?:%|procent|percent|per cent|years?\b|months?\b|år\b|månader|jaar\b|maanden|units?\b)",
                            after, re.I))
        grouped = v.replace(".", "") != re.sub(r"[^\d]", "", raw) or bool(re.search(rf"{_SEP}|,\d{{3}}", raw))
        if re.fullmatch(r"(19|20)\d\d", v) and not (money or grouped):
            continue                                    # a year, not a figure
        if len(v.replace(".", "")) >= 3 or "." in v or money or pct:
            out.add(v)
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


class CantCheck(Exception):
    """Something check-plan needs isn't readable: not a problem in the plan, a check that couldn't run (exit 2)."""


def _json(path: Path, what: str):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise CantCheck(f"{what} ({path.name}) couldn't be read as JSON: {e}") from e


_PAPER_FILE = (".pdf", ".doc", ".docx", ".odt", ".rtf", ".ppt", ".pptx", ".png", ".jpg", ".jpeg", ".heic", ".tif", ".tiff")


def _course_json(w: Path, export: str | None):
    """The export's course.json: from the export itself (a folder or the extension's zip), else from the work folder."""
    if export:
        e = Path(export).expanduser()
        try:
            if e.is_dir():
                f = next(iter(sorted(e.rglob("course.json"), key=lambda p: len(p.parts))), None)
                if f is not None:
                    return json.loads(f.read_text(encoding="utf-8"))
            elif zipfile.is_zipfile(e):
                with zipfile.ZipFile(e) as z:
                    names = sorted((n for n in z.namelist() if n.rsplit("/", 1)[-1] == "course.json"), key=lambda n: n.count("/"))
                    if names:
                        return json.loads(z.read(names[0]).decode("utf-8"))
        except (OSError, ValueError, zipfile.BadZipFile):
            pass
    cj = next(iter(sorted(w.rglob("course.json"), key=lambda p: len(p.parts))), None)
    if cj is not None:
        try:
            return json.loads(cj.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return None
    return None


def _export_files(w: Path, export: str | None) -> list[str]:
    """Every file of the export, by its path in it: the export's record (`source/source.json`, from
    `course_context diff`), the export itself, and the files the engine extracted (their notes' `source`)."""
    found: list[str] = []
    for sj in w.rglob("source.json"):
        try:
            files = json.loads(sj.read_text(encoding="utf-8")).get("files")
        except (OSError, ValueError, AttributeError):
            continue
        if isinstance(files, dict):
            found += [str(k) for k in files]
    if export:
        e = Path(export).expanduser()
        try:
            if e.is_dir():
                found += [str(p.relative_to(e)) for p in e.rglob("*") if p.is_file()]
            elif zipfile.is_zipfile(e):
                with zipfile.ZipFile(e) as z:
                    found += [n for n in z.namelist() if not n.endswith("/")]
        except (OSError, zipfile.BadZipFile):
            pass
    for p in w.rglob("*.md"):
        try:
            with open(p, encoding="utf-8", errors="replace") as fh:
                head = fh.read(800)
        except OSError:
            continue
        meta = _front(head) if head.startswith("---\n") and "\n---\n" in head else {}
        if meta.get("type") == "file-extract" and meta.get("source"):
            found.append(str(meta["source"]))
    return found


def _export_papers(w: Path, export: str | None, update: bool) -> list[str]:
    """The export's past papers, by file name, counted from the export itself, not from papers.json: what
    course.json calls an exam (less copies and older versions), and any other file named like an exam (in English,
    Swedish or Dutch) that course.json doesn't list. Solutions aren't papers. For an update, only the files
    changes.json says were added or changed."""
    from .kinds import kind_of_name
    data = _course_json(w, export) or {}
    listed: dict[str, dict] = {}
    for f in (data.get("files") or []) if isinstance(data, dict) else []:
        if isinstance(f, dict):
            for key in (f.get("path"), f.get("name")):
                if key:
                    listed.setdefault(Path(str(key)).name.casefold(), f)
    papers: dict[str, str] = {}
    for name, f in listed.items():
        if f.get("kind") == "exam" and not f.get("duplicate_of") and not f.get("older_version_of"):
            papers[name] = Path(str(f.get("path") or f.get("name"))).name
    for rel in _export_files(w, export):
        name = Path(rel.replace("\\", "/")).name
        key = name.casefold()
        if key in listed or key in papers or Path(name).suffix.lower() not in _PAPER_FILE:
            continue
        if kind_of_name(Path(name).stem) == "exam":
            papers[key] = name
    if update:
        ch = next(iter(sorted(w.rglob("changes.json"), key=lambda p: len(p.parts))), None)
        if ch is None:
            return []
        try:
            c = json.loads(ch.read_text(encoding="utf-8"))
            only = {Path(str(p)).name.casefold() for p in (c.get("added") or []) + (c.get("changed") or [])}
        except (OSError, ValueError, AttributeError):
            return []
        papers = {k: v for k, v in papers.items() if k in only}
    return sorted(papers.values(), key=str.casefold)


def _is_update(subject: str) -> bool:
    """The plan's latest version in history.json is an update: only then do checks.json's "new" ids count."""
    try:
        sys.path.insert(0, str(ROOT / "src"))
        from versions import Plans
        h = json.loads((Path(Plans().folder(subject)) / "history.json").read_text(encoding="utf-8"))
        v = h.get("versions") or []
        return bool(v) and v[-1].get("kind") == "update"
    except (Exception, SystemExit):  # noqa: BLE001
        return False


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
    """An answer with figures to check: a block of working; an equals or ≈ sign before a figure, however it's
    written ("= €863.84", "≈ 12%", "= –200", "= .05"); a table with figures in it; or any figure the question
    doesn't give (an answer in words, "the present value is €912.40")."""
    a = q.get("answer") or ""
    t = re.sub(r"<[^>]+>", " ", a)
    if "class='eq'" in a or 'class="eq"' in a:
        return True
    if re.search(rf"[=≈]\s*[−–\-]?\s*\(?\s*{_CUR}?\s*[−–\-]?\s*\.?\d", t):
        return True
    if re.search(r"<t[dh][^>]*>[^<]*\d", a, re.I):
        return True
    return bool(_figures(a) - _all_figures(q.get("prompt", "")))


def _ids(xs) -> list[str]:
    """checks.json's lists: ids, or {"id": …} each."""
    return [str(x.get("id") if isinstance(x, dict) else x) for x in (xs or []) if x is not None]


def check(subject: str, work: str, export: str | None = None, update: bool | None = None) -> dict:
    w = Path(work)
    c = _plan(subject)
    qs = c.get("questions") or []
    twins = c.get("twins") or []                    # same idea, new numbers: kept apart by the loader
    problems, look, trust = [], [], []
    all_ids = {str(q.get("id")) for q in qs + twins}

    # update or build: "new" in checks.json counts only when the plan's latest version is an update
    ck_path = w / "checks.json"
    ck = _json(ck_path, "checks.py's results") if ck_path.exists() else None
    if ck is not None and not isinstance(ck, dict):
        raise CantCheck("checks.json isn't an object with \"checked\" and \"failed\"")
    if update is None:
        update = _is_update(subject)
    new_ids = None
    if ck is not None and isinstance(ck.get("new"), list):
        if update:
            new_ids = set(_ids(ck["new"]))
        else:
            problems.append("checks.json has \"new\", which is only for an update, and this plan's latest version isn't "
                            "one: every question is held to the checks.")

    # coverage: every question of every past paper, or a reason
    inv_path = w / "papers.json"
    covered = total = left = 0
    past_ids: set[str] = set()                      # the plan's questions from a past paper
    if not inv_path.exists():
        problems.append("No papers.json: step 2's inventory of the past papers and their questions is missing.")
        inv = {"papers": []}
    else:
        inv = _json(inv_path, "the inventory of past papers")
        if not isinstance(inv, dict) or not isinstance(inv.get("papers", []), list):
            raise CantCheck("papers.json isn't {\"papers\": [...]}")
    papers = [p for p in inv.get("papers", []) if isinstance(p, dict)]
    marks_off = 0
    for paper in papers:
        lab = _label(paper.get("label"))
        mine = [q for q in qs if _label(q.get("year")) == lab]
        past_ids.update(str(q.get("id")) for q in mine)
        out = {_label(x.get("num")): x.get("why", "") for x in paper.get("left_out", []) if isinstance(x, dict)}
        pqs = [pq for pq in paper.get("questions", []) if isinstance(pq, dict)]
        if not pqs:
            if not str(paper.get("why", "")).strip():
                problems.append(f"{paper.get('label')}: papers.json lists no questions for it (every question and "
                                "sub-question, or a \"why\" if it really has none).")
            continue
        # marks: the plan's questions carry less than the paper's (less what's left out): a part is missing
        if mine and all(_num(pq.get("marks")) for pq in pqs):
            inv_marks = sum(pq["marks"] for pq in pqs if not out.get(_label(pq.get("num")), "").strip())
            plan_marks = sum(q["marks"] for q in mine if _num(q.get("marks")))
            if plan_marks + 1e-9 < inv_marks:
                marks_off += 1
                problems.append(f"{paper.get('label')}: its questions carry {inv_marks:g} marks in papers.json (less "
                                f"what's left out), the plan's carry {plan_marks:g}: a part is missing, or a mark copied wrong.")
            elif plan_marks > inv_marks + 1e-9:
                marks_off += 1
                look.append(f"{paper.get('label')}: its questions carry {inv_marks:g} marks in papers.json, "
                            f"the plan's carry {plan_marks:g}.")
        all_left_out = all(out.get(_label(pq.get("num")), "").strip() for pq in pqs)
        if not mine and not all_left_out:
            near = sorted({str(q.get("year")) for q in qs})
            problems.append(f"{paper.get('label')}: no question in the plan has this year label (the plan's are: {', '.join(near)}).")
        for pq in pqs:
            total += 1
            if _holds(pq, mine, pqs, out):
                covered += 1
            elif _label(pq.get("num")) in out and out[_label(pq.get("num"))].strip():
                left += 1
            else:
                problems.append(f"{paper.get('label')} question {pq.get('num')} is not in the plan (whole), and not in left_out with a reason.")
        # the other way: a question under this paper's label that the paper doesn't have
        for q in mine:
            if not any(_covers(q.get("num"), pq.get("num")) for pq in pqs):
                problems.append(f"{q.get('id')}: {paper.get('label')} {q.get('num')} isn't a question of that paper in "
                                "papers.json (a question it doesn't have, or one from another paper).")
        # faithful figures, against the paper's own text
        pictured = paper.get("pictured")
        if pictured is True:
            trust.append(f"{paper.get('label')}: its figures (papers.json says the paper is a picture, a scan).")
            continue
        text = _paper_text(w, paper.get("file", ""))
        if text is None:
            problems.append(f"{paper.get('label')}: couldn't read {paper.get('file')} to compare its questions' figures "
                            "(is `file` its name in the export? A scan: \"pictured\": true).")
            continue
        pic = [x for x in pictured if x] if isinstance(pictured, list) else []
        have = _all_figures(text)
        for q in mine:
            if any(_covers(q.get("num"), x) for x in pic):
                trust.append(f"{q.get('id')}: its figures (papers.json says its paper has them only as a picture).")
                continue
            miss = _figures(q.get("prompt", "")) - have
            if not miss:
                continue
            # a figure the paper doesn't print that the question's own answer works out (after an "="):
            # it gives the answer away.
            given = sorted(miss & _results(q.get("answer", "")))
            rest = sorted(miss - set(given))
            if given:
                problems.insert(0, f"{q.get('id')} ({paper.get('label')} {q.get('num')}): {', '.join(given[:6])} gives its answer away "
                                   "(in the question and worked out in its answer, not in the paper's text).")
            if rest:
                problems.append(f"{q.get('id')} ({paper.get('label')} {q.get('num')}): {', '.join(rest[:6])} not in the paper's "
                                "text (a typo? A figure the paper only has as a picture: its num in \"pictured\").")

    # the papers themselves: counted from the export, not from papers.json
    listed = {Path(str(p.get(k))).name.casefold() for p in papers for k in ("file", "solution") if p.get(k)}
    aside = {Path(str(x.get("file"))).name.casefold() for x in inv.get("not_papers", []) or []
             if isinstance(x, dict) and x.get("file") and str(x.get("why", "")).strip()}
    found = _export_papers(w, export, update)
    unlisted = [n for n in found if n.casefold() not in listed and n.casefold() not in aside]
    for n in unlisted:
        problems.insert(0, f"{n} looks like a past paper in the export but isn't in papers.json: add it with its questions "
                           "(and them to the plan), or, if it isn't one (a cover sheet, exam rules), put it in \"not_papers\" with why.")
    if not papers and not update and not unlisted and not str(inv.get("no_papers", "")).strip():
        problems.append("papers.json lists no past papers: list every one, or, if the course really has none, say why in "
                        "\"no_papers\".")

    # checked numbers: the evidence is checks.py's own record of what it computed, found in the answer as it is now
    from .traces import _find, _shown, _text
    aside_q = {}
    for x in (ck or {}).get("no_figures", []) or []:
        qid = str(x.get("id")) if isinstance(x, dict) else str(x)
        why = str(x.get("why", "")).strip() if isinstance(x, dict) else ""
        if why:
            aside_q[qid] = why
        else:
            problems.append(f"{qid}: in checks.json's no_figures without a \"why\".")
    numeric = [q for q in qs + twins if _numeric(q) and str(q.get("id")) not in aside_q]
    if new_ids is not None:                          # an update: only its new and corrected questions
        numeric = [q for q in numeric if str(q.get("id")) in new_ids]
    checked: set[str] = set()
    failed: set[str] = set()
    ok_ids: set[str] = set()
    if ck is None:
        if numeric:
            problems.append(f"No checks.json: step 5's checks.py must recompute the {len(numeric)} answers with figures, and write which it checked.")
    else:
        checked, failed = set(_ids(ck.get("checked"))), set(_ids(ck.get("failed")))
        strangers = sorted((checked | failed | set(aside_q)) - all_ids)
        if strangers:
            problems.append(f"checks.json names {len(strangers)} ids that aren't questions of the plan: {', '.join(strangers[:12])}"
                            + (" …" if len(strangers) > 12 else ""))
        for qid in sorted(failed & all_ids):
            problems.append(f"{qid}: checks.py says its numbers don't match.")
        raw_path = w / "traces_raw.json"
        raw = (_json(raw_path, "checks.py's record of its figures").get("traces") or []) if raw_path.exists() else []
        computed: dict[str, list[float]] = {}
        for t in raw if isinstance(raw, list) else []:
            if isinstance(t, dict) and isinstance(t.get("x"), (int, float)) and not isinstance(t.get("x"), bool):
                computed.setdefault(str(t.get("q")), []).append(float(t["x"]))
        unshown = []
        for q in numeric:
            qid = str(q.get("id"))
            if qid not in checked or qid in failed:
                continue
            shown = _shown(_text(q.get("answer", "")))
            if not shown:                            # working with no figure to find (symbols only)
                ok_ids.add(qid)
                trust.append(f"{qid}: checked (its answer shows no figure to find a computed one in).")
            elif any(_find(x, shown) for x in computed.get(qid, [])):
                ok_ids.add(qid)
            else:
                unshown.append(qid)
        if unshown:
            problems.append(f"{len(unshown)} answers checks.json calls checked, but no figure checks.py recorded for them "
                            f"(T.add, in traces_raw.json) is a figure their answer shows now: {', '.join(unshown[:20])}"
                            + (" …" if len(unshown) > 20 else ""))
        unchecked = [str(q.get("id")) for q in numeric if str(q.get("id")) not in checked and str(q.get("id")) not in failed]
        if unchecked:
            problems.append(f"{len(unchecked)} answers with figures aren't checked by checks.py: {', '.join(unchecked[:20])}"
                            + (" …" if len(unchecked) > 20 else ""))
        if ok_ids:
            trust.insert(0, f"That checks.py computed the {len(ok_ids)} checked answers' figures from their questions' data "
                            "(check-plan finds what it recorded in each answer, but doesn't run it).")

    # kinds: every past-paper question has one (an update: its new and corrected ones)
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

    n_papers = len(papers)
    ok_numeric = len([q for q in numeric if str(q.get("id")) in ok_ids])
    summary = (f"Past papers: {n_papers}"
               + (f" ({len(found)} found in the export" + (f", {len(unlisted)} not in the inventory" if unlisted else "") + ")"
                  if found else "")
               + f"; their questions in the plan: {covered} of {total}"
               + (f" ({left} left out, with reasons)" if left else "")
               + f"; answers with figures checked by computation: {ok_numeric} of {len(numeric)}"
               + f"; past-paper questions with a kind: {len(held) - len(no_kind)} of {len(held)}"
               + (f"; twins (same idea, new numbers): {len(twins)}" if twins else "")
               + (f"; {marks_off} papers whose marks don't add up" if marks_off else "") + ".")
    return {"problems": problems, "look": look, "trust": trust, "summary": summary, "unlisted": len(unlisted),
            "found": len(found), "marks_off": marks_off, "covered": covered, "total": total, "left_out": left,
            "numeric": len(numeric), "checked": ok_numeric, "kinds": len(held) - len(no_kind), "kinds_of": len(held),
            "twins": len(twins), "update": bool(update)}


def report(subject: str, work: str, export: str | None = None) -> tuple[int, dict]:
    """Check, write check.md, and say how it went: (0 nothing to fix | 1 problems | 2 couldn't check, the result).
    With 2, the result is {"why": …, "summary": "", "problems": []}."""
    try:
        r = check(subject, work, export)
    except (CantCheck, SystemExit, Exception) as e:  # noqa: BLE001
        why = str(e.code if isinstance(e, SystemExit) else e) or type(e).__name__
        why = re.sub(r"^check: ", "", why)
        text = f"# Checking {subject}\n\nCouldn't check: {why}"
        try:
            (Path(work) / "check.md").write_text(text + "\n", encoding="utf-8")
        except OSError:
            pass
        return 2, {"why": why, "summary": "", "problems": [], "text": text}
    lines = [f"# Checking {subject}", "", r["summary"], ""]
    if r["problems"]:
        lines += ["## To fix", ""] + [f"- {p}" for p in r["problems"]] + [""]
    if r["look"]:
        lines += ["## To look at", ""] + [f"- {p}" for p in r["look"][:60]] + [""]
    if r["trust"]:
        lines += ["## Taken on trust (check-plan can't check these)", ""] + [f"- {p}" for p in r["trust"][:60]] + [""]
    if not r["problems"]:
        lines += ["Nothing to fix."]
    r["text"] = "\n".join(lines)
    (Path(work) / "check.md").write_text(r["text"] + "\n", encoding="utf-8")
    return (1 if r["problems"] else 0), r


def run(subject: str, work: str, export: str | None = None) -> int:
    """Exit 0: nothing to fix; 1: problems to fix (check.md's "To fix"); 2: couldn't check at all."""
    code, r = report(subject, work, export)
    print(r["text"], flush=True)
    return code
