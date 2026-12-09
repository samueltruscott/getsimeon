"""A stand-in for the model in a stepped build (course_context build-steps): no AI, canned answers to the small
course test_steps.py makes. As a program (`--runner command`) it reads the prompt on stdin and prints its reply;
test_steps.py's fake Ollama calls `answer()` itself.

STAND_IN_MODE:
  good          answers every job well
  bad           answers every job badly (a check that fails, every round)
  die:N         answers well, then dies (killed) from its Nth call on
STAND_IN_LOG    a file it appends each job's step and item to, one line each
"""
import json
import os
import re
import sys

PAPERS = {
    "Exam 2024.pdf": [{"num": "1", "marks": 4, "verb": "what is"}, {"num": "2a", "marks": 3, "verb": "explain"},
                      {"num": "2b", "marks": 4, "verb": "calculate"}],
    "Exam 2025.pdf": [{"num": "1", "marks": 6, "verb": "what is"}],
}
QUESTIONS = {
    ("Exam 2024", "1"): dict(
        prompt="<p>What is €1,000 received in 3 years worth today, at 5% a year?</p>",
        answer="<div class='eq'>PV = 1000 / 1.05^3 = 863.84</div><p>It is worth <b>€863.84</b> today.</p>",
        points=["Discounted for 3 periods", "Used 1.05 as the factor", "PV = €863.84"], kind="apply", topics=["pv"]),
    ("Exam 2024", "2a"): dict(
        prompt="<p>Explain why money today is worth more than money later.</p>",
        answer="<p>Money today can be invested to earn interest, and people would rather have it now than wait.</p>",
        points=["It can earn interest", "People are impatient", "So a later sum is discounted"], kind="explain",
        topics=["time"]),
    ("Exam 2024", "2b"): dict(
        prompt="<p>Calculate the present value of €2,500 received in 4 years, at 3% a year.</p>",
        answer="<div class='eq'>PV = 2500 / 1.03^4 = 2221.22</div><p>It is worth <b>€2,221.22</b> today.</p>",
        points=["Discounted for 4 periods", "1.03^4 = 1.12551", "PV = €2,221.22"], kind="apply", topics=["pv"]),
    ("Exam 2025", "1"): dict(
        prompt="<p>You receive €200 a year for 5 years, the first payment in one year. At 4% a year, what is that "
               "worth today?</p>",
        answer="<div class='eq'>PV = 200 / 0.04 × (1 − 1 / 1.04^5) = 5000 × (1 − 0.82193) = 890.36</div>"
               "<p>It is worth <b>€890.36</b> today.</p>",
        points=["An annuity, first payment in one period", "C/r = 5000", "PV = €890.36"], kind="apply", topics=["annuity"]),
}
CHECKS = {
    "PExam2024-1": [{"name": "PV", "expr": "1000 / 1.05**3", "formula": "C / (1 + r)^t", "inputs": {"C": 1000, "r": 0.05}}],
    "PExam2024-2b": [{"name": "PV", "expr": "2500 / 1.03**4", "formula": "C / (1 + r)^t", "inputs": {"C": 2500}}],
    "PExam2025-1": [{"name": "Cr", "expr": "200 / 0.04", "formula": "C / r", "inputs": {"C": 200, "r": 0.04}},
                    {"name": "PV", "expr": "Cr * (1 - 1 / 1.04**5)", "formula": "C/r × (1 − 1/(1 + r)^N)", "inputs": {}}],
}


def step_and_item(prompt: str):
    m = re.search(r"SIMEON STEP PROMPT — (\w+)\.", prompt)
    item = re.search(r"^ITEM: (.*)$", prompt, re.M)
    return (m.group(1) if m else None), (json.loads(item.group(1)) if item else {})


def good(step, item):
    if step == "inventory":
        return {"is_paper": True, "questions": PAPERS.get(item.get("file"), [])}
    if step == "exam":
        return {"date": None, "minutes": 120, "aids": "a calculator", "name": "the final exam"}
    if step == "topics":
        return {"topics": [{"tag": "time", "label": "Time value"}, {"tag": "pv", "label": "Present value"},
                           {"tag": "annuity", "label": "Annuities"}]}
    if step == "question":
        return {**QUESTIONS[(item["paper"], item["num"])], "note": None}
    if step == "check":
        return {"figures": CHECKS[item["id"]]}
    if step == "day":
        return {"title": "Discounting", "reading": "Lecture 1", "focus": "Moving money through time.",
                "checkpoint": "You can discount any cash flow."}
    if step == "formulas":
        return {"sections": [{"title": "Discounting", "formulas": [["Present value", "PV = C / (1 + r)^t"]]}]}
    if step == "words":
        return {"subject": "Test Course", "blurb": "The test course's past papers.", "planBlurb": "Present value first.",
                "practiceBlurb": "Every question.", "refBlurb": "Two formulas.", "fallBehind": "Keep the mock.",
                "lines": {"general": ["Draw the timeline first."], "topics": {"pv": ["Once a period."]}},
                "motivation": ["Two formulas. You can know two formulas."], "marks_lost": ["The wrong number of periods."]}
    return {}


def bad(step, item):
    if step == "inventory":
        return {"is_paper": True, "questions": [{"num": "99", "marks": -1}]}
    if step == "question":
        return {"prompt": "What is $\\frac{1}{2}$ of €9,999?", "answer": "**42**", "points": ["x"], "kind": "guess",
                "topics": ["nope"]}
    if step == "check":
        return {"figures": [{"name": "PV", "expr": "863.84"}]}
    if step == "topics":
        return {"topics": [{"tag": "Bad Tag!", "label": ""}]}
    return {"nonsense": True}


def answer(prompt: str, mode: str = "good") -> str:
    step, item = step_and_item(prompt)
    log = os.environ.get("STAND_IN_LOG")
    if log:
        with open(log, "a", encoding="utf-8") as f:
            f.write(json.dumps({"step": step, "item": item}) + "\n")
    if step is None:                                  # lost the head of its prompt: it can't know what to do
        return "I don't know what you want me to do."
    if mode.startswith("die:"):
        n = int(mode.split(":")[1])
        count = sum(1 for _ in open(log, encoding="utf-8")) if log else 0
        if count >= n:
            os.kill(os.getpid(), 9)
    return json.dumps(bad(step, item) if mode == "bad" else good(step, item), ensure_ascii=False)


if __name__ == "__main__":
    print(answer(sys.stdin.read(), os.environ.get("STAND_IN_MODE", "good")))
