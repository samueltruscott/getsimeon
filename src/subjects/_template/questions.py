# -*- coding: utf-8 -*-
"""The example's question bank. prompt and answer are HTML; points and note are plain text.
Every number here was checked by computation — do the same for a real subject.
Every past-paper question has a kind: what the paper's verb asks for (README.md, "Its kind").
Practice questions may have one too."""

Q = [
    dict(id="EX-1", year="Seminar 1", part="A", num="Q1", marks=4, topics=["pv"], day=1, kind="apply",
         prompt="What is €1,000 received in 3 years worth today, at 5% a year?",
         answer="<div class='eq'>PV = 1000 / 1.05^3 = 1000 / 1.157625 = 863.84</div>"
                "It is worth <b>€863.84</b> today.",
         points=["Discounted for 3 periods, not 1", "PV = €863.84"],
         note=None),
    dict(id="EX-2", year="Seminar 1", part="A", num="Q2", marks=4, topics=["pv"], day=1, kind="compare",
         prompt="Which is worth more at 6% a year: €500 now, or €560 in 2 years?",
         answer="<div class='eq'>PV of €560 = 560 / 1.06^2 = 560 / 1.1236 = 498.40</div>"
                "<b>€500 now</b> is worth more, by €1.60.",
         points=["Compared at the same date", "PV of €560 = €498.40", "€500 now is worth more"],
         note="Compare values at one date — never the raw amounts."),
    # an open question on the readings: more than one good answer, so the points are what a strong
    # answer covers, and the model answer is one way to write it
    dict(id="EX-R1", year="Practice", part="A", num="Essay", marks=6, topics=["pv"], day=1,
         kind="compare", open=True, readings=["fisher-1930", "modigliani-miller-1958"],
         prompt="Fisher and Modigliani &amp; Miller both lean on discounting. Compare what each uses it to argue.",
         answer="<p><b>Fisher</b> uses it to explain why interest exists at all: people are impatient, and "
                "capital can earn a return, so money now is worth more than money later.</p>"
                "<p><b>Modigliani and Miller</b> take discounting as given and use it to show that, with no "
                "taxes or frictions, how a firm is financed doesn't change its value: the value is the "
                "discounted cash flows, whoever holds the claims.</p>"
                "<p>So Fisher explains the rate; Modigliani and Miller use it to make a point about firms.</p>",
         points=["Fisher: interest comes from impatience and from what capital can earn",
                 "Modigliani and Miller: firm value is its discounted cash flows, whatever the financing",
                 "States the assumptions MM need (no taxes, no frictions)",
                 "Draws the contrast: one explains the rate, the other uses it"],
         note=None),
    dict(id="EX-M1", year="2025 exam", part="A", num="Q1", marks=6, topics=["annuity"], day=2, kind="apply",
         prompt="You receive €200 a year for 5 years, the first payment in one year. At 4% a year, "
                "what is that worth today?",
         answer="<div class='eq'>PV = 200/0.04 × (1 − 1/1.04^5) = 5000 × (1 − 0.82193) = 890.36</div>"
                "It is worth <b>€890.36</b> today.",
         points=["Recognised an annuity with the first payment in one period", "C/r = 5000",
                 "1/1.04^5 = 0.82193", "PV = €890.36"],
         note=None),
    # a twin: the same idea as EX-1 with new numbers (README.md, "Same idea, new numbers"). Simeon offers it a few
    # days after EX-1 is marked 70% or more, and never puts it on a day or in the mock
    dict(id="EX-1v", year="Variant", twin="EX-1", num="Q1, new numbers", marks=4, topics=["pv"], day=1, kind="apply",
         prompt="A payment of €2,500 arrives in 4 years. At 3% a year, what is it worth today?",
         answer="<div class='eq'>PV = 2500 / 1.03^4 = 2500 / 1.12551 = 2221.22</div>"
                "It is worth <b>€2,221.22</b> today.",
         points=["Discounted for 4 periods", "PV = €2,221.22"],
         note=None),
]
