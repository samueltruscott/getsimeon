# -*- coding: utf-8 -*-
"""The example's readings: one card per article, for a course built on readings (see ../README.md,
Readings). A real reading-heavy plan has dozens, written an article at a time by /build-subject.
title, authors, claim, concepts and links' how are plain text; summary is HTML."""

READINGS = [
    dict(id="fisher-1930", title="The Theory of Interest", authors="Irving Fisher", year=1930,
         topics=["pv"], day=1, core=True, pages=30, minutes=45,
         claim="Interest exists because people are impatient and because capital can earn a return.",
         summary="<p><b>Question:</b> why does money now trade at a premium over money later?</p>"
                 "<p><b>Argument:</b> the rate of interest balances impatience (preferring to consume sooner) "
                 "against investment opportunity (what capital can earn if consumption waits).</p>"
                 "<p><b>Why it matters here:</b> it is the reason discounting works at all.</p>",
         concepts=["time preference", "investment opportunity", "real interest rate"],
         limits="Leaves out risk: every cash flow is treated as certain.",
         links=[dict(id="modigliani-miller-1958", how="takes the discount rate as given and applies it to firms")],
         file="Files/Readings/Fisher 1930.pdf"),
    dict(id="modigliani-miller-1958", title="The Cost of Capital, Corporation Finance and the Theory of Investment",
         authors="Franco Modigliani and Merton Miller", year=1958,
         topics=["pv", "annuity"], day=2, core=False, pages=35, minutes=60,
         claim="With no taxes or frictions, how a firm is financed doesn't change what it is worth.",
         summary="<p><b>Question:</b> does the mix of debt and equity change a firm's value?</p>"
                 "<p><b>Argument:</b> an investor can copy any financing mix on their own account, so the "
                 "firm's value is just its discounted cash flows, whoever holds the claims.</p>",
         concepts=["capital structure irrelevance", "homemade leverage", "arbitrage"],
         limits="Taxes, bankruptcy costs and asymmetric information all break it.",
         links=[dict(id="fisher-1930", how="builds on discounting, which Fisher explains")],
         file="Files/Readings/Modigliani Miller 1958.pdf"),
]
