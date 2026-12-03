"""The engine's command line: each command reaches its own function.

    cd local && .venv/bin/python -m unittest tests/test_cli.py
"""
import ast
import json
import subprocess
import sys
import tempfile
import unittest
from collections import Counter
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(LOCAL))

from course_context import cli  # noqa: E402


class Commands(unittest.TestCase):
    def test_check_and_check_plan_are_different_functions(self):
        p = cli.build_parser()
        self.assertIs(p.parse_args(["check", "--json"]).func, cli.cmd_check)
        self.assertIs(p.parse_args(["check-plan", "x", "--work", "y"]).func, cli.cmd_check_plan)
        self.assertIsNot(cli.cmd_check, cli.cmd_check_plan)

    def test_no_function_is_defined_twice(self):
        tree = ast.parse((LOCAL / "course_context" / "cli.py").read_text(encoding="utf-8"))
        names = Counter(n.name for n in tree.body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)))
        self.assertEqual([n for n, c in names.items() if c > 1], [])

    def test_check_json_answers_with_ollama_off(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "config.yaml"
            cfg.write_text("ollama_host: http://127.0.0.1:9\n")
            r = subprocess.run([sys.executable, "-m", "course_context", "check", "--json", "-c", str(cfg),
                                "--cache", str(Path(tmp) / "cache")],
                               cwd=LOCAL, capture_output=True, text=True, timeout=60)
        out = [l for l in r.stdout.splitlines() if l.startswith("{")]
        self.assertEqual(len(out), 1, r.stdout + r.stderr)
        status = json.loads(out[0])
        self.assertIn("ok", status)
        self.assertIn("problems", status)
        self.assertFalse(status["ok"])
        self.assertEqual(r.returncode, 2)


if __name__ == "__main__":
    unittest.main()
