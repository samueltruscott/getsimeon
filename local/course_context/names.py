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
import unicodedata
from pathlib import Path

NAMES_FILE = "_names.json"
LECTURER = "the lecturer"
STUDENT = "a student"

# Academic titles only: "Mr Jones invests £500" is an exam question's character, not staff.
_TITLE = r"(?:Dr|Prof|Professor|Docent|Lektor|dr|prof)\.?"
# A capitalised word, but never "Dr"/"Cr" themselves: in bookkeeping they're debit and credit.
_NAME = r"(?![DC]r\b)[A-ZÅÄÖÉÜ][\w'’-]+"
_GAP = r"[ \t\u00a0]"                   # between a title and its name: never a line break
_TITLED = re.compile(rf"\b(?P<title>{_TITLE}){_GAP}+(?P<name>(?:{_NAME}\.?{_GAP})?{_NAME}(?:{_GAP}{_NAME})?)")
# "Dr Cash 500 / Cr Sales 500": a journal entry, not a doctor. A text that writes credits as "Cr X" uses
# "Dr" as debit; so does a "Dr" whose name runs into an amount, or a name that's an account.
_CREDIT = re.compile(r"(?<![\w.])Cr\.?[ \t\u00a0]+[A-ZÅÄÖ]|(?m:^[ \t]*Cr\b)")
# the rest of a debit line: a few words of the account's name, then the amount, and the line ends
_AMOUNT_AFTER = re.compile(r"[^\d.,!?:;()\n]{0,40}?(?:[£$€¥]|SEK|EUR|USD|GBP)?[ \t\u00a0]*\d[\d \t\u00a0,.]*(?:kr|SEK|EUR|USD|GBP)?[ \t]*(?:\n|$|Cr\b)")
_ACCOUNTS = {w.lower() for w in (
    "Cash Bank Inventory Inventories Stock Sales Revenue Revenues Purchases Cost Expense Expenses Capital "
    "Equipment Machinery Building Buildings Land Vehicles Furniture Accounts Receivable Receivables Payable "
    "Payables Debtors Creditors Drawings Loan Loans Interest Depreciation Accumulated Provision Retained "
    "Earnings Share Shares Dividend Dividends Rent Wages Salaries Insurance Tax VAT Prepaid Accrued Accruals "
    "Prepayments Goodwill Assets Asset Liability Liabilities Income Suspense Discount Allowance Bad Debts "
    "Kassa Bank Lager Varulager Försäljning Kundfordringar Leverantörsskulder Eget Kapital Inventarier Lön "
    "Kas Voorraad Omzet Debiteuren Crediteuren Eigen Vermogen").split()}
# One-word names that are also words or dates: "the May 2024 exam", "Grace period".
_WORDS = {w.lower() for w in (
    "January February March April May June July August September October November December "
    "Monday Tuesday Wednesday Thursday Friday Saturday Sunday Grace Hope Faith Joy Rose Mark Will Bill "
    "Frank Rich Price Penny Summer Autumn Dawn Sky Max Page Case Hunter Young Long Short Bond Cash").split()}
# What points at a file by its name (a [[wikilink]]'s target, a note's `source:`, "**Original file:** [[…]]"): left as
# it is, or the link breaks, since the files keep their names. The words a link shows (after "|") are scrubbed.
_FILE_REF = re.compile(r"(?<=\[\[)[^\]|#\n]+|(?m:^source: .*$)")
_EMAIL = re.compile(r"\b[\w.+-]+@[\w-]+(?:\.[\w-]+)+\b")
_PROFILE = re.compile(r"https?://[^\s)\]>\"']*/(?:courses/\d+/)?users/\d+[^\s)\]>\"']*")
_TEXT_EXTS = {".md", ".txt", ".json", ".csv", ".html"}
# After a bare surname, words that make it the name of a thing, not the lecturer (English, Swedish, Dutch).
_THING = ("rule|curve|model|formula|ratio|theorem|equation|effect|index|test|method|ab|ltd|inc|group|plc"
          "|regel|kurva|modell|kvot|formel|formule|methode|bv|nv")
_DASH = "‐‑‒–—\\-"           # for a character class: the hyphen escaped, last


def _key(form: str) -> str:
    """How a name is looked up: accents composed, case and spacing ignored."""
    return " ".join(unicodedata.normalize("NFC", form).split()).casefold()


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
        forms: dict[str, str] = {}          # key → the form as written, for the pattern
        surnames: set[str] = set()
        for name, label in [(n, STUDENT) for n in students] + [(n, LECTURER) for n in lecturers]:
            name = unicodedata.normalize("NFC", name)
            for form in _forms(name):
                pairs[_key(form)] = label
                forms[_key(form)] = form
            if label == LECTURER:
                # a lecturer is often "Smith" alone; a surname shorter than four letters is too likely a word
                last = name.split()[-1]
                if len(last) >= 4 and last[0].isupper() and _key(last) not in pairs:
                    surnames.add(last)
        self.pairs = pairs
        self._forms = forms
        self.surnames = surnames
        self.use_corpus(corpus)

    def use_corpus(self, corpus: str) -> None:
        """The course's own text: a surname it uses in lower case as a word (price, bond) is left alone on its own,
        and so is a one-word name it uses as a word (may, grace)."""
        corpus = unicodedata.normalize("NFC", corpus or "")
        word = lambda s: bool(corpus) and re.search(rf"(?<!\w){re.escape(s.lower())}(?!\w)", corpus) is not None
        self.as_words = {s for s in self.surnames if word(s)}
        keep = {}
        for k, form in self._forms.items():
            if " " not in k and (k in _WORDS or word(form)):
                continue                    # "May", "Grace": too likely the word, not the person
            keep[k] = form
        # longest first ("Anna Berg Lund" before "Anna Berg"); spaces match any run of white space, line breaks too
        ordered = sorted(keep.values(), key=len, reverse=True)
        alts = [r"\s+".join(map(re.escape, f.replace(",", " , ").split())).replace(r"\s+,", r"\s*,") for f in ordered]
        multi = [a for a, f in zip(alts, ordered) if " " in f.strip()]
        single = [a for a, f in zip(alts, ordered) if " " not in f.strip()]
        parts = []
        if multi:
            parts.append(r"(?i:" + "|".join(multi) + ")")          # "ERIK LUND", "erik lund"
        if single:
            parts.append(r"(?:" + "|".join(single) + ")")           # a one-word name only as written
        self.known = re.compile(r"(?<![\w@])(?:" + "|".join(parts) + r")(?![\w])") if parts else None
        bare = sorted(self.surnames - self.as_words, key=len, reverse=True)
        # not in a compound (Black-Scholes, Modigliani–Miller), not before a word that makes it a thing (Taylor rule)
        self.bare = re.compile(
            rf"(?<![\w@{_DASH}])(?:" + "|".join(map(re.escape, bare)) + rf")(?![\w{_DASH}])"
            rf"(?!\s+(?i:{_THING})\b)") if bare else None

    def __call__(self, text: str) -> str:
        if not text:
            return text
        text = unicodedata.normalize("NFC", text)
        kept: list[str] = []
        if "[[" in text or "source: " in text:
            def keep(m):
                kept.append(m.group(0))
                return f"\x00{len(kept) - 1}\x00"
            text = _FILE_REF.sub(keep, text)
        text = self._scrub(text)
        return re.sub(r"\x00(\d+)\x00", lambda m: kept[int(m.group(1))], text) if kept else text

    def _scrub(self, text: str) -> str:
        text = _PROFILE.sub("(profile link removed)", text)
        text = _EMAIL.sub("(email removed)", text)
        ledger = _CREDIT.search(text) is not None     # titles first, so "Dr Price" goes whole
        text = _TITLED.sub(lambda m: m.group(0) if self._debit(m, text, ledger) else _cap(LECTURER, text, m.start()), text)
        if self.known:
            text = self.known.sub(lambda m: _cap(self.pairs.get(_key(m.group(0)), LECTURER), text, m.start()), text)
        if self.bare:
            text = self.bare.sub(lambda m: _cap(LECTURER, text, m.start()), text)
        return text

    def _debit(self, m: re.Match, text: str, ledger: bool) -> bool:
        """Is this "Dr X" a debit line rather than a doctor?"""
        if m.group("title").rstrip(".").lower() != "dr":
            return False
        words = m.group("name").replace(".", " ").split()
        if any(w in self.surnames for w in words):
            return False                    # "Dr Price", with a lecturer called Price
        if ledger or words[0].lower() in _ACCOUNTS:
            return True
        return _AMOUNT_AFTER.match(text, m.end()) is not None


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
