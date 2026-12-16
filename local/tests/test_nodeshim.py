"""Simeon's stand-in for node (tools/nodeshim), for a Mac without Node.js: the plan checker runs on
macOS's own JavaScriptCore, passes a good plan, fails a broken one with exit code 1, and a real node,
earlier on the PATH, is still the one used.

    cd local && .venv/bin/python -m unittest tests/test_nodeshim.py
"""
import os, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHIM = ROOT / "tools" / "nodeshim"
JSC = Path("/System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc")


@unittest.skipUnless(JSC.exists(), "needs macOS's JavaScriptCore")
class NodeShim(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        cls.good = cls.tmp / "good.html"
        subprocess.run([sys.executable, str(ROOT / "src" / "build_app.py"), "--subjects", "_template", "--out", str(cls.good)],
                       check=True, capture_output=True, env=dict(os.environ, SIMEON_NO_COUNT="1", SIMEON_DATA_DIR=str(cls.tmp / "data")))
        cls.bad = cls.tmp / "bad.html"
        cls.bad.write_text(cls.good.read_text(encoding="utf-8").replace('"day": 2, "core": false', '"day": 9, "core": false', 1), encoding="utf-8")
        cls.env = dict(os.environ, PATH=f"/usr/bin:/bin:{SHIM}")

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def run_checker(self, html):
        return subprocess.run(["node", "tests/test_subjects.js", str(html)], cwd=ROOT, env=self.env, capture_output=True, text=True)

    def test_it_is_the_stand_in(self):
        v = subprocess.run(["node", "--version"], env=self.env, capture_output=True, text=True)
        self.assertIn("simeon-jsc", v.stdout)

    def test_a_good_plan_passes(self):
        r = self.run_checker(self.good)
        self.assertEqual(r.returncode, 0, r.stdout[-400:])
        self.assertIn("ALL SUBJECTS VALID", r.stdout)

    def test_a_broken_plan_fails(self):
        r = self.run_checker(self.bad)
        self.assertEqual(r.returncode, 1, r.stdout[-400:])
        self.assertIn("FAILURE", r.stdout)

    def test_a_real_node_comes_first(self):
        node = shutil.which("node", path="/usr/local/bin:/opt/homebrew/bin")
        if not node:
            self.skipTest("no real node on this Mac")
        env = dict(os.environ, PATH=f"{Path(node).parent}:/usr/bin:/bin:{SHIM}")
        v = subprocess.run(["node", "--version"], env=env, capture_output=True, text=True)
        self.assertNotIn("simeon-jsc", v.stdout)


if __name__ == "__main__":
    unittest.main()
