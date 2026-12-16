"""What a course file is, from its name, in the three languages Simeon speaks.

Shared by the course library (library.py) and the visuals stage (visuals.py), which pictures a past
paper's or a solution's pages in full. Solutions come first, so "Exam 2024 - Solutions" is a solution.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

KINDS = [
    ("solution", r"solution|answer key|answers|\bfacit|l[öo]sning|\bsvar\b|oplossing|uitwerking|antwoord"),
    # "Examples" and "Tentative schedule" aren't exams, nor is a "Final lecture": as the extension's mapper.js has it
    ("exam", r"\bexam(?!ple)|tenta(?!tive)|midterm|\bfinals?\s+(?:exam|paper|test|tenta|\d{4})|\bfinals\b|past paper|\bmock\b|\bprov\b|toets"),
    ("seminar", r"seminar|exercise|problem set|problems\b|tutorial|workshop|homework|[öo]vning|werkcollege|opgave"),
    ("lecture", r"lecture|\blec\b|topic|slides|f[öo]rel[äa]sning|hoorcollege|\bweek\b|session|chapter"),
    ("reading", r"article|reading|journal|\bpaper\b|artikel|\bl[äa]sning"),
]


def kind_of_name(title: str) -> str | None:
    """The first kind whose pattern the name matches, or None."""
    for kind, pat in KINDS:
        if re.search(pat, title or "", re.I):
            return kind
    return None


def paper_like(course) -> set[str]:
    """The ids of the course's past papers and solutions: from the export's course.json (`kind` exam or
    solutions, matched by path, then by name) and, for a file it doesn't list (or with no course.json, as
    in the student's own folder), by the file's name."""
    listed: dict[str, str] = {}      # rel path or name (case-folded) -> kind
    try:
        data = json.loads((Path(course.source_root) / "course.json").read_text(encoding="utf-8"))
        for f in data.get("files") or []:
            if not isinstance(f, dict):
                continue
            for key in (f.get("path"), f.get("name")):
                if key:
                    listed.setdefault(str(key).casefold(), str(f.get("kind") or ""))
    except (OSError, ValueError, AttributeError):
        pass
    out = set()
    for it in course.items:
        if not getattr(it, "is_binary", False):
            continue
        kind = listed.get(it.rel_path.casefold())
        if kind is None:
            kind = listed.get(Path(it.rel_path).name.casefold())
        if kind is not None:
            if kind in ("exam", "solutions"):
                out.add(it.id)
            continue
        if kind_of_name(it.title) in ("exam", "solution"):
            out.add(it.id)
    return out
