"""The course library: a course's own text, organised, kept with its plan for Ask Simeon and the student's assistant.

    python -m course_context library "<export folder or .zip>" --plan <id> [--work "<work folder>"]

A student chooses it for a plan (Make a course library, when building or updating it). It reads the course export with the
no-AI stages (the same ingest and text extraction a build reads) and writes, in the plan's own folder
`src/subjects/<id>/library/` (readable only by the student, 0600, and never in git, a version, a share or the
recovery box):

- `library.json`: every document of the course (pages, assignments, announcements, discussions, lectures,
  seminars, readings…), with its kind and its module; its whole text, cut into passages at its own pages and slides,
  so a passage can be cited as "Topic 4, slide 12"; the modules, in the course's order; and, with `--work`, the
  lecture cards and concept map the build wrote in its work folder (`cards/*.json`, `concepts.json`): the course's
  own definitions and notation, and how the past papers weigh each concept. Never `papers.json`: model answers stay
  with the plan.
- `pages/*.jpg`: the pages whose meaning is in a picture (a scan, handwriting, a chart or diagram), picked by the
  visuals stage a build already uses (no model), capped course-wide. With `--work`, `pictures.json` there holds what
  the build's assistant saw on each (`{"<file>": {"<page>": "what it shows"}}`): that goes in as the page's text, so
  a search finds a diagram as it finds a slide.
- the same as notes, the folder being a vault to open in Obsidian or any Markdown app: `Course.md`, `Files/` (a note
  per file: its card, its pictures and what they show, its text by page) and `Concepts/` (a note per concept, with
  every file that teaches it), linked both ways.

No AI runs here: the build's own Claude or Codex wrote the cards, the concepts and the descriptions. Ask Simeon's
Reference the course (AskServer.courseNote) and simeon-mcp's course tools (MCP/CourseLibrary.swift) read it.
A rebuild keeps the earlier cards, concept map and descriptions for whatever the new work folder doesn't replace.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import tempfile
import time
import zipfile
from contextlib import contextmanager
from pathlib import Path

from .extractors import extract_text
from . import names
from .ingest import ingest
from .utils import safe_filename
from .visuals import find_visuals
from .kinds import kind_of_name

FORMAT = 2
PASSAGE_CHARS = 1400      # a page or slide is one passage; a longer one is cut at paragraphs to about this
DOC_CHARS = 400_000       # most of one document's text kept
PLAN_ID = re.compile(r"[A-Za-z0-9_-]{1,64}")

# A binary's extracted text marks its own pages, slides and sheets (extractors._pdf/_pptx/_xlsx).
_UNIT = re.compile(r"^### (Page|Slide) (\d+)[ \t]*$|^### Sheet: (.+?)[ \t]*$", re.M)
_HEADING = re.compile(r"^#{1,6}\s+(.+?)\s*#*\s*$")
_WIKILINK = re.compile(r"!?\[\[([^\]|]+)(?:\|([^\]]+))?\]\]")
_TAG = re.compile(r"<[^>]+>")

_NOTE_KINDS = {"page": "page", "syllabus": "page", "assignment": "assignment",
               "announcement": "announcement", "discussion": "discussion"}
# Course pages an assistant should see first: how the course runs and how it's examined.
_KEY = re.compile(r"syllabus|course (description|information|outline)|general information|examination|\bexam"
                  r"|assessment|grading|schedule|literature|kursplan|kursbeskrivning|schema"
                  r"|cursushandleiding|toetsing|rooster", re.I)


def simeon_root() -> Path:
    """The Simeon folder this engine is part of (local/course_context/ is two below it)."""
    return Path(__file__).resolve().parents[2]


def library_dir(plan: str, root: str | Path | None = None) -> Path:
    return (Path(root).expanduser() if root else simeon_root()) / "src" / "subjects" / plan / "library"


@contextmanager
def unpacked(source: str | Path):
    """The export as a folder: itself, or the Simeon extension's zip ("Simeon - <course>.zip",
    holding one folder) unpacked somewhere temporary for as long as it's needed. As cmd_build does."""
    src = Path(source).expanduser()
    if not str(src).lower().endswith(".zip"):
        if not src.is_dir():
            raise ValueError(f"{src} is not a folder or a .zip.")
        yield src
        return
    with tempfile.TemporaryDirectory(prefix="simeon-library-") as tmp:
        try:
            with zipfile.ZipFile(src) as z:
                z.extractall(tmp)   # extractall drops absolute paths and ".." parts
        except (OSError, zipfile.BadZipFile) as e:
            raise ValueError(f"Couldn't open the zip: {e}") from e
        entries = [p for p in Path(tmp).iterdir() if p.name not in ("__MACOSX", ".DS_Store")]
        yield entries[0] if len(entries) == 1 and entries[0].is_dir() else Path(tmp)


def build_library(source: str | Path, plan: str, *, work: str | Path | None = None,
                  root: str | Path | None = None, keep_names: bool = False, log=print) -> tuple[Path, dict]:
    """Write the plan's course library from a course export. Returns (library.json's path, counts)."""
    if not PLAN_ID.fullmatch(plan or ""):
        raise ValueError(f"\"{plan}\" isn't a plan id (letters, digits, - and _, as its subject folder is named).")
    folder = library_dir(plan, root)
    if not folder.parent.is_dir():
        raise ValueError(f"There's no plan \"{plan}\" in {folder.parent.parent}: build the plan first.")
    with unpacked(source) as export:
        course = ingest(export)
        scrub = None if keep_names else names.Scrubber(*names.load(export))   # names out, as a build has them
        docs, parts, modules, doc_of = _documents(course, scrub=scrub, log=log)
        pictures = _pictures(course, doc_of, log=log)
    work = Path(work).expanduser() if work else None
    cards, concepts = _from_work(work, docs, log=log)
    described = _descriptions(work, docs, log=log)

    # An update's work folder holds cards only for what's new: keep the earlier build's cards, concept map and
    # descriptions for everything it doesn't replace.
    kept_cards, kept_concepts, kept_desc = _earlier(folder / "library.json", docs, keep_concepts=not concepts)
    cards += kept_cards
    for k, v in kept_desc.items():
        described.setdefault(k, v)
    if kept_cards:
        log(f"  kept {kept_cards} card(s) from the earlier library")
    if kept_concepts:
        concepts = kept_concepts
        log("  kept the earlier library's concepts")

    folder.mkdir(parents=True, exist_ok=True)
    os.chmod(folder, 0o700)
    pages = folder / "pages"
    if pages.exists():
        shutil.rmtree(pages)      # the pictures are made again with the library
    pages.mkdir()
    os.chmod(pages, 0o700)
    undescribed = []
    for n, p in pictures:
        name = f"{n}-{p['page']}.jpg"
        _write_private(pages / name, p["img"])
        pic = {"page": p["page"], "kind": p.get("kind", ""), "why": p.get("why", ""), "img": f"pages/{name}"}
        said = described.get((docs[n]["id"], p["page"]))
        if said:
            pic["about"] = said
        else:
            undescribed.append(f"{docs[n]['file']} · {_unit_word(docs[n])} {p['page']} → library/pages/{name}")
        docs[n].setdefault("pictures", []).append(pic)
    passages = _passages(docs, parts)

    lib = {
        "format": FORMAT,
        "plan": plan,
        "course": _course_name(course.name),
        "code": course.code or "",
        "built": time.strftime("%Y-%m-%d %H:%M"),
        "source": Path(source).name,
        "documents": docs,
        "passages": passages,
        "modules": modules,
        "concepts": concepts,
    }
    about = {k: lib[k] for k in ("format", "plan", "course", "code", "built", "source")}
    about.update(documents=len(docs), passages=len(passages), cards=cards, concepts=len(concepts),
                 pictures=len(pictures), described=len(pictures) - len(undescribed))

    out = folder / "library.json"
    _write_private(out, lib)
    _write_private(folder / "about.json", about)
    notes = write_map(lib, folder)
    about["size_kb"] = round(out.stat().st_size / 1024)
    about["notes"] = notes
    about["undescribed"] = undescribed
    teaching = ("lecture", "seminar", "reading")
    about["uncarded"] = [d["file"] for d in docs if d["kind"] in teaching and "card" not in d and d["parts"]]
    return out, about


# ---------------------------------------------------------------------------------------------
# documents and passages

def _documents(course, *, scrub=None, log=print) -> tuple[list, list, list, dict]:
    """The documents, their passages, the modules, and which document each item became."""
    order = _module_order(course)
    docs, parts_of, doc_of = [], [], {}
    read = []
    for item in sorted(course.items, key=lambda it: (_module_rank(it, order), _kind_rank(it), _natural(it.title))):
        kind = _kind(item)
        if kind is None:
            continue
        if item.is_binary:
            text, status = extract_text(item.source_path)
        else:
            text, status = _note_text(item), "ok"
        read.append((item, kind, (text or "")[:DOC_CHARS], status))
    if scrub and hasattr(scrub, "use_corpus"):          # names out keeps a surname the course uses as a word
        scrub.use_corpus("\n".join(t for _i, _k, t, _s in read))
    for item, kind, text, status in read:
        meta = item.frontmatter or {}
        if scrub:
            text = scrub(text)
        parts = _cut(text) if text.strip() else []
        if not parts and kind not in ("assignment",) and not item.is_binary:
            continue   # an empty page or announcement says nothing; an assignment's dates still matter
        doc = {
            "id": item.id,
            "title": item.title,
            "kind": kind,
            "module": item.module or "",
            "file": Path(item.rel_path).name,
            "unit": _unit(parts),
            "parts": len({loc for loc, _ in parts}),
            "chars": sum(len(t) for _, t in parts),
            "status": status if item.is_binary else "ok",
        }
        if kind == "page" and _KEY.search(item.title):
            doc["key"] = True
        for k in ("due", "points"):
            if meta.get(k) not in (None, ""):
                doc[k] = str(meta[k])
        n = len(docs)
        doc_of[item.id] = n
        docs.append(doc)
        parts_of.append(parts)
        if item.is_binary and status != "ok":
            log(f"  no text in {item.rel_path} ({status})")
    modules = [{"name": m, "docs": [i for i, d in enumerate(docs) if d["module"] == m]} for m in order]
    return docs, parts_of, [m for m in modules if m["docs"]], doc_of


def _passages(docs: list, parts_of: list) -> list[dict]:
    """Every document's passages in order, a pictured page's description in its page's place: what the build's
    assistant saw on it is the text of a page that has none, and part of one that has a little."""
    out = []
    for n, (d, parts) in enumerate(zip(docs, parts_of)):
        rows = [(loc, t) for loc, t in parts]
        for pic in d.get("pictures", []):
            if not pic.get("about"):
                continue
            loc = f"{_unit_word(d)} {pic['page']}"
            text = f"[What the picture on this {_unit_word(d)} shows] {pic['about']}"
            at = [i for i, (l, _) in enumerate(rows) if l == loc]
            if at:
                rows.insert(at[-1] + 1, (loc, text))
            else:
                after = [i for i, (l, _) in enumerate(rows) if _page_no(l) is not None and _page_no(l) < pic["page"]]
                rows.insert(after[-1] + 1 if after else 0, (loc, text))
        if any(d.get("pictures", [])) and d["parts"] == 0:
            d["parts"] = len({loc for loc, _ in rows})
            d["unit"] = _unit_word(d) if rows else d["unit"]
        out += [{"d": n, "loc": loc, "t": t} for loc, t in rows]
    return out


def _unit_word(d: dict) -> str:
    return "slide" if d.get("unit") == "slide" or d.get("file", "").lower().endswith(".pptx") else "page"


def _page_no(loc: str) -> int | None:
    m = re.fullmatch(r"(?:page|slide) (\d+)", loc)
    return int(m.group(1)) if m else None


def _pictures(course, doc_of: dict, *, log=print) -> list[tuple[int, dict]]:
    """[(document, page)] for the pages a build's visuals stage pictures (scans, handwriting, charts,
    diagrams), with their JPEGs, for look_at_page. Pictures are a bonus: without them the text stays."""
    try:
        find_visuals(course, None, log=lambda line: None)   # its own defaults and course-wide cap, as a build's
    except Exception as e:  # noqa: BLE001
        log(f"  no page pictures ({type(e).__name__}: {e})")
        return []
    return [(doc_of[it.id], p) for it in course.items if it.id in doc_of
            for p in (getattr(it, "visuals", None) or []) if p.get("img")]


def _kind(item) -> str | None:
    """What a document is, or None for what isn't one: media, modules, navigation, and the notes
    a vault adds (a vault from the Mac app or SuperCanvas Local also works as the source)."""
    if item.is_media or item.type == "module" or not item.is_content:
        return None
    top = item.rel_path.split("/", 1)[0]
    if top in ("_ai", "Concepts", ".claude") or item.rel_path in ("Course Context.md", "AGENTS.md", "CLAUDE.md"):
        return None
    if item.is_note:
        if (item.frontmatter or {}).get("type") in ("file-extract", "concept"):
            return None
        return _NOTE_KINDS.get(item.type, "page")
    if not item.is_binary:
        return None
    if item.ext in (".xlsx", ".xls"):
        return "data"
    return kind_of_name(item.title) or "file"


def _note_text(item) -> str:
    """A Canvas page's own text: the engine's (boilerplate gone), without what a vault's
    enrichment added under it, its wikilinks as plain words, and no leftover HTML."""
    text = item.text or ""
    cut = text.find("> [!summary]")
    if cut != -1:
        text = text[:cut]
    text = _WIKILINK.sub(lambda m: m.group(2) or m.group(1).rsplit("/", 1)[-1], text)
    return _squash(_TAG.sub(" ", text))


def _cut(text: str) -> list[tuple[str, str]]:
    """[(where, text)]: at the document's own pages, slides or sheets when it has them, else at its
    headings, else in numbered parts; anything longer than a passage is cut again at paragraphs."""
    units = []
    marks = list(_UNIT.finditer(text))
    if marks:
        for i, m in enumerate(marks):
            body = text[m.end(): marks[i + 1].start() if i + 1 < len(marks) else len(text)].strip()
            loc = f"{m.group(1).lower()} {m.group(2)}" if m.group(1) else f"sheet {m.group(3).strip()}"
            if body:
                units.append((loc, body))
    else:
        head, buf, n = None, [], 0
        def flush():
            nonlocal n
            body = "\n".join(buf).strip()
            if body:
                n += 1
                units.append((head or f"part {n}", body))
        for line in text.splitlines():
            h = _HEADING.match(line)
            if h:
                flush()
                head, buf = h.group(1).strip(), []
            else:
                buf.append(line)
        flush()
    return [(loc, chunk) for loc, body in units for chunk in _chunks(_squash(body))]


def _chunks(body: str, limit: int = PASSAGE_CHARS) -> list[str]:
    if len(body) <= limit:
        return [body]
    out, cur = [], ""
    for para in re.split(r"\n\s*\n|\n", body):
        para = para.strip()
        if not para:
            continue
        if cur and len(cur) + 1 + len(para) > limit:
            out.append(cur)
            cur = ""
        while len(para) > limit:            # one huge paragraph: cut at a space
            cut = para.rfind(" ", 0, limit)
            cut = cut if cut > limit // 2 else limit
            out.append(para[:cut].strip())
            para = para[cut:].strip()
        cur = f"{cur}\n{para}" if cur else para
    if cur:
        out.append(cur)
    return out


def _unit(parts) -> str:
    if parts and all(loc.startswith("page ") for loc, _ in parts):
        return "page"
    if parts and all(loc.startswith("slide ") for loc, _ in parts):
        return "slide"
    return "part"


# ---------------------------------------------------------------------------------------------
# the build's lecture cards and concept map (what the student's Claude or Codex wrote)

def _from_work(work: Path | None, docs: list, *, log=print) -> tuple[int, list]:
    if not work:
        return 0, []
    if not work.is_dir():
        raise ValueError(f"The work folder {work} isn't there.")
    by_name = _names(docs)
    cards = 0
    for path in sorted((work / "cards").glob("*.json")) if (work / "cards").is_dir() else []:
        card = _read_json(path, log)
        if not isinstance(card, dict):
            continue
        named = str(card.get("file") or path.stem)
        i = by_name.get(named.lower(), by_name.get(Path(named).stem.lower(), by_name.get(path.stem.lower())))
        if i is None:
            log(f"  card {path.name}: no document called \"{named}\" in this export")
            continue
        docs[i]["card"] = _plain(card)
        cards += 1
    raw = _read_json(work / "concepts.json", log) if (work / "concepts.json").exists() else []
    if isinstance(raw, dict):   # {"concepts": [...]}, or {name: {...}}
        raw = raw.get("concepts") if isinstance(raw.get("concepts"), list) else \
            [dict(v, name=k) if isinstance(v, dict) else {"name": k, "about": v} for k, v in raw.items()]
    concepts = [_plain(c) for c in (raw or []) if isinstance(c, dict) and str(c.get("name", "")).strip()]
    return cards, concepts


def _descriptions(work: Path | None, docs: list, *, log=print) -> dict:
    """{(document id, page): what the picture shows}, from the work folder's pictures.json, as the build's
    assistant wrote it: {"<file>": {"<page>": "…"}}, or [{"file", "page", "about"}]."""
    if not work or not (work / "pictures.json").exists():
        return {}
    raw = _read_json(work / "pictures.json", log)
    rows = []
    if isinstance(raw, dict):
        for f, pages in raw.items():
            if isinstance(pages, dict):
                rows += [(f, k, v) for k, v in pages.items()]
    elif isinstance(raw, list):
        rows = [(r.get("file"), r.get("page"), r.get("about") or r.get("description")) for r in raw if isinstance(r, dict)]
    by_name = _names(docs)
    out = {}
    for f, page, said in rows:
        named = str(f or "")
        i = by_name.get(named.lower(), by_name.get(Path(named).stem.lower()))
        n = int(re.sub(r"\D", "", str(page)) or 0)
        text = _squash(_TAG.sub(" ", str(said or "")))[:2000]
        if i is None or not n or not text:
            if named:
                log(f"  pictures.json: nothing called \"{named}\", page {page}, in this export")
            continue
        out[(docs[i]["id"], n)] = text
    return out


def _names(docs: list) -> dict[str, int]:
    by_name: dict[str, int] = {}
    for i, d in enumerate(docs):
        for key in (d["file"], Path(d["file"]).stem, d["title"]):
            by_name.setdefault(key.lower(), i)
    return by_name


def _earlier(path: Path, docs: list, *, keep_concepts: bool) -> tuple[int, list, dict]:
    """From the plan's previous library: its cards, onto the same documents that have none now, its descriptions of
    pictured pages, and (when asked) its concepts. (0, [], {}) when there isn't one."""
    if not path.exists():
        return 0, [], {}
    try:
        old = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return 0, [], {}
    old_docs = [d for d in old.get("documents", []) if isinstance(d, dict)]
    old_cards = {d.get("id"): d["card"] for d in old_docs if isinstance(d.get("card"), dict)}
    n = 0
    for d in docs:
        if "card" not in d and d["id"] in old_cards:
            d["card"] = old_cards[d["id"]]
            n += 1
    desc = {(d.get("id"), p.get("page")): p["about"] for d in old_docs for p in d.get("pictures", [])
            if isinstance(p, dict) and p.get("about")}
    concepts = old.get("concepts", []) if keep_concepts else []
    return n, concepts if isinstance(concepts, list) else [], desc


def _plain(v):
    """A card or concept as plain text throughout: a reading's summary comes as HTML."""
    if isinstance(v, str):
        return _squash(_TAG.sub(" ", v))
    if isinstance(v, list):
        return [_plain(x) for x in v]
    if isinstance(v, dict):
        return {str(k): _plain(x) for k, x in v.items()}
    return v


# ---------------------------------------------------------------------------------------------
# the library, as notes: for the student to open in Obsidian (the folder is the vault) or any Markdown app

_MAP_DIRS = ("Files", "Concepts")
_MAP_MADE = ".simeon-notes.json"      # the notes write_map made last time, so only those are replaced


def write_map(lib: dict, folder: Path) -> int:
    """Course.md, a note per file and a note per concept, linked both ways, in the library folder itself (so a
    pictured page shows as ![[pages/…]]). Made again each time: the notes it made last time are replaced (its list
    is .simeon-notes.json), and anything the student added stays, inside Files/ and Concepts/ too. Returns how many
    notes."""
    made_before = None
    try:
        made_before = json.loads((folder / _MAP_MADE).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        pass
    for d in _MAP_DIRS:
        if isinstance(made_before, list):
            for rel in made_before:
                parts = Path(str(rel)).parts
                if len(parts) == 2 and parts[0] == d and parts[1] not in ("..", ".") and str(rel).endswith(".md"):
                    (folder / d / parts[1]).unlink(missing_ok=True)
        elif (folder / d).exists():
            shutil.rmtree(folder / d)        # a library from before the list: as it always was
        (folder / d).mkdir(parents=True, exist_ok=True)
        os.chmod(folder / d, 0o700)
    made: list[str] = []
    docs, concepts = lib["documents"], lib.get("concepts") or []
    note = _note_names([d["title"] for d in docs])
    by_doc: dict[int, list] = {}
    for p in lib["passages"]:
        by_doc.setdefault(p["d"], []).append(p)

    # every concept concepts.json or a card names, once, with what's said of it
    cons: dict[str, dict] = {}
    def con(name) -> dict | None:
        name = _squash(str(name or ""))[:120]
        if not name:
            return None
        return cons.setdefault(name.lower(), {"name": name, "defs": [], "in": set(), "entry": None, "builds": set()})
    for c in concepts:
        k = con(c.get("name"))
        if k is None:
            continue
        k["entry"] = c
        for b in _as_list(c.get("builds_on")):
            k["builds"].add(_squash(str(b.get("name") if isinstance(b, dict) else b))[:120])
    for i, d in enumerate(docs):
        card = d.get("card") or {}
        for c in _as_list(card.get("concepts")):
            k = con(c.get("name") if isinstance(c, dict) else c)
            if k is None:
                continue
            k["in"].add(i)
            if isinstance(c, dict) and (c.get("definition") or c.get("meaning")):
                k["defs"].append((i, str(c.get("definition") or c.get("meaning")), str(c.get("pages") or c.get("slides") or "")))
    # …and every file that mentions one, by name, for the links a card didn't make
    texts = {i: " ".join(p["t"] for p in ps).lower() for i, ps in by_doc.items()}
    for k in cons.values():
        pat = re.compile(r"(?<!\w)" + re.escape(k["name"].lower()) + r"(?!\w)")
        for i, t in texts.items():
            if len(k["name"]) >= 3 and pat.search(t):
                k["in"].add(i)
    cnote = _note_names([k["name"] for k in cons.values()])
    cname = {key: cnote[n] for n, key in enumerate(cons)}
    def clink(name: str) -> str:
        key = _squash(name).lower()
        return f"[[Concepts/{cname[key]}|{cons[key]['name']}]]" if key in cname else name
    def flink(i: int) -> str:
        return f"[[Files/{note[i]}|{docs[i]['title']}]]"

    n = 0
    for i, d in enumerate(docs):
        card = d.get("card") or {}
        L = ["---", f"kind: {d['kind']}", f"module: {_yaml(d['module'])}", f"file: {_yaml(d['file'])}", "---",
             f"# {d['title']}", "", f"{d['kind'].capitalize()}" + (f" in **{d['module']}**" if d["module"] else "")
             + f" · {d['file']} · [[Course]]", ""]
        if d.get("due"):
            L += [f"Due {d['due']}" + (f" · {d['points']} points" if d.get("points") else ""), ""]
        if card:
            if card.get("teaches"):
                L += ["## What it teaches"] + [f"- {_line(t)}" for t in _as_list(card["teaches"])] + [""]
            if card.get("concepts"):
                L += ["## Concepts, as this course defines them"]
                for c in _as_list(card["concepts"]):
                    if isinstance(c, dict):
                        extra = " — ".join(x for x in (_line(c.get("definition") or c.get("meaning") or ""),
                                                      _line(c.get("pages") or "")) if x)
                        L.append(f"- {clink(str(c.get('name', '')))}" + (f": {extra}" if extra else ""))
                    else:
                        L.append(f"- {clink(str(c))}")
                L.append("")
            for key, head in (("methods", "Methods"), ("notation", "Notation"), ("examples", "Worked examples"),
                              ("exam_signals", "What it says about the exam")):
                if card.get(key):
                    v = card[key]
                    rows = [f"- {k}: {_line(x)}" for k, x in v.items()] if isinstance(v, dict) else [f"- {_line(x)}" for x in _as_list(v)]
                    L += [f"## {head}"] + rows + [""]
            if card.get("builds_on"):
                L += ["Builds on: " + ", ".join(clink(str(b)) for b in _as_list(card["builds_on"])), ""]
        mentioned = sorted((k for k in cons.values() if i in k["in"]), key=lambda k: k["name"].lower())
        if mentioned:
            L += ["Concepts here: " + " · ".join(clink(k["name"]) for k in mentioned[:40]), ""]
        for pic in d.get("pictures", []):
            word = _unit_word(d)
            L += [f"## {word.capitalize()} {pic['page']}, as a picture" + (f" ({pic['why']})" if pic.get("why") else ""),
                  f"![[{pic['img']}]]", ""]
            if pic.get("about"):
                L += [pic["about"], ""]
        last = None
        for p in by_doc.get(i, []):
            if p["t"].startswith("[What the picture"):
                continue
            if p["loc"] != last:
                L += [f"## {p['loc'][:1].upper()}{p['loc'][1:]}", ""]
                last = p["loc"]
            L += [p["t"], ""]
        _write_text(folder / "Files" / f"{note[i]}.md", "\n".join(L))
        made.append(f"Files/{note[i]}.md")
        n += 1

    for key, k in cons.items():
        e = k["entry"] or {}
        L = ["---", "type: concept", "---", f"# {k['name']}", ""]
        if e.get("definition"):
            L += [_line(e["definition"]), ""]
        if k["defs"]:
            L += ["## As the course defines it"] + [f"- {flink(i)}" + (f" ({_line(pg)})" if pg else "") + f": {_line(df)}"
                                                    for i, df, pg in k["defs"][:12]] + [""]
        where = [x for x in (e.get("taught"), e.get("taught_in"), e.get("where")) if x]
        if where:
            L += ["## Where it's taught"] + [f"- {_line(x)}" for w in where for x in _as_list(w)] + [""]
        if k["in"]:
            L += ["## In these files"] + [f"- {flink(i)}" for i in sorted(k["in"])] + [""]
        if k["builds"]:
            L += ["Builds on: " + ", ".join(clink(b) for b in sorted(k["builds"])), ""]
        used_by = sorted(o["name"] for o in cons.values() if k["name"] in o["builds"])
        if used_by:
            L += ["Needed for: " + ", ".join(clink(b) for b in used_by), ""]
        for f, head in (("papers", "In the past papers"), ("marks", "Marks in the past papers")):
            if e.get(f):
                L += [f"## {head}"] + [f"- {_line(x)}" for x in _as_list(e[f])] + [""]
        _write_text(folder / "Concepts" / f"{cname[key]}.md", "\n".join(L))
        made.append(f"Concepts/{cname[key]}.md")
        n += 1

    L = [f"# {lib['course']}" + (f" ({lib['code']})" if lib.get("code") and lib["code"] not in lib["course"] else ""), "",
         f"The course library Simeon made from the course export ({lib['source']}, {lib['built']}). "
         "Each file has a note, with its text by page; each concept has one, linked to every file that teaches it.", ""]
    named = set()
    for m in lib.get("modules") or []:
        L += [f"## {m['name']}"] + [f"- {flink(i)} · {docs[i]['kind']}" for i in m["docs"]] + [""]
        named.update(m["docs"])
    rest = [i for i in range(len(docs)) if i not in named]
    if rest:
        L += ["## Not in a module"] + [f"- {flink(i)} · {docs[i]['kind']}" for i in rest] + [""]
    if cons:
        L += ["## Concepts"] + [f"- {clink(k['name'])}" for k in cons.values()] + [""]
    _write_text(folder / "Course.md", "\n".join(L))
    _write_text(folder / _MAP_MADE, json.dumps(made, ensure_ascii=False))
    return n + 1


def _note_names(titles: list[str]) -> list[str]:
    """A file name for each note, unique: a second "Exercises" is "Exercises (2)"."""
    seen: dict[str, int] = {}
    out = []
    for t in titles:
        base = safe_filename(re.sub(r"[\[\]#^|]", " ", t))[:90].strip() or "untitled"
        seen[base.lower()] = seen.get(base.lower(), 0) + 1
        out.append(base if seen[base.lower()] == 1 else f"{base} ({seen[base.lower()]})")
    return out


def _as_list(v) -> list:
    return v if isinstance(v, list) else [] if v in (None, "") else [v]


def _line(v) -> str:
    if isinstance(v, dict):
        return "; ".join(f"{k}: {_line(x)}" for k, x in v.items() if x not in (None, "", []))
    if isinstance(v, list):
        return "; ".join(_line(x) for x in v)
    return " ".join(str(v).split())


def _yaml(v: str) -> str:
    return json.dumps(v or "", ensure_ascii=False)


def _write_text(path: Path, text: str) -> None:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text.rstrip() + "\n")


# ---------------------------------------------------------------------------------------------
# small helpers

def _module_order(course) -> list[str]:
    mods = sorted((it for it in course.items if it.type == "module" and it.is_note), key=lambda it: _natural(it.title))
    seen, out = set(), []
    for m in mods:
        label = re.sub(r"^\d+\s*[-–]\s*", "", m.title).strip()   # as ingest._attach_modules labels them
        if label not in seen:
            seen.add(label)
            out.append(label)
    return out


def _module_rank(item, order: list[str]) -> int:
    return order.index(item.module) if item.module in order else len(order)


def _kind_rank(item) -> int:
    return 0 if item.is_note and item.type in ("page", "syllabus") else 1 if item.is_binary else 2


def _natural(s: str):
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", s)]


def _course_name(name: str) -> str:
    for prefix in ("Simeon - ", "SuperCanvas Files - ", "SuperCanvas - "):
        if name.startswith(prefix):
            return name[len(prefix):].strip()
    return name


def _squash(text: str) -> str:
    text = re.sub(r"[ \t\r\f\v]+", " ", text)
    return re.sub(r"\n\s*\n\s*\n+", "\n\n", re.sub(r" *\n *", "\n", text)).strip()


def _read_json(path: Path, log):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        log(f"  couldn't read {path.name}: {e}")
        return None


def _write_private(path: Path, obj) -> None:
    """Written whole or not at all, and readable only by the student: it's their course. Bytes as
    they are (a page's picture), anything else as JSON."""
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    if isinstance(obj, bytes):
        with os.fdopen(fd, "wb") as f:
            f.write(obj)
    else:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(obj, f, ensure_ascii=False, separators=(",", ":"))
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)
