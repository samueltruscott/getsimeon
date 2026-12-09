"""Where a model answer's numbers come from (course_context.traces): kept only when they match the plan.

    cd local && .venv/bin/python -m unittest tests/test_traces.py
"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from course_context.traces import Traces, build, keep, norm  # noqa: E402

PLAN = {"questions": [
    {"id": "Q1", "prompt": "<p>EBIE is 5 567 and capital employed (CE) is 47 418.</p><table><tr><td>Debt</td><td>26,812</td></tr></table>",
     "answer": "<div class='eq'>ROCE = 5 567 / 47 418 = 11.7%</div><p>Debt is 26 812.</p>"},
    {"id": "Q2", "prompt": "<p>Sales 1 200, costs 900.</p>", "answer": "<p>Margin = 300 / 1 200 = 0.25, so 25%.</p>"},
]}


class Traces_(unittest.TestCase):
    def test_numbers_compare_as_the_page_does(self):
        self.assertEqual(norm("47 418"), "47418")
        self.assertEqual(norm("47,418"), "47418")
        self.assertEqual(norm("0,5"), "0.5")
        self.assertEqual(norm("11.70"), "11.7")
        self.assertEqual(norm("−5"), "-5")
        # E-11: a decimal comma after a leading 0, and both marks (the last is the decimal point)
        self.assertEqual(norm("0,125"), "0.125")
        self.assertEqual(norm("1.234,56"), "1234.56")
        self.assertEqual(norm("1,234.56"), "1234.56")

    def raw(self, *adds):
        with tempfile.TemporaryDirectory() as d:
            t = Traces(d)
            for a in adds:
                t.add(*a[:4], **({"source": a[4]} if len(a) > 4 else {}))
            t.save()
            return json.loads((Path(d) / "traces_raw.json").read_text())["traces"]

    def test_a_figure_the_answer_shows_is_kept_to_its_rounding(self):
        out, n = build(PLAN, self.raw(("Q1", 5567 / 47418 * 100, "EBIE ÷ CE × 100", {"EBIE": 5567, "CE": 47418}, "Formula sheet: ROCE")))
        self.assertEqual(n["kept"], 1)
        t = out["Q1"][0]
        self.assertEqual(t["v"], "11.7")
        self.assertEqual(t["src"], "Formula sheet: ROCE")
        self.assertEqual([(i["k"], i["v"], i["on"]) for i in t["in"]], [("EBIE", "5567", True), ("CE", "47418", True)])

    def test_a_ratio_shown_as_a_percentage(self):
        out, _ = build(PLAN, self.raw(("Q2", 300 / 1200, "profit ÷ sales", {"profit": 300, "sales": 1200})))
        self.assertIn(out["Q2"][0]["v"], ("0.25", "25"))

    def test_a_value_isnt_found_as_an_unrelated_figure(self):
        # review E-12: 0.5 isn't "50" unless a % follows it; an exact match wins over a rounded one
        from course_context.traces import _find, _shown
        self.assertIsNone(_find(0.5, _shown("The cost is 50 and 500 units")))
        self.assertEqual(_find(0.5, _shown("The margin is 50% of sales")), "50")
        self.assertEqual(_find(11.68, _shown("about 11.7, exactly 11.68")), "11.68")

    def test_a_figure_the_answer_doesnt_show_is_dropped(self):
        out, n = build(PLAN, self.raw(("Q1", 12.4, "something else", {"EBIE": 5567})))
        self.assertEqual(n["dropped"], 1)
        self.assertNotIn("Q1", out)

    def test_an_input_shown_nowhere_is_named_but_not_lit(self):
        out, _ = build(PLAN, self.raw(("Q1", 26812, "pensions + loans", {"pensions": 10000, "loans": 16812})))
        self.assertEqual([i["on"] for i in out["Q1"][0]["in"]], [False, False])

    def test_a_question_not_in_the_plan_is_left_out(self):
        out, n = build(PLAN, self.raw(("Q9", 11.7, "x", {})))
        self.assertEqual((out, n["unknown"]), ({}, 1))

    def test_an_update_keeps_the_others_while_their_figures_are_still_there(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "traces.json"
            f.write_text(json.dumps({"v": 1, "questions": {
                "Q1": [{"v": "11.7", "f": "EBIE ÷ CE × 100", "in": []}, {"v": "99.9", "f": "gone", "in": []}],
                "Q2": [{"v": "25", "f": "old", "in": []}]}}))
            kept = keep(f, PLAN, skip={"Q2"})
            self.assertEqual(list(kept), ["Q1"])                     # Q2 recorded again: not kept from before
            self.assertEqual([t["v"] for t in kept["Q1"]], ["11.7"])  # 99.9 isn't in the answer any more


if __name__ == "__main__":
    unittest.main()
