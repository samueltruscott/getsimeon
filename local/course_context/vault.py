"""Write the enriched Obsidian vault to <output_dir>/<course name>/.

The source is copied verbatim (originals preserved), then notes are rewritten
with enrichment, binary companion notes are added, and concept/context notes are
created.

Rebuilds are NON-DESTRUCTIVE to user-added files: every build records the files
it generated in `.simeon_manifest.json`; the next build deletes only those,
preserving anything the user added to the vault (study guides, decks, exports).
Files the tool owns (generated notes, copied originals) are regenerated — user
edits to *generated* files are replaced, user-*added* files survive.
"""

from __future__ import annotations

import json
import re
import os
import shutil
import time
from pathlib import Path

import frontmatter

from .concepts import Concept
from .extractors import extract_text
from .ingest import Course, Item
from .utils import collapse_ws, linked, safe_filename, wikilink


def _ignore_on_copy(folder, names):
    """What copytree leaves out: Finder's .DS_Store, and any shortcut (symlink) to a file outside the course."""
    return {n for n in names if n == ".DS_Store" or os.path.islink(os.path.join(folder, n))}


def write_vault(
    course: Course,
    concepts: list[Concept],
    primer: str,
    ai_context: str,
    out_dir: str | Path,
    config,
    *,
    log=print,
) -> Path:
    course_out = Path(out_dir).expanduser().resolve() / safe_filename(course.name)
    preserved: set[str] = set()
    if course_out.exists():
        # vaults built by SuperCanvas Local carry the older manifest name
        manifest = next((course_out / n for n in (MANIFEST_NAME, LEGACY_MANIFEST_NAME)
                         if (course_out / n).exists()), None)
        if manifest:
            _remove_generated(course_out, manifest, log=log)
            preserved = _all_files(course_out)
            if preserved:
                log(f"  preserved {len(preserved)} user-added file(s)")
        else:
            # Legacy vault with unknown contents — move aside rather than delete.
            backup = course_out.with_name(
                course_out.name + time.strftime(" (backup %Y-%m-%d %H%M%S)"))
            course_out.rename(backup)
            log(f"  existing vault had no manifest — moved to: {backup.name}")
    course_out.parent.mkdir(parents=True, exist_ok=True)

    log(f"  copying source -> {course_out}")
    shutil.copytree(
        course.source_root, course_out,
        # no .DS_Store, no shortcut to a file outside the course, and not the export's names list (names out)
        ignore=_ignore_on_copy,
        dirs_exist_ok=True,
    )

    by_id = course.by_id()
    note_rel_paths = {it.rel_path for it in course.items if it.is_note}

    # 1) rewrite content markdown notes with enrichment (nav notes copied verbatim)
    for item in course.items:
        if item.is_note and item.is_content:
            _write_note(course_out / item.rel_path, course, item, by_id)

    # 2) the visual pages' pictures and their index first, so the notes can point at them;
    #    then the binary companion notes (text already extracted in the `extract` stage)
    _write_visuals(course_out, course, log=log)
    for item in course.items:
        if item.is_binary:
            _write_binary_note(course_out, course, item, by_id, note_rel_paths, log)

    # 3) concept (map-of-content) notes
    if concepts:
        (course_out / "Concepts").mkdir(exist_ok=True)
        for c in concepts:
            _write_concept(course_out / (c.rel_path + ".md"), course, c, by_id)

    # 4) capstone outputs
    (course_out / "Course Context.md").write_text(primer + "\n", encoding="utf-8")
    (course_out / "_ai").mkdir(exist_ok=True)
    (course_out / "_ai" / "COURSE_CONTEXT.md").write_text(ai_context + "\n", encoding="utf-8")
    _write_unread(course_out, course, log=log)

    # 5) extend Course Index with a Concepts section
    _extend_index(course_out / "Course Index.md", concepts)

    # 6) drop in Obsidian agent skills + an orientation file for any AI
    _write_agent_support(course_out, course, config, log=log)

    # 7) record what this build generated so the next rebuild can remove ONLY
    #    these files and preserve anything the user added since.
    generated = sorted(_all_files(course_out) - preserved - {MANIFEST_NAME})
    (course_out / MANIFEST_NAME).write_text(
        json.dumps({"tool": "Simeon", "built": time.strftime("%Y-%m-%d %H:%M:%S"),
                    "generated": generated}, ensure_ascii=False, indent=1),
        encoding="utf-8",
    )

    return course_out


VISUALS_DIR = "_visuals"


def _write_visuals(course_out: Path, course: Course, *, log=print) -> None:
    """Each visual page's picture under `_visuals/`, and `_visuals/VISUALS.md` listing
    them all, most visual first, with where each comes from."""
    rows = []
    for item in course.items:
        for v in getattr(item, "visuals", []) or []:
            if v.get("img"):
                folder = safe_filename(item.id.replace("/", " - "))
                rel = f"{VISUALS_DIR}/{folder}/{'s' if item.ext == '.pptx' else 'p'}{v['page']:03d}.jpg"
                p = course_out / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(v["img"])
                v["file"] = rel
            rows.append((v["score"], item, v))
    if not rows:
        return
    rows.sort(key=lambda r: (not r[2].get("paper"), -r[0]))   # past papers and solutions first
    lines = ["# Visual pages", "",
             "Pages whose meaning is in a picture, a diagram or a chart — the extracted text",
             "misses it. Past papers and solutions first (every such page of theirs is here), then",
             "most visual first. Each links the page's image; open the image to read the page.", "",
             "| # | File | Page | Kind | Why | First line | Image |",
             "|---|---|---|---|---|---|---|"]
    for n, (_s, item, v) in enumerate(rows, 1):
        unit = "slide" if item.ext == ".pptx" else "p."
        first = (v.get("first") or "").replace("|", "/")
        img = f"`{v['file']}`" if v.get("file") else "— (open the original)"
        kind = f"{v['kind']} · Past paper or solution" if v.get("paper") else v["kind"]
        lines.append(f"| {n} | {Path(item.rel_path).name} | {unit} {v['page']} | {kind} "
                     f"| {v['why']} | {first} | {img} |")
    (course_out / VISUALS_DIR).mkdir(exist_ok=True)
    (course_out / VISUALS_DIR / "VISUALS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    papers = sum(1 for r in rows if r[2].get("paper"))
    log(f"  visuals: {len(rows)} page(s), {papers} from past papers and solutions → {VISUALS_DIR}/VISUALS.md")


PICTURE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".heic", ".heif", ".tif", ".tiff", ".bmp", ".svg"}


def _plain_reason(status: str) -> str:
    """An extraction error, in plain words."""
    s = status.removeprefix("error:")
    low = s.lower()
    if s.startswith("unsupported"):
        ext = s.split(" ", 1)[-1]
        if ext in (".doc", ".ppt", ".xls", ".rtf", ".odt"):
            return f"an older Office format ({ext}) Simeon can't open here"
        return f"a format Simeon can't open ({ext})"
    if "password" in low or "encrypt" in low:
        return "password-protected"
    if s.startswith("missing-lib"):
        return f"a part of Simeon's engine is missing ({s.split(' ', 1)[-1]})"
    return f"damaged or unreadable ({s[:120]})"


def _size(path: Path) -> str:
    try:
        n = path.stat().st_size
    except OSError:
        return "?"
    return f"{n / 1_048_576:.1f} MB" if n >= 1_048_576 else f"{max(1, round(n / 1024))} KB"


def _write_unread(course_out: Path, course: Course, *, log=print) -> None:
    """`_ai/UNREAD.md`: what the engine couldn't read as text, so the assistant opens it itself.
    A list, not a gate: nothing here stops a build. Not written when everything read."""
    root = Path(course.source_root)
    own_folder = not (root / "Course Index.md").exists()     # the student's own folder, not an export
    binaries = [it for it in course.items if it.is_binary]

    no_text = []
    for it in binaries:
        if it.extract_status == "empty":
            n = sum(1 for v in it.visuals if v.get("file"))
            pics = f"{n} page(s) pictured in `{VISUALS_DIR}/`" if n else "no pages pictured"
            no_text.append(f"- `{it.rel_path}`: {pics}")
    failed = [f"- `{it.rel_path}`: {_plain_reason(it.extract_status)}"
              for it in binaries if it.extract_status.startswith("error:")]
    cut = [f"- `{it.rel_path}`: only {it.truncated_at} are in its note"
           for it in binaries if getattr(it, "truncated_at", "")]

    other, pictures_by_folder = [], {}
    rels = list(getattr(course, "skipped", []) or [])
    rels += [it.rel_path for it in course.items if it.is_media and it.ext in PICTURE_EXTS]
    for rel in sorted(set(rels)):
        parts = rel.split("/")
        name = parts[-1]
        if name in ("course.json", "_names.json") or any(p.startswith(".") for p in parts) \
                or name.lower().endswith(".md"):
            continue
        ext = Path(name).suffix.lower()
        if ext in PICTURE_EXTS and not (own_folder or parts[0] == "Files"):
            folder = "/".join(parts[:-1]) or "(top)"
            pictures_by_folder[folder] = pictures_by_folder.get(folder, 0) + 1
            continue
        other.append(f"- `{rel}` ({_size(root / rel)})")
    for folder, n in sorted(pictures_by_folder.items()):
        other.append(f"- {n} picture(s) in `{folder}/`")

    sections = [("No text (scans or pictures only)", no_text), ("Couldn't be read", failed),
                ("Not a kind Simeon reads", other), ("Cut short", cut)]
    summary = (f"unread: {len(no_text)} with no text, {len(failed)} couldn't be read, "
               f"{len(other)} not a kind Simeon reads" + (f", {len(cut)} cut short" if cut else ""))
    if not any(lines for _t, lines in sections):
        log("unread: every file was read")
        return
    out = ["# What couldn't be read", "",
           "The engine couldn't turn these into text. Any of them could be a past paper, a solution or a",
           "problem set: open each that might be (Read opens PDFs, pictures and plain text; render a",
           "scanned PDF's pages with PyMuPDF), and treat it like any other file.", ""]
    for title, lines in sections:
        if lines:
            out += [f"## {title}", "", *lines, ""]
    (course_out / "_ai").mkdir(exist_ok=True)
    (course_out / "_ai" / "UNREAD.md").write_text("\n".join(out), encoding="utf-8")
    log(f"{summary} → _ai/UNREAD.md")


ASSETS = Path(__file__).resolve().parent / "assets"
MANIFEST_NAME = ".simeon_manifest.json"
LEGACY_MANIFEST_NAME = ".supercanvas_manifest.json"


def _all_files(root: Path) -> set[str]:
    return {p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()}


def _remove_generated(course_out: Path, manifest: Path, *, log=print) -> None:
    """Delete only the files a previous build generated; keep user additions."""
    try:
        listed = json.loads(manifest.read_text(encoding="utf-8")).get("generated", [])
    except Exception:  # unreadable manifest — treat as legacy, delete nothing
        log("  manifest unreadable — keeping all existing files")
        return
    for rel in listed:
        p = course_out / rel
        # never follow paths escaping the vault
        if not p.resolve().is_relative_to(course_out.resolve()):
            continue
        if p.is_file():
            p.unlink()
    manifest.unlink(missing_ok=True)
    # prune now-empty directories bottom-up (rmdir fails harmlessly on non-empty)
    for dirpath, _dirnames, _filenames in os.walk(course_out, topdown=False):
        if dirpath != str(course_out):
            try:
                os.rmdir(dirpath)
            except OSError:
                pass


def _write_agent_support(course_out: Path, course: Course, config, *, log=print) -> None:
    """Make the vault self-describing to an AI: bundle the Obsidian skills and
    write AGENTS.md / CLAUDE.md orientation files at the vault root."""
    include_skills = config.get("vault", "include_obsidian_skills", default=True)
    skills_src = ASSETS / "obsidian_skills"
    have_skills = include_skills and (skills_src / "skills").is_dir()

    if have_skills:
        dst = course_out / ".claude" / "skills"
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.exists():
            shutil.rmtree(dst)
        shutil.copytree(skills_src / "skills", dst,
                        ignore=shutil.ignore_patterns(".DS_Store"))
        license_src = skills_src / "LICENSE"
        if license_src.exists():
            shutil.copy(license_src, dst / "LICENSE")
        log("  bundled Obsidian agent skills into .claude/skills/")

    orientation = _orientation_md(course, have_skills)
    (course_out / "AGENTS.md").write_text(orientation, encoding="utf-8")
    # Claude Code reads CLAUDE.md on open; point it at the same guidance.
    (course_out / "CLAUDE.md").write_text(
        f"# {course.name}\n\nSee [AGENTS.md](AGENTS.md) for how to read this vault, and "
        f"[_ai/COURSE_CONTEXT.md](_ai/COURSE_CONTEXT.md) for the course briefing.\n"
        + ("\nObsidian Flavored Markdown / Bases / Canvas skills are in `.claude/skills/` — "
           "load them when reading or editing vault files.\n" if have_skills else ""),
        encoding="utf-8",
    )


def _orientation_md(course: Course, have_skills: bool) -> str:
    skills_line = (
        "Agent skills for this format (Markdown, Bases, Canvas, CLI) live in "
        "**`.claude/skills/`** — load them when reading or editing vault files. "
        "_Skills: [kepano/obsidian-skills](https://github.com/kepano/obsidian-skills), MIT._"
        if have_skills else
        "Notes use Obsidian Flavored Markdown."
    )
    return f"""# AGENTS.md — how to read this vault

This folder is an **Obsidian vault** generated by the **Simeon Mac app** for the course
**{course.name}** ({course.code}). It is plain Markdown — open it in Obsidian or read the files
directly.

## Start here
- **`_ai/COURSE_CONTEXT.md`** — a compact, complete briefing on the whole course (modules,
  materials, assessment, key concepts). Read this first.
- **`Course Context.md`** — a longer narrative primer.
- **`Course Index.md`** — links to every note in the vault.

## How it is organised
- `Modules/` — one note per Canvas module.
- `Pages/`, `Assignments/`, `Announcements/`, `Discussions/` — Canvas content as notes.
- `Files/` — every lecture slide / PDF / doc has a companion `.md` holding its **extracted text**
  (under `## Extracted content`), an LLM summary, tags, and links to related notes and concepts.
- `Concepts/` — topic hubs (maps of content); each links every item that teaches or uses that
  concept. This is the conceptual cross-link layer on top of Canvas's structure.

## Format conventions
Notes use Obsidian Flavored Markdown: `[[wikilinks]]` between notes, `![[embeds]]` for files,
`> [!summary]` callouts, and YAML frontmatter (`type`, `course`, `tags`). {skills_line}
"""


# -- note writers -----------------------------------------------------------

def _enrichment_block(course: Course, item: Item, by_id: dict[str, Item]) -> str:
    parts: list[str] = []
    if item.summary:
        body = item.summary.replace("\n", "\n> ")
        parts.append(f"> [!summary] Summary\n> {body}")

    if item.concept_links:
        links = " · ".join(
            wikilink(cp, cp.split("/")[-1]) for cp in dict.fromkeys(item.concept_links)
        )
        parts.append(f"**Concepts:** {links}")

    if item.tags:
        parts.append("**Tags:** " + " ".join(f"#{t}" for t in item.tags))

    related = [by_id[r] for r in item.related if r in by_id]
    if related:
        lines = ["## Related"]
        for r in related:
            ctx = " · ".join(x for x in (r.type, r.module or "") if x)
            lines.append(f"- {wikilink(r.id, r.title)} ({ctx})")
        parts.append("\n".join(lines))

    return "\n\n".join(parts)


def _merge_tags(meta: dict, new_tags: list[str]) -> list[str]:
    existing = meta.get("tags") or []
    if isinstance(existing, str):
        existing = [existing]
    merged = list(dict.fromkeys([*existing, *new_tags]))
    return merged


def _write_note(path: Path, course: Course, item: Item, by_id: dict[str, Item]) -> None:
    meta = dict(item.frontmatter)
    meta["tags"] = _merge_tags(meta, item.tags)
    block = _enrichment_block(course, item, by_id)
    content = item.body.rstrip()
    if block:
        content = f"{content}\n\n---\n\n{block}\n"
    post = frontmatter.Post(content, **meta)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(frontmatter.dumps(post), encoding="utf-8")


def _write_binary_note(
    course_out: Path, course: Course, item: Item, by_id: dict[str, Item],
    note_rel_paths: set[str], log,
) -> None:
    # Text is normally populated by the `extract` stage; fall back if run alone.
    if item.extract_status:
        text, status = item.text, item.extract_status
    else:
        text, status = extract_text(item.source_path)
        item.extract_status = status

    note_rel = item.id + ".md"
    if note_rel in note_rel_paths:           # avoid clobbering a real note
        note_rel = item.id + " (file).md"
    path = course_out / note_rel

    meta = {
        "type": "file-extract",
        "course": course.code,
        "source": item.rel_path,
        "extract_status": status,
        **({"truncated": True} if getattr(item, "truncated_at", "") else {}),
        "tags": _merge_tags({"tags": ["canvas", "extracted"]}, item.tags),
    }

    lines = [f"# {item.title}", "", "[[Course Index]]", "",
             f"**Original file:** [[{Path(item.rel_path).name}]]", ""]
    if item.ext == ".pdf":
        lines += [f"![[{Path(item.rel_path).name}]]", ""]

    block = _enrichment_block(course, item, by_id)
    if block:
        lines += [block, ""]

    if item.visual_notes.strip():
        lines += ["## Visual notes", "",
                  "_Read from the slide images by a vision model._", "",
                  item.visual_notes.strip(), ""]

    if item.visuals:
        lines += ["## Visual pages", "",
                  "_These pages carry their meaning in a picture, diagram or chart: the "
                  "text below misses it. Open the image to read it._", ""]
        for v in item.visuals:
            unit = "Slide" if item.ext == ".pptx" else "Page"
            img = f" → `{v['file']}`" if v.get("file") else " (no picture: open the original)"
            lines.append(f"- {unit} {v['page']} — {v['kind']}, {v['why']}{img}")
        lines.append("")

    lines += ["## Extracted content", ""]
    if status == "ok" and getattr(item, "truncated_at", ""):
        lines += [f"_Only {item.truncated_at} are below: the file is too long to keep whole. "
                  f"Open the original for the rest._", ""]
    if status == "ok":
        body = collapse_ws(text)
        # mark the visual pages where they fall in the text, too
        for v in item.visuals:
            unit = "Slide" if item.ext == ".pptx" else "Page"
            mark = f"### {unit} {v['page']}"
            tag = f" _(visual: {v['kind']}" + (f" — see `{v['file']}`)_" if v.get("file") else ")_")
            body = re.sub(rf"^{re.escape(mark)}$", mark + tag, body, count=1, flags=re.M)
        lines.append(body)
    elif status == "empty" and any(v.get("file") for v in item.visuals):
        lines.append("_No selectable text (a scan or pictures). Its pages are pictured above: read them there._")
    elif status == "empty":
        lines.append("_No selectable text found (likely a scanned/image PDF). "
                     "OCR not run._")
    else:
        lines.append(f"_Extraction failed: `{status}`._")

    post = frontmatter.Post("\n".join(lines), **meta)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(frontmatter.dumps(post), encoding="utf-8")
    log(f"  extract[{status}]: {item.rel_path}")


def _write_concept(path: Path, course: Course, c: Concept, by_id: dict[str, Item]) -> None:
    tags = ["concept", "logistics"] if c.is_admin else ["concept"]
    meta = {"type": "concept", "course": course.code, "tags": tags}
    # Promote name variants to Obsidian aliases so references resolve to this note.
    aliases = sorted({v.strip() for v in c.variants
                      if v.strip().lower() != c.title.strip().lower() and v.strip()})
    if aliases:
        meta["aliases"] = aliases
    lines = [f"# {c.title}", "",
             f"Concept hub — material in **{course.name}** that teaches or uses "
             f"*{c.title}*.", "", "## Materials", ""]

    items = [by_id[i] for i in c.item_ids if i in by_id]
    by_type: dict[str, list[Item]] = {}
    for it in items:
        by_type.setdefault(it.type, []).append(it)
    for typ in sorted(by_type):
        lines.append(f"### {typ.title()}")
        for it in by_type[typ]:
            ctx = f" — {it.module}" if it.module else ""
            lines.append(f"- {wikilink(it.id, it.title)}{ctx}")
        lines.append("")

    if len(c.variants) > 1:
        lines.append("**Also referred to as:** " + ", ".join(sorted(c.variants)))

    post = frontmatter.Post("\n".join(lines), **meta)
    path.write_text(frontmatter.dumps(post), encoding="utf-8")


def _extend_index(path: Path, concepts: list[Concept]) -> None:
    if not path.exists() or not concepts:
        return
    topics = [c for c in concepts if not c.is_admin]
    admin = [c for c in concepts if c.is_admin]
    text = path.read_text(encoding="utf-8").rstrip()
    lines = [text, "", f"## Concepts ({len(topics)})", ""]
    for c in topics:
        lines.append(f"- {wikilink(c.rel_path, c.title)} · {len(c.item_ids)} items")
    lines.append("")
    if admin:
        lines.append(f"## Course logistics ({len(admin)})")
        lines.append("")
        for c in admin:
            lines.append(f"- {wikilink(c.rel_path, c.title)} · {len(c.item_ids)} items")
        lines.append("")
    lines.append("## Course Context")
    lines.append("")
    lines.append("- [[Course Context]] · [[_ai/COURSE_CONTEXT|AI context block]]")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
