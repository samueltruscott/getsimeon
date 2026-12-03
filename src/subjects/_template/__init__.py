# -*- coding: utf-8 -*-
"""A complete, working example subject. Copy this folder to start a new one.

The loader skips folders starting with "_", so it never shows up in Simeon.
`python3 build_app.py --subjects _template` builds it alone, and tests/test_empty.js
runs tests/test_subjects.js on that build, so it can't drift out of date.
Every key is explained in ../README.md.
"""
from .questions import Q
from .readings import READINGS

ORDER = 100   # where the card sits on the home screen; lower comes first

TOPICS = {
    "pv":      "Present value",
    "annuity": "Annuities",
}

PLAN = [
    dict(day=1, title="Present value",
         reading="Lecture 1 slides. Seminar 1.",
         focus="Moving one cash flow through time — the idea every later topic uses.",
         checkpoint="You can discount any single cash flow, and compare two offers at different dates."),
    dict(day=2, title="Annuities, then the mock",
         reading="Lecture 2 slides. Seminar 2.",
         focus="The annuity formula, then the whole paper once, timed.",
         checkpoint="You finish the mock inside the time and know which step cost you marks."),
]

FORMULAS = [
    ("Discounting", [
        ("Present value", "PV = C / (1 + r)^t"),
        ("Annuity, first payment in one period", "PV = C/r × (1 − 1/(1 + r)^N)"),
    ]),
]

SUBJECT = dict(
    id="example", code="EX101", subject="Example",
    title="Example Subject — Present Value",
    school="Example School", director="A. Teacher",
    exam="Final exam · 1 h", years="2025",
    questions=Q, plan=PLAN, formulas=FORMULAS, topics=TOPICS,
    readings=READINGS,                     # optional: a course built on articles (see README, Readings)
    minsPerMark=3.0,
    srcStyle="plain",                      # provenance reads "Seminar 1 · Q1"
    answerSource="worked in full",
    blurb="Two days to the final. Everything here comes from the seminars and the one past paper.",
    planBlurb="Present value first, because the annuity formula is built on it. Day 2 ends with the mock.",
    practiceBlurb="Every question is labelled with where it came from.",
    refBlurb="The two formulas the whole exam uses.",
    fallBehind="Protect day 1 — everything else discounts. If you must cut, skip re-doing the seminars; never skip the mock.",
    refCards=[
        dict(tone="red", title="Where marks get lost",
             items=["Discounting with the wrong number of periods.",
                    "Using the annuity formula when the first payment is today."]),
    ],
    lines=dict(
        general=["Draw the timeline first. Always."],
        topics=dict(pv=["Divide by (1 + r) once for every period it waits."],
                    annuity=["First payment in one period? Then the formula fits."]),
        day1=["One cash flow at a time today."],
        day2=["Mock this afternoon. Timeline, formula, answer."],
    ),
    motivation=["Two formulas. You can know two formulas cold by tomorrow."],
    highlightTitle="Where the marks are",
    highlights=[
        dict(badge="Day 2", title="The mock", day=2, view="day", action="Open the mock",
             body="The whole paper, once, in an hour."),
    ],
    mock=dict(day=2, hours=1, title="Mock exam — the 2025 paper",
              blurb="One sitting, calculator only. Mark it honestly afterwards.",
              order=["EX-M1"],
              parts=[dict(part="A", label="Questions", time="~1 h")]),
)
