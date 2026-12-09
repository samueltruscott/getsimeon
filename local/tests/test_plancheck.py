"""A built plan against its course, before a build ends: `python -m course_context check-plan`.

The template subject, with a made-up work folder: an inventory of one past paper (papers.json), the
paper's extracted text, and checks.py's results (checks.json).

    cd local && .venv/bin/python -m unittest tests/test_plancheck.py
"""
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(LOCAL))

from course_context import plancheck  # noqa: E402

PLAN = plancheck._plan("_template")
M1 = next(q for q in PLAN["questions"] if q["id"] == "EX-M1")
NUMERIC = [q["id"] for q in PLAN["questions"] + PLAN.get("twins", []) if plancheck._numeric(q)]


def note(text, source, **meta) -> str:
    """The engine's companion note for a file, as the extract stage writes it."""
    front = {"type": "file-extract", "source": source, "extract_status": "ok", **meta}
    return "---\n" + "".join(f"{k}: {json.dumps(v)}\n" for k, v in front.items()) + "---\n\n" + text


def computed(qs=None) -> list:
    """What checks.py records (T.add) as it recomputes each answer: here, the last figure each answer shows."""
    from course_context.traces import _shown, _text
    out = []
    for q in qs or PLAN["questions"] + PLAN.get("twins", []):
        shown = _shown(_text(q.get("answer", "")))
        if shown:
            out.append({"q": q["id"], "x": shown[-1][1], "f": "", "in": []})
    return out


def work(papers, paper_text=None, checks=None, traces=None, inv_extra=None) -> str:
    d = Path(tempfile.mkdtemp())
    (d / "papers.json").write_text(json.dumps({"papers": papers, **(inv_extra or {})}))
    if paper_text is not None:
        (d / "Files").mkdir()
        (d / "Files" / "2025 exam.md").write_text(note(paper_text, "Files/2025 exam.pdf"))
    if checks is not None:
        (d / "checks.json").write_text(json.dumps(checks))
        (d / "traces_raw.json").write_text(json.dumps({"v": 1, "traces": computed() if traces is None else traces}))
    return str(d)


PAPER_TEXT = re.sub(r"<[^>]+>", " ", M1["prompt"])        # the paper, as its question was set
ALL_CHECKED = {"checked": NUMERIC, "failed": []}


class Coverage(unittest.TestCase):
    def test_every_question_in(self):
        r = plancheck.check("_template", work([{"file": "2025 exam.pdf", "label": "2025 exam",
                                                 "questions": [{"num": "Q1", "marks": 6}]}], PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertEqual((r["covered"], r["total"]), (1, 1))
        self.assertIn("1 of 1", r["summary"])

    def test_a_question_left_out_silently_is_a_problem(self):
        r = plancheck.check("_template", work([{"file": "2025 exam.pdf", "label": "2025 exam",
                                                 "questions": [{"num": "Q1"}, {"num": "Q2"}]}], PAPER_TEXT, ALL_CHECKED))
        self.assertTrue(any("question Q2 is not in the plan" in p for p in r["problems"]), r["problems"])

    def test_left_out_with_a_reason_is_fine_and_said(self):
        r = plancheck.check("_template", work([{"file": "2025 exam.pdf", "label": "2025 exam",
                                                 "questions": [{"num": "Q1"}, {"num": "Q2"}],
                                                 "left_out": [{"num": "Q2", "why": "not enough days"}]}], PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertIn("1 left out, with reasons", r["summary"])

    def test_numbers_match_however_written(self):
        self.assertTrue(plancheck._covers("1.1", "1"))
        self.assertTrue(plancheck._covers("Q1", "1a"))
        self.assertTrue(plancheck._covers("Question 2(b)", "2b"))
        self.assertFalse(plancheck._covers("1.2", "1.1"))
        self.assertFalse(plancheck._covers("11", "1"))
        # the words around a number, in three languages (review X2-5)
        self.assertTrue(plancheck._covers("Question 1 part a", "1a"))
        self.assertTrue(plancheck._covers("Section A Q1", "A1"))
        self.assertTrue(plancheck._covers("Uppgift 3", "3"))
        self.assertTrue(plancheck._covers("Opgave 3", "3"))

    def test_whole_paper_left_out_with_reasons_is_fine(self):
        paper = {"file": "2025 exam.pdf", "label": "Older paper",
                 "questions": [{"num": "1"}, {"num": "2"}],
                 "left_out": [{"num": "1", "why": "one-hour daily limit"},
                              {"num": "2", "why": "one-hour daily limit"}]}
        r = plancheck.check("_template", work([paper], PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertEqual((r["covered"], r["total"], r["left_out"]), (0, 2, 2))

    def test_whole_paper_omission_still_requires_each_reason(self):
        paper = {"file": "2025 exam.pdf", "label": "Older paper",
                 "questions": [{"num": "1"}, {"num": "2"}],
                 "left_out": [{"num": "1", "why": "one-hour daily limit"},
                              {"num": "2", "why": " "}]}
        r = plancheck.check("_template", work([paper], PAPER_TEXT, ALL_CHECKED))
        self.assertTrue(any("question 2 is not in the plan" in p for p in r["problems"]))

    def test_a_paper_whose_label_matches_nothing_says_so(self):
        r = plancheck.check("_template", work([{"file": "x.pdf", "label": "Main exam 2019",
                                                 "questions": [{"num": "1"}]}], None, ALL_CHECKED))
        self.assertTrue(any("no question in the plan has this year label" in p for p in r["problems"]))

    def test_no_inventory_is_a_problem(self):
        d = Path(tempfile.mkdtemp())
        (d / "checks.json").write_text(json.dumps(ALL_CHECKED))
        r = plancheck.check("_template", str(d))
        self.assertTrue(any("No papers.json" in p for p in r["problems"]))


class Holding(unittest.TestCase):
    """A plan question covers only what it holds (review X2-5, E-4)."""

    def check_with(self, qs, papers, update=False):
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(PLAN, questions=qs, twins=[])
        try:
            return plancheck.check("_template", work(papers, PAPER_TEXT, {"checked": [q["id"] for q in qs], "failed": []},
                                                     traces=computed(qs)), update=update)
        finally:
            plancheck._plan = orig

    def paper(self, nums, marks=None):
        return [{"file": "2025 exam.pdf", "label": "2025 exam",
                 "questions": [dict(num=n, **({"marks": marks[i]} if marks else {})) for i, n in enumerate(nums)]}]

    def test_q1_doesnt_cover_1a_to_1d_on_six_marks_of_thirty(self):
        r = self.check_with([M1], self.paper(["1a", "1b", "1c", "1d"], [6, 8, 8, 8]))
        self.assertEqual(r["covered"], 0)
        self.assertTrue(any("question 1b is not in the plan" in p for p in r["problems"]), r["problems"])
        self.assertTrue(any("carry 30 marks" in p for p in r["problems"]), r["problems"])

    def test_q1_covers_its_parts_when_its_marks_add_up(self):
        r = self.check_with([M1], self.paper(["1a", "1b"], [3, 3]))
        self.assertEqual((r["covered"], r["total"]), (2, 2))
        self.assertEqual(r["problems"], [])

    def test_with_no_marks_the_prompt_names_each_part(self):
        q = dict(M1, prompt=M1["prompt"] + " (a) first (b) second")
        q.pop("marks")
        r = self.check_with([q], self.paper(["1a", "1b", "1c"]))
        self.assertEqual(r["covered"], 2)
        self.assertTrue(any("question 1c is not in the plan" in p for p in r["problems"]), r["problems"])

    def test_one_part_doesnt_cover_the_paper_s_whole_question(self):
        r = self.check_with([dict(M1, num="1a", marks=3)], self.paper(["1"], [6]))
        self.assertEqual(r["covered"], 0)

    def test_a_question_the_paper_doesnt_have_is_a_problem(self):
        r = self.check_with([M1, dict(M1, id="EX-M9", num="Q9")], self.paper(["Q1"], [6]))
        self.assertTrue(any("EX-M9" in p and "isn't a question of that paper" in p for p in r["problems"]), r["problems"])

    def test_a_paper_with_no_questions_is_a_problem(self):
        r = self.check_with([M1], [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": []}])
        self.assertTrue(any("lists no questions" in p for p in r["problems"]), r["problems"])


class Papers(unittest.TestCase):
    """The past papers are counted from the export, not taken from papers.json (review X2-2)."""

    def test_an_empty_inventory_is_a_problem(self):
        r = plancheck.check("_template", work([], None, ALL_CHECKED))
        self.assertTrue(any("lists no past papers" in p for p in r["problems"]), r["problems"])

    def test_no_papers_with_a_reason_is_fine(self):
        d = Path(tempfile.mkdtemp())
        (d / "papers.json").write_text(json.dumps({"papers": [], "no_papers": "the course has a project, not an exam"}))
        (d / "checks.json").write_text(json.dumps(ALL_CHECKED))
        (d / "traces_raw.json").write_text(json.dumps({"traces": computed()}))
        self.assertFalse(any("past paper" in p for p in plancheck.check("_template", str(d))["problems"]))

    def test_an_empty_update_inventory_is_fine(self):
        r = plancheck.check("_template", work([], PAPER_TEXT, dict(ALL_CHECKED, new=NUMERIC)), update=True)
        self.assertFalse(any("lists no past papers" in p for p in r["problems"]), r["problems"])

    def test_a_paper_in_the_export_s_course_json_is_a_problem(self):
        exp = Path(tempfile.mkdtemp())
        (exp / "course.json").write_text(json.dumps({"files": [{"path": "Files/2024 resit.pdf", "kind": "exam"}]}))
        r = plancheck.check("_template", work([], None, ALL_CHECKED), export=str(exp))
        self.assertTrue(r["problems"][0].startswith("2024 resit.pdf looks like a past paper"), r["problems"])
        self.assertEqual(r["found"], 1)

    def test_a_paper_named_like_one_in_the_export_s_record_counts_too(self):
        d = work([], None, ALL_CHECKED)
        (Path(d) / "source").mkdir()
        (Path(d) / "source" / "source.json").write_text(json.dumps({"files": {"Files/Tentamen 2023.pdf": {},
                                                                              "Files/Tentamen 2023 facit.pdf": {},
                                                                              "Files/Lecture 1.pdf": {}}}))
        r = plancheck.check("_template", d)
        self.assertEqual(r["unlisted"], 1, r["problems"])
        self.assertIn("Tentamen 2023.pdf", r["problems"][0])

    def test_set_aside_with_a_reason_is_fine(self):
        exp = Path(tempfile.mkdtemp())
        (exp / "course.json").write_text(json.dumps({"files": [{"path": "Files/2025 exam.pdf", "kind": "exam"},
                                                               {"path": "Files/Exam rules.pdf", "kind": "exam"}]}))
        papers = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1", "marks": 6}]}]
        d = work(papers, PAPER_TEXT, ALL_CHECKED, inv_extra={"not_papers": [{"file": "Exam rules.pdf", "why": "the rules"}]})
        self.assertEqual(plancheck.check("_template", d, export=str(exp))["problems"], [])
        d = work(papers, PAPER_TEXT, ALL_CHECKED, inv_extra={"not_papers": [{"file": "Exam rules.pdf", "why": ""}]})
        self.assertEqual(plancheck.check("_template", d, export=str(exp))["unlisted"], 1)


class Checks(unittest.TestCase):
    paper = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1"}]}]

    def test_the_template_has_answers_with_working(self):
        self.assertIn("EX-1", NUMERIC)

    def test_unchecked_answers_are_a_problem(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, {"checked": [], "failed": []}))
        self.assertTrue(any("aren't checked by checks.py" in p for p in r["problems"]), r["problems"])

    def test_a_failed_check_is_a_problem(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, {"checked": NUMERIC[1:], "failed": NUMERIC[:1]}))
        self.assertTrue(any("don't match" in p for p in r["problems"]))

    def test_an_update_answers_only_for_its_new_questions(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, {"checked": ["EX-M1"], "failed": [], "new": ["EX-M1"]}),
                            update=True)
        self.assertEqual(r["problems"], [])
        self.assertIn("1 of 1", r["summary"].split("computation:")[1])

    def test_new_in_a_build_turns_nothing_off(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, {"checked": [], "failed": [], "new": []}), update=False)
        self.assertTrue(any("only for an update" in p for p in r["problems"]), r["problems"])
        self.assertTrue(any("aren't checked by checks.py" in p for p in r["problems"]), r["problems"])

    def test_checked_with_nothing_computed_is_a_problem(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED, traces=[]))
        self.assertTrue(any("no figure checks.py recorded" in p for p in r["problems"]), r["problems"])
        self.assertIn(f"0 of {len(NUMERIC)}", r["summary"])

    def test_an_answer_changed_after_its_check_is_a_problem(self):
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(PLAN, questions=[dict(q, answer="The present value is €912.40.") if q["id"] == "EX-M1"
                                                          else q for q in PLAN["questions"]])
        try:
            r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        finally:
            plancheck._plan = orig
        self.assertTrue(any("no figure checks.py recorded" in p and "EX-M1" in p for p in r["problems"]), r["problems"])

    def test_an_id_that_isnt_a_question_is_a_problem(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, {"checked": NUMERIC + ["NOPE-1"], "failed": []}))
        self.assertTrue(any("NOPE-1" in p for p in r["problems"]), r["problems"])

    def test_what_is_taken_on_trust_is_said(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        self.assertTrue(any("doesn't run it" in t for t in r["trust"]), r["trust"])

    def test_answers_written_every_way_are_held_to_checks(self):
        for a in ["PV = €863.84", "NPV = £1 200", "NPV ≈ 1 234", "the present value is €912.40", "NPV = –200",
                  "ROE ≈ 12.5%", "<table class='dt'><tr><td>Cash</td><td>5 000</td></tr></table>", "rate = .05"]:
            self.assertTrue(plancheck._numeric({"prompt": "Work it out.", "answer": a}), a)
        self.assertFalse(plancheck._numeric({"prompt": "Explain.", "answer": "Because demand falls."}))

    def test_no_figures_with_a_reason_sets_an_answer_aside(self):
        checks = {"checked": [x for x in NUMERIC if x != "EX-2"], "failed": [],
                  "no_figures": [{"id": "EX-2", "why": "its figures are the question's own"}]}
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, checks))
        self.assertFalse(any("EX-2" in p for p in r["problems"]), r["problems"])

    def test_no_checks_at_all_is_a_problem(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, None))
        self.assertTrue(any("No checks.json" in p for p in r["problems"]))


class Figures(unittest.TestCase):
    paper = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1"}]}]

    def test_figures_as_set(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["look"], [])

    def test_a_figure_not_in_the_paper_is_a_problem(self):
        figs = sorted(plancheck._figures(M1["prompt"]))
        self.assertTrue(figs, "the template's 2025 exam question should have a figure in it")
        changed = re.sub(r"(?<![\d.,])" + re.escape(figs[0]) + r"(?![\d])", "", PAPER_TEXT)
        r = plancheck.check("_template", work(self.paper, changed, ALL_CHECKED))
        self.assertTrue(any("EX-M1" in x and "not in the paper" in x for x in r["problems"]), r["problems"])

    def test_pictured_sets_it_aside_and_says_so(self):
        figs = sorted(plancheck._figures(M1["prompt"]))
        changed = re.sub(r"(?<![\d.,])" + re.escape(figs[0]) + r"(?![\d])", "", PAPER_TEXT)
        paper = [dict(self.paper[0], pictured=["Q1"])]
        r = plancheck.check("_template", work(paper, changed, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertTrue(any("EX-M1" in t and "picture" in t for t in r["trust"]), r["trust"])

    def test_small_figures_that_matter_are_compared(self):
        self.assertEqual(plancheck._figures("at 4% for 5 years"), {"4", "5"})
        self.assertEqual(plancheck._figures("€50"), {"50"})
        self.assertEqual(plancheck._figures("€2 050 in 2024"), {"2050"})      # an amount, not a year
        self.assertEqual(plancheck._figures("0,125"), {"0.125"})               # a Swedish decimal
        self.assertEqual(plancheck._figures("1.000.000"), {"1000000"})         # Dutch thousands

    def test_an_unreadable_paper_is_a_problem(self):
        r = plancheck.check("_template", work(self.paper, None, ALL_CHECKED))
        self.assertTrue(any("couldn't read" in p for p in r["problems"]), r["problems"])

    def test_a_figure_from_its_own_answer_may_give_it_away(self):
        ans = sorted(plancheck._results(M1["answer"]) - plancheck._figures(M1["prompt"]))
        self.assertTrue(ans, "the template's 2025 exam answer should work out a figure")
        plan = dict(PLAN)
        q = dict(M1, prompt=M1["prompt"] + f" The total is {ans[0]}.")
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(plan, questions=[q if x["id"] == "EX-M1" else x for x in plan["questions"]])
        try:
            r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        finally:
            plancheck._plan = orig
        self.assertTrue(r["problems"] and "gives its answer away" in r["problems"][0], r["problems"])

    def test_only_a_worked_out_figure_counts(self):
        self.assertEqual(plancheck._results("<div class='eq'>D = 1 147 + 13 328 = 14 475\nSales = 4 678.9</div>"), {"14475"})

    def test_figures_are_read_however_written(self):
        self.assertEqual(plancheck._figures("10 889 and 10,889 and 10889"), {"10889"})
        self.assertEqual(plancheck._figures("1.050 in 2024"), {"1.05"})


class Kinds(unittest.TestCase):
    """Every past-paper question has a kind: What this exam rewards is worked out from them."""
    paper = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1", "marks": 6, "verb": "calculate"}]}]

    def check_with(self, qs, checks=ALL_CHECKED, update=None):
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(PLAN, questions=qs)
        try:
            return plancheck.check("_template", work(self.paper, PAPER_TEXT, checks), update=update)
        finally:
            plancheck._plan = orig

    def test_the_template_has_them(self):
        r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertEqual((r["kinds"], r["kinds_of"]), (1, 1))
        self.assertIn("past-paper questions with a kind: 1 of 1", r["summary"])
        self.assertIn("twins (same idea, new numbers): 1", r["summary"])

    def test_a_past_paper_question_without_one_is_a_problem(self):
        qs = [dict(x) for x in PLAN["questions"]]
        for q in qs:
            if q["id"] == "EX-M1":
                q.pop("kind", None)
        r = self.check_with(qs)
        self.assertTrue(any("have no kind" in p and "EX-M1" in p for p in r["problems"]), r["problems"])

    def test_a_kind_it_doesnt_know_is_one_too(self):
        qs = [dict(x, kind="analyse") if x["id"] == "EX-M1" else x for x in PLAN["questions"]]
        self.assertTrue(any("have no kind" in p for p in self.check_with(qs)["problems"]))

    def test_practice_questions_arent_held_to_it(self):
        qs = [dict(x) for x in PLAN["questions"]]
        for q in qs:
            if q["year"] == "Practice":
                q.pop("kind", None)
        self.assertEqual(self.check_with(qs)["problems"], [])

    def test_an_update_holds_only_its_new_questions(self):
        qs = [dict(x) for x in PLAN["questions"]]
        for q in qs:
            if q["id"] == "EX-M1":
                q.pop("kind", None)
        r = self.check_with(qs, dict(ALL_CHECKED, new=["EX-1"]), update=True)
        self.assertFalse(any("have no kind" in p for p in r["problems"]), r["problems"])


class Twins(unittest.TestCase):
    """Same idea, new numbers: a twin names a real question, an apply, explain or compare one, and is checked."""
    paper = Kinds.paper

    def check_with(self, twins, checks=ALL_CHECKED):
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(PLAN, twins=twins)
        try:
            return plancheck.check("_template", work(self.paper, PAPER_TEXT, checks))
        finally:
            plancheck._plan = orig

    def test_the_loader_keeps_the_templates_apart(self):
        self.assertEqual([t["id"] for t in PLAN.get("twins", [])], ["EX-1v"])
        self.assertFalse(any(q["id"] == "EX-1v" for q in PLAN["questions"]))

    def test_a_twin_of_nothing_is_a_problem(self):
        r = self.check_with([dict(PLAN["twins"][0], twin="NOPE")])
        self.assertTrue(any("isn't a question of the plan" in p for p in r["problems"]), r["problems"])

    def test_a_twin_of_a_recall_question_is_a_problem(self):
        orig = plancheck._plan
        plancheck._plan = lambda s: dict(PLAN, questions=[dict(q, kind="recall") if q["id"] == "EX-1" else q for q in PLAN["questions"]])
        try:
            r = plancheck.check("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED))
        finally:
            plancheck._plan = orig
        self.assertTrue(any("twins are for apply" in p for p in r["problems"]), r["problems"])

    def test_an_unchecked_twin_is_a_problem(self):
        r = self.check_with(PLAN["twins"], {"checked": [x for x in NUMERIC if x != "EX-1v"], "failed": []})
        self.assertTrue(any("EX-1v" in p and "aren't checked" in p for p in r["problems"]), r["problems"])


class FindingThePaper(unittest.TestCase):
    """The paper's own text is found by its name as written, from the engine's own note (engine review, item 5)."""

    def pdf(self, path: Path, text: str):
        import fitz
        doc = fitz.open()
        doc.new_page().insert_text((72, 72), text)
        path.parent.mkdir(parents=True, exist_ok=True)
        doc.save(path)

    def test_brackets_in_a_name_are_letters(self):
        d = Path(tempfile.mkdtemp())
        (d / "Files").mkdir()
        (d / "Files" / "Exam [2023] retake.md").write_text(note("Figure 12345", "Files/Exam [2023] retake.pdf"))
        self.pdf(d / "Files" / "Exam [2023] retake.pdf", "Figure 12345")
        self.assertIn("12345", plancheck._paper_text(d, "Exam [2023] retake.pdf"))
        (d / "Files" / "Exam [2023] retake.md").unlink()
        self.assertIn("12345", plancheck._paper_text(d, "Exam [2023] retake.pdf"))

    def test_a_page_with_the_same_name_is_ignored(self):
        d = Path(tempfile.mkdtemp())
        (d / "Pages").mkdir()
        (d / "Pages" / "2024 exam.md").write_text("---\ntype: page\n---\n\nPage text 55555\n")
        self.pdf(d / "Files" / "2024 exam.pdf", "Paper text 77777")
        text = plancheck._paper_text(d, "2024 exam.pdf")
        self.assertIn("77777", text)
        self.assertNotIn("55555", text)

    def test_a_truncated_note_falls_back_to_the_pdf(self):
        d = Path(tempfile.mkdtemp())
        (d / "Files").mkdir()
        (d / "Files" / "2024 exam.md").write_text(note("first half 11111", "Files/2024 exam.pdf", truncated=True))
        self.pdf(d / "Files" / "2024 exam.pdf", "first half 11111 second half 99999")
        self.assertIn("99999", plancheck._paper_text(d, "2024 exam.pdf"))
        (d / "Files" / "2024 exam.pdf").unlink()             # no PDF: the part there is beats nothing
        self.assertIn("11111", plancheck._paper_text(d, "2024 exam.pdf"))


class UnlistedAndMarks(unittest.TestCase):
    """A past paper the inventory missed is a problem, and so are marks short of the paper's (review X2-2, X2-5)."""

    PAPERS = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1", "marks": M1.get("marks")}]}]

    def course_json(self, d, files):
        (Path(d) / "export").mkdir()
        (Path(d) / "export" / "course.json").write_text(json.dumps({"files": files}))

    def test_an_exam_not_in_papers_json_is_a_problem_first(self):
        d = work(self.PAPERS, PAPER_TEXT, ALL_CHECKED)
        self.course_json(d, [{"path": "Files/2025 exam.pdf", "kind": "exam"},
                             {"path": "Files/BE302 Main exam 2024.pdf", "kind": "exam"},
                             {"path": "Files/Copy of 2024.pdf", "kind": "exam", "duplicate_of": "Files/BE302 Main exam 2024.pdf"},
                             {"path": "Files/Old 2024.pdf", "kind": "exam", "older_version_of": "x"},
                             {"path": "Files/Lecture 1.pdf", "kind": "lecture"}])
        r = plancheck.check("_template", d)
        self.assertEqual(len(r["problems"]), 1, r["problems"])
        self.assertTrue(r["problems"][0].startswith("BE302 Main exam 2024.pdf looks like a past paper"), r["problems"])
        self.assertEqual(r["unlisted"], 1)
        self.assertIn("1 not in the inventory", r["summary"])

    def test_no_course_json_no_line(self):
        r = plancheck.check("_template", work(self.PAPERS, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual((r["unlisted"], r["marks_off"]), (0, 0))
        self.assertNotIn("inventory", r["summary"])
        self.assertEqual(r["problems"], [])

    def test_an_update_looks_only_at_added_and_changed(self):
        checks = dict(ALL_CHECKED, new=[])
        d = work(self.PAPERS, PAPER_TEXT, checks)
        self.course_json(d, [{"path": "Files/Old exam 2019.pdf", "kind": "exam"},
                             {"path": "Files/New exam 2026.pdf", "kind": "exam"}])
        self.assertEqual(plancheck.check("_template", d, update=True)["unlisted"], 0)      # no changes.json: skipped
        (Path(d) / "changes").mkdir()
        (Path(d) / "changes" / "changes.json").write_text(json.dumps({"added": ["Files/New exam 2026.pdf"], "changed": []}))
        r = plancheck.check("_template", d, update=True)
        self.assertEqual(r["unlisted"], 1)
        self.assertIn("New exam 2026.pdf", r["problems"][0])

    def test_marks_short_of_the_paper_s_are_a_problem(self):
        papers = [{"file": "2025 exam.pdf", "label": "2025 exam",
                   "questions": [{"num": "Q1", "marks": M1["marks"] + 6}]}]
        r = plancheck.check("_template", work(papers, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["marks_off"], 1)
        self.assertIn(f"carry {M1['marks'] + 6} marks in papers.json", " ".join(r["problems"]))
        self.assertIn("1 papers whose marks don't add up", r["summary"])

    def test_marks_above_the_paper_s_are_to_look_at(self):
        papers = [{"file": "2025 exam.pdf", "label": "2025 exam",
                   "questions": [{"num": "Q1", "marks": M1["marks"] - 1}]}]
        r = plancheck.check("_template", work(papers, PAPER_TEXT, ALL_CHECKED))
        self.assertEqual(r["problems"], [])
        self.assertIn("the plan's carry", " ".join(r["look"]))

    def test_marks_left_out_are_taken_off(self):
        papers = [{"file": "2025 exam.pdf", "label": "2025 exam",
                   "questions": [{"num": "Q1", "marks": M1["marks"]}, {"num": "Q2", "marks": 20}],
                   "left_out": [{"num": "Q2", "why": "not on this year's syllabus"}]}]
        self.assertEqual(plancheck.check("_template", work(papers, PAPER_TEXT, ALL_CHECKED))["marks_off"], 0)

    def test_a_paper_with_a_missing_mark_is_skipped(self):
        papers = [{"file": "2025 exam.pdf", "label": "2025 exam",
                   "questions": [{"num": "Q1", "marks": None}, {"num": "Q2", "marks": 20}],
                   "left_out": [{"num": "Q2", "why": "x"}]}]
        self.assertEqual(plancheck.check("_template", work(papers, PAPER_TEXT, ALL_CHECKED))["marks_off"], 0)


class ExitCodes(unittest.TestCase):
    """A crash and "problems found" are told apart (review E-17): 0 nothing to fix, 1 problems, 2 couldn't check."""
    paper = [{"file": "2025 exam.pdf", "label": "2025 exam", "questions": [{"num": "Q1", "marks": 6}]}]

    def test_nothing_to_fix_problems_and_couldnt_check(self):
        self.assertEqual(plancheck.run("_template", work(self.paper, PAPER_TEXT, ALL_CHECKED)), 0)
        self.assertEqual(plancheck.run("_template", work(self.paper, PAPER_TEXT, {"checked": [], "failed": []})), 1)
        d = work(self.paper, PAPER_TEXT, ALL_CHECKED)
        (Path(d) / "papers.json").write_text("{not json")
        self.assertEqual(plancheck.run("_template", d), 2)
        self.assertIn("Couldn't check", (Path(d) / "check.md").read_text())
        self.assertEqual(plancheck.run("no-such-plan-here", work(self.paper, PAPER_TEXT, ALL_CHECKED)), 2)


if __name__ == "__main__":
    unittest.main()
