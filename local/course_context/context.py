"""Build the capstone outputs:

- `Course Context.md`         — an LLM-authored narrative primer for humans/AI.
- `_ai/COURSE_CONTEXT.md`     — a deterministic, compact context block to paste
                                into any AI (always complete, never hallucinated).
"""

from __future__ import annotations

from .concepts import Concept
from .ingest import Course, Item
from .model import LLM
from .utils import truncate

PAGE_PRIORITY = [
    "course description", "literature", "examination", "assessment",
    "tentative schedule", "final exam format", "general information",
]

SYSTEM = (
    "You are an expert curriculum designer. Using ONLY the structured facts "
    "provided, write a clear, well-structured course primer in Markdown. Do not "
    "invent topics, dates, or policies that are not present in the facts."
)

PRIMER_PROMPT = """Write a Markdown course primer titled "# {course} — Course Context".

Use ONLY these facts:

{facts}

Structure the primer with these sections (omit a section if there are no facts for it):
## Overview
## Learning Objectives
## Module-by-Module Topics
## Key Concepts
## Assessment & Examination
## How to Navigate This Vault

Keep it information-dense and accurate. The audience is a student and any AI assistant
that needs to quickly understand this course. Markdown only."""


def _ordered_pages(course: Course) -> list[Item]:
    pages = [it for it in course.items if it.type in {"page", "syllabus"}]

    def rank(it: Item) -> int:
        name = it.title.lower()
        for i, key in enumerate(PAGE_PRIORITY):
            if key in name:
                return i
        return len(PAGE_PRIORITY)

    return sorted(pages, key=rank)


def _modules(course: Course) -> list[Item]:
    mods = [it for it in course.items if it.type == "module"]
    return sorted(mods, key=lambda it: it.title)


def _facts_block(course: Course, concepts: list[Concept]) -> str:
    lines = [f"Course: {course.name}", f"Code: {course.code}", ""]

    pages = _ordered_pages(course)
    if pages:
        lines.append("Key info pages:")
        for p in pages:
            if p.summary:
                lines.append(f"- {p.title}: {p.summary}")
        lines.append("")

    mods = _modules(course)
    if mods:
        lines.append("Modules and their material:")
        by_module: dict[str, list[Item]] = {}
        for it in course.items:
            if it.module and it.type not in {"module", "index"}:
                by_module.setdefault(it.module, []).append(it)
        for m in mods:
            label = m.title
            lines.append(f"- {label}")
            for child in by_module.get(_module_label(m.title), [])[:12]:
                s = child.summary.split(". ")[0] if child.summary else ""
                lines.append(f"    - {child.title}: {truncate(s, 160)}")
        lines.append("")

    topics = [c for c in concepts if not c.is_admin]
    if topics:
        lines.append("Most connected subject-matter concepts (with how many items use them):")
        for c in topics[:25]:
            lines.append(f"- {c.title} ({len(c.item_ids)} items)")
        lines.append("")

    assignments = [it for it in course.items if it.type == "assignment"]
    if assignments:
        lines.append("Assessment items:")
        for a in assignments:
            due = a.frontmatter.get("due", "")
            pts = a.frontmatter.get("points", "")
            meta = ", ".join(str(x) for x in (f"{pts} pts" if pts else "", f"due {due}" if due else "") if x)
            lines.append(f"- {a.title}{(' — ' + meta) if meta else ''}: {truncate(a.summary, 160)}")
        lines.append("")

    return "\n".join(lines)


def _module_label(title: str) -> str:
    import re
    return re.sub(r"^\d+\s*[-–]\s*", "", title).strip()


def build_primer(llm: LLM, course: Course, concepts: list[Concept]) -> str:
    facts = _facts_block(course, concepts)
    try:
        return llm.generate(
            PRIMER_PROMPT.format(course=course.name, facts=truncate(facts, 9000)),
            system=SYSTEM,
        ).strip()
    except Exception as e:  # noqa: BLE001
        return f"# {course.name} — Course Context\n\n(Primer generation failed: {e})\n\n{facts}"


def build_ai_context(course: Course, concepts: list[Concept]) -> str:
    """Deterministic, compact, paste-anywhere context block."""
    out = [f"# {course.name} — AI Course Context", ""]
    out.append(
        "> Compact, machine-readable briefing on this course. Generated from the "
        "course materials. Paste into any AI to give it context.\n"
    )
    out.append(f"- **Course:** {course.name}")
    out.append(f"- **Code:** {course.code}")
    if course.index_meta.get("url"):
        out.append(f"- **Canvas:** {course.index_meta['url']}")
    out.append("")

    out.append("## Reading this vault")
    out.append(
        "This is an **Obsidian vault** (Obsidian Flavored Markdown: `[[wikilinks]]`, "
        "`![[embeds]]`, `> [!summary]` callouts, YAML frontmatter). `Modules/` holds the course "
        "structure; `Files/` has a companion note per slide/PDF with its **extracted text** and "
        "summary; `Concepts/` are topic hubs linking related material; `Course Index.md` links "
        "everything. Format skills are in `.claude/skills/`; see `AGENTS.md`."
    )
    out.append("")

    pages = _ordered_pages(course)
    if pages:
        out.append("## Course information")
        for p in pages:
            if p.summary:
                out.append(f"- **{p.title}:** {p.summary}")
        out.append("")

    out.append("## Modules and materials")
    by_module: dict[str, list[Item]] = {}
    for it in course.items:
        if it.module and it.type not in {"module", "index"}:
            by_module.setdefault(it.module, []).append(it)
    for m in _modules(course):
        out.append(f"### {m.title}")
        children = by_module.get(_module_label(m.title), [])
        if not children:
            out.append("_(no linked materials)_")
        for child in children:
            s = truncate(child.summary, 200)
            out.append(f"- **{child.title}** ({child.type}): {s}")
        out.append("")

    assignments = [it for it in course.items if it.type == "assignment"]
    if assignments:
        out.append("## Assessment")
        for a in assignments:
            due = a.frontmatter.get("due", "")
            pts = a.frontmatter.get("points", "")
            extra = " · ".join(x for x in (f"{pts} pts" if pts else "", f"due {due}" if due else "") if x)
            out.append(f"- **{a.title}**{(' — ' + extra) if extra else ''}: {truncate(a.summary, 200)}")
        out.append("")

    topics = [c for c in concepts if not c.is_admin]
    admin = [c for c in concepts if c.is_admin]
    if topics:
        out.append("## Key concepts")
        for c in topics:
            out.append(f"- **{c.title}** — {len(c.item_ids)} related items")
        out.append("")
    if admin:
        out.append("## Course logistics")
        out.append("_Administrative concepts (exams, registration, deadlines, platforms) — "
                   "separated from the subject matter above._")
        out.append(", ".join(c.title for c in admin))
        out.append("")

    return "\n".join(out)
