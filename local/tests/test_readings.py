"""The course's readings, found for a reading-heavy build: `python -m course_context readings`.

Made-up extracted notes, shaped like the `write` stage's: articles (long, with an abstract and
references), a lecture deck, a past paper and a short handout, which aren't readings.

    cd local && .venv/bin/python -m unittest tests/test_readings.py
"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(LOCAL))

import frontmatter  # noqa: E402

from course_context.readings import find_readings  # noqa: E402


def note(root: Path, source: str, words: int, article: bool, pages: int = 0):
    body = "Abstract. We study firms. Keywords: governance.\n" if article else "Some text.\n"
    per = max(1, words // max(1, pages)) if pages else words
    text = "\n".join(f"### Page {p}\n" + "word " * per for p in range(1, pages + 1)) if pages else "word " * words
    body += text + ("\nReferences\nSmith, J. (2019). Journal of Finance, vol. 3, pp. 1-20. doi:10.1/x\n" if article else "")
    post = frontmatter.Post(f"# {Path(source).stem}\n\n## Extracted content\n\n{body}",
                            type="file-extract", source=source, extract_status="ok")
    p = root / (Path(source).stem + ".md")
    p.write_text(frontmatter.dumps(post), encoding="utf-8")


class Readings(unittest.TestCase):
    def test_finds_the_articles_and_nothing_else(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            note(root, "Files/Readings/Jensen Meckling 1976.pdf", 9000, True, pages=20)
            note(root, "Files/Readings/Shleifer Vishny 1997.pdf", 7000, True, pages=16)
            note(root, "Files/Lecture 3 slides.pdf", 9000, True)            # a lecture: not a reading
            note(root, "Files/Exam 2023.pdf", 6000, True)                   # a past paper: not a reading
            note(root, "Files/Short handout.pdf", 800, True)                # too short
            note(root, "Files/Long memo.pdf", 6000, False)                  # long, but no sign of an article
            r = find_readings(root)
            self.assertEqual([a["id"] for a in r["articles"]], ["jensen-meckling-1976", "shleifer-vishny-1997"])
            self.assertEqual(r["articles"][0]["pages"], 20)
            self.assertFalse(r["heavy"])

    def test_forty_articles_is_reading_heavy_and_batched(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for i in range(40):
                note(root, f"Files/Article {i:02d}.pdf", 6000, True, pages=15)
            r = find_readings(root)
            self.assertTrue(r["heavy"])
            self.assertEqual(r["pages"], 600)
            self.assertTrue(all(len(b) * 15 <= 80 for b in r["batches"]))
            self.assertEqual(sum(len(b) for b in r["batches"]), 40)
            self.assertEqual(len({a["id"] for a in r["articles"]}), 40)

    def test_the_command_writes_its_files(self):
        with tempfile.TemporaryDirectory() as d:
            note(Path(d), "Files/Paper A.pdf", 6000, True, pages=12)
            out = subprocess.run([sys.executable, "-m", "course_context", "readings", d],
                                 cwd=LOCAL, capture_output=True, text=True)
            self.assertEqual(out.returncode, 0, out.stderr)
            self.assertIn("1 articles", out.stdout)
            self.assertEqual(json.loads((Path(d) / "readings.json").read_text())["articles"][0]["id"], "paper-a")
            self.assertTrue((Path(d) / "READINGS.md").exists())


if __name__ == "__main__":
    unittest.main()
