"""A plan built in small steps, for a model on the student's own computer (Ollama): `course_context build-steps`.

build-subject hands a model the whole procedure (45 KB) and lets it walk the build alone. A large model in the cloud
can; a small one on a laptop can't: Ollama's room is a few thousand tokens unless told otherwise, and what doesn't fit
is dropped from the front, the procedure first. So here Simeon drives, and the model only answers:

1. Reading the export: no AI. `course_context build` extracts every file to text, `diff` records the export.
2. Finding the past papers: the export's papers are found by code (check-plan's own `_export_papers`), each paper's
   text split into questions where it allows; then one short job a paper checks and completes that inventory
   (`papers.json`). One job finds the exam's date and length, one the course's topics.
3. Planning the question bank: code. The mock is the most recent paper; with a total time set, the oldest papers
   are left out first, never the two most recent, each with why (`left_out`).
4. One job a question: the question as set, the model answer, the marking points, its kind and topics.
5. One job a question with figures: the arithmetic behind each figure, which Simeon works out itself (arith.py,
   never the model's code) and finds in the answer. `checks.json`, `traces_raw.json` and a `checks.py` record.
6. Writing the plan: the days by code, at the student's hours; one job a day for its headings, one for the formula
   sheet, one for the plan's own words. Then `src/subjects/<id>/` and `versions.py record`.
7. Building Simeon and checking: build_app.py, test_subjects.js and check-plan; one more round for any question
   they name; then `traces`.
8. The report.

After every job its answer is checked by code; one that fails goes back with the exact list, three rounds at most,
then it's kept as it is and listed in `<work>/steps/unchecked.json`, which verify-plan counts in "N things not
checked". Each finished job is saved (`<work>/steps/items/`), so a stopped build run again carries on from the last
one. The model never gets a tool: text in, one JSON object out, over Ollama's own API on this computer (or, with
`--runner command`, any program that reads the prompt and writes the reply: the tests' stand-ins, or Codex later).

    python -m course_context build-steps "<export>" --work "<folder>" --runner ollama --model llama3.2:3b --ctx 16384
"""
from __future__ import annotations

import argparse
import hashlib
import http.client
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import date
from pathlib import Path

from . import arith, plancheck, stepprompts as P

ROOT = plancheck.ROOT
KINDS = plancheck.KINDS
ROUNDS = 3
MINS_PER_MARK = 3.2


# ----- what the student sees, in their language ------------------------------------------------------------------

UI = {
    1: ("Reading the export", "Läser exporten", "De export lezen"),
    2: ("Finding the exam and the past papers", "Hittar tentan och de gamla tentorna", "Het tentamen en de oude tentamens zoeken"),
    3: ("Planning the question bank", "Planerar frågebanken", "De vragenbank plannen"),
    4: ("Writing questions, model answers and marking points", "Skriver frågor, lösningsförslag och rättningspunkter",
        "Vragen, modelantwoorden en beoordelingspunten schrijven"),
    5: ("Checking every answer by computation", "Kontrollerar varje svar genom att räkna", "Elk antwoord narekenen"),
    6: ("Writing the plan into Simeon", "Skriver in planen i Simeon", "Het plan in Simeon zetten"),
    7: ("Building Simeon and running the checks", "Bygger Simeon och kör kontrollerna", "Simeon bouwen en de controles uitvoeren"),
    8: ("Done", "Klart", "Klaar"),
}
OF = ("of", "av", "van")


def _ui(lang: str, en: str, sv: str, nl: str) -> str:
    return {"sv": sv, "nl": nl}.get(lang, en)


# ----- talking to the model ----------------------------------------------------------------------------------------

class Gone(Exception):
    """The model can't be reached (Ollama not running, the model missing) or died twice in a row: the build stops,
    everything so far kept, and Continue carries on."""


class Ollama:
    """Ollama's own chat API on this computer, with the context the app sized for this model and Mac (num_ctx):
    Codex can't pass it, which is why the old single prompt lost its front."""

    def __init__(self, url: str, model: str, ctx: int, timeout: float):
        self.url, self.model, self.ctx, self.timeout = url.rstrip("/"), model, ctx, timeout
        self.errors = 0

    def ask(self, system: str, user: str, out_tokens: int) -> str | None:
        body = {"model": self.model, "stream": False, "format": "json", "keep_alive": "30m",
                "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
                "options": {"num_ctx": self.ctx, "num_predict": out_tokens, "temperature": 0.2}}
        req = urllib.request.Request(self.url + "/api/chat", data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                data = json.loads(r.read().decode("utf-8", "replace"))
        except urllib.error.HTTPError as e:
            said = e.read().decode("utf-8", "replace")[:300]
            if e.code == 404:
                raise Gone(f"Ollama doesn't have the model {self.model} ({said}). Choose another in Settings → AI connection.")
            if e.code >= 500:
                self.errors += 1
                if self.errors >= 2:                  # out of memory, a model that won't load: it won't mend itself
                    raise Gone(f"Ollama couldn't run {self.model}: {said}")
            return None
        except (http.client.HTTPException, ConnectionResetError):
            return None                              # Ollama stopped while answering: one round lost
        except (TimeoutError, OSError) as e:
            if isinstance(e, urllib.error.URLError) and not isinstance(getattr(e, "reason", None), TimeoutError) \
                    and "timed out" not in str(e):
                raise Gone(f"Ollama is not running (could not connect to Ollama at {self.url}: {e}). "
                           "Open the Ollama app, then Continue.")
            return None                              # this job took too long: one round lost
        except ValueError:
            return None
        self.errors = 0
        if data.get("done_reason") == "length":
            return CUT
        return ((data.get("message") or {}).get("content")) or ""


class Command:
    """Any program that reads the prompt on stdin and writes its reply to stdout, or to the file `{out}` names:
    the tests' stand-in assistants, and Codex run read-only when the stepped build is tried there."""

    def __init__(self, argv: list[str], ctx: int, timeout: float):
        self.argv, self.ctx, self.timeout = argv, ctx, timeout

    def ask(self, system: str, user: str, out_tokens: int) -> str | None:
        fd, out = tempfile.mkstemp(prefix="simeon-step-", suffix=".txt")
        os.close(fd)
        argv = [a.replace("{out}", out) for a in self.argv]
        try:
            r = subprocess.run(argv, input=system + "\n\n" + user, capture_output=True, text=True, timeout=self.timeout)
        except subprocess.TimeoutExpired:
            return None
        except OSError as e:
            raise Gone(f"The assistant couldn't start: {e}")
        finally:
            said = Path(out).read_text(encoding="utf-8", errors="replace") if Path(out).exists() else ""
            Path(out).unlink(missing_ok=True)
        reply = said.strip() if any("{out}" in a for a in self.argv) else r.stdout
        if r.returncode != 0 and not reply.strip():
            raise Died((r.stderr or r.stdout or f"code {r.returncode}").strip()[-300:])
        return reply


CUT = "\x00cut"        # what a runner returns for a reply cut off at its length


def write(path: Path, text: str):
    """A file written whole or not at all: a stop at any moment leaves the old one or the new one."""
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def pos(x, most: float = 1000):
    """A model's number when it's a real positive one (JSON lets NaN and Infinity through), else None."""
    return x if plancheck._num(x) and math.isfinite(x) and 0 < x <= most else None


class NoPapers(Exception):
    """Nothing to build from: no past paper with questions. Said, and the build ends (Continue wouldn't help)."""


class Died(Exception):
    """The assistant stopped while answering (a crash, a kill): that job is asked again, once."""


def parse_reply(text: str | None):
    """The model's reply as one JSON object: as it is, or out of ``` fences, or the first {…} in it."""
    if not text:
        return None
    t = text.strip()
    t = re.sub(r"^```(?:json)?\s*|\s*```$", "", t)
    for s in (t, t[t.find("{"):t.rfind("}") + 1] if "{" in t else ""):
        try:
            v = json.loads(s)
            if isinstance(v, dict):
                return v
        except ValueError:
            continue
    return None


CHARS = 2.5          # characters a token, cautiously: English is nearer four, a PDF's maths and figures far fewer
MIN_CTX = 6144       # below this, a step's own rules leave no room for the course


def est_tokens(text: str) -> int:
    return int(len(text) / CHARS) + 1


def fit(text: str, tokens: int) -> str:
    """Text cut to fit a number of tokens, saying where it was cut."""
    room = max(0, int(tokens * CHARS))
    if len(text) <= room:
        return text
    return text[:max(0, room - 80)] + "\n[… cut here: the rest isn't shown, to fit this computer's model]"


# ----- the course, read by code ------------------------------------------------------------------------------------

_HEAD_TOP = re.compile(r"^\s*(?:(?:question|fråga|uppgift|vraag|opgave|opdracht|problem|task|q)\s*\.?\s*(\d{1,2})([a-h])?(?![\d])"
                       r"|(\d{1,2})\s*[.)](?:\s+(?=\S)|\s*$))", re.I)
_HEAD_DOT = re.compile(r"^\s*(?:(?:question|fråga|uppgift|vraag|opgave|q)\s*)?(\d{1,2})\.(\d{1,2})(?![\d])(?:\s|$)", re.I)
# a part: "(a)", "a)", "a.", "(ii)" — lower case only, so a multiple choice's "A) 100" stays in its question
_HEAD_SUB = re.compile(r"^\s*(?:\(([a-h]|i{1,3}|iv|v)\)|([a-h])[.)])(?:\s+|$)")
_MARKS = re.compile(r"[(\[]\s*(\d{1,3}(?:[.,]5)?)\s*(?:marks?|points?|pts?\.?|p|poäng|punten|punt)?\s*[)\]]", re.I)


def _marks(line: str, body: str):
    """A question's marks: on its heading line first, else the last mark in its text."""
    for t in (line, body):
        mm = [m for m in _MARKS.finditer(t) if t is line or re.search(r"[a-zä]", m.group(0), re.I)]
        if mm:
            v = mm[0 if t is line else -1].group(1)
            return float(v.replace(",", ".")) if ("." in v or "," in v) else int(v)
    return None


def split_questions(text: str) -> list[dict]:
    """A paper's questions where its text allows: "Question 2", "Q2", "Uppgift 2", "2." (only the next number:
    a numbered list inside a question isn't a question), "1.2", "(b)", "b)" at the start of a line, the label alone
    on its line or not, with "(4 marks)", "(4p)" or "[4]" as marks. A part carries its question's lead-in (the case,
    the table) as `lead`. [{"num": "2b", "marks": 4, "text": …, "lead": …}], in order; [] when it finds none."""
    out: list[dict] = []
    top, cur, parent = None, None, None
    for line in text.splitlines():
        m, d, s = _HEAD_TOP.match(line), _HEAD_DOT.match(line), _HEAD_SUB.match(line)
        word = bool(m and m.group(1))
        if m and not word and top is not None and m.group(3) != str(int(top) + 1):
            m = None                                   # "3." inside question 2: a list, not question 3
        if d and (top is None or d.group(1) in (top, str(int(top) + 1))):
            top = d.group(1)
            if parent is None or parent["num"] != top:
                parent = {"num": top, "text": "", "head": True}
                out.append(parent)
            cur = {"num": f"{top}.{d.group(2)}", "text": line.strip(), "parent": top}
            out.append(cur)
        elif m:
            top = m.group(1) or m.group(3)
            cur = parent = {"num": top + (m.group(2) or "").lower(), "text": line.strip(), "head": True}
            out.append(cur)
        elif s and top is not None:
            sub = (s.group(1) or s.group(2)).lower()
            cur = {"num": top + sub, "text": line.strip(), "parent": top}
            out.append(cur)
        elif cur is not None:
            cur["text"] += "\n" + line
    for q in out:
        first = q["text"].split("\n", 1)[0]
        q["marks"] = _marks(first, q["text"])
    # a question with parts: its parts are the questions, and its own words before them are their lead-in
    parents = {q.get("parent") for q in out if q.get("parent")}
    for q in out:
        if q.get("parent"):
            par = next((x for x in out if x["num"] == q["parent"] and x.get("head")), None)
            if par and par["text"].strip():
                q["lead"] = par["text"][:2000]
    return [{k: v for k, v in q.items() if k != "head"} for q in out
            if not (q["num"] in parents and q.get("head"))]


def questions_py(qs: list[dict]) -> str:
    return ('# -*- coding: utf-8 -*-\n"""Written by Simeon\'s stepped build, one question at a time, on this computer."""\n\n'
            "Q = [\n" + "".join(f"    {q!r},\n" for q in qs) + "]\n")


def parts_only(qs: list[dict]) -> list[dict]:
    """A question listed with its own parts (1, 1a, 1b): the parts are the questions; its marks are theirs."""
    toks = [plancheck._tokens(q["num"]) for q in qs]
    return [q for q, t in zip(qs, toks) if not any(len(u) > len(t) and u[:len(t)] == t for u in toks)]


def _letters(s: str) -> str:
    return re.sub(r"[^a-z0-9åäöéü]", "", s.lower())


def _solution_for(paper: str, names: list[str], course: dict | None) -> str | None:
    """The paper's solutions file: course.json's pair for it, else a file named as the paper plus a word for
    solutions ("… Solution", "… facit", "… uitwerking"), nothing else different."""
    for p in (course or {}).get("solution_pairs") or []:
        if isinstance(p, dict) and Path(str(p.get("file"))).name.casefold() == paper.casefold():
            return Path(str(p.get("solutions"))).name
    stem = _letters(Path(paper).stem)
    words = ("solutions", "solution", "losningsforslag", "lösningsförslag", "losning", "lösning", "losningar",
             "lösningar", "facit", "answers", "answerkey", "uitwerkingen", "uitwerking", "oplossingen", "oplossing",
             "antwoorden", "modelanswers")
    for n in names:
        s = _letters(Path(n).stem)
        if Path(n).name == Path(paper).name:
            continue
        for w in words:
            if w in s and s.replace(w, "", 1) == stem:
                return Path(n).name
    return None


def _age(label: str, file: str = "") -> tuple:
    """How recent a paper is, from its label or file name: a full date (2023-01-12, 230112, 12.01.2023) first, else
    a year, else a number; for sorting oldest first."""
    for s in (label or "", file or ""):
        m = re.search(r"((?:19|20)\d\d)[-./ ]?(0[1-9]|1[0-2])[-./ ]?(0[1-9]|[12]\d|3[01])", s)
        if m:
            return (int(m.group(1)), int(m.group(2)), int(m.group(3)))
        m = re.search(r"(?<!\d)(0[1-9]|[12]\d|3[01])[-./](0[1-9]|1[0-2])[-./]((?:19|20)\d\d)(?!\d)", s)
        if m:
            return (int(m.group(3)), int(m.group(2)), int(m.group(1)))
        m = re.search(r"(?<!\d)(\d\d)(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])(?!\d)", s)
        if m:
            return (2000 + int(m.group(1)), int(m.group(2)), int(m.group(3)))
        ys = re.findall(r"(?<!\d)((?:19|20)\d\d)(?!\d)", s)
        if ys:
            return (int(ys[-1]), 0, 0)
    for s in (label or "", file or ""):
        ns = re.findall(r"\d+", s)
        if ns:
            return (0, 0, int(ns[-1]))
    return (0, 0, 0)


def label_for(name: str, code: str) -> str:
    """A paper's label (its questions' `year`) from its file name: the course code and noise out."""
    s = Path(name).stem
    if code:
        s = re.sub(re.escape(code), " ", s, flags=re.I)
    s = re.sub(r"[_]+", " ", s)
    s = re.sub(r"\s+", " ", s).strip(" -–—")
    return s or Path(name).stem


def _slug(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", s.lower())


# ----- checking a model's answer -----------------------------------------------------------------------------------

_LATEX = re.compile(r"\\(?:frac|alpha|beta|sigma|sum|sqrt|cdot|times|left|right|text|mathrm|le|ge|neq|pi|Delta|delta|"
                    r"lambda|mu|theta|infty|approx)\b|\$[^$\n]{1,80}\$|\\\(|\\\[")
_MD = re.compile(r"\*\*|__|`|^\s*#{1,6}\s|^\s*\|.*\|\s*$", re.M)
_SOLVER = re.compile(r"solve numerically|financial calculator|in excel|goal ?seek|solver\b", re.I)


def tidy_html(s: str) -> str:
    """What a model writes by habit, made what a study page wants: **bold** → <b>, `x` → x."""
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", str(s or ""))
    s = s.replace("`", "")
    return s.strip()


def tidy_plain(s: str) -> str:
    s = re.sub(r"<[^>]+>", "", str(s or ""))
    s = re.sub(r"\*\*(.+?)\*\*", r"\1", s).replace("`", "")
    return re.sub(r"^\s*[-*•]\s+", "", s).strip()


def form_problems(field: str, text: str) -> list[str]:
    out = []
    if _LATEX.search(text):
        out.append(f"{field} has LaTeX ({_LATEX.search(text).group(0)!r}): write the symbols themselves (α, √, ×) and maths as written by hand.")
    if _MD.search(text):
        out.append(f"{field} has Markdown ({_MD.search(text).group(0).strip()!r}): HTML in prompt and answer (<b>, <ul>, <table class='dt'>), plain words elsewhere.")
    if _SOLVER.search(text):
        out.append(f"{field} leans on a solver or Excel: work it as on a Casio fx-82EX (two trial rates, then interpolation).")
    if re.search(r"<\s*(script|pre|code|iframe|style)\b", text, re.I):
        out.append(f"{field} has a <pre>, <code> or <script>: not on a study page.")
    return out


def question_problems(q: dict, paper_text: str, tags: set[str]) -> list[str]:
    """What's wrong with a written question, by the same rules check-plan and test_subjects.js hold a plan to."""
    p = []
    for k, t in (("prompt", str), ("answer", str), ("points", list)):
        if not isinstance(q.get(k), t) or not q.get(k):
            p.append(f"\"{k}\" is missing or empty.")
    if p:
        return p
    if len(re.sub(r"<[^>]+>", "", q["answer"]).strip()) < 15:
        p.append("The answer is too short: a full model answer shows the working.")
    pts = q["points"]
    if not 3 <= len(pts) <= 8:
        p.append(f"{len(pts)} marking points: give 3 to 8.")
    for x in pts:
        if not isinstance(x, str) or not x.strip():
            p.append("A marking point is empty or not text.")
            break
        if len(x) > 240:
            p.append(f"A marking point is too long ({len(x)} characters): short and checkable.")
            break
    if q.get("kind") not in KINDS:
        p.append(f"\"kind\" is {q.get('kind')!r}: one of {', '.join(KINDS)}, from the paper's verb.")
    tops = q.get("topics")
    if not isinstance(tops, list) or not tops or any(t not in tags for t in tops):
        p.append(f"\"topics\" must be tags from this list only: {', '.join(sorted(tags))}.")
    for f in ("prompt", "answer"):
        p += form_problems(f, q[f])
    for x in pts:
        p += form_problems("A marking point", str(x))
    if paper_text:
        miss = plancheck._figures(q["prompt"]) - plancheck._all_figures(paper_text)
        given = sorted(miss & plancheck._results(q["answer"]))
        rest = sorted(miss - set(given))
        if given:
            p.append(f"The prompt has {', '.join(given[:6])}, which the paper doesn't print and the answer works out: "
                     "it gives the answer away. Take it out of the prompt.")
        if rest:
            p.append(f"The prompt has {', '.join(rest[:6])}, which isn't in the paper's text: copy the paper's own "
                     "figures exactly.")
    return p


def check_figures(q: dict, reply: dict) -> tuple[list[str], list[dict], str | None]:
    """A check job's reply against its question: (problems, the figures worked out, a reason for no figures)."""
    from .traces import _find, _shown, _text
    prompt_text = re.sub(r"<[^>]+>", " ", q.get("prompt", ""))
    answer = reply.get("answer") if isinstance(reply.get("answer"), str) and reply.get("answer").strip() else q["answer"]
    if reply.get("no_figures") and not reply.get("figures"):
        own = plancheck._figures(answer) - plancheck._all_figures(prompt_text)
        if own:
            return ([f"The answer shows figures the question doesn't give ({', '.join(sorted(own)[:6])}): give the "
                     "arithmetic for them instead of no_figures."], [], None)
        return [], [], str(reply["no_figures"])[:200]
    figs = reply.get("figures")
    if not isinstance(figs, list) or not figs:
        return ["No \"figures\": give the arithmetic for each figure the answer works out."], [], None
    names: dict[str, float] = {}
    done, problems = [], []
    given = {float(plancheck._value(x)) for x in plancheck._all_figures(prompt_text) if re.fullmatch(r"-?\d+(\.\d+)?", plancheck._value(x))}
    given |= {round(g / 100, 10) for g in list(given)} | {round(1 + g / 100, 10) for g in list(given)} \
        | {round(1 - g / 100, 10) for g in list(given)}          # a rate as written: 6% is 0.06, 1.06 or 0.94
    used_question = False
    for f in figs[:40]:
        if not isinstance(f, dict) or not str(f.get("expr", "")).strip():
            problems.append("A figure has no \"expr\".")
            continue
        name = re.sub(r"[^A-Za-z0-9_]", "_", str(f.get("name") or f"x{len(done) + 1}")) or f"x{len(done) + 1}"
        if name[0].isdigit():
            name = "x_" + name
        try:
            v = arith.evaluate(str(f["expr"]), names)
        except arith.Bad as e:
            problems.append(f"{f.get('name')}: {f['expr']!r} can't be worked out ({e}). Plain arithmetic only.")
            continue
        names[name] = v
        lit = arith.is_literal(str(f["expr"]))
        if any(abs(n - g) < 1e-9 for n in arith.numbers_in(str(f["expr"])) for g in given if g not in (0, 1, 2, 100)) \
                or any(isinstance(x, (int, float)) and abs(float(x) - g) < 1e-9 for x in (f.get("inputs") or {}).values()
                       if not isinstance(x, bool) for g in given if g not in (0, 1, 2, 100)):
            used_question = True
        inputs = f.get("inputs") if isinstance(f.get("inputs"), dict) else {}
        inputs = {str(k)[:40]: float(x) for k, x in inputs.items() if isinstance(x, (int, float)) and not isinstance(x, bool)}
        done.append({"name": name, "expr": str(f["expr"])[:300], "x": v, "literal": lit,
                     "f": str(f.get("formula") or f["expr"])[:200], "in": inputs})
    if problems:
        return problems, done, None
    if given and not used_question:
        return ["None of the arithmetic uses the question's own figures: work each figure out from the question's "
                "data."], done, None
    shown = _shown(_text(answer))
    worked = [d for d in done if not d["literal"]]
    if not worked:
        return ["Every expression is a figure typed in: give the arithmetic that gives it."], done, None
    if shown and not any(_find(d["x"], shown) for d in worked):
        got = ", ".join(f"{d['name']} = {d['x']:.6g}" for d in worked[:6])
        show = ", ".join(sorted({str(s[0]) for s in shown})[:10])
        return [f"Your arithmetic gives {got}, and the answer shows {show}: none of yours is one of its figures. Fix the "
                "arithmetic, or, if the answer's figure is wrong, give the whole corrected answer in \"answer\"."], done, None
    return [], done, None


# ----- the driver --------------------------------------------------------------------------------------------------

class Build:
    def __init__(self, a):
        self.a = a
        self.work = Path(a.work).expanduser().resolve()
        self.dir = self.work / "steps"
        (self.dir / "items").mkdir(parents=True, exist_ok=True)
        self.state_path = self.dir / "state.json"
        self.state = json.loads(self.state_path.read_text(encoding="utf-8")) if self.state_path.exists() else {"v": 1, "done": []}
        self.ui = a.ui if a.ui in ("en", "sv", "nl") else "en"
        self.lang = a.lang if a.lang in ("en", "sv", "nl") else "en"
        self.blocks = P.blocks()
        ctx = int(a.ctx or 16384)
        self.out_tokens = max(1024, min(4096, ctx // 4))
        self.room = max(1500, ctx - self.out_tokens - 300)            # what a prompt may take
        if a.runner == "ollama":
            self.runner = Ollama(a.url, a.model, ctx, a.step_timeout)
        else:
            self.runner = Command(json.loads(a.argv), ctx, a.step_timeout)
        self.calls = 0
        if getattr(a, "again", False):
            self.again()

    def again(self):
        """Continue after "Built, N things not checked": every job that failed its checks gets three fresh rounds;
        everything that passed is kept as it is (asked nothing), and the plan is written and checked again."""
        n = 0
        for f in (self.dir / "items").glob("*.json"):
            try:
                ok = json.loads(f.read_text(encoding="utf-8")).get("ok")
            except ValueError:
                ok = False
            if not ok:
                f.unlink()
                n += 1
        (self.dir / "unchecked.json").unlink(missing_ok=True)
        keep = {k: v for k, v in self.state.items() if k in ("v", "id", "folder")}
        self.state = {**keep, "done": ["read"] if "read" in self.state.get("done", []) else []}
        self.save()
        print(f"Asking again: {n} jobs that weren't checked.", flush=True)

    # -- saying where it is
    def step(self, n: int, extra: str = ""):
        words = UI[n][("en", "sv", "nl").index(self.ui)]
        print(f"SIMEON STEP {n}/8 — {words}{(' ' + extra) if extra else ''}", flush=True)

    def say(self, en: str, sv: str, nl: str):
        print(_ui(self.ui, en, sv, nl), flush=True)

    def save(self):
        write(self.state_path, json.dumps(self.state, ensure_ascii=False, indent=1))
        self._progress()

    def _progress(self):
        """PROGRESS.md, as build-subject keeps it, for a person reading the work folder."""
        s = self.state
        lines = ["# Progress (a stepped build: Simeon drives, the model answers one small job at a time)", "",
                 f"Finished: {', '.join(s.get('done', [])) or 'nothing yet'}", f"Plan id: {s.get('id', '?')}",
                 f"Jobs answered: {len(list((self.dir / 'items').glob('*.json')))}",
                 "Each finished job is in steps/items/; a stopped build carries on from them.", ""]
        write(self.work / "PROGRESS.md", "\n".join(lines))

    # -- one job, checked, at most three rounds
    def item_path(self, key: str) -> Path | None:
        """The saved answer to a job, as last asked (its inputs may have changed since: then it's another file)."""
        f = self.state.get("items", {}).get(key)
        return self.dir / "items" / f if f and (self.dir / "items" / f).exists() else None

    def saved(self, key: str) -> dict:
        p = self.item_path(key)
        try:
            return json.loads(p.read_text(encoding="utf-8")) if p else {}
        except ValueError:
            return {}

    def job(self, key: str, step: str, item: dict, material: list[tuple[str, str]], check, label: str = "",
            first: list[str] | None = None):
        """Ask the model for one item; `check(reply)` gives its problems ([] when fine), `first` the problems to send
        with the first round (a repair). Saved under its key and a hash of what it was given, so a stopped build
        doesn't ask again, and a job whose inputs changed (a corrected answer, new topics) is asked afresh.
        Returns (reply, ok)."""
        digest = hashlib.sha1(json.dumps([step, item, material, first or []], ensure_ascii=False, sort_keys=True)
                              .encode("utf-8")).hexdigest()[:10]
        name = re.sub(r"[^A-Za-z0-9_.-]+", "_", key)[:60] + "--" + digest + ".json"
        path = self.dir / "items" / name
        if path.exists():
            try:
                saved = json.loads(path.read_text(encoding="utf-8"))
                self.state.setdefault("items", {})[key] = name
                return saved.get("reply"), saved.get("ok", False)
            except ValueError:
                path.unlink()                         # cut short by a stop while it was written: asked again
        material = self._fitted(step, item, material)
        best, best_n, problems, died = None, 10 ** 6, (first or None), 0
        last_problems: list[str] = []
        r = 0
        while r < ROUNDS:
            text = P.prompt(step, item, material, self.lang, problems, self.blocks)
            try:
                said = self.runner.ask(P.SYSTEM, text, self.out_tokens)
                died = 0
            except Died as e:
                died += 1
                if died >= 2:
                    raise Gone(f"The assistant stopped twice while answering ({e}).")
                continue                              # the same round again, once
            self.calls += 1
            r += 1
            reply = parse_reply(said)
            if said is None:
                problems = [f"No reply within {int(self.a.step_timeout // 60)} minutes."]
            elif said == CUT:
                problems = ["Your reply was cut off before it ended: it was too long. Reply again, shorter."]
            elif reply is None:
                problems = ["Your reply wasn't one JSON object. Reply with the JSON only."]
            else:
                try:
                    problems = check(reply)
                except (KeyError, TypeError, ValueError, AttributeError) as e:
                    problems = [f"Your reply isn't in the shape asked for ({type(e).__name__}: {str(e)[:80]})."]
            if reply is not None and len(problems) < best_n:
                best, best_n = reply, len(problems)
            last_problems = problems
            if not problems:
                break
        ok = not last_problems and best is not None
        rec = {"key": key, "ok": ok, "reply": best, "problems": [] if ok else last_problems, "rounds": r, "label": label}
        write(path, json.dumps(rec, ensure_ascii=False, indent=1))
        self.state.setdefault("items", {})[key] = name
        self.save()
        return best, ok

    def _fitted(self, step: str, item: dict, material: list[tuple[str, str]]) -> list[tuple[str, str]]:
        """The material cut to what's left of the room once the step's own words are in (the last material first)."""
        base = est_tokens(P.prompt(step, item, [], self.lang, ["x" * P.PROBLEM_CHARS] * P.PROBLEMS, self.blocks))
        left = self.room - base - 40 * len(material)
        out = []
        for i, (t, text) in enumerate(material):
            share = max(200, left // max(1, len(material) - i))
            cut = fit(text, share)
            left -= est_tokens(cut)
            out.append((t, cut))
        return out

    def _student(self, item: dict) -> dict:
        """The student's own words, where the build was given them (what to emphasise or skip)."""
        say = (self.a.say or "").strip()
        return {**item, "the student asked": say[:600]} if say else item

    # -- 1
    def read(self):
        self.step(1)
        if "read" in self.state["done"]:
            return
        py = sys.executable
        src = str(Path(self.a.export).expanduser())
        for args in (["build", src, "-o", str(self.work), "--stages", "ingest,extract,visuals,write"],
                     ["diff", src, "-o", str(self.work / "source")]):
            r = subprocess.run([py, "-m", "course_context", *args], cwd=str(ROOT / "local"), capture_output=True, text=True)
            for ln in (r.stdout or "").splitlines()[-3:]:
                print(ln, flush=True)
            if r.returncode != 0 and args[0] == "build":
                raise SystemExit(f"Couldn't read the export: {(r.stderr or r.stdout).strip()[-400:]}")
        self.state["done"].append("read")
        self.save()

    def course(self) -> dict:
        cj = plancheck._course_json(self.work, self.a.export)
        return cj if isinstance(cj, dict) else {}

    def text_of(self, name: str) -> str:
        return plancheck._paper_text(self.work, name) or ""

    def note_text(self, *names: str, cap: int = 6000) -> str:
        out = []
        for n in names:
            for p in sorted(self.work.rglob(n)):
                if p.is_file():
                    out.append(p.read_text(encoding="utf-8", errors="replace")[:cap])
                    break
        return "\n\n".join(out)

    # -- 2
    def papers(self):
        self.step(2)
        st = self.state
        course = self.course()
        c = course.get("course") or {}
        name = str(c.get("name") or re.sub(r"^Simeon - ", "", Path(self.a.export).stem)).strip()
        code = str(c.get("code") or "").strip()
        if not code:
            m = re.search(r"\b([A-Z]{2,4}\s?\d{2,4}[A-Z]?)\b", name)
            code = m.group(1).replace(" ", "") if m else _slug(name)[:8].upper() or "COURSE"
        st.setdefault("course", {"name": name, "code": code})
        files = [Path(x.replace("\\", "/")).name for x in plancheck._export_files(self.work, self.a.export)]
        cands = plancheck._export_papers(self.work, self.a.export, False)
        sols = {s for s in (_solution_for(p, files, course) for p in cands) if s}
        cands = [p for p in cands if p not in sols]
        inv = {"papers": [], "not_papers": []}
        unchecked = st.setdefault("unchecked", {})
        for i, f in enumerate(cands, 1):
            self.step(2, f"({i} {OF[('en', 'sv', 'nl').index(self.ui)]} {len(cands)})")
            text = self.text_of(f)
            if not text.strip():
                inv["papers"].append({"file": f, "label": label_for(f, code), "solution": _solution_for(f, files, course),
                                      "questions": [], "pictured": True,
                                      "why": "a scan or picture: no text to read on this computer"})
                unchecked[f"paper:{f}"] = {"what": f, "why": ["Its text couldn't be read (a scan): its questions weren't listed."],
                                           "seen": False}
                continue
            draft = split_questions(text)
            item = {"file": f, "draft": [{k: q[k] for k in ("num", "marks")} for q in draft]}

            def check(r, text=text):
                if r.get("is_paper") is False:
                    return [] if str(r.get("why", "")).strip() else ["is_paper is false: say what the file is in \"why\"."]
                qs = r.get("questions")
                if not isinstance(qs, list) or not qs:
                    return ["No questions listed: list every question and sub-question, or is_paper false with why."]
                p, seen = [], set()
                low = text.lower()
                for q in qs:
                    if not isinstance(q, dict) or not str(q.get("num", "")).strip():
                        p.append("A question has no \"num\".")
                        continue
                    num = str(q["num"]).strip()
                    if num.lower() in seen:
                        p.append(f"Question {num} is listed twice.")
                    seen.add(num.lower())
                    toks = plancheck._tokens(num)
                    if toks and not re.search(r"(?<![\d])" + re.escape(toks[0]) + r"(?![\d])", low):
                        p.append(f"Question {num}: the paper's text has no number {toks[0]}.")
                    mk = q.get("marks")
                    if mk is not None and pos(mk) is None:
                        p.append(f"Question {num}: marks must be a positive number, or null.")
                    if not str(q.get("verb", "")).strip():
                        p.append(f"Question {num}: give its verb, the word it asks with.")
                return p

            reply, ok = self.job(f"inventory-{f}", "inventory", item, [("the file's text", text)], check, f)
            entry = {"file": f, "label": label_for(f, code), "solution": _solution_for(f, files, course), "left_out": []}
            if reply and reply.get("is_paper") is False and ok:
                inv["not_papers"].append({"file": f, "why": str(reply.get("why"))[:200]})
                continue
            if not ok and draft:                       # its list failed the check: Simeon's own split, where the text allowed
                entry["questions"] = [{"num": q["num"], "marks": q["marks"], "verb": ""} for q in draft]
            elif reply and isinstance(reply.get("questions"), list) and reply["questions"]:
                entry["questions"] = parts_only([{"num": str(q.get("num")).strip()[:20], "marks": pos(q.get("marks")),
                                                  "verb": str(q.get("verb") or "").strip()[:40]}
                                                 for q in reply["questions"] if isinstance(q, dict) and str(q.get("num", "")).strip()])
            else:
                entry["questions"] = [{"num": q["num"], "marks": q["marks"], "verb": ""} for q in draft]
            if not entry["questions"]:
                entry["why"] = "its questions couldn't be told apart on this computer"
            if not ok:
                unchecked[f"paper:{f}"] = {"what": f, "seen": False, "why": ["The local model's list of its questions "
                                           "didn't pass Simeon's check after three tries; the list kept may be incomplete."]}
            inv["papers"].append(entry)
        # labels must be unique
        seen: set[str] = set()
        for p in inv["papers"]:
            lab, n = p["label"], 1
            while plancheck._label(lab) in seen:
                n += 1
                lab = f"{p['label']} ({n})"
            p["label"] = lab
            seen.add(plancheck._label(lab))
        if not any(p.get("questions") for p in inv["papers"]):
            write(self.work / "papers.json", json.dumps(inv, ensure_ascii=False, indent=1))
            raise NoPapers("No past paper with readable questions was found in the export. A build on this computer "
                           "builds a plan from the course's past papers: build this course with Claude Code or ChatGPT "
                           "Codex instead, or add its past papers with Your own files.")
        write(self.work / "papers.json", json.dumps(inv, ensure_ascii=False, indent=1))
        st["inventory"] = inv

        # the exam: the app's date wins; its length and aids from the course's own words
        cal = self.note_text("Calendar.md", "Grading.md", cap=4000)
        syl = ""
        for f in sorted(self.work.rglob("*.md")):
            if re.search(r"syllab|course ?(guide|plan|description)|kursplan|studiehandledning|studiewijzer", f.stem, re.I):
                syl = f.read_text(encoding="utf-8", errors="replace")[:8000]
                break

        def check_exam(r):
            d = r.get("date")
            if d not in (None, "", "null") and not re.fullmatch(r"\d{4}-\d\d-\d\d", str(d)):
                return ["\"date\" must be YYYY-MM-DD, or null."]
            if d not in (None, "", "null") and str(d) < date.today().isoformat():
                return [f"{d} is already past: the coming exam's date, or null."]
            if r.get("minutes") is not None and not (pos(r.get("minutes"), 600) and r["minutes"] >= 15):
                return ["\"minutes\" must be the exam's length in minutes (15–600), or null."]
            if r.get("name") is not None and not isinstance(r.get("name"), str):
                return ["\"name\" must be text, or null."]
            return []

        exam = {}
        if cal.strip() or syl.strip():
            got, ok = self.job("exam", "exam", {"course": name}, [("calendar and grading", cal), ("syllabus", syl)], check_exam)
            if got and ok:
                exam = {k: got.get(k) for k in ("date", "minutes", "aids", "name") if got.get(k) not in (None, "", "null")}
                if isinstance(exam.get("name"), str):
                    exam["name"] = tidy_plain(exam["name"])[:60]
        if self.a.exam_date:
            exam["date"] = self.a.exam_date
        st["exam"] = exam

        # the topics, from the modules and lectures and the papers' questions
        mods = [str(m.get("name")) for m in course.get("modules") or [] if isinstance(m, dict) and m.get("name")]
        lect = [Path(str(x.get("name") or x.get("path"))).stem for x in course.get("files") or []
                if isinstance(x, dict) and x.get("kind") in ("lecture", "seminar", "reading")]
        if not mods and not lect:
            lect = sorted({Path(f).stem for f in files if Path(f).suffix.lower() in (".pdf", ".pptx", ".ppt", ".docx")
                           and f not in cands})[:80]
        qtexts = []
        for p in inv["papers"][:6]:
            for q in split_questions(self.text_of(p["file"]))[:12]:
                qtexts.append(re.sub(r"\s+", " ", q["text"])[:160])

        def check_topics(r):
            ts = r.get("topics")
            if not isinstance(ts, list) or not 3 <= len(ts) <= 12:
                return ["Give 5 to 12 topics."]
            tags = [str(t.get("tag", "")) if isinstance(t, dict) else "" for t in ts]
            if any(not re.fullmatch(r"[a-z][a-z0-9_]{0,24}", t) for t in tags):
                return ["Each tag is a short lowercase slug: letters, digits and _, starting with a letter."]
            if len(set(tags)) != len(tags):
                return ["Two topics have the same tag."]
            if any(not str(t.get("label", "")).strip() or len(str(t.get("label"))) > 60 for t in ts):
                return ["Each topic needs a label of a few words."]
            return []

        tops, ok = self.job("topics", "topics", self._student({"course": name}),
                            [("modules", "\n".join(mods)), ("lectures and seminars", "\n".join(lect)),
                             ("past-paper questions", "\n".join(qtexts))], check_topics)
        if tops and not check_topics(tops):
            st["topics"] = {str(t["tag"]): tidy_plain(t["label"]) for t in tops["topics"]}
        else:
            base = mods[:8] or ["The course"]
            st["topics"] = {f"t{i + 1}": tidy_plain(m)[:60] for i, m in enumerate(base)}
            unchecked["topics"] = {"what": "topics", "why": ["The topics were taken from the course's modules: the local "
                                   "model's topics didn't pass Simeon's check."], "seen": False}
        st["done"].append("papers")
        self.save()

    # -- 3
    def bank(self):
        self.step(3)
        st = self.state
        papers = [p for p in st["inventory"]["papers"] if p.get("questions")]
        by_age = sorted(papers, key=lambda p: (_age(p["label"], p["file"]), p["label"]))
        mock = by_age[-1] if len(by_age) >= 2 else None          # one paper only: practised, not held back
        mpm = MINS_PER_MARK

        def mins(q):
            return (q["marks"] if plancheck._num(q.get("marks")) else 5) * mpm * 4 / 3
        total = sum(mins(q) for p in papers for q in p["questions"]) / 60
        left_papers = []
        if self.a.total_hours and total > self.a.total_hours:
            keep = {id(p) for p in by_age[-2:]}
            for p in by_age:                                       # the oldest first, never the two most recent
                if total <= self.a.total_hours or id(p) in keep:
                    continue
                total -= sum(mins(q) for q in p["questions"]) / 60
                why = (f"{self.a.total_hours:g} hours for this course: no room for {p['label']}, the oldest papers go first")
                p["left_out"] = [{"num": q["num"], "why": why} for q in p["questions"]]
                left_papers.append(p["label"])
        bank = []
        for i, p in enumerate(by_age, 1):
            if p["label"] in left_papers:
                continue
            pre = "P" + re.sub(r"[^A-Za-z0-9]", "", p["label"])[:24]
            if sum(1 for o in by_age if "P" + re.sub(r"[^A-Za-z0-9]", "", o["label"])[:24] == pre) > 1:
                pre += hashlib.sha1(p["file"].encode("utf-8")).hexdigest()[:4]
            for q in p["questions"]:
                qid = f"{pre}-{re.sub(r'[^A-Za-z0-9.]', '', q['num'])[:12] or 'Q'}"
                while any(b["id"] == qid for b in bank):
                    qid += "x"
                bank.append({"id": qid, "file": p["file"], "solution": p.get("solution"), "label": p["label"],
                             "num": q["num"], "marks": q.get("marks"), "verb": q.get("verb", ""), "mock": p is mock})
        st["bank"] = bank
        st["left_papers"] = left_papers
        st["hours_needed"] = round(sum(mins(q) for p in papers for q in p["questions"]) / 60, 1)
        write(self.work / "papers.json", json.dumps(st["inventory"], ensure_ascii=False, indent=1))
        st["done"].append("bank")
        self.save()

    def segment(self, b: dict, text: str) -> str:
        """The paper's words for one question: its lead-in and its own part, where the text splits; else the paper."""
        parts = split_questions(text)
        want = plancheck._tokens(b["num"])
        hit = [q for q in parts if plancheck._tokens(q["num"]) == want] or \
              [q for q in parts if plancheck._covers(q["num"], b["num"])]
        if not hit:
            return text
        q = hit[0]
        lead = q.get("lead", "")
        # the paper's start (its case, its tables) matters to every question
        first = parts[0]["text"] if parts else ""
        head = text[:max(0, text.find(first[:40]))] if first and text.find(first[:40]) > 0 else ""
        return "\n\n".join(x for x in (head[:3000], lead, "\n\n".join(h["text"] for h in hit)) if x.strip())

    # -- 4
    def questions(self):
        st = self.state
        tags = set(st["topics"])
        bank = st["bank"]
        topic_list = "\n".join(f"{k}: {v}" for k, v in st["topics"].items())
        for i, b in enumerate(bank, 1):
            self.step(4, f"({i} {OF[('en', 'sv', 'nl').index(self.ui)]} {len(bank)})")
            text = self.text_of(b["file"])
            sol = self.text_of(b["solution"]) if b.get("solution") else ""
            item = {"id": b["id"], "paper": b["label"], "num": b["num"], "marks": b["marks"], "verb": b["verb"]}
            mat = [("the paper's words for this question", self.segment(b, text))]
            if sol:
                mat.append(("the official solution's words for it", self.segment(b, sol)))
            mat.append(("topics", topic_list))
            reply, ok = self.job(f"q-{b['id']}", "question", item, mat,
                                 lambda r, text=text: question_problems(self._question(b, r), text, tags), b["id"])
            if not ok:
                last = self.saved(f"q-{b['id']}").get("problems") or []
                st["unchecked"][f"q:{b['id']}"] = {"what": b["id"], "seen": False,
                                                    "why": ["Its model answer didn't pass Simeon's checks after three tries"
                                                            + (": " + "; ".join(last[:3]) if last else ".")]}
        st["done"].append("questions")
        self.save()

    def _question(self, b: dict, r: dict | None) -> dict:
        r = r or {}
        q = {"id": b["id"], "year": b["label"], "part": "A", "num": b["num"],
             "marks": pos(b.get("marks")) or pos(r.get("marks")) or 5,
             "topics": [t for t in (r.get("topics") or []) if isinstance(t, str)] if isinstance(r.get("topics"), list) else [],
             "kind": r.get("kind"),
             "prompt": tidy_html(r.get("prompt")) if isinstance(r.get("prompt"), str) else "",
             "answer": tidy_html(r.get("answer")) if isinstance(r.get("answer"), str) else "",
             "points": [tidy_plain(x) for x in r.get("points") or [] if isinstance(x, str) and tidy_plain(x)]
             if isinstance(r.get("points"), list) else [],
             "note": tidy_plain(r.get("note")) if isinstance(r.get("note"), str) and r.get("note").strip() else None}
        return q

    def written(self) -> list[dict]:
        """Every question as the plan will hold it, with a corrected answer from step 5 where there is one."""
        out = []
        tags = list(self.state["topics"])
        for b in self.state["bank"]:
            rec = self.saved(f"q-{b['id']}")
            q = self._question(b, self.state.get("repaired", {}).get(b["id"]) or rec.get("reply"))
            fix = self.state.get("fixed", {}).get(b["id"])
            if fix:
                q["answer"] = tidy_html(fix)
            if not q["prompt"]:
                seg = self.segment(b, self.text_of(b["file"]))
                q["prompt"] = "<p>" + re.sub(r"\s+", " ", seg).replace("&", "&amp;").replace("<", "&lt;")[:1500] + "</p>"
            if not q["answer"]:
                q["answer"] = _ui(self.lang, "<p><i>Not written: this computer's model couldn't write this answer. "
                                  "Compare with the paper's official solution.</i></p>",
                                  "<p><i>Inte skrivet: den här datorns modell kunde inte skriva svaret. "
                                  "Jämför med tentans lösningsförslag.</i></p>",
                                  "<p><i>Niet geschreven: het model op deze computer kon dit antwoord niet schrijven. "
                                  "Vergelijk met het modelantwoord van het tentamen.</i></p>")
            if len(q["points"]) < 1:
                q["points"] = [_ui(self.lang, "Compared with the official solution", "Jämfört med lösningsförslaget",
                                   "Vergeleken met het modelantwoord")]
            q["points"] = q["points"][:8]
            q["topics"] = [t for t in q["topics"] if t in tags] or tags[:1]
            if q["kind"] not in KINDS:
                q.pop("kind")
            out.append(q)
        return out

    # -- 5
    def checks(self):
        st = self.state
        qs = self.written()
        numeric = [q for q in qs if plancheck._numeric(q)]
        res = st.setdefault("check_results", {})
        for i, q in enumerate(numeric, 1):
            self.step(5, f"({i} {OF[('en', 'sv', 'nl').index(self.ui)]} {len(numeric)})")
            paper = self.text_of(next(b["file"] for b in st["bank"] if b["id"] == q["id"]))
            tags = set(st["topics"])
            item = {"id": q["id"], "marks": q["marks"]}
            mat = [("the question", re.sub(r"<[^>]+>", " ", q["prompt"])), ("its model answer", q["answer"])]

            def check(r, q=q, paper=paper):
                probs, _, _ = check_figures(q, r)
                if not probs and isinstance(r.get("answer"), str) and r["answer"].strip():
                    probs = question_problems({**q, "answer": tidy_html(r["answer"])}, paper, tags)
                return probs

            reply, ok = self.job(f"c-{q['id']}", "check", item, mat, check, q["id"])
            probs, figs, why = check_figures(q, reply or {}) if reply else (["no reply"], [], None)
            if reply and isinstance(reply.get("answer"), str) and reply["answer"].strip() and not probs:
                st.setdefault("fixed", {})[q["id"]] = reply["answer"]
            res[q["id"]] = {"ok": ok and not probs, "figures": figs, "no_figures": why}
        self._write_checks()
        if "checks" not in st["done"]:
            st["done"].append("checks")
        self.save()

    def _write_checks(self):
        from .traces import Traces
        st = self.state
        res = st.get("check_results", {})
        checked = [k for k, v in res.items() if v["ok"] and not v.get("no_figures")]
        failed = [k for k, v in res.items() if not v["ok"]]
        nof = [{"id": k, "why": v["no_figures"]} for k, v in res.items() if v["ok"] and v.get("no_figures")]
        (self.work / "checks.json").write_text(json.dumps({"checked": checked, "failed": failed, "no_figures": nof},
                                                          ensure_ascii=False, indent=1), encoding="utf-8")
        T = Traces(str(self.work))
        for qid, v in res.items():
            for f in v.get("figures") or []:
                if not f.get("literal"):
                    T.add(qid, f["x"], f["f"], f["in"])
        T.save()
        rec = [{"id": k, "figures": [{"name": f["name"], "expr": f["expr"], "formula": f["f"], "inputs": f["in"]}
                                     for f in v.get("figures") or []]} for k, v in res.items()]
        (self.work / "checks.py").write_text(
            '"""Step 5 of a stepped build: how each figure of each model answer is worked out, as the local model gave\n'
            "its arithmetic, worked out by Simeon (course_context.arith: numbers, + - * / ** and a calculator's functions\n"
            'only; never the model\'s own code). Run it to work them out again: it writes traces_raw.json."""\n'
            "import json, sys\nfrom pathlib import Path\nfrom course_context.arith import evaluate\n"
            "from course_context.traces import Traces\n\n"
            f"CHECKS = json.loads({json.dumps(json.dumps(rec, ensure_ascii=False))})\n\n"
            "T = Traces(str(Path(__file__).parent))\nfor c in CHECKS:\n    names = {}\n    for f in c['figures']:\n"
            "        names[f['name']] = T.add(c['id'], evaluate(f['expr'], names), f['formula'], f['inputs'])\nT.save()\n",
            encoding="utf-8")
        for qid in failed:
            st["unchecked"].pop(f"q:{qid}", None)          # check-plan names it (checks.py says it doesn't match)

    # -- 6
    def plan(self):
        st = self.state
        qs = self.written()
        tags = list(st["topics"])
        order = {t: i for i, t in enumerate(tags)}
        mock_ids = [q["id"] for q, b in zip(qs, st["bank"]) if b["mock"]]
        practice = [q for q in qs if q["id"] not in mock_ids]
        practice.sort(key=lambda q: min(order.get(t, 99) for t in q["topics"]))
        cap = (self.a.hours_per_day or 2.5) * 60
        days, cur, used = [], [], 0.0
        for q in practice:
            m = q["marks"] * MINS_PER_MARK * 4 / 3
            if cur and used + m > cap:
                days.append(cur)
                cur, used = [], 0.0
            cur.append(q)
            used += m
        if cur:
            days.append(cur)
        for n, day in enumerate(days, 1):
            for q in day:
                q["day"] = n
        mock_day = len(days) + 1 if mock_ids else None
        for q in qs:
            if q["id"] in mock_ids:
                q["day"] = mock_day
        st["days_of"] = {q["id"]: q["day"] for q in qs}

        lect = [Path(str(x.get("name") or x.get("path"))).stem for x in self.course().get("files") or []
                if isinstance(x, dict) and x.get("kind") in ("lecture", "seminar", "reading")][:60]
        plan_days = []
        for n, day in enumerate(days, 1):
            self.step(6, f"({n} {OF[('en', 'sv', 'nl').index(self.ui)]} {len(days)})")
            mat = [("the day's questions", "\n".join(f"{q['num']} ({', '.join(st['topics'][t] for t in q['topics'])}): "
                                                    + re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", q["prompt"]))[:220]
                                                    for q in day)),
                   ("the course's lectures and seminars", "\n".join(lect))]

            def check_day(r):
                p = []
                for k, mx in (("title", 70), ("reading", 300), ("focus", 300), ("checkpoint", 300)):
                    v = r.get(k)
                    if not isinstance(v, str) or not v.strip():
                        p.append(f"\"{k}\" is missing.")
                    elif len(v) > mx:
                        p.append(f"\"{k}\" is too long: at most {mx} characters.")
                    else:
                        p += form_problems(k, v)
                return p

            r, ok = self.job(f"day-{n}", "day", self._student({"day": n}), mat, check_day)
            topics = []
            for q in day:
                for t in q["topics"]:
                    if st["topics"][t] not in topics:
                        topics.append(st["topics"][t])
            d = {"day": n, "title": ", ".join(topics[:2])[:70] or f"Day {n}",
                 "reading": _ui(self.lang, "Your notes on these topics", "Dina anteckningar om de här ämnena",
                                "Je aantekeningen over deze onderwerpen"),
                 "focus": ", ".join(topics), "checkpoint": _ui(self.lang, "You can do these questions without the answer.",
                                                              "Du kan göra de här frågorna utan svaret.",
                                                              "Je kunt deze vragen maken zonder het antwoord.")}
            if r and ok:
                d.update({k: tidy_plain(r[k]) for k in ("title", "reading", "focus", "checkpoint")})
            mins = sum(q["marks"] * MINS_PER_MARK * 4 / 3 for q in day)
            d["hours"] = max(0.25, round(mins / 60 * 4) / 4)
            plan_days.append(d)
        exam = st.get("exam") or {}
        mock = None
        if mock_ids:
            mq = [q for q in qs if q["id"] in mock_ids]
            label = mq[0]["year"]
            mm = exam.get("minutes") if plancheck._num(exam.get("minutes")) else sum(q["marks"] for q in mq) * MINS_PER_MARK
            hours = max(0.5, round(mm / 60 * 4) / 4)
            title = _ui(self.lang, f"Mock exam: {label}", f"Provtenta: {label}", f"Proeftentamen: {label}")
            plan_days.append({"day": mock_day, "title": title,
                              "reading": _ui(self.lang, "Nothing new: the paper, timed.", "Inget nytt: tentan, på tid.",
                                             "Niets nieuws: het tentamen, op tijd."),
                              "focus": _ui(self.lang, "The whole paper in one sitting, as in the exam.",
                                           "Hela tentan på en gång, som på riktigt.", "Het hele tentamen in één keer, zoals op het echte tentamen."),
                              "checkpoint": _ui(self.lang, "You finish in time and know where marks went.",
                                                "Du blir klar i tid och vet var poängen försvann.",
                                                "Je bent op tijd klaar en weet waar punten verloren gingen."),
                              "hours": hours})
            mock = dict(day=mock_day, hours=hours, title=title,
                        blurb=_ui(self.lang, "One sitting, as in the exam. Mark it honestly afterwards.",
                                  "En sittning, som på tentan. Rätta ärligt efteråt.",
                                  "Eén zitting, zoals op het tentamen. Kijk het daarna eerlijk na."),
                        order=mock_ids, parts=[dict(part="A", label=_ui(self.lang, "Questions", "Frågor", "Vragen"),
                                                    time=f"~{hours:g} h")])

        # the formula sheet, from the answers' working
        eq = []
        for q in qs:
            for m in re.finditer(r"<div class=['\"]eq['\"]>(.*?)</div>", q["answer"], re.S):
                eq.append(f"[{', '.join(q['topics'])}] " + re.sub(r"<br\s*/?>", "; ", m.group(1))[:200])

        def check_formulas(r):
            s = r.get("sections")
            if not isinstance(s, list) or not 1 <= len(s) <= 10:
                return ["Give 1 to 8 sections."]
            p = []
            for sec in s:
                if not isinstance(sec, dict) or not str(sec.get("title", "")).strip() or not isinstance(sec.get("formulas"), list):
                    return ["Each section has a \"title\" and \"formulas\": [[label, formula], …]."]
                for f in sec["formulas"]:
                    if not (isinstance(f, list) and len(f) == 2 and all(isinstance(x, str) and x.strip() for x in f)):
                        return ["Each formula is [label, formula], both text."]
                    p += form_problems("A formula", f[1])
                    if "<" in f[0] + f[1].replace("<=", ""):
                        p.append("No HTML in the formula sheet: plain text.")
            return p[:6]

        formulas = []
        if eq:
            self.step(6)
            r, ok = self.job("formulas", "formulas", {"topics": st["topics"]}, [("the answers' working", "\n".join(eq))],
                             check_formulas)
            if r and ok:
                formulas = [(tidy_plain(s["title"]), [(tidy_plain(a), str(b).strip()) for a, b in s["formulas"]])
                            for s in r["sections"]]
            elif r:
                st["unchecked"]["formulas"] = {"what": "formulas", "seen": False,
                                               "why": ["The formula sheet didn't pass Simeon's check, and was left empty."]}

        # the plan's own words
        def check_words(r):
            p = []
            for k in ("blurb", "planBlurb", "practiceBlurb", "refBlurb", "fallBehind"):
                if not isinstance(r.get(k), str) or not r[k].strip():
                    p.append(f"\"{k}\" is missing.")
                else:
                    p += form_problems(k, r[k])
            lines = r.get("lines") if isinstance(r.get("lines"), dict) else {}
            for x in (lines.get("general") or []) + [y for v in (lines.get("topics") or {}).values() if isinstance(v, list) for y in v]:
                if isinstance(x, str) and len(x) > 90:
                    p.append(f"A line is {len(x)} characters: Simeon's lines are at most 90.")
                    break
            for x in r.get("motivation") or []:
                if isinstance(x, str) and len(x) > 110:
                    p.append(f"A motivation message is {len(x)} characters: at most 110.")
                    break
            return p

        self.step(6)
        about = "\n".join(f"{t}: {lab}" for t, lab in st["topics"].items())
        sample = "\n".join(re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", q["prompt"]))[:160] for q in qs[:20])
        w, ok = self.job("words", "words", self._student({"course": st["course"]["name"], "days": len(plan_days),
                                                          "mock": mock["title"] if mock else None}),
                         [("topics", about), ("some of its questions", sample)], check_words)
        w = w if (w and ok) else {}
        self._write_subject(qs, plan_days, formulas, mock, w)
        st["done"].append("plan")
        self.save()

    def _write_subject(self, qs, plan_days, formulas, mock, w):
        st = self.state
        sub_dir = ROOT / "src" / "subjects"
        if not st.get("id"):
            base = self.a.id or (re.sub(r"[^a-z0-9]", "", st["course"]["code"].lower()) or "course")
            taken = {p.name for p in sub_dir.iterdir() if p.is_dir()}
            for init in sub_dir.glob("*/__init__.py"):
                m = re.search(r"""\bid\s*=\s*['"]([^'"]+)['"]""", init.read_text(encoding="utf-8", errors="replace"))
                if m:
                    taken.add(m.group(1))
            pid = base
            for suf in "bcdefghijklmnopqrstuvwxyz":
                if pid not in taken or self.a.id:
                    break
                pid = base + suf
            st["id"] = pid
            st["folder"] = self.a.folder or pid
            self.save()
        pid = st["id"]
        folder = sub_dir / st.get("folder", pid)
        folder.mkdir(parents=True, exist_ok=True)
        lang = self.lang
        T = st["topics"]
        lines_in = w.get("lines") if isinstance(w.get("lines"), dict) else {}
        gen = [tidy_plain(x)[:90] for x in lines_in.get("general") or [] if isinstance(x, str) and tidy_plain(x)][:6]
        tl = {t: [tidy_plain(x)[:90] for x in v if isinstance(x, str) and tidy_plain(x)][:3]
              for t, v in (lines_in.get("topics") or {}).items() if t in T and isinstance(v, list)}
        tl = {t: v for t, v in tl.items() if v}
        lines = {"general": gen or [_ui(lang, "One question at a time. Then mark it honestly.",
                                       "En fråga i taget. Rätta den sedan ärligt.",
                                       "Eén vraag tegelijk. Kijk hem daarna eerlijk na.")]}
        if tl:
            lines["topics"] = tl
        motivation = [tidy_plain(x)[:110] for x in w.get("motivation") or [] if isinstance(x, str) and tidy_plain(x)][:6]
        n_q = len(qs)
        exam = st.get("exam") or {}
        name = tidy_plain(w.get("subject"))[:40] if isinstance(w.get("subject"), str) and tidy_plain(w.get("subject")) else st["course"]["name"][:40]

        def say(k, en, sv, nl):
            v = w.get(k)
            return tidy_plain(v) if isinstance(v, str) and tidy_plain(v) else _ui(lang, en, sv, nl)
        last = plan_days[-1]["day"] if plan_days else 1
        subject = dict(
            id=pid, code=st["course"]["code"], subject=name, title=st["course"]["name"],
            exam=(exam.get("name") or _ui(lang, "Final exam", "Tenta", "Tentamen")) + (f" · {exam['date']}" if exam.get("date") else ""),
            questions="Q", plan="PLAN", formulas=formulas, topics=T,
            minsPerMark=MINS_PER_MARK, srcStyle="plain",
            answerSource=_ui(lang, "written on this computer, step by step, and its figures worked out by Simeon",
                             "skrivet på den här datorn, steg för steg, och siffrorna räknade av Simeon",
                             "stap voor stap op deze computer geschreven, de getallen nagerekend door Simeon"),
            blurb=say("blurb", "Built from the course's past papers on this computer.",
                      "Byggd av kursens gamla tentor på den här datorn.", "Gebouwd uit de oude tentamens van de cursus, op deze computer."),
            planBlurb=say("planBlurb", "Topic by topic, then the mock.", "Ämne för ämne, sedan provtentan.",
                          "Onderwerp voor onderwerp, dan het proeftentamen."),
            practiceBlurb=say("practiceBlurb", "Every past-paper question, with its model answer.",
                              "Varje fråga från gamla tentor, med lösningsförslag.", "Elke vraag uit oude tentamens, met modelantwoord."),
            refBlurb=say("refBlurb", "What to know cold.", "Det du ska kunna utantill.", "Wat je uit je hoofd moet kennen."),
            fallBehind=say("fallBehind", "Keep the mock. Cut repeats of question types you already get right.",
                           "Behåll provtentan. Hoppa över frågetyper du redan kan.",
                           "Houd het proeftentamen. Sla vraagtypes over die je al goed doet."),
            lines=lines,
            highlightTitle=_ui(lang, "Where the marks are", "Där poängen finns", "Waar de punten zitten"),
            highlights=[dict(badge=_ui(lang, f"{n_q} questions", f"{n_q} frågor", f"{n_q} vragen"),
                             title=_ui(lang, "The past papers", "De gamla tentorna", "De oude tentamens"),
                             body=_ui(lang, "Every question, with a model answer and marking points.",
                                      "Varje fråga, med lösningsförslag och rättningspunkter.",
                                      "Elke vraag, met modelantwoord en beoordelingspunten."),
                             view="practice", action=_ui(lang, "Practise", "Öva", "Oefenen"))]
            + ([dict(badge=_ui(lang, f"Day {mock['day']}", f"Dag {mock['day']}", f"Dag {mock['day']}"),
                     title=mock["title"], body=mock["blurb"], day=mock["day"], view="day",
                     action=_ui(lang, "Open the mock", "Öppna provtentan", "Open het proeftentamen"))] if mock else
               [dict(badge=_ui(lang, f"Day {last}", f"Dag {last}", f"Dag {last}"),
                     title=_ui(lang, "The last day", "Sista dagen", "De laatste dag"), body="", day=last, view="day",
                     action=_ui(lang, "Open it", "Öppna", "Openen"))]),
        )
        if motivation:
            subject["motivation"] = motivation
        marks_lost = [tidy_plain(x) for x in w.get("marks_lost") or [] if isinstance(x, str) and tidy_plain(x)][:6]
        if marks_lost:
            subject["refCards"] = [dict(tone="red", title=_ui(lang, "Where marks get lost", "Där poäng försvinner",
                                                              "Waar punten verloren gaan"), items=marks_lost)]
        if exam.get("date"):
            subject["examDate"] = exam["date"]
        if lang in ("sv", "nl"):
            subject["lang"] = lang
        if mock:
            subject["mock"] = mock
        body = ",\n    ".join(f"{k}={'Q' if k == 'questions' else 'PLAN' if k == 'plan' else repr(v)}" for k, v in subject.items())
        write(folder / "questions.py", questions_py(qs))
        write(folder / "plan.py", "# -*- coding: utf-8 -*-\nPLAN = [\n" + "".join(f"    {d!r},\n" for d in plan_days) + "]\n")
        doc = repr(st["course"]["name"] + ": built step by step on this computer (course_context build-steps).")
        write(folder / "__init__.py", f"# -*- coding: utf-8 -*-\n{doc}\nfrom .questions import Q\nfrom .plan import PLAN\n\n"
              f"ORDER = 200\n\nSUBJECT = dict(\n    {body},\n)\n")
        src = self.work / "source" / "source.json"
        summary = f"{len(st['inventory']['papers'])} past papers, built step by step on this computer"
        args = [sys.executable, str(ROOT / "src" / "versions.py"), "record", st.get("folder", pid), "--kind", "build", "--summary", summary]
        args += ["--source", str(src)] if src.exists() else ["--export", str(self.a.export)]
        r = subprocess.run(args, cwd=str(ROOT), capture_output=True, text=True)
        if r.returncode != 0:
            print((r.stderr or r.stdout).strip()[-300:], flush=True)

    # -- 7
    def verify(self):
        self.step(7)
        st = self.state
        pid = st.get("folder", st["id"])
        fails = self._tests(pid)
        code, rep = plancheck.report(pid, str(self.work), self.a.export)
        problems = (rep or {}).get("problems") or []
        named = {b["id"] for b in st["bank"] if any(re.search(rf"(?<![\w-]){re.escape(b['id'])}(?![\w-])", x)
                                                    for x in fails + problems)}
        if named and "repair" not in st["done"]:
            tags = set(st["topics"])
            for b in st["bank"]:
                if b["id"] not in named:
                    continue
                old = self.saved(f"q-{b['id']}")
                if not old.get("ok"):
                    continue                          # it has had its three rounds: kept as it is, not checked
                said = [x[:300] for x in fails + problems if re.search(rf"(?<![\w-]){re.escape(b['id'])}(?![\w-])", x)][:4]
                text = self.text_of(b["file"])
                item = {"id": b["id"], "paper": b["label"], "num": b["num"], "marks": b["marks"], "verb": b["verb"]}
                mat = [("the paper's words for this question", self.segment(b, text)),
                       ("your last answer", json.dumps(old.get("reply") or {}, ensure_ascii=False))]
                reply, ok = self.job(f"fix-{b['id']}", "question", item, mat,
                                     lambda r, text=text, b=b: question_problems(self._question(b, r), text, tags),
                                     b["id"], first=["Simeon's checks of the plan said: " + x for x in said])
                if reply and ok:
                    st.setdefault("repaired", {})[b["id"]] = reply
                    st.get("fixed", {}).pop(b["id"], None)
                    st["unchecked"].pop(f"q:{b['id']}", None)
            self.save()
            # the repaired answers' numbers checked again (a check is asked afresh only where its answer changed)
            self.checks()
            self._rewrite(pid)
            st["done"].append("repair")
            self.save()
        r = subprocess.run([sys.executable, "-m", "course_context", "traces", pid, "--work", str(self.work)],
                           cwd=str(ROOT / "local"), capture_output=True, text=True)
        if r.stdout.strip():
            print(r.stdout.strip().splitlines()[-1], flush=True)
        st["done"].append("verify")
        self.save()

    def _rewrite(self, pid):
        """After the repair round: the plan written again from the jobs as they now are (days kept)."""
        folder = ROOT / "src" / "subjects" / pid
        qs = self.written()
        for q in qs:
            q["day"] = self.state.get("days_of", {}).get(q["id"], 1)
        write(folder / "questions.py", questions_py(qs))

    def _tests(self, pid) -> list[str]:
        with tempfile.TemporaryDirectory() as t:
            page = Path(t) / "plan.html"
            r = subprocess.run([sys.executable, str(ROOT / "src" / "build_app.py"), "--subjects", pid, "--out", str(page)],
                               capture_output=True, text=True, cwd=str(ROOT))
            if r.returncode != 0 or not page.exists():
                return ["The plan doesn't build: " + (r.stderr or r.stdout).strip()[-300:]]
            node = shutil.which("node")
            if not node:
                return []
            tr = subprocess.run([node, str(ROOT / "tests" / "test_subjects.js"), str(page)], capture_output=True, text=True,
                                cwd=str(ROOT), timeout=600)
            return [ln.strip() for ln in (tr.stdout + tr.stderr).splitlines() if ln.strip().startswith("FAIL")]

    # -- 8
    def report(self) -> str:
        self.step(8)
        st = self.state
        code, rep = plancheck.report(st.get("folder", st["id"]), str(self.work), self.a.export)
        un = [v for v in st.get("unchecked", {}).values()]
        write(self.dir / "unchecked.json", json.dumps(un, ensure_ascii=False, indent=1))
        qs = self.written()
        lines = [f"Plan: {st['course']['name']} ({st['id']}), built step by step on this computer "
                 f"({self.a.model or 'the assistant'}, {self.a.ctx or '?'} tokens of room a job).",
                 f"{len(qs)} questions, {sum(q['marks'] for q in qs):g} marks; "
                 f"{len([d for d in st['inventory']['papers']])} past papers.",
                 (rep or {}).get("summary") or "",
                 f"Jobs the model answered: {len(list((self.dir / 'items').glob('*.json')))}; "
                 f"left as they were after three tries: {len(un)}."]
        if st.get("left_papers"):
            lines.append(f"Left out for time: {', '.join(st['left_papers'])} (the whole plan would need about "
                         f"{st.get('hours_needed')} hours).")
        lines.append("A stepped build writes the past papers' questions, their answers and checks, the days, the mock "
                     "and the formula sheet. It doesn't write twins, question types (labels.json), worked methods, "
                     "flashcards or extra checks, and reads no notes or own files: build again with Claude Code or "
                     "ChatGPT Codex for those.")
        for v in un[:20]:
            lines.append(f"Not checked: {v['what']}: {' '.join(v['why'])}")
        text = "\n".join(x for x in lines if x)
        print(text, flush=True)
        return text

    def run(self) -> str:
        if "read" not in self.state["done"]:
            self.read()
        else:
            self.step(1)
        if "papers" not in self.state["done"]:
            self.papers()
        if "bank" not in self.state["done"]:
            self.bank()
        if "questions" not in self.state["done"]:
            self.questions()
        if "checks" not in self.state["done"]:
            self.checks()
        if "plan" not in self.state["done"]:
            self.plan()
        if "verify" not in self.state["done"]:
            self.verify()
        return self.report()


def run(a) -> int:
    if a.runner == "ollama" and not a.model:
        print("build-steps: --model is needed with --runner ollama", file=sys.stderr)
        return 2
    if a.runner == "command":
        try:
            argv = json.loads(a.argv or "")
            assert isinstance(argv, list) and argv and all(isinstance(x, str) for x in argv)
        except (ValueError, AssertionError):
            print("build-steps: --argv must be a JSON list of strings", file=sys.stderr)
            return 2
    if (a.ctx or 0) < MIN_CTX:
        print(f"Stopped: this model holds only {a.ctx} tokens, too few to build a plan with (at least {MIN_CTX}). "
              "Choose a larger model in Settings → AI connection.", flush=True)
        return 4
    b = Build(a)
    try:
        text = b.run()
    except Gone as e:
        print(f"Stopped: {e}", flush=True)
        b.save()
        return 3
    except NoPapers as e:
        print(f"Stopped: {e}", flush=True)
        b.save()
        return 4
    if a.output:
        Path(a.output).write_text(text + "\n", encoding="utf-8")
    return 0


def add_parser(sub):
    s = sub.add_parser("build-steps", help="a plan built in small checked steps, for a model on this computer (Ollama)")
    s.add_argument("export", help="the course export: a folder, or the Simeon extension's .zip")
    s.add_argument("--work", required=True, help="the build's work folder (its checkpoint: steps/)")
    s.add_argument("--exam-date", help="YYYY-MM-DD")
    s.add_argument("--say", default="", help="the student's own words: what to emphasise or skip")
    s.add_argument("--lang", default="en", help="the plan's language: en, sv or nl")
    s.add_argument("--ui", default="en", help="the language of the progress lines: en, sv or nl")
    s.add_argument("--hours-per-day", type=float, help="the student's study day, in hours (default 2.5)")
    s.add_argument("--total-hours", type=float, help="the hours this course has before its exam")
    s.add_argument("--id", help="the plan's id (default: the course code, the first free one)")
    s.add_argument("--folder", help=argparse.SUPPRESS)              # the tests: a folder the loader skips
    s.add_argument("--runner", choices=["ollama", "command"], default="ollama")
    s.add_argument("--model", help="Ollama's model, e.g. llama3.2:3b")
    s.add_argument("--ctx", type=int, default=16384, help="the model's context, in tokens (the app sizes it)")
    s.add_argument("--url", default="http://127.0.0.1:11434", help="Ollama, on this computer")
    s.add_argument("--argv", help="with --runner command: the program, as a JSON list; {out} is a file for its reply")
    s.add_argument("--step-timeout", type=float, default=900, help="seconds one job may take (default 15 minutes)")
    s.add_argument("--again", action="store_true",
                   help="Continue after things not checked: the jobs that failed get fresh rounds, the rest is kept")
    s.add_argument("-o", "--output", help="where to write the report")
    s.set_defaults(func=run)
