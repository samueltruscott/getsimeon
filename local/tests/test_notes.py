"""Your own notes, read into sections: `python -m course_context notes`.

Made-up notes shaped like a Google Doc download — a title, a heading per lecture,
sub-headings, bullets, a highlighted line — as Word and as Markdown; and an Anki deck.

    cd local && .venv/bin/python -m unittest tests/test_notes.py
"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(LOCAL))


def make_docx(path: Path):
    from docx import Document
    from docx.enum.text import WD_COLOR_INDEX
    d = Document()
    d.add_heading("Finance I — my notes", level=0)                    # the Doc's title
    d.add_heading("Lecture 1 – Present value", level=1)
    d.add_paragraph("A euro today is worth more than a euro tomorrow.")
    d.add_paragraph("PV = C / (1 + r)^t", style="List Bullet")
    d.add_paragraph("Prof said this will be on the exam!!")
    d.add_heading("Worked example", level=2)
    d.add_paragraph("1000 in 3 years at 5% is 863.84")
    d.add_heading("Lecture 2 – Annuities", level=1)
    p = d.add_paragraph()
    run = p.add_run("Annuity factor = (1 - (1+r)^-T) / r")
    run.font.highlight_color = WD_COLOR_INDEX.YELLOW
    d.add_paragraph("growing annuity vs growing perpetuity ?? don't get the difference")
    d.add_heading("Lecture 3 – Bonds", level=1)
    d.add_paragraph("Price falls when yields rise.")
    d.save(path)


MD = """# Finance I — my notes

## Lecture 1 – Present value
A euro today is worth more than a euro tomorrow.
* PV = C / (1 + r)^t
**Important:** remember to discount every cash flow.

### Worked example
1000 in 3 years at 5% is 863.84

## Lecture 2 – Annuities
==Annuity factor = (1 - (1+r)^-T) / r==
why is this r and not g (?) ask the TA
"""


def make_apkg(path: Path, *, compressed: bool):
    """An Anki export: a sub-deck per lecture. compressed is the newer kind (collection.anki21b,
    zstd, decks in their own table, beside an old stub); otherwise the old one (decks as JSON in col)."""
    import sqlite3
    import zipfile
    db_path = path.with_suffix(".db")
    db = sqlite3.connect(db_path)
    db.execute("CREATE TABLE notes (id INTEGER PRIMARY KEY, flds TEXT, tags TEXT)")
    db.execute("CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER, did INTEGER)")
    decks = {1: "Finance\x1fL1 – Present value", 2: "Finance\x1fL2 – Annuities"} if compressed \
        else {1: "Finance::L1 – Present value", 2: "Finance::L2 – Annuities"}
    if compressed:
        db.execute("CREATE TABLE decks (id INTEGER PRIMARY KEY, name TEXT)")
        db.executemany("INSERT INTO decks VALUES (?, ?)", decks.items())
    else:
        db.execute("CREATE TABLE col (decks TEXT)")
        db.execute("INSERT INTO col VALUES (?)", (json.dumps({str(k): {"name": v} for k, v in decks.items()}),))
    notes = [(1, "What is PV?\x1fC / (1 + r)<sup>t</sup>", "", 1),
             (2, "What does discounting mean?\x1fValuing a later cash flow today", "", 1),
             (3, "Annuity factor\x1f{{c1::(1 - (1+r)^-T) / r}}<br>&amp; nothing else", "leech", 2),
             (4, "Growing perpetuity\x1fC / (r - g)", "exam marked", 2)]
    for nid, flds, tags, did in notes:
        db.execute("INSERT INTO notes VALUES (?, ?, ?)", (nid, flds, tags))
        db.execute("INSERT INTO cards VALUES (?, ?, ?)", (nid, nid, did))
    db.commit(); db.close()
    raw = db_path.read_bytes()
    with zipfile.ZipFile(path, "w") as z:
        if compressed:
            import zstandard
            z.writestr("collection.anki21b", zstandard.ZstdCompressor().compress(raw))
            z.writestr("collection.anki2", b"please update to the latest Anki version")
        else:
            z.writestr("collection.anki2", raw)
        z.writestr("media", "{}")


class Notes(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def test_a_word_download_splits_by_lecture(self):
        from course_context.notes import read_notes
        f = self.tmp / "Finance notes.docx"
        make_docx(f)
        n = read_notes(f)
        self.assertEqual([s["title"] for s in n["sections"]],
                         ["Lecture 1 – Present value", "Lecture 2 – Annuities", "Lecture 3 – Bonds"])
        first = n["sections"][0]
        self.assertIn("- PV = C / (1 + r)^t", first["body"])          # bullets stay bullets
        self.assertIn("## Worked example", first["body"])             # sub-headings stay inside
        self.assertNotIn("Finance I — my notes", first["body"])       # the title is not a line

    def test_it_finds_what_the_student_marked(self):
        from course_context.notes import read_notes
        f = self.tmp / "Finance notes.docx"
        make_docx(f)
        s = read_notes(f)["sections"]
        self.assertIn({"kind": "exam", "text": "Prof said this will be on the exam!!"}, s[0]["flags"])
        kinds = {f["kind"] for f in s[1]["flags"]}
        self.assertEqual(kinds, {"highlight", "confused"})
        self.assertEqual(s[2]["flags"], [])

    def test_markdown_too(self):
        from course_context.notes import read_notes
        f = self.tmp / "notes.md"
        f.write_text(MD)
        s = read_notes(f)["sections"]
        self.assertEqual([x["title"] for x in s], ["Lecture 1 – Present value", "Lecture 2 – Annuities"])
        self.assertIn("Important: remember to discount every cash flow.", s[0]["body"])   # ** gone
        self.assertEqual({f["kind"] for f in s[1]["flags"]}, {"highlight", "confused"})

    def test_notes_with_no_headings_are_one_section(self):
        from course_context.notes import read_notes
        f = self.tmp / "scribbles.txt"
        f.write_text("just some lines\nno structure at all\n")
        s = read_notes(f)["sections"]
        self.assertEqual(len(s), 1)
        self.assertEqual(s[0]["title"], "scribbles")

    def test_plain_text_lecture_lines_are_headings(self):
        from course_context.notes import read_notes
        f = self.tmp / "notes.txt"
        f.write_text("Lecture 1 intro\nstuff\nLecture 2 bonds\nmore stuff\n")
        self.assertEqual(len(read_notes(f)["sections"]), 2)

    def test_swedish_and_dutch_notes(self):
        # engine review, item 11: the flags and plain-text headings in Simeon's other two languages
        from course_context.notes import read_notes
        for name, text in [
            ("anteckningar.txt", "Föreläsning 1 nuvärde\nDetta kommer på tentan.\nvanlig rad\n"
                                 "Föreläsning 2 annuiteter\nFörstår inte formeln för annuitet.\n"),
            ("aantekeningen.txt", "Hoorcollege 1 contante waarde\nDit komt op het tentamen.\ngewone regel\n"
                                  "Hoorcollege 2 annuïteiten\nSnap ik niet, navragen bij de docent.\n"),
        ]:
            f = self.tmp / name
            f.write_text(text, encoding="utf-8")
            s = read_notes(f)["sections"]
            self.assertEqual(len(s), 2, (name, [x["title"] for x in s]))
            self.assertEqual({x["kind"] for x in s[0]["flags"]}, {"exam"}, (name, s[0]["flags"]))
            self.assertEqual({x["kind"] for x in s[1]["flags"]}, {"confused"}, (name, s[1]["flags"]))

    def test_the_command(self):
        f = self.tmp / "Finance notes.docx"
        make_docx(f)
        out = self.tmp / "scratch"
        r = subprocess.run([sys.executable, "-m", "course_context", "notes", str(f), "-o", str(out)],
                           cwd=LOCAL, capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("3 sections", r.stdout)
        draft = json.loads((out / "notes.draft.json").read_text())
        self.assertEqual(draft["source"], "Finance notes.docx")
        self.assertEqual([s["id"] for s in draft["sections"]], ["n-01", "n-02", "n-03"])
        self.assertIn("# [n-02] Lecture 2 – Annuities", (out / "NOTES.md").read_text())

    def test_an_anki_deck_a_section_per_deck(self):
        from course_context.notes import read_notes
        for compressed in (False, True):
            f = self.tmp / f"Finance{int(compressed)}.apkg"
            make_apkg(f, compressed=compressed)
            s = read_notes(f)["sections"]
            self.assertEqual([x["title"] for x in s], ["L1 – Present value", "L2 – Annuities"])
            self.assertIn("- What is PV? — C / (1 + r)t", s[0]["body"])
            self.assertIn("(1 - (1+r)^-T) / r & nothing else", s[1]["body"])          # cloze, <br>, &amp;
            self.assertEqual(s[0]["flags"], [])         # "what does … mean" on a card is a question, not unsure
            self.assertEqual(sorted(f["kind"] for f in s[1]["flags"]), ["confused", "exam", "highlight"])

    def test_any_text_file_is_read(self):
        from course_context.notes import read_notes
        f = self.tmp / "notes.org"
        f.write_text("Lecture 1 intro\nstuff\nLecture 2 bonds\nmore stuff\n")
        self.assertEqual(len(read_notes(f)["sections"]), 2)

    def test_a_scan_with_no_text_goes_to_the_assistant(self):
        import pymupdf
        from course_context.notes import NeedsReading, read_notes
        f = self.tmp / "handwritten.pdf"
        doc = pymupdf.open()
        doc.new_page().draw_rect(pymupdf.Rect(50, 50, 200, 100))   # a drawing, no text
        doc.save(f)
        with self.assertRaises(NeedsReading):
            read_notes(f)

    def test_a_file_it_cannot_read_goes_to_the_assistant(self):
        f = self.tmp / "notes.pages"
        f.write_bytes(b"PK\x03\x04\x00\x00binary")
        r = subprocess.run([sys.executable, "-m", "course_context", "notes", str(f), "-o", str(self.tmp)],
                           cwd=LOCAL, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 3)
        self.assertIn("read it yourself", r.stdout)

class LongNotes(unittest.TestCase):
    def test_nothing_is_cut(self):
        # review E-7: notes with no headings were one section, cut at 30 000 characters
        from course_context.notes import MAX_BODY, read_notes
        paras = [f"Paragraph {i}. " + "word " * 120 for i in range(200)]
        paras[150] += " this will be on the exam"
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "notes.txt"
            path.write_text("\n\n".join(paras), encoding="utf-8")
            notes = read_notes(path)
        secs = notes["sections"]
        self.assertGreater(len(secs), 1)
        self.assertTrue(all(len(s["body"]) <= MAX_BODY for s in secs))
        whole = "\n".join(s["body"] for s in secs)
        self.assertIn("Paragraph 0.", whole)
        self.assertIn("Paragraph 199.", whole)
        self.assertEqual(secs[1]["title"], secs[0]["title"] + " (part 2)")
        flagged = [s for s in secs if any(f["kind"] == "exam" for f in s["flags"])]
        self.assertEqual(len(flagged), 1)
        self.assertIn("Paragraph 150.", flagged[0]["body"])


if __name__ == "__main__":
    unittest.main()
