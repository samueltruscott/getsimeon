"""The app's own check once a build has finished: `python -m course_context verify-plan` (review X1-1, X2-1, X3-2).

A copy of the template as a plan in src/subjects (removed after), a work folder made up for it, and the check:
the plan builds, Simeon's tests pass on it, check-plan finds nothing; the record is kept beside the plan.

    cd local && .venv/bin/python -m unittest tests/test_verify.py
"""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
ROOT = LOCAL.parent
sys.path.insert(0, str(LOCAL))

from course_context import verify  # noqa: E402
from tests.test_plancheck import ALL_CHECKED, PAPER_TEXT, work  # noqa: E402

PAPERS = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1", "marks": 6}]}]


class VerifyPlan(unittest.TestCase):
    def setUp(self):
        self.name = "_verifytest"
        self.folder = ROOT / "src" / "subjects" / self.name
        shutil.rmtree(self.folder, ignore_errors=True)
        shutil.copytree(ROOT / "src" / "subjects" / "_template", self.folder,
                        ignore=shutil.ignore_patterns("__pycache__"))
        self.addCleanup(shutil.rmtree, self.folder, True)

    def run_cli(self, w):
        r = subprocess.run([sys.executable, "-m", "course_context", "verify-plan", self.name, "--work", w],
                           capture_output=True, text=True, cwd=str(LOCAL))
        line = next(ln for ln in r.stdout.splitlines() if ln.startswith("SIMEON CHECK "))
        return r.returncode, json.loads(line[len("SIMEON CHECK "):])

    def test_a_good_plan_passes_and_its_record_is_kept(self):
        code, r = self.run_cli(work(PAPERS, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual((code, r["ok"], r["things"], r["tests"], r["built"]), (0, True, 0, "passed", True), r)
        self.assertIn("their questions in the plan: 1 of 1", r["summary"])
        kept = self.folder / "build"
        saved = json.loads((kept / "check.json").read_text())
        self.assertEqual(saved["things"], 0)
        for f in ("papers.json", "checks.json", "traces_raw.json", "check.md", "tests.txt"):
            self.assertTrue((kept / f).exists(), f)

    def test_a_plan_that_fails_simeon_s_tests_is_not_ready(self):
        with open(self.folder / "__init__.py", "a") as fh:      # two days numbered 1: builds, but the tests fail
            fh.write('\nSUBJECT["plan"] = SUBJECT["plan"][:1] + [dict(SUBJECT["plan"][0])]\n')
        code, r = self.run_cli(work(PAPERS, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual((code, r["ok"], r["tests"]), (1, False, "failed"), r)
        self.assertTrue(any("tests fail" in p for p in r["problems"]), r["problems"])
        self.assertEqual(json.loads((self.folder / "build" / "check.json").read_text())["tests"], "failed")

    def test_a_build_that_skipped_its_checks_is_not_ready(self):
        code, r = self.run_cli(tempfile.mkdtemp())             # no papers.json, no checks.json
        self.assertEqual((code, r["ok"]), (1, False))
        self.assertTrue(any("No papers.json" in p for p in r["problems"]), r["problems"])
        self.assertEqual(r["things"], len(r["problems"]))

    def test_a_plan_that_wont_build_is_not_ready(self):
        (self.folder / "questions.py").write_text("Q = [dict(prompt='cut short)]\n")
        code, r = self.run_cli(work(PAPERS, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual((code, r["ok"], r["built"]), (1, False, False), r)
        self.assertTrue(r["problems"][0].startswith("The plan doesn't build"), r["problems"])

    def test_no_node_is_a_thing_not_checked(self):
        orig = shutil.which
        verify.shutil.which = lambda n: None if n == "node" else orig(n)
        try:
            r = verify.verify(self.name, work(PAPERS, PAPER_TEXT, ALL_CHECKED))
        finally:
            verify.shutil.which = orig
        self.assertEqual((r["ok"], r["tests"]), (False, "couldn't run"))


if __name__ == "__main__":
    unittest.main()
