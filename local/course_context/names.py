"""Names out: classmates become "a student" and staff "the lecturer", before anything reaches an AI.

The Simeon export (mapper.js) already writes discussion replies without names and leaves the
names it saw in `_names.json` at the export's root: the course's teachers and TAs, and everyone
who replied. This pass replaces those names in every text the engine reads or writes, and also
email addresses, links to a Canvas profile, and an academic title followed by a name ("Dr Smith",
"Prof. Jansen"). Then the list is deleted from the vault. It runs locally, from a list, and costs
nothing.

What it can't do: pages kept as pictures still show what's printed on them, and a name the export
never saw (a guest lecturer named only in a PDF) gets through unless a title comes before it.
A lecturer's surname standing alone is left in where it's likely a word, not them: in a compound
(Black-Scholes, Price–earnings), before a word that makes it a thing (Taylor rule, Phillips curve,
Berg AB), or when the course itself uses it in lower case (price, bond). Their full name, email,
profile link and "Dr Price" always come out: a corrupted exam question is the worse failure.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

NAMES_FILE = "_names.json"
LECTURER = "the lecturer"
STUDENT = "a student"

# Academic titles only: "Mr Jones invests £500" is an exam question's character, not staff.
_TITLE = r"(?:Dr|Prof|Professor|Docent|Lektor|dr|prof)\.?"
_NAME = r"[A-ZÅÄÖÉÜ][\w'’-]+"
_TITLED = re.compile(rf"\b{_TITLE}\s+(?:{_NAME}\.?\s+)?{_NAME}(?:\s+{_NAME})?")
_EMAIL = re.compile(r"\b[\w.+-]+@[\w-]+(?:\.[\w-]+)+\b")
_PROFILE = re.compile(r"https?://[^\s)\]>\"']*/(?:courses/\d+/)?users/\d+[^\s)\]>\"']*")
_TEXT_EXTS = {".md", ".txt", ".json", ".csv", ".html"}
# After a bare surname, words that make it the name of a thing, not the lecturer (English, Swedish, Dutch).
_THING = ("rule|curve|model|formula|ratio|theorem|equation|effect|index|test|method|ab|ltd|inc|group|plc"
          "|regel|kurva|modell|kvot|formel|formule|methode|bv|nv")
_DASH = "‐‑‒–—\\-"           # for a character class: the hyphen escaped, last


def load(root: str | Path) -> tuple[list[str], list[str]]:
    """The lecturers' and students' names the export left, or two empty lists."""
    try:
        d = json.loads((Path(root) / NAMES_FILE).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return [], []
    clean = lambda xs: [str(x).strip() for x in xs or [] if isinstance(x, str) and len(str(x).strip()) > 1]
    return clean(d.get("lecturers")), clean(d.get("students"))


class Scrubber:
    def __init__(self, lecturers: list[str] = (), students: list[str] = (), corpus: str = ""):
        pairs: dict[str, str] = {}
        surnames: set[str] = set()
        for name, label in [(n, STUDENT) for n in students] + [(n, LECTURER) for n in lecturers]:
            for form in _forms(name):
                pairs[form] = label
            if label == LECTURER:
                # a lecturer is often "Smith" alone; a surname shorter than four letters is too likely a word
                last = name.split()[-1]
                if len(last) >= 4 and last[0].isupper() and last not in pairs:
                    surnames.add(last)
        self.pairs = pairs
        forms = sorted(pairs, key=len, reverse=True)   # "Anna Berg Lund" before "Anna Berg"
        self.known = re.compile(r"(?<![\w@])(?:" + "|".join(map(re.escape, forms)) + r")(?![\w])") if forms else None
        self.surnames = surnames
        self.use_corpus(corpus)

    def use_corpus(self, corpus: str) -> None:
        """The course's own text: a surname it uses in lower case as a word (price, bond) is left alone on its own."""
        self.as_words = {s for s in self.surnames if corpus and re.search(rf"(?<!\w){re.escape(s.lower())}(?!\w)", corpus)}
        bare = sorted(self.surnames - self.as_words, key=len, reverse=True)
        # not in a compound (Black-Scholes, Modigliani–Miller), not before a word that makes it a thing (Taylor rule)
        self.bare = re.compile(
            rf"(?<![\w@{_DASH}])(?:" + "|".join(map(re.escape, bare)) + rf")(?![\w{_DASH}])"
            rf"(?!\s+(?i:{_THING})\b)") if bare else None

    def __call__(self, text: str) -> str:
        if not text:
            return text
        text = _PROFILE.sub("(profile link removed)", text)
        text = _EMAIL.sub("(email removed)", text)
        if self.known:
            text = self.known.sub(lambda m: _cap(self.pairs[m.group(0)], text, m.start()), text)
        if self.bare:
            text = self.bare.sub(lambda m: _cap(LECTURER, text, m.start()), text)
        text = _TITLED.sub(lambda m: _cap(LECTURER, text, m.start()), text)
        return text


def _forms(name: str) -> list[str]:
    """A name as it's written: "Anna Berg", and "Berg, Anna" (Canvas's sortable name)."""
    parts = name.split()
    out = [" ".join(parts)]
    if "," in name:
        last, _, first = name.partition(",")
        if first.strip():
            out.append(f"{first.strip()} {last.strip()}")
    elif len(parts) > 1:
        out.append(f"{parts[-1]}, {' '.join(parts[:-1])}")
    return out


def _cap(label: str, text: str, at: int) -> str:
    """Capitalised where a sentence or line starts."""
    before = text[:at].rstrip(" \t*_>#-")
    return label[0].upper() + label[1:] if not before or before[-1] in ".!?:\n" else label


def scrub_course(course, scrub: Scrubber) -> None:
    """Every item's text, before any AI stage reads it."""
    for it in course.items:
        it.body = scrub(it.body)
        it.text = scrub(it.text)
        it.title = scrub(it.title)


def scrub_tree(folder: str | Path, scrub: Scrubber) -> int:
    """Every text file the vault holds, after it's written; and the list goes. Returns how many changed."""
    folder = Path(folder)
    (folder / NAMES_FILE).unlink(missing_ok=True)
    changed = 0
    for p in folder.rglob("*"):
        if not p.is_file() or p.suffix.lower() not in _TEXT_EXTS:
            continue
        try:
            raw = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        new = scrub(raw)
        if new != raw:
            p.write_text(new, encoding="utf-8")
            changed += 1
    return changed
