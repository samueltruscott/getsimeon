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

    def test_journal_entries_are_not_doctors(self):
        # review E-1: "Dr"/"Cr" in bookkeeping are debit and credit, never a title
        s = Scrubber()
        for text in ["Dr Cash 500\nCr Sales 500", "Dr Accounts Receivable 1 000", "Dr Inventory  Cr Bank",
                     "Dr Cost of Sales 300", "Dr Motor vehicles 500", "Dr Wages £1,200.50",
                     "Dr Inventory\n    Cr Bank", "Journal: Dr Bank 200, Cr Capital 200"]:
            self.assertEqual(s(text), text)
        self.assertEqual(self.s("Dr Cash 500\nCr Sales 500 (Erik Lund's answer)"), "Dr Cash 500\nCr Sales 500 (a student's answer)")
        # a doctor is still a doctor
        self.assertEqual(s("Contact Dr Smith, room 204"), "Contact the lecturer, room 204")
        self.assertEqual(s("Dr Smith wrote 3 papers"), "The lecturer wrote 3 papers")
        # a lecturer on the list still goes, even in a ledger
        self.assertEqual(Scrubber(lecturers=["Anna Price"])("Dr Price set it. Dr Cash 5 Cr Bank 5"),
                         "The lecturer set it. Dr Cash 5 Cr Bank 5")

    def test_case_line_breaks_and_accents(self):
        # review E-5: names get through on capitals, a line break, two spaces, decomposed accents
        import unicodedata
        s = Scrubber(students=["Erik Lund", "José García"])
        self.assertEqual(s("erik lund asked"), "A student asked")
        self.assertEqual(s("ERIK LUND"), "A student")
        self.assertEqual(s("Erik\nLund wrote"), "A student wrote")
        self.assertEqual(s("Erik  Lund"), "A student")
        self.assertEqual(s(unicodedata.normalize("NFD", "José García said")), "A student said")
        self.assertEqual(s("Lund,\nErik"), "A student")

    def test_one_word_names_that_are_words(self):
        # review E-5: a one-word Canvas name that's also a word or a month stays a word
        s = Scrubber(students=["May", "Grace"])
        self.assertEqual(s("The May 2024 exam"), "The May 2024 exam")
        self.assertEqual(s("Grace period of 30 days"), "Grace period of 30 days")
        self.assertEqual(Scrubber(students=["Kimberly"])("Kimberly said"), "A student said")
        self.assertEqual(Scrubber(students=["Kimberly"], corpus="the kimberly process")("Kimberly said"), "Kimberly said")

    def test_links_to_files_keep_working(self):
        # review E-9: the files keep their names, so a link's target and a note's source: aren't rewritten
        text = ("---\nsource: Files/Anna Berg – Lecture 3.pdf\n---\n# Anna Berg – Lecture 3\n\n"
                "**Original file:** [[Anna Berg – Lecture 3.pdf]] and [[Files/Anna Berg – Lecture 3|Anna Berg's slides]]\n")
        out = self.s(text)
        self.assertIn("source: Files/Anna Berg – Lecture 3.pdf", out)
        self.assertIn("[[Anna Berg – Lecture 3.pdf]]", out)
        self.assertIn("[[Files/Anna Berg – Lecture 3|the lecturer's slides]]", out)
        self.assertIn("# The lecturer – Lecture 3", out)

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
