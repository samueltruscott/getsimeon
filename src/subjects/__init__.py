"""Simeon's subjects. Each is a package in this folder: <folder>/__init__.py defines

    ORDER   = 40        # where its card sits on the home screen (lower = earlier)
    SUBJECT = dict(...) # everything the app shows — see README.md in this folder

and keeps its question bank, plan and the rest in files beside it. Adding a subject is
adding a folder; build_app.py finds it. Folders starting with "_" or "." are skipped.
"""
from __future__ import annotations      # list[str] | None on the engine's older Python too

import importlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FOLDERS: dict[str, str] = {}     # each plan's id → its folder, as the last load() found them
SKIPPED: dict[str, str] = {}     # each folder the last load() of every plan left out, and why


def names() -> list[str]:
    return sorted(p.name for p in HERE.iterdir()
                  if p.is_dir() and (p / "__init__.py").exists() and not p.name.startswith(("_", ".")))


def _folder_for(name: str) -> str | None:
    """The folder of a plan asked for by its id rather than its folder's name: a plan added from a
    friend's file lives in a folder named for its id with - as _ (be302b-2 in be302b_2)."""
    if "/" in name or "\\" in name or name.startswith("."):
        return None
    alt = name.replace("-", "_")
    if alt != name and (HERE / alt / "__init__.py").exists():
        return alt
    import re
    for n in names():
        f = HERE / n
        try:
            if (f / "subject.json").exists():
                sid = json.loads((f / "subject.json").read_text(encoding="utf-8")).get("id")
            else:
                m = re.search(r"""(?:["']id["']\s*:|\bid\s*=)\s*["']([^"']+)["']""", (f / "__init__.py").read_text(encoding="utf-8"))
                sid = m.group(1) if m else None
        except (OSError, ValueError):
            continue
        if sid == name:
            return n
    return None


def _whole(m) -> dict:
    return _with_changed(m, _with_twins(_with_goal(m, _with_library(m, _with_traces(m, _with_missing(m, _with_shared(m, _with_history(m, _with_notes(m, _with_labels(m, _with_summary(m, _with_flashcards(m))))))))))))


def load(only: list[str] | None = None) -> list[dict]:
    """Every subject, in home-screen order. `only` keeps just the plans named, by folder or by id."""
    if only:
        only = [n if (HERE / n / "__init__.py").exists() else (_folder_for(n) or n) for n in only]
    # a folder can be asked for by name even if it starts with "_" (the template)
    named = {n for n in (only or []) if (HERE / n / "__init__.py").exists() and n not in ("_lib",)}
    unknown = sorted(set(only or []) - set(names()) - named)
    if unknown:
        raise SystemExit(f"no such subject folder: {', '.join(unknown)} (have: {', '.join(names())})")
    SKIPPED.clear()
    loaded = []
    for n in sorted(set(names()) | named):
        if only is not None and n not in only:
            continue
        if only is not None:                          # a plan asked for by name: its error is the answer
            m = importlib.import_module(f"{__name__}.{n}")
            loaded.append((m, _whole(m)))
            continue
        # Every plan: one that won't load (a build stopped halfway through writing it, a file cut short)
        # is left out and named, so it can't take every other plan down with it.
        try:
            m = importlib.import_module(f"{__name__}.{n}")
            s = _whole(m)
            if not isinstance(s.get("id"), str) or not isinstance(s.get("plan"), list):
                raise ValueError("its SUBJECT has no id or no plan")
        except Exception as e:  # noqa: BLE001
            SKIPPED[n] = f"{type(e).__name__}: {e}"
            print(f"skipped {n}: this plan won't load ({type(e).__name__}: {e})", file=sys.stderr)
            continue
        loaded.append((m, s))
    loaded.sort(key=lambda ms: (getattr(ms[0], "ORDER", 100), ms[0].__name__))
    mods = [m for m, _ in loaded]
    found = [s for _, s in loaded]
    # A second plan of a course that kept the first one's id (an older build): it goes by its
    # folder's name instead, so both build and their progress stays apart. The first keeps it.
    seen = set()
    for i, m in enumerate(mods):
        folder, sid = m.__name__.rsplit(".", 1)[-1], found[i]["id"]
        if sid in seen and folder not in seen and folder not in {x["id"] for x in found}:
            print(f"note: {folder} has the id {sid} of another plan, so it goes by {folder}", file=sys.stderr)
            found[i] = dict(found[i], id=folder)
        seen.add(found[i]["id"])
    FOLDERS.clear()
    FOLDERS.update({s["id"]: m.__name__.rsplit(".", 1)[-1] for m, s in zip(mods, found)})
    ids = [s["id"] for s in found]
    dupes = sorted({i for i in ids if ids.count(i) > 1})
    if dupes:
        raise SystemExit(f"two subjects share the id {', '.join(dupes)} — ids must be unique")
    return found


# not the plan's own: the course library (made again from its export), the Desk's files (the student's), caches
_NOT_PLAN = {"library", "desk", "__pycache__"}


def _committed(folder: Path) -> int:
    """The time of the last commit that touched a plan's folder, if it's in git and nothing in it has changed since
    (nothing modified, added or left out of the commit); otherwise 0. No git, or a plan git doesn't keep (a student's,
    the owner's own, which .git/info/exclude keeps out), is 0 at once."""
    import subprocess
    root = HERE.parent.parent
    if not (root / ".git").exists():
        return 0
    try:
        run = lambda *a: subprocess.run(["git", "-C", str(root), *a], capture_output=True, text=True, timeout=10)
        log = run("log", "-1", "--format=%ct", "--", str(folder))
        if log.returncode or not log.stdout.strip():
            return 0
        dirty = run("status", "--porcelain", "--untracked-files=all", "--", str(folder))
        if dirty.returncode or any(not l.endswith("__pycache__/") and "/__pycache__/" not in l for l in dirty.stdout.splitlines()):
            return 0
        return int(log.stdout.strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0


def changed(folder: Path) -> str:
    """When a plan's folder last changed: its newest file's time, in UTC ("2026-11-10T16:20:00Z"). Two Macs with the
    same recovery code compare it to tell which has the newer version of a plan they both have (docs/features.md,
    If your laptop breaks); a plan put back from the box gets its files' times set to the one it came with
    (import_plan.py), so it's no newer than where it came from.

    A plan kept in git with nothing changed since (the demo's, _template) is dated by its last commit instead: a
    fresh checkout's files are all as new as the checkout, which would make every copy build a different page."""
    from datetime import datetime, timezone
    kept = _committed(folder)
    if kept:
        return datetime.fromtimestamp(kept, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    newest = 0.0
    stack = [folder]
    while stack:
        d = stack.pop()
        try:
            entries = list(d.iterdir())
        except OSError:
            continue
        for e in entries:
            if e.name.startswith(".") or e.name in _NOT_PLAN:
                continue
            if e.is_dir():
                stack.append(e)
            else:
                try:
                    newest = max(newest, e.stat().st_mtime)
                except OSError:
                    pass
    return datetime.fromtimestamp(int(newest), timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ") if newest else ""


def _with_changed(mod, subject: dict) -> dict:
    """The subject, with when its folder last changed (`changed`, above)."""
    c = changed(Path(mod.__file__).parent)
    return dict(subject, changed=c) if c else subject


def _with_twins(subject: dict) -> dict:
    """The subject, with its twins apart: questions with year "Variant" and a `twin` (the id of the question they
    copy the idea of, in new numbers or a new case) go in `twins`, never in `questions`, so they are never on a day,
    in the mock, in Practice's count or in the past papers' shares. A plan restored with `twins` already apart keeps them."""
    qs = subject.get("questions") or []
    tw = [q for q in qs if isinstance(q, dict) and q.get("twin") and str(q.get("year", "")).strip().lower() == "variant"]
    if not tw and not subject.get("twins"):
        return subject
    keep = [q for q in qs if not any(q is t for t in tw)]
    return dict(subject, questions=keep, twins=list(subject.get("twins") or []) + tw)


def _with_traces(mod, subject: dict) -> dict:
    """The subject, with where its model answers' numbers come from, if a build wrote them (traces.json,
    by `course_context traces`). Display only: they never change a question, answer or marking point."""
    f = Path(mod.__file__).parent / "traces.json"
    if not f.exists():
        return subject
    try:
        t = json.loads(f.read_text(encoding="utf-8")).get("questions") or {}
    except (OSError, ValueError):
        return subject
    return dict(subject, traces=t) if isinstance(t, dict) and t else subject


def _with_flashcards(mod) -> dict:
    """The subject, with its flashcards if it has any. They are optional and live in
    flashcards.json beside the subject's own files — written by /make-flashcards, not by
    hand — so a subject without that file is exactly what it was."""
    deck = Path(mod.__file__).parent / "flashcards.json"
    if not deck.exists():
        return mod.SUBJECT
    return dict(mod.SUBJECT, flashcards=_topics_back(json.loads(deck.read_text(encoding="utf-8"))))


_SQUEEZE = re.compile(r"[^A-Za-z0-9_.:+-]")      # import_plan.py's SAFE_ID


def _topics_back(deck):
    """A deck restored from a recovery code before 10 November 2026 had each card's topic squeezed like an id
    ("Grand challenges & robust action" → "Grandchallengesrobustaction"), so no card matched the deck's topics.
    Such a card gets the deck's own name back: the topic that squeezes to the same thing."""
    if not isinstance(deck, dict) or not isinstance(deck.get("topics"), list) or not isinstance(deck.get("cards"), list):
        return deck
    names = [t for t in deck["topics"] if isinstance(t, str)]
    by = {}
    for t in names:
        by.setdefault(_SQUEEZE.sub("", t)[:100], t)
    have = set(names)
    for c in deck["cards"]:
        t = c.get("topic") if isinstance(c, dict) else None
        if isinstance(t, str) and t not in have and t in by:
            c["topic"] = by[t]
    return deck


def _with_summary(mod, subject: dict) -> dict:
    """The subject, with its summary of the whole course if it has one: summary.json beside its files,
    written by /make-summary, for the day before the exam. Optional, like flashcards."""
    f = Path(mod.__file__).parent / "summary.json"
    if not f.exists():
        return subject
    return dict(subject, summary=json.loads(f.read_text(encoding="utf-8")))


def _with_labels(mod, subject: dict) -> dict:
    """The subject, with its question types if the build wrote them: labels.json beside its files ({types, qtype, needs};
    src/subjects/README.md). The page arranges the last week before the exam by them, with no AI. Optional, like
    flashcards: a plan without it works as before."""
    f = Path(mod.__file__).parent / "labels.json"
    if not f.exists():
        return subject
    try:
        labels = json.loads(f.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return subject
    return dict(subject, labels=labels) if isinstance(labels, dict) else subject


def _with_notes(mod, subject: dict) -> dict:
    """The subject, with the student's own notes if a build brought them in: notes.json
    beside its files, written by /build-subject-with-notes. Optional, like flashcards."""
    f = Path(mod.__file__).parent / "notes.json"
    if not f.exists():
        return subject
    return dict(subject, notes=json.loads(f.read_text(encoding="utf-8")))


def _with_goal(mod, subject: dict) -> dict:
    """The subject, with the aim the student chose when the app built or updated it (goal.json beside its files:
    {"aim": "pass" | "good" | "top", "say": their words, "at": when}). The page saves it into the plan's progress once,
    unless they've set one there since. Without the file, nothing changes."""
    f = Path(mod.__file__).parent / "goal.json"
    if not f.exists():
        return subject
    try:
        g = json.loads(f.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return subject
    if not isinstance(g, dict) or g.get("aim") not in ("pass", "good", "top") or not isinstance(g.get("at"), str):
        return subject
    return dict(subject, buildGoal={"aim": g["aim"], "say": str(g.get("say") or "")[:300], "at": g["at"][:40]})


def _with_library(mod, subject: dict) -> dict:
    """Whether the plan has a course library (Make a course library: library/ beside its files, written by course_context
    library). Only that it has one: the library itself never goes into the page, and Ask Simeon's Reference the course
    reads it through the app."""
    if not (Path(mod.__file__).parent / "library" / "library.json").exists():
        return subject
    return dict(subject, library=True)


HISTORY_KEPT = 30         # versions carried into Simeon; history.json itself keeps them all


def _with_history(mod, subject: dict) -> dict:
    """The subject, with its versions if it has a history: history.json beside its files,
    written by src/versions.py when a plan is built or updated. Simeon shows the latest
    update as "What's new". Only the log goes in — source.json, the export's record,
    stays in the folder for the next update to compare with."""
    f = Path(mod.__file__).parent / "history.json"
    if not f.exists():
        return subject
    h = json.loads(f.read_text(encoding="utf-8"))
    versions = h if isinstance(h, list) else h.get("versions", [])   # a bare list: restored by an older import_plan.py
    return dict(subject, history=versions[-HISTORY_KEPT:])


def _with_shared(mod, subject: dict) -> dict:
    """The subject, with who it came from if it's a plan a friend shared, added before sharing went (October 2026):
    shared.json beside its files. The page no longer shows it; the tests use it to let such a copy share its
    original's wording."""
    f = Path(mod.__file__).parent / "shared.json"
    if not f.exists():
        return subject
    s = json.loads(f.read_text(encoding="utf-8"))
    return dict(subject, shared={"from": s.get("from", ""), "added": s.get("added", "")})


def _with_missing(mod, subject: dict) -> dict:
    """The subject, with what its Canvas export was missing: missing.json beside its files,
    written by a build or an update. Simeon lists it on the dashboard."""
    f = Path(mod.__file__).parent / "missing.json"
    if not f.exists():
        return subject
    m = json.loads(f.read_text(encoding="utf-8"))
    # Canvas files the student can't open either aren't theirs to find: an older build listed them, so leave them out
    if isinstance(m, dict) and isinstance(m.get("items"), list):
        m = dict(m, items=[x for x in m["items"] if not (isinstance(x, dict) and x.get("why") == "restricted")])
    return dict(subject, missing=m)
