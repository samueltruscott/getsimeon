"""The `visuals` stage: find the pages whose meaning is in a picture, not in the text.

Text extraction keeps the words on a slide and loses everything else: a graph, a
diagram built from shapes, a scanned page, a formula pasted in as an image. This stage
needs no model. It looks at each PDF page and each PowerPoint slide, decides whether it
is *visual*, and keeps a small picture of the ones that are, so whoever builds the plan
(Claude Code, Codex) can open just those instead of every page of every deck.

What counts as visual on a PDF page:
- pictures covering a good part of the page — but not a picture the course repeats: the
  logo on every slide, the photo on every seminar's cover, the background of every
  section divider. Those are the template, not the content, and they are recognised by
  appearing on several pages anywhere in the course.
- many vector drawings: charts, diagrams, arrows, drawn axes
- almost no text but something on the page: a scan, a photo, a handwritten slide

On a PowerPoint slide: pictures (again, minus the repeated ones), charts, and diagrams
built from grouped shapes. A slide can't be rendered without LibreOffice, so when that
isn't installed the slide's own largest picture is kept instead; a chart's numbers and a
diagram's labels are already in the text (see extractors._pptx).

Everything is ranked by how visual it is and capped, course-wide, so a 40-deck course
still hands over a bounded number of images. Past papers and solutions (kinds.paper_like) are
the exception: model answers depend on them, so every visual page of theirs is kept, first,
up to their own course-wide ceiling (`max_paper_pages`), on top of the ordinary cap. The write stage puts them in `_visuals/`
with an index, `_visuals/VISUALS.md`.
"""

from __future__ import annotations

import hashlib
import shutil
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

DEFAULTS = {
    "max_pages_total": 120,       # across the whole course
    "max_pages_per_file": 15,
    "max_paper_pages": 200,       # past papers and solutions: no per-file cap, this course-wide, on top
    "dpi": 90,                    # a 16:9 slide comes out ~900px wide: readable, small
    "min_picture_share": 0.18,    # pictures covering this much of a page make it visual
    "min_drawings": 25,           # this many vector shapes make it a diagram or chart
    "sparse_text_chars": 80,      # less text than this, with something drawn, is visual
    "repeated_share": 0.5,        # a picture on more than this share of a file's pages …
    "course_repeats": 3,          # … or on this many pages across the course, is template
    "jpg_quality": 70,            # a tenth the size of a PNG, and just as readable
}


def _cfg(cfg, key):
    try:
        v = cfg.get("visuals", key, default=None)
    except Exception:  # noqa: BLE001 - a bare dict or None in tests
        v = None
    return DEFAULTS[key] if v is None else v


def find_visuals(course, cfg, *, log=print, progress=None) -> None:
    """Fill `item.visuals` for every PDF and PowerPoint file: a list of
    {"page", "kind", "why", "score", "img", "first"} — `img` is JPEG bytes, or None when
    the page could not be pictured (a PowerPoint diagram with no LibreOffice to draw it)."""
    from .kinds import paper_like
    targets = [it for it in course.items
               if it.is_binary and it.is_content and it.ext in (".pdf", ".pptx")]
    total = len(targets)
    common = _course_template(targets, cfg)
    papers = paper_like(course)
    found, paper_found = [], []
    for i, item in enumerate(targets, 1):
        try:
            # scored first, pictured later: only the pages the caps keep are drawn (_draw_kept)
            pages = _pdf_pages(item.source_path, cfg, common, render=False) if item.ext == ".pdf" \
                else _pptx_pages(item.source_path, cfg, common, render=False)
        except Exception as e:  # noqa: BLE001 - never abort the run over one file
            log(f"  [{i}/{total}] visuals skip {item.rel_path}: {type(e).__name__}")
            pages = []
        if item.id in papers:                      # a past paper or solution: every visual page
            for p in pages:
                p["paper"] = True
                paper_found.append((p["score"], item, p))
        else:
            pages.sort(key=lambda p: -p["score"])
            pages = pages[:_cfg(cfg, "max_pages_per_file")]
            for p in pages:
                found.append((p["score"], item, p))
        if pages:
            log(f"  [{i}/{total}] visuals: {item.rel_path} — {len(pages)} page(s)"
                + (" (past paper or solution)" if item.id in papers else ""))
        if progress:
            progress(i, total)

    # past papers' and solutions' pages first, in file and page order, to their own ceiling;
    # then the ordinary course-wide cap, most visual first
    paper_found.sort(key=lambda t: (t[1].rel_path, t[2]["page"]))
    paper_keep = paper_found[:_cfg(cfg, "max_paper_pages")]
    found.sort(key=lambda t: -t[0])
    keep = found[:_cfg(cfg, "max_pages_total")]
    for it in course.items:
        it.visuals = []
    for _score, item, p in paper_keep + keep:
        item.visuals.append(p)
    for it in course.items:
        it.visuals.sort(key=lambda p: p["page"])
    _draw_kept([it for it in targets if it.visuals], cfg, log)
    dropped = len(found) - len(keep) + len(paper_found) - len(paper_keep)
    log(f"visuals: {len(keep) + len(paper_keep)} visual page(s) kept, {len(paper_keep)} from past papers and solutions"
        + (f", {dropped} fewer-visual ones left out by the cap" if dropped else ""))


def _draw_kept(items, cfg, log) -> None:
    """The kept pages, pictured: a PDF's pages drawn one by one, a deck's slides through LibreOffice (once per deck
    with a kept slide). A slide LibreOffice can't draw keeps the slide's own biggest picture, found when scoring."""
    import fitz
    dpi = _cfg(cfg, "dpi")
    for item in items:
        try:
            if item.ext == ".pdf":
                with fitz.open(item.source_path) as doc:
                    for p in item.visuals:
                        if p.get("img") is None:
                            p["img"] = _jpg(doc[p["page"] - 1].get_pixmap(dpi=dpi), cfg)
            else:
                rendered = _render_pptx(item.source_path, cfg)
                for p in item.visuals:
                    p["img"] = rendered.get(p["page"]) or p.get("img")
        except Exception as e:  # noqa: BLE001 - a page left unpictured, never the run stopped
            log(f"  visuals: couldn't picture {item.rel_path}: {type(e).__name__}")


def _course_template(items, cfg) -> set:
    """The pictures the course repeats: on `course_repeats` or more pages in all, or on
    most pages of one file. Counted once per page, by the picture's own bytes."""
    total, per_file = Counter(), []
    for item in items:
        counts, n = Counter(), 0
        try:
            if item.ext == ".pdf":
                import fitz
                with fitz.open(item.source_path) as doc:
                    n = len(doc)
                    for page in doc:
                        counts.update({_pdf_key(im) for im in page.get_image_info(hashes=True)})
            else:
                from pptx import Presentation
                slides = list(Presentation(str(item.source_path)).slides)
                n = len(slides)
                for slide in slides:
                    counts.update({h for sh in _walk(slide.shapes) for h in [_pic_hash(sh)] if h})
        except Exception:  # noqa: BLE001 - the page pass will report the file
            continue
        total.update(counts)
        per_file.append((counts, n))
    common = {k for k, c in total.items() if c >= _cfg(cfg, "course_repeats")}
    for counts, n in per_file:
        common |= {k for k, c in counts.items()
                   if n >= 4 and c / n > _cfg(cfg, "repeated_share")}
    return common


def _pdf_key(im) -> str:
    d = im.get("digest")
    return "pdf:" + (d.hex() if isinstance(d, (bytes, bytearray)) else str((im.get("width"), im.get("height"), im.get("size"))))


def _walk(shapes):
    from pptx.enum.shapes import MSO_SHAPE_TYPE
    for sh in shapes:
        yield sh
        if sh.shape_type == MSO_SHAPE_TYPE.GROUP:
            yield from _walk(sh.shapes)


def _pic_hash(sh):
    if not hasattr(sh, "image"):
        return None
    try:
        return "pptx:" + hashlib.sha1(sh.image.blob).hexdigest()
    except Exception:  # noqa: BLE001 - a picture placeholder with nothing in it
        return None


# ---------------------------------------------------------------- PDF

def _pdf_pages(path, cfg, common=frozenset(), *, render=True) -> list[dict]:
    import fitz  # PyMuPDF

    share_min = _cfg(cfg, "min_picture_share")
    drawings_min = _cfg(cfg, "min_drawings")
    sparse = _cfg(cfg, "sparse_text_chars")
    dpi = _cfg(cfg, "dpi")

    out = []
    with fitz.open(path) as doc:
        for i, page in enumerate(doc, 1):
            area = abs(page.rect) or 1.0
            text = page.get_text("text").strip()
            pics = [im for im in page.get_image_info(hashes=True) if _pdf_key(im) not in common]
            share = min(1.0, sum(abs(fitz.Rect(im["bbox"]) & page.rect) for im in pics) / area)
            try:
                drawings = len(page.get_drawings())
            except Exception:  # noqa: BLE001
                drawings = 0

            kind, why = None, ""
            if share >= share_min:
                kind = "scan" if share > .8 and len(text) < sparse else "picture"
                why = f"pictures cover {round(share * 100)}% of the page"
            elif drawings >= drawings_min:
                kind, why = "diagram", f"{drawings} drawn shapes"
            elif len(text) < sparse and (pics or drawings >= 5):
                kind, why = "picture", f"almost no text ({len(text)} characters)"
            if not kind:
                continue
            score = share + min(drawings, 300) / 300 + (0.4 if len(text) < sparse else 0)
            img = _jpg(page.get_pixmap(dpi=dpi), cfg) if render else None
            out.append({"page": i, "kind": kind, "why": why, "score": round(score, 3),
                        "img": img, "first": _first_line(text)})
    return out


def _jpg(pix, cfg) -> bytes:
    import fitz
    if pix.alpha or pix.n > 3:
        pix = fitz.Pixmap(fitz.csRGB, pix)
    return pix.tobytes("jpg", jpg_quality=_cfg(cfg, "jpg_quality"))


# ---------------------------------------------------------------- PowerPoint

def _pptx_pages(path, cfg, common=frozenset(), *, render=True) -> list[dict]:
    from pptx import Presentation
    from pptx.enum.shapes import MSO_SHAPE_TYPE

    prs = Presentation(str(path))
    slide_area = (prs.slide_width or 1) * (prs.slide_height or 1)
    slides = list(prs.slides)
    walk = _walk

    rendered = _render_pptx(path, cfg) if render else {}   # {slide: jpg}, when LibreOffice is here
    share_min = _cfg(cfg, "min_picture_share")
    out = []
    for i, slide in enumerate(slides, 1):
        pics, charts, groups, words = [], 0, 0, 0
        for sh in walk(slide.shapes):
            h = _pic_hash(sh)
            if h and h not in common:
                pics.append(sh)
            if getattr(sh, "has_chart", False) and sh.has_chart:
                charts += 1
            if sh.shape_type == MSO_SHAPE_TYPE.GROUP and len(sh.shapes) >= 3:
                groups += 1
            if getattr(sh, "has_text_frame", False) and sh.has_text_frame:
                words += len(sh.text_frame.text.split())
        share = min(1.0, sum((p.width or 0) * (p.height or 0) for p in pics) / slide_area)

        kind, why = None, ""
        if charts:
            kind, why = "chart", f"{charts} chart(s) — the numbers are in the text too"
        elif share >= share_min:
            kind, why = "picture", f"pictures cover {round(share * 100)}% of the slide"
        elif groups:
            kind, why = "diagram", f"{groups} diagram(s) built from shapes"
        if not kind:
            continue
        score = share + 0.5 * charts + 0.4 * groups + (0.3 if words < 15 else 0)

        img = rendered.get(i)
        if img is None and pics:                   # no LibreOffice: the slide's own picture
            biggest = max(pics, key=lambda p: (p.width or 0) * (p.height or 0))
            img = _as_jpg(biggest.image.blob, cfg)
        first = next((sh.text_frame.text for sh in walk(slide.shapes)
                      if getattr(sh, "has_text_frame", False) and sh.has_text_frame
                      and sh.text_frame.text.strip()), "")
        out.append({"page": i, "kind": kind, "why": why, "score": round(score, 3),
                    "img": img, "first": _first_line(first)})
    return out


def _soffice() -> str | None:
    for c in (shutil.which("soffice"), "/Applications/LibreOffice.app/Contents/MacOS/soffice",
              r"C:\Program Files\LibreOffice\program\soffice.exe"):
        if c and Path(c).exists():
            return c
    return None


def _render_pptx(path, cfg) -> dict[int, bytes]:
    """Every slide as a PNG, through LibreOffice when it is installed; {} otherwise."""
    soffice = _soffice()
    if not soffice:
        return {}
    import fitz
    with tempfile.TemporaryDirectory() as tmp:
        try:
            subprocess.run([soffice, "--headless", "--convert-to", "pdf", "--outdir", tmp,
                            str(path)], capture_output=True, timeout=180, check=False)
        except Exception:  # noqa: BLE001
            return {}
        pdf = next(Path(tmp).glob("*.pdf"), None)
        if not pdf:
            return {}
        # LibreOffice leaves hidden slides out of the PDF: its page i is the i-th slide that's shown
        shown = _shown_slides(path)
        with fitz.open(pdf) as doc:
            if shown is None or len(shown) != len(doc):
                shown = list(range(1, len(doc) + 1))
            return {shown[i]: _jpg(p.get_pixmap(dpi=_cfg(cfg, "dpi")), cfg) for i, p in enumerate(doc)}


def _shown_slides(path) -> list[int] | None:
    """The numbers of a deck's slides that aren't hidden (show="0"), or None when it can't be read."""
    try:
        from pptx import Presentation
        return [i for i, s in enumerate(Presentation(str(path)).slides, 1) if s._element.get("show") != "0"]
    except Exception:  # noqa: BLE001
        return None


def _as_jpg(blob: bytes, cfg) -> bytes | None:
    """A picture from inside a deck, as JPEG, scaled down: they can be huge."""
    try:
        import fitz
        pix = fitz.Pixmap(blob)
        while pix.width > 1400:
            pix.shrink(1)
        return _jpg(pix, cfg)
    except Exception:  # noqa: BLE001 - an EMF/WMF picture PyMuPDF can't open
        return None


def _first_line(text: str) -> str:
    for line in (text or "").splitlines():
        line = " ".join(line.split())
        if line:
            return line[:90]
    return ""
