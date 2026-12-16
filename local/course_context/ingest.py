"""Ingest a course export (Simeon extension or SuperCanvas) into a list of Item records.

We reuse SuperCanvas's own structure rather than re-deriving it:
- per-note YAML frontmatter already carries `type`/`course`/`tags`
- `Course Index.md` + `Modules/*.md` already encode hierarchy and membership
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Optional

import frontmatter

from .utils import collapse_ws, linked, sha256

# Folders/files we never treat as content items.
SKIP_DIRS = {".obsidian", ".git", "__pycache__"}
SKIP_FILES = {".DS_Store"}

# Plain text is read as it is (extractors.extract_text); .doc, .rtf and .odt through macOS's textutil
# where there is one. .ppt and .xls stay unread: they land on _ai/UNREAD.md.
TEXT_EXTS = {".txt", ".csv", ".tsv", ".tex"}
BINARY_EXTS = {".pdf", ".pptx", ".docx", ".xlsx", ".doc", ".ppt", ".xls", ".rtf", ".odt"} | TEXT_EXTS
MEDIA_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".mp4", ".mov", ".mp3", ".webp", ".svg"}

# Generated/navigational notes that carry no teachable content — copied verbatim,
# never enriched, summarised, or pulled into concept/related links.
SKIP_ENRICH_TYPES = {"index", "files-index", "external-files"}
SKIP_ENRICH_NAMES = {"Map"}

# Map a top-level folder to an item `type` when frontmatter doesn't give one.
FOLDER_TYPE = {
    "Announcements": "announcement",
    "Assignments": "assignment",
    "Discussions": "discussion",
    "Modules": "module",
    "Pages": "page",
    "Files": "file",
}

_WIKILINK = re.compile(r"\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\]")


@dataclass
class Item:
    id: str                       # vault-relative path WITHOUT extension (unique, link-ready)
    title: str
    type: str
    rel_path: str                 # path relative to source root (with extension)
    source_path: str              # absolute path on disk
    ext: str
    is_binary: bool
    is_media: bool
    module: Optional[str] = None
    frontmatter: dict = field(default_factory=dict)
    body: str = ""                # markdown body for .md notes
    text: str = ""                # content used for enrichment (body or extracted text)
    content_hash: str = ""
    extract_status: str = ""      # "", "ok", "empty", "error:<msg>" for binaries
    truncated_at: str = ""        # when the text was too long to keep whole: what was kept, "pages 1–118 of 240"
    visual_notes: str = ""        # optional VLM description of visually-rich pages
    visuals: list = field(default_factory=list)   # visual pages found by the `visuals` stage
    # enrichment / linking results
    summary: str = ""
    key_concepts: list = field(default_factory=list)
    tags: list = field(default_factory=list)
    related: list = field(default_factory=list)   # list of item ids
    concept_links: list = field(default_factory=list)  # concept note rel paths

    @property
    def is_note(self) -> bool:
        return self.ext == ".md"

    @property
    def is_content(self) -> bool:
        """True for items that should be enriched / linked (vs. nav/media files)."""
        if self.is_media:
            return False
        if self.type in SKIP_ENRICH_TYPES:
            return False
        return self.title not in SKIP_ENRICH_NAMES


@dataclass
class Course:
    name: str                     # display name, e.g. "BE401 - Finance I"
    code: str
    source_root: Path
    items: list = field(default_factory=list)
    index_meta: dict = field(default_factory=dict)
    skipped: list = field(default_factory=list)   # rel paths of files ingest didn't take (an unknown kind)

    def by_id(self) -> dict[str, Item]:
        return {it.id: it for it in self.items}


def _course_name(root: Path) -> str:
    name = root.name
    for prefix in ("Simeon - ", "SuperCanvas Files - ", "SuperCanvas - ", "SuperCanvas "):
        if name.startswith(prefix):
            return name[len(prefix):].strip()
    return name


def _rel_id(rel_path: Path) -> str:
    return rel_path.with_suffix("").as_posix()


def ingest(source: str | Path) -> Course:
    root = Path(source).expanduser().resolve()
    if not root.is_dir():
        raise NotADirectoryError(f"Source course folder not found: {root}")

    code = ""
    index_meta = {}
    index_path = root / "Course Index.md"
    if index_path.exists():
        try:
            post = frontmatter.load(index_path)
            index_meta = dict(post.metadata)
            code = str(index_meta.get("course", "")) or code
        except Exception:
            pass

    items: list[Item] = []
    skipped: list[str] = []
    for path in sorted(root.rglob("*")):
        if path.is_dir():
            continue
        parts = set(path.relative_to(root).parts)
        if parts & SKIP_DIRS or path.name in SKIP_FILES:
            continue
        if linked(path, root):               # a shortcut to a file elsewhere on the computer: never read it
            skipped.append(path.relative_to(root).as_posix())
            continue

        rel = path.relative_to(root)
        ext = path.suffix.lower()
        top = rel.parts[0] if len(rel.parts) > 1 else ""
        is_media = ext in MEDIA_EXTS
        is_binary = ext in BINARY_EXTS

        if ext not in {".md"} and not is_binary and not is_media:
            skipped.append(rel.as_posix())   # not a kind the engine reads: _ai/UNREAD.md lists it
            continue

        item = Item(
            id=_rel_id(rel),
            title=path.stem,
            type=FOLDER_TYPE.get(top, "file"),
            rel_path=rel.as_posix(),
            source_path=str(path),
            ext=ext,
            is_binary=is_binary,
            is_media=is_media,
        )

        if item.is_note:
            try:
                post = frontmatter.load(path)
                item.frontmatter = dict(post.metadata)
                item.body = post.content or ""
            except Exception:
                item.body = path.read_text(encoding="utf-8", errors="ignore")
            ftype = item.frontmatter.get("type")
            if ftype:
                item.type = str(ftype)
            item.text = collapse_ws(_strip_boilerplate(item.body))
            item.content_hash = sha256(item.text)
            if not code:
                code = str(item.frontmatter.get("course", "")) or code

        items.append(item)

    _unique_ids(items)
    _attach_modules(root, items)

    name = _course_name(root)
    code = code or name.split(" ", 1)[0]
    return Course(name=name, code=code, source_root=root, items=items, index_meta=index_meta,
                  skipped=skipped)


def _unique_ids(items: list[Item]) -> None:
    """Two files that differ only in extension ("Exam 2024.pdf" and "Exam 2024.docx") each keep their own id,
    and so their own note: "Exam 2024 (pdf)" and "Exam 2024 (docx)". Without a clash the id stays as it was."""
    seen: dict[str, int] = {}
    for it in items:
        if it.is_binary or it.is_media:
            seen[it.id] = seen.get(it.id, 0) + 1
    for it in items:
        if (it.is_binary or it.is_media) and seen.get(it.id, 0) > 1:
            it.id = f"{it.id} ({it.ext.lstrip('.')})"


def _strip_boilerplate(body: str) -> str:
    """Drop SuperCanvas placeholder/navigation lines that carry no information."""
    lines = []
    for ln in body.splitlines():
        s = ln.strip()
        if s in {"---", "[[Course Index]]"}:
            continue
        if s.lower() in {"*no description provided.*", "*no syllabus provided.*",
                         "*no content provided.*"}:
            continue
        lines.append(ln)
    return "\n".join(lines)


def _attach_modules(root: Path, items: list[Item]) -> None:
    """Tag each item with its module, from Modules/*.md.

    SuperCanvas lists module items either as `[[wikilinks]]` or as plain-text
    filename bullets (e.g. `- Topic 01 ... .pptx`), so we resolve both.
    """
    by_id = {it.id: it for it in items}
    by_name_ext: dict[str, list[Item]] = {}   # "Topic 01 ....pptx" -> items
    by_stem: dict[str, list[Item]] = {}       # "Topic 01 ..." -> items
    for it in items:
        by_name_ext.setdefault(Path(it.rel_path).name, []).append(it)
        by_stem.setdefault(it.title, []).append(it)

    def resolve(text: str) -> Item | None:
        text = text.strip()
        if not text:
            return None
        if text in by_id:                              # wikilink path
            return by_id[text]
        for table, key in ((by_name_ext, text), (by_stem, text),
                           (by_stem, Path(text).stem)):
            cands = table.get(key)
            if cands and len(cands) == 1:
                return cands[0]
        return None

    for it in items:
        if it.type != "module" or not it.is_note:
            continue
        module_label = re.sub(r"^\d+\s*[-–]\s*", "", it.title).strip()
        candidates = [m.group(1) for m in _WIKILINK.finditer(it.body)]
        for line in it.body.splitlines():
            s = line.strip()
            if s.startswith(("-", "*")) and "[[" not in s:
                candidates.append(s.lstrip("-* ").strip())
        for cand in candidates:
            linked = resolve(cand)
            if linked is not None and linked.id != it.id:
                linked.module = module_label
