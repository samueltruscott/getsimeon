"""A document as a PDF for the Desk, on Windows (course_context/deskpdf.py): its words come through, searchable."""
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from course_context import deskpdf  # noqa: E402

ODT = """<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
<office:body><office:text><text:h text:outline-level="1">Räntor</text:h><text:p>Första <text:span>stycket</text:span> här</text:p>
<text:list><text:list-item><text:p>a point</text:p></text:list-item></text:list>
<table:table><table:table-row><table:table-cell><text:p>left cell</text:p></table:table-cell>
<table:table-cell><text:p>right cell</text:p></table:table-cell></table:table-row></table:table>
</office:text></office:body></office:document-content>"""


class DeskPdf(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def words(self, name):
        import pymupdf
        out = self.dir / "out.pdf"
        self.assertEqual(deskpdf.main(["", str(self.dir / name), str(out)]), 0)
        with pymupdf.open(out) as doc:
            self.assertEqual((round(doc[0].rect.width), round(doc[0].rect.height)), (595, 842), "A4")
            return "\n".join(p.get_text() for p in doc), len(doc)

    def test_docx(self):
        from docx import Document
        d = Document()
        d.add_heading("Kapitel ett", 1)
        d.add_paragraph("Första stycket, naïve & <kept>")
        d.add_paragraph("A point", style="List Bullet")
        t = d.add_table(rows=1, cols=2)
        t.rows[0].cells[0].text, t.rows[0].cells[1].text = "left cell", "right cell"
        d.save(self.dir / "a.docx")
        text, _ = self.words("a.docx")
        for w in ["Kapitel ett", "Första stycket", "naïve & <kept>", "A point", "left cell", "right cell"]:
            self.assertIn(w, text)

    def test_odt(self):
        with zipfile.ZipFile(self.dir / "a.odt", "w") as z:
            z.writestr("content.xml", ODT)
        text, _ = self.words("a.odt")
        for w in ["Räntor", "Första stycket här", "a point", "left cell", "right cell"]:
            self.assertIn(w, text)

    def test_rtf(self):
        (self.dir / "a.rtf").write_bytes(
            rb"{\rtf1\ansi{\fonttbl{\f0 Hidden Font;}}{\*\generator Nope;}\f0 F\'f6rsta raden\par Andra \u229?ret \{ok\}\par}")
        text, _ = self.words("a.rtf")
        self.assertIn("Första raden", text)
        self.assertIn("Andra året {ok}", text)
        self.assertNotIn("Hidden Font", text)
        self.assertNotIn("Nope", text)

    def test_text_and_markdown(self):
        (self.dir / "a.txt").write_text("Första raden\n\nnext", encoding="utf-8")
        (self.dir / "b.md").write_bytes("# Rubrik på latin-1".encode("cp1252"))
        self.assertIn("Första raden", self.words("a.txt")[0])
        self.assertIn("Rubrik på latin-1", self.words("b.md")[0])

    def test_long_document_is_cut_into_pages(self):
        (self.dir / "a.txt").write_text("\n".join(f"line {i}" for i in range(400)), encoding="utf-8")
        text, pages = self.words("a.txt")
        self.assertGreater(pages, 3)
        self.assertIn("line 399", text)

    def test_empty_and_unreadable(self):
        (self.dir / "a.txt").write_text("  \n\n", encoding="utf-8")
        out = self.dir / "out.pdf"
        self.assertEqual(deskpdf.main(["", str(self.dir / "a.txt"), str(out)]), 2)
        self.assertFalse(out.exists())
        (self.dir / "b.docx").write_bytes(b"not a zip")
        with self.assertRaises(Exception):
            deskpdf.main(["", str(self.dir / "b.docx"), str(out)])


if __name__ == "__main__":
    unittest.main()
