"""The `visuals` stage: which pages are pictures, not text — and what reaches the vault.

A made-up export with one slide PDF and one PowerPoint deck, each with a logo on every
page (the template, which must not count) and one page of each kind that should.

    cd local && .venv/bin/python -m unittest tests/test_visuals.py
"""
import io
import re
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
COURSE = "BE998 Visual Course"
TEXT = ("Bond prices move inversely to yields. A bond's price is the present value of its "
        "coupons and its face value, discounted at the market yield. ") * 3


def png(w, h, rgb=(200, 90, 60)):
    import fitz
    pix = fitz.Pixmap(fitz.csRGB, fitz.IRect(0, 0, w, h), 0)
    pix.set_rect(pix.irect, rgb)
    return pix.tobytes("png")


def cover_photo() -> bytes:
    import fitz
    pix = fitz.Pixmap(fitz.csRGB, fitz.IRect(0, 0, 720, 405), 0)
    for k in range(0, 720, 60):                                      # something photo-like
        pix.set_rect(fitz.IRect(k, 0, k + 60, 405), ((k * 3) % 255, 80, 140))
    return pix.tobytes("png")


def make_cover_deck(title: str) -> bytes:
    """A short deck whose first page is the course's cover photo with a title on it."""
    import fitz
    doc = fitz.open()
    page = doc.new_page(width=720, height=405)
    page.insert_image(page.rect, stream=cover_photo())
    page.insert_text((60, 300), title, fontsize=28)
    doc.new_page(width=720, height=405).insert_textbox(fitz.Rect(40, 40, 680, 380), TEXT)
    return doc.tobytes()


def make_pdf() -> bytes:
    import fitz
    logo = png(40, 20, (30, 30, 30))
    doc = fitz.open()
    for i in range(1, 6):
        page = doc.new_page(width=720, height=405)                  # a 16:9 slide
        page.insert_image(fitz.Rect(660, 10, 700, 30), stream=logo)  # template logo, every page
        if i == 1:                                                   # the cover, as in every deck
            page.insert_image(page.rect, stream=cover_photo())
            page.insert_text((60, 300), "Lecture 4: Bonds", fontsize=28)
        elif i == 2:                                                 # a big picture
            page.insert_text((40, 40), "Figure: the yield curve")
            page.insert_image(fitz.Rect(40, 60, 520, 380), stream=png(480, 320))
        elif i == 3:                                                 # a drawn chart
            page.insert_text((40, 40), "Price against yield")
            for k in range(40):
                page.draw_line((60 + k * 14, 360), (60 + k * 14, 360 - (k * 7) % 280))
        elif i == 4:
            page.insert_textbox(fitz.Rect(40, 40, 680, 380), "Slide 4. " + TEXT)
        else:                                                        # a scan: all picture
            page.insert_image(fitz.Rect(0, 0, 720, 405), stream=png(720, 405, (240, 240, 230)))
    return doc.tobytes()


def make_pptx() -> bytes:
    from pptx import Presentation
    from pptx.chart.data import CategoryChartData
    from pptx.enum.chart import XL_CHART_TYPE
    from pptx.util import Inches

    prs = Presentation()
    prs.slide_width, prs.slide_height = Inches(13.333), Inches(7.5)
    blank = prs.slide_layouts[6]
    logo = io.BytesIO(png(40, 20, (30, 30, 30)))

    def slide():
        s = prs.slides.add_slide(blank)
        logo.seek(0)
        s.shapes.add_picture(logo, Inches(12.5), Inches(0.1), Inches(0.6))   # every slide
        return s

    s = slide()                                                     # 1: text only
    s.shapes.add_textbox(Inches(1), Inches(1), Inches(10), Inches(4)).text_frame.text = TEXT
    s = slide()                                                     # 2: a diagram of grouped boxes
    g = s.shapes.add_group_shape()
    for k, label in enumerate(["Coupons", "Discount at the yield", "Add them up"]):
        box = g.shapes.add_textbox(Inches(1 + 3.5 * k), Inches(3), Inches(3), Inches(1))
        box.text_frame.text = label
    s = slide()                                                     # 3: a chart
    data = CategoryChartData()
    data.categories = ["1y", "5y", "10y"]
    data.add_series("Yield %", (3.1, 3.6, 4.0))
    s.shapes.add_chart(XL_CHART_TYPE.LINE, Inches(1), Inches(1), Inches(8), Inches(5), data)
    s = slide()                                                     # 4: a big picture
    s.shapes.add_picture(io.BytesIO(png(900, 500)), Inches(1), Inches(1), Inches(10))
    slide()                                                         # 5: nothing but the logo
    out = io.BytesIO()
    prs.save(out)
    return out.getvalue()


def make_export(where: Path) -> Path:
    root = f"Simeon - {COURSE}"
    z = where / f"{root}.zip"
    with zipfile.ZipFile(z, "w") as zf:
        zf.writestr(f"{root}/Course Index.md", f"# {COURSE}\n")
        zf.writestr(f"{root}/Files/Lecture 4.pdf", make_pdf())
        zf.writestr(f"{root}/Files/Lecture 5.pptx", make_pptx())
        zf.writestr(f"{root}/Files/Seminar 1.pdf", make_cover_deck("Seminar 1"))
        zf.writestr(f"{root}/Files/Seminar 2.pdf", make_cover_deck("Seminar 2"))
    return z


def build(source, out: Path, cache: Path, stages="ingest,extract,visuals,write"):
    return subprocess.run(
        [sys.executable, "-m", "course_context", "build", str(source), "-o", str(out),
         "--cache", str(cache), "--stages", stages],
        cwd=LOCAL, capture_output=True, text=True, timeout=300)


class Visuals(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory()
        cls.tmp = Path(cls._tmp.name)
        cls.out = cls.tmp / "out"
        cls.zip = make_export(cls.tmp)
        cls.run_ = build(cls.zip, cls.out, cls.tmp / "cache")
        cls.vault = cls.out / COURSE

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def index_rows(self):
        text = (self.vault / "_visuals" / "VISUALS.md").read_text()
        return [r for r in text.splitlines() if re.match(r"\| \d+ \|", r)]

    def test_the_build_runs(self):
        self.assertEqual(self.run_.returncode, 0, self.run_.stdout + self.run_.stderr)

    def test_the_right_pdf_pages(self):
        pages = sorted(int(m.group(1)) for r in self.index_rows() if "Lecture 4.pdf" in r
                       for m in [re.search(r"\| p\. (\d+) \|", r)])
        self.assertEqual(pages, [2, 3, 5], "the picture, the chart and the scan — "
                         "not the text pages, and not because of the logo on every page "
                         "or the cover photo the course puts on every deck")

    def test_a_cover_the_course_repeats_is_not_content(self):
        self.assertFalse([r for r in self.index_rows() if "Seminar" in r])

    def test_the_right_slides(self):
        rows = [r for r in self.index_rows() if "Lecture 5.pptx" in r]
        kinds = {int(re.search(r"\| slide (\d+) \|", r).group(1)): r.split("|")[4].strip()
                 for r in rows}
        self.assertEqual(kinds, {2: "diagram", 3: "chart", 4: "picture"}, kinds)

    def test_every_pdf_page_has_its_picture(self):
        for r in self.index_rows():
            if "Lecture 4.pdf" in r:
                rel = re.search(r"`(_visuals/[^`]+\.jpg)`", r).group(1)
                self.assertTrue((self.vault / rel).stat().st_size > 1000, rel)

    def test_the_note_points_at_them(self):
        note = next(self.vault.rglob("Lecture 4.md")).read_text()
        self.assertIn("## Visual pages", note)
        self.assertRegex(note, r"### Page 3 _\(visual: diagram — see `_visuals/")
        self.assertNotRegex(note, r"### Page 1 _\(visual")

    def test_grouped_shapes_and_charts_reach_the_text(self):
        note = next(self.vault.rglob("Lecture 5.md")).read_text()
        for label in ("Coupons", "Discount at the yield", "Add them up"):
            self.assertIn(label, note)
        self.assertIn("Categories: 1y, 5y, 10y", note)
        self.assertIn("Yield %: 3.1, 3.6, 4", note)

    def test_the_cap(self):
        out = self.tmp / "capped"
        r = subprocess.run(
            [sys.executable, "-m", "course_context", "build", str(self.zip), "-o", str(out),
             "--cache", str(self.tmp / "cache2"), "--stages", "ingest,extract,visuals,write",
             "--visual-pages", "2"], cwd=LOCAL, capture_output=True, text=True, timeout=300)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        rows = (out / COURSE / "_visuals" / "VISUALS.md").read_text()
        self.assertEqual(len([x for x in rows.splitlines() if re.match(r"\| \d+ \|", x)]), 2)

    def test_without_the_stage_nothing_changes(self):
        out = self.tmp / "plain"
        r = build(self.zip, out, self.tmp / "cache3", stages="ingest,extract,write")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse((out / COURSE / "_visuals").exists())

    def test_a_rebuild_replaces_them(self):
        out = self.tmp / "twice"
        for _ in range(2):
            self.assertEqual(build(self.zip, out, self.tmp / "cache4").returncode, 0)
        pngs = list((out / COURSE / "_visuals").rglob("*.jpg"))
        self.assertEqual(len(pngs), len(set(pngs)))
        self.assertGreaterEqual(len(pngs), 4)


def scan_pdf(pages: int, seed: int = 0) -> bytes:
    """A scanned paper: every page one picture, each a little different, and no text."""
    import fitz
    doc = fitz.open()
    for i in range(pages):
        page = doc.new_page(width=595, height=842)
        k = seed * 97 + i
        page.insert_image(page.rect, stream=png(119, 168, (k % 251, (k * 7) % 253, (k * 13) % 241)))
    return doc.tobytes()


class PastPapersPictured(unittest.TestCase):
    """A past paper's or solution's scanned pages are all pictured, first (engine review, item 3)."""

    def course(self, files: dict, course_json=None):
        sys.path.insert(0, str(LOCAL))
        from course_context.ingest import ingest
        from course_context.visuals import find_visuals
        tmp = Path(tempfile.mkdtemp())
        root = tmp / f"Simeon - {COURSE}"
        (root / "Files").mkdir(parents=True)
        (root / "Course Index.md").write_text(f"# {COURSE}\n")
        for name, data in files.items():
            (root / "Files" / name).write_bytes(data)
        if course_json is not None:
            import json
            (root / "course.json").write_text(json.dumps(course_json))
        course = ingest(root)
        self.lines = []
        find_visuals(course, None, log=self.lines.append)
        return {Path(it.rel_path).name: it.visuals for it in course.items if it.is_binary}

    def test_a_scanned_solution_keeps_every_page(self):
        v = self.course({"Exam 2024 solutions.pdf": scan_pdf(20)})
        self.assertEqual(len(v["Exam 2024 solutions.pdf"]), 20)
        self.assertTrue(all(p.get("paper") for p in v["Exam 2024 solutions.pdf"]))
        self.assertIn("20 from past papers and solutions", self.lines[-1])

    def test_a_lecture_keeps_fifteen(self):
        v = self.course({"Lecture 3.pdf": scan_pdf(20)})
        self.assertEqual(len(v["Lecture 3.pdf"]), 15)
        self.assertFalse(any(p.get("paper") for p in v["Lecture 3.pdf"]))

    def test_course_json_names_an_oddly_named_file(self):
        v = self.course({"Scan0042.pdf": scan_pdf(20)},
                        {"files": [{"path": "Files/Scan0042.pdf", "name": "Scan0042.pdf", "kind": "solutions"}]})
        self.assertEqual(len(v["Scan0042.pdf"]), 20)

    def test_course_json_overrides_the_name(self):
        v = self.course({"Exam talk slides.pdf": scan_pdf(20)},
                        {"files": [{"path": "Files/Exam talk slides.pdf", "kind": "lecture"}]})
        self.assertEqual(len(v["Exam talk slides.pdf"]), 15)

    def test_the_exam_survives_a_course_full_of_pictures(self):
        files = {f"Lecture {n}.pdf": scan_pdf(13, seed=n + 1) for n in range(12)}     # 156 picture pages
        files["Old exam 2019.pdf"] = scan_pdf(10, seed=99)
        v = self.course(files)
        self.assertEqual(len(v["Old exam 2019.pdf"]), 10)
        self.assertEqual(sum(len(v[f]) for f in v if f.startswith("Lecture")), 120)


class DrawOnlyWhatsKept(unittest.TestCase):
    def test_a_long_scan_draws_only_the_pages_kept(self):
        # review E-8: every candidate page was drawn before the caps threw most away
        import fitz
        sys.path.insert(0, str(LOCAL))
        from course_context.ingest import ingest
        from course_context.visuals import find_visuals
        tmp = Path(tempfile.mkdtemp())
        root = tmp / f"Simeon - {COURSE}"
        (root / "Files").mkdir(parents=True)
        (root / "Course Index.md").write_text(f"# {COURSE}\n")
        (root / "Files" / "Reader.pdf").write_bytes(scan_pdf(40))
        course = ingest(root)
        drawn, real = [], fitz.Page.get_pixmap
        fitz.Page.get_pixmap = lambda self, *a, **k: (drawn.append(self.number), real(self, *a, **k))[1]
        try:
            find_visuals(course, None, log=lambda line: None)
        finally:
            fitz.Page.get_pixmap = real
        v = next(it for it in course.items if it.rel_path.endswith("Reader.pdf")).visuals
        self.assertEqual(len(v), 15)
        self.assertTrue(all(p["img"] for p in v))
        self.assertEqual(len(drawn), 15, "only the 15 pages kept are drawn, not all 40")


class HiddenSlides(unittest.TestCase):
    def test_libreoffice_pages_skip_hidden_slides(self):
        # review E-13: LibreOffice leaves hidden slides out of its PDF, so page i is the i-th slide shown
        import fitz
        from unittest import mock
        from pptx import Presentation
        sys.path.insert(0, str(LOCAL))
        from course_context import visuals
        tmp = Path(tempfile.mkdtemp())
        prs = Presentation()
        for _ in range(3):
            prs.slides.add_slide(prs.slide_layouts[6])
        prs.slides[1]._element.set("show", "0")
        deck = tmp / "Deck.pptx"
        prs.save(deck)

        def convert(cmd, **kw):          # what LibreOffice writes: two pages, slides 1 and 3
            out = Path(cmd[cmd.index("--outdir") + 1])
            doc = fitz.open()
            for rgb in ((1, 0, 0), (0, 0, 1)):
                page = doc.new_page(width=200, height=100)
                page.draw_rect(page.rect, color=rgb, fill=rgb)
            doc.save(out / "Deck.pdf")
        with mock.patch.object(visuals, "_soffice", return_value="soffice"), \
             mock.patch.object(visuals.subprocess, "run", side_effect=convert):
            got = visuals._render_pptx(deck, None)
        self.assertEqual(sorted(got), [1, 3])
        blue = fitz.Pixmap(got[3]).pixel(100, 50)
        self.assertGreater(blue[2], 200, "slide 3 has the second page's picture")


if __name__ == "__main__":
    unittest.main()
