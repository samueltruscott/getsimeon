"""Names out (course_context.names): classmates become "a student", staff "the lecturer".

    cd local && .venv/bin/python -m unittest tests/test_names.py
"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from course_context.names import NAMES_FILE, Scrubber, load, scrub_tree  # noqa: E402
from course_context.pipeline import run_build  # noqa: E402
from course_context.config import Config  # noqa: E402


class Names(unittest.TestCase):
    def setUp(self):
        self.s = Scrubber(lecturers=["Anna Berg"], students=["Erik Lund", "Kim Ng"])

    def test_known_names(self):
        self.assertEqual(self.s("Anna Berg posted the slides."), "The lecturer posted the slides.")
        self.assertEqual(self.s("Thanks, Erik Lund!"), "Thanks, a student!")
        self.assertEqual(self.s("As Berg said in week 2"), "As the lecturer said in week 2")
        self.assertEqual(self.s("Lund, Erik replied"), "A student replied")

    def test_emails_and_profile_links(self):
        self.assertEqual(self.s("Mail anna.berg@uni.se for help"), "Mail (email removed) for help")
        self.assertIn("(profile link removed)", self.s("[Erik](https://canvas.uni.se/courses/12/users/345)"))

    def test_titles(self):
        self.assertEqual(self.s("Contact Dr Smith before Friday."), "Contact the lecturer before Friday.")
        self.assertEqual(self.s("Prof. Jansen: week 3"), "The lecturer: week 3")
        self.assertEqual(Scrubber()("Prepared by Dr. Maria Olsson"), "Prepared by the lecturer")

    def test_leaves_words_and_exam_characters(self):
        self.assertEqual(self.s("Smithson and Bergman"), "Smithson and Bergman")
        self.assertEqual(self.s("Mr Jones invests £500 at 5%."), "Mr Jones invests £500 at 5%.")
        self.assertEqual(self.s("Kim"), "Kim")   # a first name alone isn't on the list
        self.assertEqual(self.s("The Ng ratio"), "The Ng ratio")   # a student's surname alone stays

    def test_surnames_that_are_words_stay(self):
        # engine review, item 9: a lecturer called Price, Black or Berg doesn't rewrite the course's words
        text = "Price of the bond = PV of coupons. The Price–earnings ratio is 12."
        self.assertEqual(Scrubber(lecturers=["Anna Price"], corpus="the price of a bond")(text), text)
        self.assertEqual(Scrubber(lecturers=["Fischer Black"])("Use the Black-Scholes formula."), "Use the Black-Scholes formula.")
        self.assertEqual(Scrubber(lecturers=["Erik Berg"])("Berg AB reports sales of 5 000."), "Berg AB reports sales of 5 000.")
        self.assertEqual(Scrubber(lecturers=["John Taylor"])("The Taylor rule sets rates."), "The Taylor rule sets rates.")
        self.assertEqual(Scrubber(lecturers=["Merton Miller"])("Modigliani–Miller says so."), "Modigliani–Miller says so.")

    def test_a_surname_alone_still_goes_when_its_a_name(self):
        s = Scrubber(lecturers=["Anna Price"])
        self.assertEqual(s("Ask Price before Friday"), "Ask the lecturer before Friday")
        self.assertEqual(s("Price: week 3"), "The lecturer: week 3")
        self.assertEqual(s("Anna Price posted it"), "The lecturer posted it")
        word = Scrubber(lecturers=["Anna Price"], corpus="the price is right")
        self.assertEqual(word("Ask Price before Friday"), "Ask Price before Friday")
        self.assertEqual(word("Anna Price posted it"), "The lecturer posted it")     # the full name always
        self.assertEqual(word("Dr Price posted it"), "The lecturer posted it")       # and a title with it
        self.assertEqual(Scrubber(lecturers=["Anna Price"], corpus="Price said so")("Ask Price"), "Ask the lecturer")  # a capital isn't a word

    def test_tree_and_list(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / NAMES_FILE).write_text(json.dumps({"lecturers": ["Anna Berg"], "students": ["Erik Lund"]}))
            (root / "Pages").mkdir()
            (root / "Pages" / "Welcome.md").write_text("# Welcome\n\nI'm Anna Berg; Erik Lund asked a question.\n")
            lec, stu = load(root)
            self.assertEqual((lec, stu), (["Anna Berg"], ["Erik Lund"]))
            self.assertEqual(scrub_tree(root, Scrubber(lec, stu)), 1)
            self.assertFalse((root / NAMES_FILE).exists())
            text = (root / "Pages" / "Welcome.md").read_text()
            self.assertNotIn("Berg", text)
            self.assertNotIn("Lund", text)

    def test_build_takes_names_out_unless_kept(self):
        for keep in (False, True):
            with tempfile.TemporaryDirectory() as d:
                src = Path(d) / "Simeon - Course"
                (src / "Pages").mkdir(parents=True)
                (src / NAMES_FILE).write_text(json.dumps({"lecturers": ["Anna Berg"], "students": []}))
                (src / "Course Index.md").write_text("---\ntype: index\ncourse: C1\n---\n# Course\n")
                (src / "Pages" / "Intro.md").write_text("---\ntype: page\n---\n# Intro\n\nAsk Anna Berg.\n")
                out = Path(d) / "out"
                run_build(str(src), str(out), Config.load(None), ["ingest", "extract", "write"], keep_names=keep)
                vault = next(out.iterdir())
                text = (vault / "Pages" / "Intro.md").read_text()
                self.assertEqual("Anna Berg" in text, keep)
                self.assertEqual((vault / NAMES_FILE).exists(), keep)


if __name__ == "__main__":
    unittest.main()
