"""The course library (course_context/library.py): made from an export into the plan's own folder, with the build's
cards, concepts and descriptions of pictured pages, kept again on a rebuild, and written as linked notes.

    cd local && .venv/bin/python -m unittest tests/test_library.py
"""
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from course_context import library
from tests.test_engine import make_export


def fake_pictures(course, doc_of, *, log=print):
    """The visuals stage, standing in: page 1 of Lecture 1 is a diagram."""
    return [(doc_of[it.id], {"page": 1, "kind": "diagram", "why": "a diagram", "img": b"\xff\xd8\xff fake jpeg"})
            for it in course.items if it.id in doc_of and it.title == "Lecture 1"]


class CourseMap(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.root = self.tmp / "Simeon"
        (self.root / "src" / "subjects" / "be999").mkdir(parents=True)
        self.export = make_export(self.tmp)
        self.work = self.tmp / "work"
        (self.work / "cards").mkdir(parents=True)
        self.lib = self.root / "src" / "subjects" / "be999" / "library"

    def make(self, work=True):
        with mock.patch.object(library, "_pictures", fake_pictures):
            return library.build_library(self.export, "be999", work=self.work if work else None, root=self.root,
                                         log=lambda line: None)

    def test_in_the_plans_folder_and_private(self):
        out, n = self.make(work=False)
        self.assertEqual(out, self.lib / "library.json")
        self.assertEqual(out.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.lib.stat().st_mode & 0o777, 0o700)
        self.assertEqual(n["pictures"], 1)
        self.assertEqual(n["described"], 0)
        self.assertEqual(len(n["undescribed"]), 1)
        self.assertIn("Lecture 1.pdf · page 1", n["undescribed"][0])

    def test_no_plan_no_map(self):
        with self.assertRaises(ValueError):
            library.build_library(self.export, "nope", root=self.root, log=lambda line: None)
        with self.assertRaises(ValueError):
            library.build_library(self.export, "../x", root=self.root, log=lambda line: None)

    def test_cards_concepts_and_descriptions(self):
        (self.work / "cards" / "Lecture 1.json").write_text(json.dumps({
            "file": "Lecture 1.pdf", "teaches": ["Present value, slide 1"],
            "concepts": [{"name": "Present value", "definition": "what a future sum is worth today", "pages": "1"}]}))
        (self.work / "concepts.json").write_text(json.dumps([
            {"name": "Present value", "builds_on": ["Discounting"], "papers": ["2024 Q1, 10 marks"]},
            {"name": "Discounting"}]))
        (self.work / "pictures.json").write_text(json.dumps({"Lecture 1.pdf": {"1": "A timeline: 100 today, 110 in a year."}}))
        out, n = self.make()
        self.assertEqual((n["cards"], n["concepts"], n["described"]), (1, 2, 1))
        lib = json.loads(out.read_text())
        doc = next(d for d in lib["documents"] if d["title"] == "Lecture 1")
        self.assertEqual(doc["pictures"][0]["about"], "A timeline: 100 today, 110 in a year.")
        # the description is searchable text, in its page's place
        texts = [p["t"] for p in lib["passages"] if lib["documents"][p["d"]]["title"] == "Lecture 1"]
        self.assertTrue(any("A timeline" in t for t in texts), texts)
        # …and the notes link both ways
        note = (self.lib / "Files" / "Lecture 1.md").read_text()
        self.assertIn("[[Concepts/Present value|Present value]]", note)
        self.assertIn("![[pages/", note)
        self.assertIn("euro today", note)
        concept = (self.lib / "Concepts" / "Present value.md").read_text()
        self.assertIn("[[Files/Lecture 1|Lecture 1]]", concept)
        self.assertIn("[[Concepts/Discounting|Discounting]]", concept)
        self.assertIn("2024 Q1, 10 marks", concept)
        self.assertIn("Needed for: [[Concepts/Present value|Present value]]",
                      (self.lib / "Concepts" / "Discounting.md").read_text())
        self.assertIn("[[Files/Lecture 1|Lecture 1]]", (self.lib / "Course.md").read_text())

    def test_an_update_keeps_what_it_doesnt_replace(self):
        (self.work / "cards" / "Lecture 1.json").write_text(json.dumps({"file": "Lecture 1.pdf", "teaches": ["PV"]}))
        (self.work / "pictures.json").write_text(json.dumps([{"file": "Lecture 1", "page": 1, "about": "A timeline."}]))
        self.make()
        (self.lib / "My own note.md").write_text("mine")
        # the update's work folder has neither
        (self.work / "cards" / "Lecture 1.json").unlink()
        (self.work / "pictures.json").unlink()
        _, n = self.make()
        self.assertEqual((n["cards"], n["described"]), (1, 1))
        self.assertEqual((self.lib / "My own note.md").read_text(), "mine")

    def test_a_rebuild_keeps_the_students_notes_inside_files_and_concepts(self):
        # review E-15: write_map emptied Files/ and Concepts/ each time
        (self.work / "concepts.json").write_text(json.dumps([{"name": "Discounting"}]))
        self.make()
        (self.lib / "Concepts" / "My summary.md").write_text("mine")
        (self.lib / "Files" / "Extra reading.md").write_text("mine too")
        (self.work / "concepts.json").write_text(json.dumps([{"name": "Present value"}]))
        self.make()
        self.assertEqual((self.lib / "Concepts" / "My summary.md").read_text(), "mine")
        self.assertEqual((self.lib / "Files" / "Extra reading.md").read_text(), "mine too")
        self.assertTrue((self.lib / "Concepts" / "Present value.md").exists())
        self.assertFalse((self.lib / "Concepts" / "Discounting.md").exists(), "a note it made and no longer makes goes")


if __name__ == "__main__":
    unittest.main()
