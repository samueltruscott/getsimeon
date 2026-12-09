"""Your own notes — a Google Doc downloaded as Word, Markdown, text or PDF, or an Anki deck —
read into sections, with no model. Any other file it can't read raises NeedsReading, and the
build reads that one itself (the assistant can open nearly anything).

A student's notes are usually one Doc per course, with a tab or a heading per lecture.
This splits them the same way: at the highest heading level that repeats (a tab exported
as a heading, "Lecture 4", "Week 2"…), each section keeping the sub-headings, bullets and
paragraphs under it. It also picks out the lines that say something about the student:

- **exam** — what the lecturer flagged: "this will be on the exam", "important", "!!", ★
- **confused** — what the student wasn't sure of: "??", "(?)", "don't get this", "ask …"
- **highlight** — text highlighted in the Doc (Word downloads keep highlighting)

It writes `notes.draft.json` (the sections, for /build-subject-with-notes to tie to topics
and days) and `NOTES.md` (the same, readable). Nothing here decides what the notes mean.

    python -m course_context notes "<notes file>" -o "<scratch dir>"
"""

from __future__ import annotations

import html
import json
import re
from pathlib import Path

from .utils import read_text_any

MAX_BODY = 30000          # characters per section: a lecture's notes, not a book
MAX_FLAGS = 15            # per section, per kind — the lines worth pointing at

EXAM = re.compile(
    r"(\bexam(inable)?\b|\bwill be (on|tested|examined)\b|\bcomes? up\b|\bimportant\b|"
    r"\bkey (point|idea|concept)\b|\bmust know\b|\bremember\b|\bpast papers?\b|\bdon'?t forget\b|"
    r"!!|★|⭐|\(!\)|"
    # Swedish and Dutch
    r"\btenta(n|men)?\b|\bkommer på tentan\b|\bviktig(t|a)?\b|\bkom ihåg\b|\bglöm inte\b|\bgammal tenta\b|"
    r"\bbelangrijk\b|\bkomt op het tentamen\b|\bonthoud\b|\bniet vergeten\b|\boud tentamen\b)", re.I)
CONFUSED = re.compile(
    r"(\?\?|\(\?\)|\bconfus|\bdon'?t (get|understand)\b|\bnot sure\b|\bunclear\b|"
    r"\bask (the )?(prof|professor|teacher|lecturer|ta|tutor)\b|\bcheck this\b|\brevisit\b|"
    r"\breview this\b|\bno idea\b|\bwhat does .{1,40} mean\b|\bTODO\b|"
    # Swedish and Dutch
    r"\bförstår inte\b|\bfattar inte\b|\bosäker\b|\boklart\b|\bfråga (läraren|föreläsaren)\b|\bkolla upp\b|"
    r"\bsnap ik niet\b|\bbegrijp ik niet\b|\bonduidelijk\b|\bniet zeker\b|\bnavragen\b|\bvraag (de )?docent\b)", re.I)
ANKI_CLOZE = re.compile(r"\{\{c\d+::(.*?)(?:::[^}]*)?\}\}", re.S)
PLAIN_HEAD = re.compile(
    r"^(lecture|lec|week|seminar|session|topic|chapter|module|class|tutorial|lab"
    r"|föreläsning|vecka|kapitel|övning|hoorcollege|werkcollege|college|hoofdstuk)\s*\.?\s*\d+\b.{0,80}$",
    re.I)


class NeedsReading(ValueError):
    """A file this can't read on its own: the build's assistant reads it instead."""


def read_notes(path: str | Path) -> dict:
    """The notes as {"source", "sections": [{id, title, body, flags}], "stats"}."""
    p = Path(path)
    ext = p.suffix.lower()
    if ext == ".docx":
        lines = _docx_lines(p)
    elif ext in (".md", ".markdown"):
        lines = _md_lines(read_text_any(p))
    elif ext == ".txt":
        lines = _txt_lines(read_text_any(p))
    elif ext == ".pdf":
        lines = _pdf_lines(p)
    elif ext in (".html", ".htm"):
        lines = _html_lines(read_text_any(p))
    elif ext in (".apkg", ".colpkg"):
        lines = _anki_lines(p)
    elif not p.is_file():
        raise FileNotFoundError(f"No notes at {p}")
    elif (text := _plain_text(p)) is not None:
        lines = _txt_lines(text)
    else:
        raise NeedsReading(f"{p.name}: Simeon can't read {ext or 'this'} files on its own — "
                           "read it yourself and write notes.draft.json and NOTES.md in the same shape.")
    sections = _split(lines, fallback=p.stem)
    if not sections:                                   # a scan, or photos in a PDF: no text to take
        raise NeedsReading(f"{p.name}: no text in it (a scan or photos?) — look at it yourself and "
                           "write notes.draft.json and NOTES.md in the same shape.")
    return {"source": p.name, "sections": sections,
            "stats": {"sections": len(sections),
                      "characters": sum(len(s["body"]) for s in sections),
                      "exam": sum(f["kind"] == "exam" for s in sections for f in s["flags"]),
                      "confused": sum(f["kind"] == "confused" for s in sections for f in s["flags"]),
                      "highlight": sum(f["kind"] == "highlight" for s in sections for f in s["flags"])}}


# Each reader gives a list of (kind, level, text, highlighted): kind is "head", "line" or "card".

def _docx_lines(p: Path) -> list[tuple]:
    from docx import Document

    doc = Document(str(p))
    out = []
    body = doc.element.body
    # paragraphs and tables in document order
    from docx.table import Table
    from docx.text.paragraph import Paragraph
    for child in body.iterchildren():
        tag = child.tag.rsplit("}", 1)[-1]
        if tag == "p":
            para = Paragraph(child, doc)
            text = para.text.strip()
            if not text:
                continue
            style = (para.style.name if para.style is not None else "") or ""
            m = re.match(r"(Heading|Título|Titre|Überschrift)\s*(\d)", style, re.I)
            if style.lower() in ("title",):
                out.append(("head", 0, text, False))
            elif m:
                out.append(("head", int(m.group(2)), text, False))
            else:
                bullet = "List" in style or para._p.pPr is not None and para._p.pPr.numPr is not None
                lit = any(r.font.highlight_color is not None for r in para.runs)
                out.append(("line", 0, ("- " if bullet else "") + text, lit))
        elif tag == "tbl":
            for row in Table(child, doc).rows:
                cells = [c.text.strip() for c in row.cells]
                if any(cells):
                    out.append(("line", 0, " | ".join(cells), False))
    return out


def _md_lines(text: str) -> list[tuple]:
    out = []
    for raw in text.splitlines():
        line = raw.rstrip()
        m = re.match(r"^(#{1,6})\s+(.*)$", line)
        if m:
            out.append(("head", len(m.group(1)), _unmark(m.group(2)).strip(), False))
        elif line.strip():
            lit = "==" in line or "<mark>" in line
            t = re.sub(r"^\s*[*+]\s+", "- ", line.strip())
            out.append(("line", 0, _unmark(t), lit))
    return out


def _txt_lines(text: str) -> list[tuple]:
    out = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        out.append(("head", 1, line, False) if PLAIN_HEAD.match(line) else ("line", 0, line, False))
    return out


def _pdf_lines(p: Path) -> list[tuple]:
    import fitz
    with fitz.open(p) as doc:
        text = "\n".join(page.get_text("text") for page in doc)
    return _txt_lines(text)


def _plain_text(p: Path) -> str | None:
    """The file as text, if it is text (Org, LaTeX, a .rtf saved as plain…); None if it isn't."""
    raw = p.read_bytes()
    if b"\0" in raw[:8192]:
        return None
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return None


def _anki_lines(p: Path) -> list[tuple]:
    """An Anki export: a heading per deck (a lecture's sub-deck, usually), a "card" line per note:
    flagged by its tags only (a card's front is a question, not the student unsure).
    Newer exports keep the collection zstd-compressed (collection.anki21b) beside an old stub."""
    import sqlite3
    import tempfile
    import zipfile

    with zipfile.ZipFile(p) as z:
        names = set(z.namelist())
        if "collection.anki21b" in names:
            try:
                import zstandard
            except ImportError:
                raise NeedsReading(f"{p.name}: this Anki deck is compressed and zstandard isn't installed — "
                                   "read it yourself and write notes.draft.json and NOTES.md in the same shape.")
            raw = zstandard.ZstdDecompressor().stream_reader(z.read("collection.anki21b")).read()
        elif "collection.anki21" in names:
            raw = z.read("collection.anki21")
        elif "collection.anki2" in names:
            raw = z.read("collection.anki2")
        else:
            raise NeedsReading(f"{p.name}: no Anki collection inside — read it yourself.")
    with tempfile.TemporaryDirectory() as tmp:
        db_path = Path(tmp) / "collection.db"
        db_path.write_bytes(raw)
        db = sqlite3.connect(db_path)
        try:
            tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if "decks" in tables:
                decks = dict(db.execute("SELECT id, name FROM decks"))
            else:
                decks = {int(k): v["name"] for k, v in json.loads(db.execute("SELECT decks FROM col").fetchone()[0]).items()}
            rows = db.execute("SELECT n.id, n.flds, n.tags, MIN(c.did) FROM notes n "
                              "LEFT JOIN cards c ON c.nid = n.id GROUP BY n.id ORDER BY MIN(c.did), n.id").fetchall()
        finally:
            db.close()

    out, deck = [], None
    for _, flds, tags, did in rows:
        name = re.split(r"\x1f|::", decks.get(did, "") or "Default")[-1].strip()
        if name != deck:
            deck = name
            out.append(("head", 1, name, False))
        fields = [f for f in (_anki_text(x) for x in flds.split("\x1f")) if f]
        if not fields:
            continue
        tags = tags.strip()
        out.append(("card", 0, "- " + " — ".join(fields) + (f" [{tags}]" if tags else ""), False))
    return out


def _anki_text(s: str) -> str:
    s = ANKI_CLOZE.sub(r"\1", s)
    s = re.sub(r"\[sound:[^\]]*\]", "", s)
    s = re.sub(r"<br\s*/?>|</(div|p|li)>", " ", s, flags=re.I)
    s = re.sub(r"<[^>]+>", "", s)
    return re.sub(r"\s+", " ", html.unescape(s)).strip()


def _html_lines(text: str) -> list[tuple]:
    out = []
    for m in re.finditer(r"<(h[1-6]|p|li|td)[^>]*>(.*?)</\1>", text, re.S | re.I):
        tag, inner = m.group(1).lower(), re.sub(r"<[^>]+>", "", m.group(2))
        inner = re.sub(r"\s+", " ", inner).strip()
        if not inner:
            continue
        if tag.startswith("h"):
            out.append(("head", int(tag[1]), inner, False))
        else:
            out.append(("line", 0, ("- " if tag == "li" else "") + inner, "background-color" in m.group(0)))
    return out


def _unmark(s: str) -> str:
    s = re.sub(r"\*\*(.+?)\*\*|__(.+?)__", lambda m: m.group(1) or m.group(2), s)
    s = re.sub(r"==(.+?)==", r"\1", s)
    s = re.sub(r"</?mark>", "", s)
    s = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", s)                 # images: nothing to read
    s = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", s)               # links: keep the words
    return s


def _split(lines: list[tuple], *, fallback: str) -> list[dict]:
    """Sections at the highest heading level that occurs at least twice (one Title or
    one top heading is the document's name, not a section)."""
    heads = [lvl for kind, lvl, *_ in lines if kind == "head"]
    level = next((lv for lv in sorted(set(heads)) if heads.count(lv) >= 2), None)
    sections, cur = [], None

    def start(title):
        nonlocal cur
        cur = {"title": title[:120], "lines": [], "flags": []}
        sections.append(cur)

    for kind, lvl, text, lit in lines:
        if kind == "head" and level is not None and lvl <= level:
            if lvl < level and cur is None:            # the document's own title
                continue
            start(text)
            continue
        if cur is None:
            start(fallback)
        if kind == "head":
            cur["lines"].append("## " + text)
            continue
        cur["lines"].append(text)
        bare = text[2:] if text.startswith("- ") else text
        scan = bare
        if kind == "card":                             # Anki: its tags say it, "leech" (keeps failing) and "marked" too
            tags = (m.group(1).lower().split() if (m := re.search(r"\[([^\]]*)\]$", bare)) else [])
            scan = " ".join(tags)
            lit = lit or "marked" in tags
            if "leech" in tags:
                cur["flags"].append({"kind": "confused", "text": bare[:300]})
        for k, rx in (("exam", EXAM), ("confused", CONFUSED)):
            if rx.search(scan):
                cur["flags"].append({"kind": k, "text": bare[:300]})
        if lit:
            cur["flags"].append({"kind": "highlight", "text": bare[:300]})

    out = []
    for s in (sec for sec in sections if sec["lines"]):
        # a section longer than MAX_BODY (notes with no headings are one section) goes on in parts: none is dropped
        parts = _parts("\n".join(s["lines"]))
        for n, body in enumerate(parts):
            flags, seen = [], set()
            for f in s["flags"]:
                key = (f["kind"], f["text"])
                if len(parts) > 1 and f["text"] not in body:
                    continue                           # the part its line is in
                if key in seen or sum(x["kind"] == f["kind"] for x in flags) >= MAX_FLAGS:
                    continue
                seen.add(key); flags.append(f)
            title = s["title"] if n == 0 else f"{s['title']} (part {n + 1})"
            out.append({"id": f"n-{len(out) + 1:02d}", "title": title, "body": body, "flags": flags})
    return out


def _parts(body: str) -> list[str]:
    """The body in pieces of at most MAX_BODY characters, cut at a paragraph, else a line, else a space."""
    parts = []
    while len(body) > MAX_BODY:
        head = body[:MAX_BODY]
        cut = max(head.rfind("\n\n"), 0) or max(head.rfind("\n"), 0) or max(head.rfind(" "), 0) or MAX_BODY
        if cut < MAX_BODY // 2:                        # no break near the end: take the last line or space anyway
            cut = max(head.rfind("\n"), head.rfind(" "), MAX_BODY // 2)
        parts.append(body[:cut].rstrip())
        body = body[cut:].lstrip("\n ")
    parts.append(body)
    return [p for p in parts if p.strip()] or [""]


def write_notes(path: str | Path, out_dir: str | Path) -> dict:
    notes = read_notes(path)
    out = Path(out_dir).expanduser()
    out.mkdir(parents=True, exist_ok=True)
    (out / "notes.draft.json").write_text(json.dumps(notes, ensure_ascii=False, indent=1),
                                          encoding="utf-8")
    md = [f"# Your notes — {notes['source']}", "",
          f"{notes['stats']['sections']} sections · {notes['stats']['exam']} lines flagged for the exam · "
          f"{notes['stats']['confused']} you weren't sure of · {notes['stats']['highlight']} highlighted", ""]
    for s in notes["sections"]:
        md += [f"# [{s['id']}] {s['title']}", ""]
        for f in s["flags"]:
            md.append(f"> **{f['kind']}:** {f['text']}")
        if s["flags"]:
            md.append("")
        md += [s["body"], ""]
    (out / "NOTES.md").write_text("\n".join(md), encoding="utf-8")
    return notes
