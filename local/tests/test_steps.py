"""A plan built in small checked steps, for a model on the student's own computer: `course_context build-steps`.

A small made-up course (two past papers, a solution, a lecture), built against stand-in models (stand_in_steps.py),
never a real one: one that answers every job well, one that answers badly every time, one that dies partway (and the
build carried on from where it stopped), and a fake Ollama with a small context, which every job's prompt fits and the
old single prompt doesn't. Then the rules: each step's rules come from build-subject's SKILL.md, and a model's
arithmetic is worked out, never run.

    cd local && .venv/bin/python -m unittest tests/test_steps.py
"""
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import zipfile
from pathlib import Path

LOCAL = Path(__file__).resolve().parent.parent
ROOT = LOCAL.parent
sys.path.insert(0, str(LOCAL))
sys.path.insert(0, str(LOCAL / "tests"))

from course_context import arith, plancheck, stepprompts, steps  # noqa: E402
import stand_in_steps  # noqa: E402

STAND_IN = str(LOCAL / "tests" / "stand_in_steps.py")
FILES = {
    "Files/Exam 2024.pdf": "Final exam 2024\n\nQuestion 1 (4 marks)\nWhat is €1,000 received in 3 years worth today, at 5% "
                           "a year?\n\nQuestion 2\n(a) Explain why money today is worth more than money later. (3 marks)\n"
                           "(b) Calculate the present value of €2,500 received in 4 years, at 3% a year. (4 marks)\n",
    "Files/Exam 2025.pdf": "Final exam 2025\n\nQuestion 1 (6 marks)\nYou receive €200 a year for 5 years, the first payment "
                           "in one year. At 4% a year, what is that worth today?\n",
    "Files/Exam 2025 Solution.pdf": "Solutions 2025\n\nQuestion 1\nPV = 200/0.04 x (1 - 1/1.04^5) = 890.36\n",
    "Files/Lecture 1.pdf": "Lecture 1: Present value. A euro today beats a euro tomorrow.\n",
}


def make_export(where: Path, files: dict | None = None) -> Path:
    files = FILES if files is None else files
    import fitz
    root = "Simeon - BE999 Test Course"

    def pdf(text):
        d = fitz.open()
        d.new_page().insert_textbox(fitz.Rect(50, 50, 550, 800), text, fontsize=10)
        return d.tobytes()
    kind = lambda k: "solutions" if "Solution" in k else "exam" if "Exam" in k else "lecture"  # noqa: E731
    course = {"v": 1, "course": {"name": "BE999 Test Course", "code": "BE999"},
              "modules": [{"position": 1, "name": "Present value"}, {"position": 2, "name": "Annuities"}],
              "files": [{"name": Path(k).name, "path": k, "kind": kind(k)} for k in files],
              "solution_pairs": [{"kind": "exam", "file": "Files/Exam 2025.pdf", "solutions": "Files/Exam 2025 Solution.pdf"}]}
    z = where / f"{root}.zip"
    with zipfile.ZipFile(z, "w") as zf:
        zf.writestr(f"{root}/Course Index.md", "# BE999 Test Course\n")
        zf.writestr(f"{root}/course.json", json.dumps(course))
        for k, t in files.items():
            zf.writestr(f"{root}/{k}", pdf(t))
    return z


class Course(unittest.TestCase):
    """Each test: a fresh export, work folder and plan folder (src/subjects/_steptest_<n>, which the loader skips)."""
    n = 0

    def setUp(self):
        Course.n += 1
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.export = make_export(self.tmp)
        self.work = self.tmp / "work"
        self.folder = f"_steptest_{os.getpid()}_{Course.n}"
        self.addCleanup(shutil.rmtree, ROOT / "src" / "subjects" / self.folder, True)
        self.log = self.tmp / "calls.log"

    def build(self, mode="good", *extra, runner=None, env=None):
        args = [sys.executable, "-m", "course_context", "build-steps", str(self.export), "--work", str(self.work),
                "--id", "steptest", "--folder", self.folder, "-o", str(self.tmp / "report.txt"), *extra]
        args += runner or ["--runner", "command", "--argv", json.dumps([sys.executable, STAND_IN])]
        e = {**os.environ, "STAND_IN_MODE": mode, "STAND_IN_LOG": str(self.log), **(env or {})}
        return subprocess.run(args, cwd=str(LOCAL), capture_output=True, text=True, env=e, timeout=600)

    def calls(self):
        return [json.loads(x) for x in self.log.read_text().splitlines()] if self.log.exists() else []

    def verify(self):
        r = subprocess.run([sys.executable, "-m", "course_context", "verify-plan", self.folder, "--work", str(self.work),
                            "--export", str(self.export)], cwd=str(LOCAL), capture_output=True, text=True)
        line = next(ln for ln in r.stdout.splitlines() if ln.startswith("SIMEON CHECK "))
        return json.loads(line[len("SIMEON CHECK "):])

    def plan(self):
        return plancheck._plan(self.folder)


class GoodModel(Course):
    def test_a_good_model_builds_a_whole_checked_plan(self):
        r = self.build("good")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        steps_seen = [int(ln.split()[2].split("/")[0]) for ln in r.stdout.splitlines() if ln.startswith("SIMEON STEP ")]
        self.assertEqual(sorted(set(steps_seen)), list(range(1, 9)))
        self.assertEqual(steps_seen, sorted(steps_seen), "the steps come in order")
        p = self.plan()
        self.assertEqual(p["id"], "steptest")
        self.assertEqual(sorted(q["id"] for q in p["questions"]), ["PExam2024-1", "PExam2024-2a", "PExam2024-2b", "PExam2025-1"])
        self.assertEqual(p["mock"]["order"], ["PExam2025-1"], "the most recent paper is the mock")
        inv = json.loads((self.work / "papers.json").read_text())
        self.assertEqual([x["file"] for x in inv["papers"]], ["Exam 2024.pdf", "Exam 2025.pdf"])
        self.assertEqual(inv["papers"][1]["solution"], "Exam 2025 Solution.pdf")
        ck = json.loads((self.work / "checks.json").read_text())
        self.assertEqual(sorted(ck["checked"]), ["PExam2024-1", "PExam2024-2b", "PExam2025-1"])
        self.assertTrue((self.work / "checks.py").exists() and (self.work / "traces_raw.json").exists())
        v = self.verify()
        self.assertTrue(v["ok"], v["problems"])
        self.assertEqual(v["things"], 0)
        self.assertIn("4 of 4", v["summary"])
        self.assertIn("checked by computation: 3 of 3", v["summary"])
        self.assertIn("Past papers: 2", (self.tmp / "report.txt").read_text())

    def test_progress_in_the_students_language(self):
        r = self.build("good", "--ui", "sv")
        self.assertIn("SIMEON STEP 4/8 — Skriver frågor, lösningsförslag och rättningspunkter (1 av 4)", r.stdout)
        self.assertIn("SIMEON STEP 8/8 — Klart", r.stdout)

    def test_done_twice_asks_nothing_again(self):
        self.assertEqual(self.build("good").returncode, 0)
        n = len(self.calls())
        r = self.build("good")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(len(self.calls()), n, "a finished build run again asks the model nothing")

    def test_time_leaves_out_the_oldest_paper_with_a_reason(self):
        r = self.build("good", "--total-hours", "0.5")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        inv = json.loads((self.work / "papers.json").read_text())
        # two papers: the two most recent are never left out
        self.assertFalse(any(p.get("left_out") for p in inv["papers"]))


class BadModel(Course):
    def test_a_model_wrong_every_time_gets_three_rounds_then_the_build_goes_on(self):
        r = self.build("bad")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        calls = self.calls()
        q = [c for c in calls if c["step"] == "question" and c["item"]["id"] == "PExam2024-1"]
        self.assertEqual(len(q), 3, "three rounds at most")
        un = json.loads((self.work / "steps" / "unchecked.json").read_text())
        self.assertTrue(any(u["what"] == "PExam2024-2a" for u in un), un)
        # the round sent back says exactly what was wrong
        item = json.loads(next((self.work / "steps" / "items").glob("q-PExam2024-1--*.json")).read_text())
        self.assertFalse(item["ok"])
        self.assertTrue(any("kind" in p for p in item["problems"]), item["problems"])
        v = self.verify()
        self.assertFalse(v["ok"])
        self.assertGreater(v["things"], 0, "Built, N things not checked")
        self.assertTrue(any("after three tries" in p for p in v["problems"]), v["problems"])
        # a question check-plan already names isn't counted a second time from unchecked.json
        self.assertEqual(sum("PExam2024-1 " in p or p.startswith("PExam2024-1:") for p in v["problems"]), 1, v["problems"])

    def test_continue_after_things_not_checked_asks_only_those_again(self):
        self.assertEqual(self.build("bad").returncode, 0)
        self.assertFalse(self.verify()["ok"])
        n = len(self.calls())
        r = self.build("good", "--again")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        again = self.calls()[n:]
        self.assertTrue(again and all(c["step"] in ("inventory", "topics", "question", "check", "day", "formulas", "words", "exam")
                                      for c in again))
        v = self.verify()
        self.assertTrue(v["ok"], v["problems"])

    def test_problems_go_back_with_the_next_round(self):
        seen = []
        b = steps.Build.__new__(steps.Build)
        b.a = type("A", (), {"step_timeout": 60})()
        b.dir = self.tmp / "s"
        (b.dir / "items").mkdir(parents=True)
        b.state = {"done": []}
        b.state_path = b.dir / "state.json"
        b.work = self.tmp
        b.lang, b.ui, b.blocks, b.room, b.out_tokens, b.calls = "en", "en", stepprompts.blocks(), 6000, 1000, 0

        class R:
            def ask(self, system, user, out):
                seen.append(user)
                return json.dumps({"date": "soon"})
        b.runner = R()
        reply, ok = b.job("exam", "exam", {}, [], lambda r: ["\"date\" must be YYYY-MM-DD, or null."])
        self.assertFalse(ok)
        self.assertEqual(len(seen), 3)
        self.assertNotIn("Your last reply had these problems", seen[0])
        self.assertIn("- \"date\" must be YYYY-MM-DD, or null.", seen[1])


class DiesAndCarriesOn(Course):
    def test_a_model_that_dies_mid_step_stops_the_build_and_continue_carries_on(self):
        r = self.build("die:5")
        self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
        self.assertIn("Stopped:", r.stdout)
        before = self.calls()
        done = [c for c in before[:4]]
        state = json.loads((self.work / "steps" / "state.json").read_text())
        self.assertIn("read", state["done"])
        # Continue: the same command again, and a model that's well now
        r = self.build("good")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        after = self.calls()[len(before):]
        for c in done:
            self.assertNotIn(c, after, f"asked again after Continue: {c}")
        self.assertTrue(self.verify()["ok"])

    def test_a_job_saved_is_never_asked_again(self):
        self.assertEqual(self.build("good").returncode, 0)
        items = sorted((self.work / "steps" / "items").glob("*.json"))
        self.assertGreaterEqual(len(items), 10)
        # throw away the end, as a stop in step 6 would, and go again
        st = json.loads((self.work / "steps" / "state.json").read_text())
        st["done"] = st["done"][:4]
        (self.work / "steps" / "state.json").write_text(json.dumps(st))
        n = len(self.calls())
        self.assertEqual(self.build("good").returncode, 0)
        self.assertEqual(len(self.calls()), n)


class FakeOllama(http.server.BaseHTTPRequestHandler):
    """Ollama's /api/chat, as it behaves: with num_ctx tokens of room, what doesn't fit is dropped from the front."""
    seen: list = []

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        ctx = body.get("options", {}).get("num_ctx", 4096)
        text = "\n\n".join(m["content"] for m in body["messages"])
        fits = len(text) // 3 <= ctx
        kept = text if fits else text[-ctx * 3:]
        FakeOllama.seen.append({"ctx": ctx, "fits": fits, "model": body["model"], "format": body.get("format")})
        out = json.dumps({"message": {"role": "assistant", "content": stand_in_steps.answer(kept, "good")}}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *a):
        pass


class SmallContext(Course):
    def test_every_job_fits_a_small_context_where_the_old_single_prompt_did_not(self):
        FakeOllama.seen = []
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeOllama)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.shutdown)
        url = f"http://127.0.0.1:{srv.server_address[1]}"
        r = self.build("good", runner=["--runner", "ollama", "--model", "llama3.2:3b", "--ctx", "8192", "--url", url])
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertGreater(len(FakeOllama.seen), 10)
        self.assertTrue(all(s["ctx"] == 8192 and s["model"] == "llama3.2:3b" and s["format"] == "json"
                            for s in FakeOllama.seen), FakeOllama.seen[:3])
        self.assertTrue(all(s["fits"] for s in FakeOllama.seen), "every job's prompt fits num_ctx")
        self.assertTrue(self.verify()["ok"])
        # the old way: the whole procedure in one prompt, as BuildRunner.prompt and jobs.rs inline it for Codex
        skill = stepprompts.SKILL.read_text(encoding="utf-8")
        old = ("Follow this procedure exactly. It is Simeon's own, and the app is watching for the progress lines it "
               "tells you to print.\n\n--- begin build-subject ---\n" + skill + "\n--- end build-subject ---")
        self.assertGreater(len(old) // 3, 8192, "the old single prompt is bigger than the room")
        kept = old[-8192 * 3:]
        self.assertNotIn("Follow this procedure exactly", kept, "and Ollama drops its front: the procedure's start")
        self.assertIn("I don't know", stand_in_steps.answer(kept))

    def test_a_long_paper_is_cut_to_fit_the_room(self):
        b = steps.Build.__new__(steps.Build)
        b.lang, b.blocks, b.room = "en", stepprompts.blocks(), 8192 - 2048 - 300
        mat = b._fitted("question", {"id": "x"}, [("paper", "word " * 40000), ("solution", "sol " * 40000)])
        text = stepprompts.prompt("question", {"id": "x"}, mat, "en", ["a problem " * 50] * 3, b.blocks)
        self.assertLessEqual(steps.est_tokens(text), 8192 - 2048)
        self.assertIn("cut here", mat[0][1])

    def test_a_context_too_small_for_any_step_is_said_before_anything_is_asked(self):
        r = self.build("good", "--ctx", "4096")
        self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
        self.assertEqual(self.calls(), [])

    def test_ollama_not_running_stops_the_build_with_why(self):
        r = self.build("good", runner=["--runner", "ollama", "--model", "llama3.2:3b", "--url", "http://127.0.0.1:9"])
        self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
        self.assertIn("Ollama is not running", r.stdout)


class NoPapers(Course):
    def test_a_course_with_no_past_paper_says_so_and_asks_nothing(self):
        self.export = make_export(self.tmp, {"Files/Lecture 1.pdf": FILES["Files/Lecture 1.pdf"]})
        r = self.build("good")
        self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
        self.assertFalse([c for c in self.calls() if c["step"] not in ("inventory", "exam", "topics")])


class OneSourceOfTruth(unittest.TestCase):
    """The steps' rules are build-subject's own: read from SKILL.md, never kept here twice."""

    def test_every_block_a_step_needs_is_marked_in_the_skill(self):
        have = stepprompts.blocks()
        for step, names in stepprompts.USES.items():
            for n in names:
                self.assertIn(n, have, f"build-subject's SKILL.md lost <!-- steps:{n} --> ({step})")
                self.assertGreater(len(have[n]), 40)

    def test_each_prompt_carries_the_skill_text_verbatim(self):
        have = stepprompts.blocks()
        for step, names in stepprompts.USES.items():
            p = stepprompts.prompt(step, {}, [])
            for n in names:
                self.assertIn(have[n], p, f"{step} lost the skill's {n} block")

    def test_the_rules_are_not_copied_into_the_engine(self):
        src = (LOCAL / "course_context" / "stepprompts.py").read_text() + (LOCAL / "course_context" / "steps.py").read_text()
        for n, text in stepprompts.blocks().items():
            first = max(text.splitlines(), key=len)[:60]     # its longest line: a short first line could be any word
            self.assertNotIn(first, src, f"the skill's {n} block is copied into the engine: read it from SKILL.md")

    def test_the_kinds_in_the_skill_are_the_checks_kinds(self):
        table = stepprompts.blocks()["kinds"]
        import re
        self.assertEqual(tuple(k for k in re.findall(r"\| `(\w+)` \|", table) if k != "kind"), plancheck.KINDS)

    def test_every_steps_own_words_fit_a_small_model(self):
        for step in stepprompts.USES:
            p = stepprompts.prompt(step, {"id": "x"}, [], "sv", ["a problem"] * 3)
            self.assertLess(steps.est_tokens(p), 2500, f"{step}'s own words leave too little room at 8k")


class Arithmetic(unittest.TestCase):
    def test_worked_out(self):
        self.assertAlmostEqual(arith.evaluate("1000 / 1.05**3"), 863.8376, places=3)
        self.assertAlmostEqual(arith.evaluate("200 / 0.04 × (1 − 1 / 1.04^5)"), 890.3645, places=3)
        self.assertAlmostEqual(arith.evaluate("PV * 2", {"PV": 1.5}), 3.0)
        self.assertAlmostEqual(arith.evaluate("10 889 + 1"), 10890)
        self.assertAlmostEqual(arith.evaluate("5% * 200"), 10)
        self.assertAlmostEqual(arith.evaluate("sqrt(16) + ln(e)"), 5)

    def test_never_run(self):
        for bad in ("__import__('os').system('true')", "open('/etc/passwd')", "().__class__", "x.y", "[1,2]",
                    "lambda: 1", "9**9**9", "a", "1/0"):
            with self.assertRaises(arith.Bad, msg=bad):
                arith.evaluate(bad)

    def test_too_big_is_refused_not_hung(self):
        for bad in ("10**400", "(10**6)**100", "comb(2000, 1000)", "factorial(170) * factorial(170)",
                    "comb(10**7, 5*10**6)", "1" + "+1" * 400):
            with self.assertRaises(arith.Bad, msg=bad[:40]):
                arith.evaluate(bad)

    def test_a_figure_typed_in_is_not_a_check(self):
        self.assertTrue(arith.is_literal("863.84"))
        self.assertTrue(arith.is_literal("-(12)"))
        self.assertFalse(arith.is_literal("1000/1.05**3"))


class Splitting(unittest.TestCase):
    def test_questions_and_parts_and_marks(self):
        qs = steps.split_questions(FILES["Files/Exam 2024.pdf"])
        self.assertEqual([(q["num"], q["marks"]) for q in qs], [("1", 4), ("2a", 3), ("2b", 4)])

    def test_check_figures(self):
        q = {"prompt": "<p>What is €1,000 in 3 years at 5%?</p>",
             "answer": "<div class='eq'>PV = 1000 / 1.05^3 = 863.84</div>"}
        self.assertEqual(steps.check_figures(q, {"figures": [{"name": "PV", "expr": "1000/1.05**3"}]})[0], [])
        probs = steps.check_figures(q, {"figures": [{"name": "PV", "expr": "1000/1.06**3"}]})[0]
        self.assertTrue(probs and "none of yours" in probs[0], probs)
        self.assertTrue(steps.check_figures(q, {"figures": [{"name": "PV", "expr": "863.84"}]})[0])
        self.assertTrue(steps.check_figures(q, {"no_figures": "restated"})[0], "the answer works figures out")
        # a rate given as 5% may be written 0.05 or 1.05: that's still the question's own figure
        self.assertEqual(steps.check_figures(q, {"figures": [{"name": "r", "expr": "0.05"},
                                                             {"name": "PV", "expr": "1000 / (1 + r)**3"}]})[0], [])

    def test_headings_as_courses_write_them(self):
        t = ("Uppgift 1 (10p)\n1.1 Beräkna NPV. (4p)\n1.2 Förklara. (6p)\nUppgift 2\nEtt företag har kassaflöden på 1 000.\n"
             "(a) Calculate NPV. (6 marks)\n(b)\nExplain IRR. (4 pts.)\nQuestion 3a (3p)\nWhich is right?\nA) 100\nB) 200\n"
             "Q4 Discuss. [10]\n1. first point\n2. second point\n")
        qs = steps.split_questions(t)
        self.assertEqual([(q["num"], q["marks"]) for q in qs],
                         [("1.1", 4), ("1.2", 6), ("2a", 6), ("2b", 4), ("3a", 3), ("4", 10)])
        self.assertIn("kassaflöden", qs[2]["lead"], "a part keeps its question's lead-in")
        self.assertIn("B) 200", qs[4]["text"], "multiple choice stays in its question")
        self.assertIn("2. second point", qs[5]["text"], "a numbered list isn't a new question")

    def test_parts_not_their_parent_too(self):
        self.assertEqual([q["num"] for q in steps.parts_only([{"num": "1"}, {"num": "1a"}, {"num": "1b"}, {"num": "2"}])],
                         ["1a", "1b", "2"])

    def test_solutions_paired_in_any_language(self):
        names = ["Tentamen hösten 2023 facit.pdf", "Tentamen hösten 2023.pdf", "Exam 2024 resit solutions.pdf"]
        self.assertEqual(steps._solution_for("Tentamen hösten 2023.pdf", names, None), "Tentamen hösten 2023 facit.pdf")
        self.assertIsNone(steps._solution_for("Exam 2024.pdf", names, None), "a resit's solutions aren't the exam's")

    def test_oldest_first_however_dated(self):
        self.assertEqual(sorted(["Tentamen 220825", "Exam 200115", "Tentamen 2023-01-12"], key=steps._age),
                         ["Exam 200115", "Tentamen 220825", "Tentamen 2023-01-12"])

    def test_marks_must_be_a_sane_number(self):
        for bad in (float("nan"), float("inf"), -3, 0, "x", 10**9):
            self.assertIsNone(steps.pos(bad), bad)
        self.assertEqual(steps.pos(4), 4)


if __name__ == "__main__":
    unittest.main()
