"""What changed in a course between two exports: `python -m course_context diff`.

Two made-up exports of one course, a few weeks apart, the way the Simeon extension saves
them: a lecture added, a page edited, an assignment's date moved, slides renamed, an
announcement taken down — and the Course Index, which says when it was made every time.

    cd local && .venv/bin/python -m unittest tests/test_changes.py
"""
import json
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(LOCAL))
COURSE = "BE999 - Test Course"


def index(made: str, course_id: int = 4242) -> str:
    return (f"---\ntype: \"index\"\ncourse: \"BE999\"\ncreated: \"{made}\"\n---\n\n# {COURSE}\n\n"
            f"**Code:** BE999  \n**URL:** [Open in Canvas](https://school.instructure.com/courses/{course_id})\n")


EARLY = {
    "Course Index.md": index("2026-09-01T10:00:00Z"),
    "Syllabus.md": "# Syllabus\n\nExam: 10 January.\n",
    "Pages/Welcome.md": "# Welcome\n\nHello.\n",
    "Assignments/Problem set 1.md": "# Problem set 1\n\nDue 20 September.\n",
    "Announcements/Room change.md": "# Room change\n\nRoom B today.\n",
    "Files/Lecture 1.pdf": b"%PDF lecture one",
    "Files/Slides/Lecture 2.pdf": b"%PDF lecture two",
}
LATER = dict(EARLY)
LATER.update({
    "Course Index.md": index("2026-10-15T09:30:00Z"),            # only the date differs
    "Pages/Welcome.md": "# Welcome\n\nHello, and the exam is now on 14 January.\n",
    "Assignments/Problem set 1.md": "# Problem set 1\n\nDue 27 September.\n",
    "Files/Lecture 3.pdf": b"%PDF lecture three",
    "Files/Past papers/Exam 2025.pdf": b"%PDF the 2025 paper",
})
del LATER["Announcements/Room change.md"]
LATER["Files/Lecture 2 - Bonds.pdf"] = LATER.pop("Files/Slides/Lecture 2.pdf")   # renamed


def make_zip(where: Path, files: dict, name: str) -> Path:
    z = where / name
    with zipfile.ZipFile(z, "w") as zf:
        for rel, data in files.items():
            zf.writestr(f"Simeon - {COURSE}/{rel}", data)
    return z


def diff(*args):
    return subprocess.run([sys.executable, "-m", "course_context", "diff", *map(str, args)],
                          cwd=LOCAL, capture_output=True, text=True, timeout=60)


class Changes(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        (self.tmp / "a").mkdir()
        (self.tmp / "b").mkdir()
        self.early = make_zip(self.tmp / "a", EARLY, f"Simeon - {COURSE}.zip")
        self.later = make_zip(self.tmp / "b", LATER, f"Simeon - {COURSE}.zip")

    def tearDown(self):
        self._tmp.cleanup()

    def test_a_first_build_records_the_course(self):
        r = diff(self.early, "-o", self.tmp / "first")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        rec = json.loads((self.tmp / "first" / "source.json").read_text())
        self.assertEqual(rec["canvas"], {"host": "school.instructure.com", "course_id": "4242"})
        self.assertEqual(rec["code"], "BE999")
        self.assertEqual(len(rec["files"]), len(EARLY))
        self.assertIn("Files/Lecture 1.pdf", rec["files"])                  # paths inside the export
        self.assertNotIn("lecture one", json.dumps(rec))                     # fingerprints, not the files
        self.assertIn("all listed as new", r.stdout)

    def test_what_changed(self):
        diff(self.early, "-o", self.tmp / "first")
        r = diff(self.later, "--against", self.tmp / "first" / "source.json", "-o", self.tmp / "now")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        ch = json.loads((self.tmp / "now" / "changes.json").read_text())
        self.assertEqual(ch["added"], ["Files/Lecture 3.pdf", "Files/Past papers/Exam 2025.pdf"])
        self.assertEqual(ch["changed"], ["Assignments/Problem set 1.md", "Pages/Welcome.md"])
        self.assertEqual(ch["removed"], ["Announcements/Room change.md"])
        self.assertEqual(ch["moved"], [["Files/Slides/Lecture 2.pdf", "Files/Lecture 2 - Bonds.pdf"]])
        self.assertNotIn("Course Index.md", ch["changed"], "a new export date is not a change")
        md = (self.tmp / "now" / "CHANGES.md").read_text()
        self.assertIn("2 added · 2 changed · 1 removed · 1 moved or renamed", md)
        self.assertIn("**Files**", md)

    def test_an_older_export_works_as_the_record_too(self):
        r = diff(self.later, "--against", self.early, "-o", self.tmp / "now")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("2 added, 2 changed, 1 removed, 1 moved", r.stdout)

    def test_the_same_export_twice_is_nothing_new(self):
        again = make_zip(self.tmp, dict(EARLY, **{"Course Index.md": index("2026-12-01T00:00:00Z")}), "again.zip")
        diff(self.early, "-o", self.tmp / "first")
        diff(again, "--against", self.tmp / "first" / "source.json", "-o", self.tmp / "now")
        self.assertIn("Nothing has changed", (self.tmp / "now" / "CHANGES.md").read_text())

    def test_an_unzipped_export_lines_up_with_the_zip(self):
        folder = self.tmp / "unzipped"
        with zipfile.ZipFile(self.later) as zf:
            zf.extractall(folder)
        diff(self.later, "-o", self.tmp / "z")
        r = diff(folder, "--against", self.tmp / "z" / "source.json", "-o", self.tmp / "f")
        self.assertIn("0 added, 0 changed, 0 removed, 0 moved", r.stdout)

    def test_another_course_is_flagged(self):
        other = make_zip(self.tmp, dict(EARLY, **{"Course Index.md": index("2026-10-01", course_id=9999)}), "other.zip")
        diff(self.early, "-o", self.tmp / "first")
        r = diff(other, "--against", self.tmp / "first" / "source.json", "-o", self.tmp / "now")
        self.assertIn("different Canvas courses", r.stdout)
        self.assertTrue(json.loads((self.tmp / "now" / "changes.json").read_text()).get("other_course"))

    def test_not_an_export_says_so(self):
        f = self.tmp / "notes.txt"
        f.write_text("x")
        r = diff(f, "-o", self.tmp / "x")
        self.assertEqual(r.returncode, 2)
        self.assertIn("not a zip or a folder", r.stdout)


if __name__ == "__main__":
    unittest.main()
