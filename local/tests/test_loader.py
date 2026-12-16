"""One plan that won't load can't hide the rest (review X1-3).

A copy of src/subjects with the template as a good plan beside half-written ones: a build stopped after
writing `__init__.py` but before `questions.py`, a file cut off partway, and a SUBJECT with no plan.

    cd local && .venv/bin/python -m unittest tests/test_loader.py
"""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "src"


def copy_subjects() -> Path:
    d = Path(tempfile.mkdtemp())
    s = d / "subjects"
    s.mkdir()
    shutil.copy(SRC / "subjects" / "__init__.py", s / "__init__.py")
    shutil.copytree(SRC / "subjects" / "_lib", s / "_lib")
    shutil.copytree(SRC / "subjects" / "_template", s / "good")
    return d


def load(d: Path, only=None):
    code = ("import json, sys; sys.path.insert(0, sys.argv[1]); import subjects; "
            "only = json.loads(sys.argv[2]); "
            "print(json.dumps({'ids': [s['id'] for s in subjects.load(only)], 'skipped': subjects.SKIPPED}))")
    return subprocess.run([sys.executable, "-c", code, str(d), json.dumps(only)], capture_output=True, text=True)


class Loader(unittest.TestCase):
    def setUp(self):
        self.d = copy_subjects()
        self.addCleanup(shutil.rmtree, self.d, True)
        r = load(self.d)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.good = json.loads(r.stdout)["ids"]
        self.assertEqual(len(self.good), 1)

    def half(self, name, files):
        f = self.d / "subjects" / name
        f.mkdir()
        for k, v in files.items():
            (f / k).write_text(v)

    def test_a_missing_file_skips_only_that_plan(self):
        self.half("half", {"__init__.py": "from .questions import Q\nSUBJECT = dict(id='half', plan=[], questions=Q)\n"})
        r = load(self.d)
        self.assertEqual(r.returncode, 0, r.stderr)
        out = json.loads(r.stdout)
        self.assertEqual(out["ids"], self.good)
        self.assertIn("half", out["skipped"])
        self.assertIn("skipped half", r.stderr)

    def test_a_file_cut_short_skips_only_that_plan(self):
        self.half("cut", {"__init__.py": "SUBJECT = dict(id='cut', plan=[], questions=[dict(prompt='unterminated)]\n"})
        out = json.loads(load(self.d).stdout)
        self.assertEqual(out["ids"], self.good)
        self.assertIn("SyntaxError", out["skipped"]["cut"])

    def test_a_subject_with_no_plan_is_skipped(self):
        self.half("noplan", {"__init__.py": "SUBJECT = dict(id='noplan', questions=[])\n"})
        out = json.loads(load(self.d).stdout)
        self.assertEqual(out["ids"], self.good)
        self.assertIn("noplan", out["skipped"])

    def test_a_plan_asked_for_by_name_still_fails_loudly(self):
        self.half("half", {"__init__.py": "from .questions import Q\nSUBJECT = dict(id='half', plan=[])\n"})
        r = load(self.d, ["half"])
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("ModuleNotFoundError", r.stderr)


if __name__ == "__main__":
    unittest.main()
