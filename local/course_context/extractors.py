"""Extract plain text from binary course files (pdf / pptx / docx / xlsx).

Each extractor returns (text, status) where status is "ok", "empty", or
"error:<msg>". Missing libraries degrade to a clear status rather than crashing.
"""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path

from .utils import collapse_ws

# The headings the extractors put before each unit: a long file is cut at one of these, never mid-page.
_UNIT = re.compile(r"^### (Page|Slide) (\d+)\b|^### Sheet: ", re.M)


def cut_at_unit(text: str, max_chars: int) -> tuple[str, str]:
    """The text, kept whole when it fits; otherwise cut at the last page, slide or sheet heading that fits.

    Returns (text, truncated_at): truncated_at is "" when nothing was cut, else what was kept, e.g.
    "pages 1–118 of 240". A file with no such headings (a Word file) is cut at a word, and says how much.
    """
    if text is None:
        return "", ""
    if len(text) <= max_chars:
        return text, ""
    heads = list(_UNIT.finditer(text))
    kept = [m for m in heads if 0 < m.start() <= max_chars]
    if heads and kept:
        cut = kept[-1].start()            # the heading that would start past the cap's page: drop it and what follows
        body = text[:cut].rstrip()
        first = heads[0]
        if first.group(1):                # pages or slides: say their numbers
            unit = "pages" if first.group(1) == "Page" else "slides"
            done = [m for m in heads if m.start() < cut and m.group(2)]
            last_kept = int(done[-1].group(2)) if done else 0
            total = max(int(m.group(2)) for m in heads if m.group(2))
            return body, f"{unit} {int(first.group(2))}–{last_kept} of {total}"
        n_kept = sum(1 for m in heads if m.start() < cut)
        return body, f"sheets 1–{n_kept} of {len(heads)}"
    body = text[:max_chars].rsplit(" ", 1)[0].rstrip()
    return body, f"the first {len(body):,} of {len(text):,} characters"


def extract_all(course, config, *, log=print, progress=None) -> None:
    """Populate `item.text` / `item.extract_status` for every binary item.

    Runs BEFORE enrichment so summaries, concepts, and related-links are built
    from real lecture/seminar content, not just filenames.
    """
    from .utils import sha256

    max_chars = config.get("extract", "max_chars", default=400_000)
    binaries = [it for it in course.items if it.is_binary]
    total = len(binaries)
    for i, item in enumerate(binaries, 1):
        text, status = extract_text(item.source_path)
        item.extract_status = status
        item.text, item.truncated_at = cut_at_unit(text, max_chars)
        item.content_hash = sha256(item.text)
        cut = f", cut: {item.truncated_at}" if item.truncated_at else ""
        log(f"  [{i}/{total}] extract[{status}{cut}]: {item.rel_path}")
        if progress:
            progress(i, total)


def extract_text(path: str | Path) -> tuple[str, str]:
    p = Path(path)
    ext = p.suffix.lower()
    try:
        if ext == ".pdf":
            text = _pdf(p)
        elif ext == ".pptx":
            text = _pptx(p)
        elif ext == ".docx":
            text = _docx(p)
        elif ext == ".xlsx":
            text = _xlsx(p)
        elif ext in (".txt", ".csv", ".tsv", ".tex"):
            text = p.read_text(encoding="utf-8", errors="replace")
        elif ext in (".doc", ".rtf", ".odt") and shutil.which("textutil"):
            text = _textutil(p)
        else:
            return "", f"error:unsupported {ext}"
    except ImportError as e:
        return "", f"error:missing-lib {e.name}"
    except Exception as e:  # noqa: BLE001 - report, never abort the run
        return "", f"error:{type(e).__name__}: {e}"

    text = collapse_ws(text)
    return (text, "ok") if text.strip() else ("", "empty")


def _textutil(p: Path) -> str:
    """An old Word, RTF or OpenDocument file, through macOS's own converter (never a shell)."""
    r = subprocess.run([shutil.which("textutil"), "-convert", "txt", "-stdout", str(p)],
                       capture_output=True, timeout=30, check=False)
    if r.returncode != 0:
        raise ValueError((r.stderr or b"").decode("utf-8", "replace").strip()[:200] or "textutil couldn't read it")
    return r.stdout.decode("utf-8", errors="replace")


def _pdf(p: Path) -> str:
    import fitz  # PyMuPDF

    out = []
    with fitz.open(p) as doc:
        for i, page in enumerate(doc, 1):
            t = page.get_text("text").strip()
            if t:
                out.append(f"### Page {i}\n{t}")
    return "\n\n".join(out)


def _pptx(p: Path) -> str:
    from pptx import Presentation
    from pptx.enum.shapes import MSO_SHAPE_TYPE

    def walk(shapes):
        # into groups too: a diagram of labelled boxes is usually one group
        for sh in shapes:
            yield sh
            if sh.shape_type == MSO_SHAPE_TYPE.GROUP:
                yield from walk(sh.shapes)

    prs = Presentation(str(p))
    out = []
    for i, slide in enumerate(prs.slides, 1):
        lines = []
        for shape in walk(slide.shapes):
            if shape.has_text_frame:
                for para in shape.text_frame.paragraphs:
                    txt = "".join(r.text for r in para.runs).strip()
                    if txt:
                        lines.append(txt)
            if getattr(shape, "has_table", False) and shape.has_table:
                for row in shape.table.rows:
                    cells = [c.text.strip() for c in row.cells]
                    if any(cells):
                        lines.append(" | ".join(cells))
            if getattr(shape, "has_chart", False) and shape.has_chart:
                lines += _chart_lines(shape.chart)
        notes = ""
        if slide.has_notes_slide and slide.notes_slide.notes_text_frame:
            notes = slide.notes_slide.notes_text_frame.text.strip()
        block = f"### Slide {i}\n" + "\n".join(lines) if lines else f"### Slide {i}"
        if notes:
            block += f"\n\n_Speaker notes:_ {notes}"
        out.append(block)
    return "\n\n".join(out)


def _chart_lines(chart) -> list[str]:
    """A chart's numbers, as text: its title, its categories, each series."""
    lines = []
    try:
        title = chart.chart_title.text_frame.text.strip() if chart.has_title else ""
    except Exception:  # noqa: BLE001
        title = ""
    kind = str(chart.chart_type).split(".")[-1].split(" ")[0].lower().replace("_", " ")
    lines.append(f"[Chart: {kind}{' — ' + title if title else ''}]")
    try:
        cats = [str(c) for c in chart.plots[0].categories]
        if cats:
            lines.append("Categories: " + ", ".join(cats))
        for plot in chart.plots:
            for series in plot.series:
                vals = ", ".join("" if v is None else f"{v:g}" for v in series.values)
                lines.append(f"{series.name}: {vals}")
    except Exception:  # noqa: BLE001 - an odd chart: the title is still worth having
        pass
    return lines


def _docx(p: Path) -> str:
    from docx import Document

    doc = Document(str(p))
    out = [para.text for para in doc.paragraphs if para.text.strip()]
    for table in doc.tables:
        for row in table.rows:
            cells = [c.text.strip() for c in row.cells]
            if any(cells):
                out.append(" | ".join(cells))
    return "\n".join(out)


def _xlsx(p: Path) -> str:
    from openpyxl import load_workbook

    wb = load_workbook(str(p), read_only=True, data_only=True)
    out = []
    for ws in wb.worksheets:
        rows = []
        for row in ws.iter_rows(values_only=True):
            vals = [str(v) for v in row if v is not None]
            if vals:
                rows.append(" | ".join(vals))
        if rows:
            more = f"\n… {len(rows) - 200} more rows not shown" if len(rows) > 200 else ""
            out.append(f"### Sheet: {ws.title}\n" + "\n".join(rows[:200]) + more)
    wb.close()
    return "\n\n".join(out)
