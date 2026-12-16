"""What a course file is, from its name (course_context.kinds).

    cd local && .venv/bin/python -m unittest tests/test_kinds.py
"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from course_context.kinds import kind_of_name  # noqa: E402


class Kinds(unittest.TestCase):
    def test_not_exams(self):
        # review E-6: examples, a tentative schedule and the final lecture aren't past papers
        self.assertNotEqual(kind_of_name("Examples week 3"), "exam")
        self.assertNotEqual(kind_of_name("Worked example 5"), "exam")
        self.assertNotEqual(kind_of_name("Tentative schedule"), "exam")
        self.assertEqual(kind_of_name("Final lecture"), "lecture")

    def test_exams(self):
        for name in ("Exam 2024", "Tentamen 2023-01-12", "Omtenta HT22", "Final exam 2022", "Finals 2021",
                     "Final 2020", "Midterm", "Past paper 3", "Mock"):
            self.assertEqual(kind_of_name(name), "exam", name)
        self.assertEqual(kind_of_name("Exam 2024 - Solutions"), "solution")


if __name__ == "__main__":
    unittest.main()
