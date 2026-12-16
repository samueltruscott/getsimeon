"""The course's readings: which of its files are articles to read, and how long they are.

A course built on readings (an exam on 40 articles, say) is more than one build can hold in its
head at once. So /build-subject reads such a course an article at a time, writes each one up as a
card, and plans from the cards. This finds the articles for it, with no AI: every extracted file
that reads like an article or a book chapter (long, with an abstract, references, a DOI, a
journal) and isn't a slide deck, a past paper or the course's own admin.

    python -m course_context readings "<scratch dir>"   → readings.json and READINGS.md there

readings.json: {"heavy": bool, "pages": n, "articles": [{id, title, file, note, pages, words,
minutes}], "batches": [[id, …], …]}. `heavy` is the build's cue to go article by article;
`batches` are the articles in groups of about 80 pages, the size one reading pass takes well.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import frontmatter

ARTICLE_MARKS = re.compile(r"\babstract\b|\breferences\b|\bbibliography\b|\bdoi\b|doi\.org|\bjournal\b|"
                           r"\bvol\.\s*\d|\bpp\.\s*\d|\bet al\.|\bkeywords\b|\bjel\b", re.I)
NOT_READING = re.compile(r"exam|tenta|tentamen|solution|answer|facit|l[öo]sning|quiz|assignment|"
                         r"seminar|lecture|f[öo]rel[äa]sning|slides?\b|syllabus|schedule|schema|"
                         r"handout|template|rubric|instructions?", re.I)
SLIDE_EXT = {".pptx", ".ppt", ".key"}
MIN_WORDS = 2500           # shorter than this is a handout, not an article
HEAVY_ARTICLES = 12        # this many articles, or…
HEAVY_PAGES = 250          # …this many pages of them, and the course is read article by article
BATCH_PAGES = 80
WORDS_A_MINUTE = 180       # careful reading, not skimming


def _slug(s: str, taken: set) -> str:
    base = re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")[:40].strip("-") or "reading"
    out, n = base, 2
    while out in taken:
        out, n = f"{base}-{n}", n + 1
    taken.add(out)
    return out


def _pages(body: str) -> int:
    nums = [int(m) for m in re.findall(r"^### Page (\d+)", body, re.M)]
    return max(nums) if nums else 0


def find_readings(root: str | Path) -> dict:
    """Every article-like extracted file under `root` (the scratch dir a build extracted into)."""
    root = Path(root)
    found, taken = [], set()
    for note in sorted(root.rglob("*.md")):
        try:
            post = frontmatter.load(note)
        except Exception:                     # noqa: BLE001 — not a note of ours
            continue
        if post.get("type") != "file-extract" or post.get("extract_status") != "ok":
            continue
        src = str(post.get("source") or "")
        if Path(src).suffix.lower() in SLIDE_EXT or NOT_READING.search(Path(src).stem):
            continue
        body = post.content.split("## Extracted content", 1)[-1]
        words = len(body.split())
        if words < MIN_WORDS:
            continue
        head, tail = body[:4000], body[-6000:]
        marks = len(set(m.lower() for m in ARTICLE_MARKS.findall(head + " " + tail)))
        if marks < 2:
            continue
        title = (post.content.splitlines() or [""])[0].lstrip("# ").strip() or Path(src).stem
        pages = _pages(body) or max(1, round(words / 450))
        found.append(dict(id=_slug(Path(src).stem, taken), title=title, file=src,
                          note=note.relative_to(root).as_posix(), pages=pages, words=words,
                          minutes=max(5, round(words / WORDS_A_MINUTE / 5) * 5)))
    pages = sum(a["pages"] for a in found)
    batches, cur, n = [], [], 0
    for a in found:
        if cur and n + a["pages"] > BATCH_PAGES:
            batches.append(cur); cur, n = [], 0
        cur.append(a["id"]); n += a["pages"]
    if cur:
        batches.append(cur)
    heavy = len(found) >= HEAVY_ARTICLES or pages >= HEAVY_PAGES
    return dict(heavy=heavy, pages=pages, articles=found, batches=batches)


def write_readings(root: str | Path) -> dict:
    root = Path(root)
    r = find_readings(root)
    (root / "readings.json").write_text(json.dumps(r, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    lines = [f"# Readings: {len(r['articles'])} articles, {r['pages']} pages",
             "",
             ("**Reading-heavy:** read it an article at a time (see /build-subject, Readings)."
              if r["heavy"] else "Not reading-heavy: build as usual, with any readings as part of the course."),
             ""]
    for i, b in enumerate(r["batches"], 1):
        lines.append(f"## Batch {i}")
        for a in (x for x in r["articles"] if x["id"] in b):
            lines.append(f"- `{a['id']}` {a['title']} — {a['pages']} pages, ~{a['minutes']} min ({a['note']})")
        lines.append("")
    (root / "READINGS.md").write_text("\n".join(lines), encoding="utf-8")
    return r
