"""Per-item enrichment: summary + key concepts + tags via the local LLM."""

from __future__ import annotations

from .config import Config
from .ingest import Course, Item
from .model import LLM
from .utils import tag_slug, title_case_concept, truncate

SYSTEM = (
    "You are a meticulous teaching assistant building study notes for a university "
    "course. You read course material and produce concise, accurate metadata. "
    "Never invent facts that are not supported by the text. Respond with JSON only."
)

PROMPT = """Course: {course}
Item type: {type}
Module: {module}
Title: {title}

--- CONTENT START ---
{content}
--- CONTENT END ---

Produce a JSON object with exactly these keys:
- "summary": 2-4 sentence plain-English summary of what this item covers and why it matters in the course. If the content is empty or purely administrative, say so briefly.
- "key_concepts": array of 3-8 short concept/topic phrases (1-4 words each) that this item teaches or relies on. Use canonical academic terms (e.g. "Present Value", "Bond Pricing", "Market Efficiency"). Empty array if none.
- "tags": array of 2-5 lowercase keyword tags (single words or hyphenated).

JSON only, no commentary."""


def enrich_item(llm: LLM, course: Course, item: Item, max_input: int) -> None:
    content = item.text.strip()
    if item.visual_notes.strip():
        visual = "Visual content (read from slide images):\n" + item.visual_notes.strip()
        content = f"{content}\n\n{visual}" if content else visual
    if not content:
        item.summary = _fallback_summary(item)
        return

    prompt = PROMPT.format(
        course=course.name,
        type=item.type,
        module=item.module or "—",
        title=item.title,
        content=truncate(content, max_input),
    )
    try:
        data = llm.generate_json(prompt, system=SYSTEM)
    except Exception as e:  # noqa: BLE001
        item.summary = f"(enrichment failed: {type(e).__name__})"
        return

    item.summary = (data.get("summary") or "").strip() or _fallback_summary(item)
    item.key_concepts = _clean_concepts(data.get("key_concepts"))
    item.tags = _clean_tags(data.get("tags"))


def enrich_all(llm: LLM, course: Course, config: Config, *, log=print, limit=None,
               progress=None) -> None:
    max_input = config.get("enrich", "max_input_chars", default=12000)
    targets = [it for it in course.items if it.is_content]
    if limit:
        targets = targets[:limit]
    total = len(targets)
    for i, item in enumerate(targets, 1):
        log(f"  [{i}/{total}] enrich: {item.rel_path}")
        enrich_item(llm, course, item, max_input)
        if progress:
            progress(i, total)


def _fallback_summary(item: Item) -> str:
    return f"{item.type.title()} '{item.title}' (no extractable content)."


def _clean_concepts(value) -> list[str]:
    if not isinstance(value, list):
        return []
    out, seen = [], set()
    for v in value:
        if not isinstance(v, str):
            continue
        name = title_case_concept(v)
        if 2 <= len(name) <= 60 and name.lower() not in seen:
            seen.add(name.lower())
            out.append(name)
    return out[:8]


def _clean_tags(value) -> list[str]:
    if not isinstance(value, list):
        return []
    out, seen = [], set()
    for v in value:
        if not isinstance(v, str):
            continue
        t = tag_slug(v)
        if t and t not in seen:
            seen.add(t)
            out.append(t)
    return out[:5]
