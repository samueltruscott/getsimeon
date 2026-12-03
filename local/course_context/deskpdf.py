"""A document as an A4 PDF for the Desk, on a computer without the Mac's text system (the Windows app's /desk/convert).

Usage: python deskpdf.py <in-file> <out.pdf>

Reads .docx, .odt, .rtf, .txt and .md: its words, headings, lists and tables, black on white, so they can be
highlighted and searched on the Desk. No Office needed. Prints "empty" and exits 2 when there are no words in it; any
other failure exits 1.
"""
import html
import re
import sys
import zipfile
from pathlib import Path

CSS = """
* { font-family: sans-serif; font-size: 11pt; color: #000; }
p { margin: 0 0 6pt 0; }
h1 { font-size: 20pt; font-weight: bold; margin: 10pt 0 6pt 0; }
h2 { font-size: 16pt; font-weight: bold; margin: 10pt 0 5pt 0; }
h3 { font-size: 13pt; font-weight: bold; margin: 8pt 0 4pt 0; }
"""
MARGIN = 56  # points, as the Mac's


def _e(s):
    return html.escape(s, quote=False)


def _block(text, tag="p"):
    return f"<{tag}>{text}</{tag}>"


def plain_html(data):
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = data.decode("cp1252", "replace")
    return "".join(_block(_e(line) or "&nbsp;") for line in text.splitlines())


def _docx_paragraph(par):
    out = ""
    for run in par.runs:
        t = _e(run.text).replace("\n", "<br/>")
        if not t:
            continue
        if run.bold:
            t = f"<b>{t}</b>"
        if run.italic:
            t = f"<i>{t}</i>"
        out += t
    style = (par.style.name if par.style is not None else "").lower()
    match = re.match(r"heading (\d)", style)
    if match:
        return _block(out, "h" + str(min(int(match.group(1)), 3))) if out else ""
    if style == "title":
        return _block(out, "h1") if out else ""
    if style.startswith("list") and out:
        return _block("•&nbsp;" + out)
    return _block(out) if out else ""


def docx_html(path):
    from docx import Document
    from docx.table import Table
    from docx.text.paragraph import Paragraph

    doc = Document(str(path))
    parts = []
    for item in doc.iter_inner_content():
        if isinstance(item, Paragraph):
            parts.append(_docx_paragraph(item))
        elif isinstance(item, Table):
            # tables come through as lines, as on the Mac
            for row in item.rows:
                cells, seen = [], set()
                for cell in row.cells:
                    if id(cell._tc) in seen:
                        continue
                    seen.add(id(cell._tc))
                    cells.append(_e(cell.text.replace("\n", " ").strip()))
                if any(cells):
                    parts.append(_block("   |   ".join(cells)))
    return "".join(parts)


def odt_html(path):
    from lxml import etree

    text_ns = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
    table_ns = "urn:oasis:names:tc:opendocument:xmlns:table:1.0"
    t = lambda name: "{%s}%s" % (text_ns, name)
    with zipfile.ZipFile(path) as z:
        root = etree.fromstring(z.read("content.xml"), etree.XMLParser(resolve_entities=False, no_network=True))

    def words(el):
        out = _e(el.text or "")
        for child in el:
            if child.tag == t("line-break"):
                out += "<br/>"
            elif child.tag == t("s"):
                out += " " * int(child.get(t("c"), "1"))
            elif child.tag == t("tab"):
                out += "    "
            elif child.tag not in (t("note"), t("annotation")):
                out += words(child)
            out += _e(child.tail or "")
        return out

    parts = []

    def walk(el, bullet=False):
        for child in el:
            if child.tag == t("h"):
                level = min(int(child.get(t("outline-level"), "1")), 3)
                w = words(child)
                if w.strip():
                    parts.append(_block(w, f"h{level}"))
            elif child.tag == t("p"):
                w = words(child)
                if w.strip():
                    parts.append(_block(("•&nbsp;" if bullet else "") + w))
            elif child.tag == t("list"):
                walk(child, True)
            elif child.tag == "{%s}table" % table_ns:
                for row in child.iter("{%s}table-row" % table_ns):
                    cells = ["".join(words(p) for p in cell.iter(t("p"))) for cell in row.findall("{%s}table-cell" % table_ns)]
                    if any(c.strip() for c in cells):
                        parts.append(_block("   |   ".join(cells)))
            else:
                walk(child, bullet)

    walk(root)
    return "".join(parts)


SKIPPED_RTF = {"fonttbl", "colortbl", "stylesheet", "info", "pict", "header", "footer", "headerl", "headerr", "headerf",
               "footerl", "footerr", "footerf", "object", "themedata", "datastore", "latentstyles", "listtable",
               "listoverridetable", "rsidtbl", "generator", "filetbl"}
RTF_TOKEN = re.compile(r"\\([a-zA-Z]+)(-?\d+)? ?|\\'([0-9a-fA-F]{2})|\\([^a-zA-Z])|([{}])|[\r\n]+|([^\\{}\r\n]+)")


def rtf_text(data):
    """The words of an RTF file: its paragraphs, Unicode and code-page characters, without its tables of fonts and pictures."""
    source = data.decode("latin-1")
    if not source.lstrip().startswith("{\\rtf"):
        raise ValueError("not RTF")
    out, stack, skip, uc, pending = [], [], False, 1, 0
    bytes_ = bytearray()

    def flush():
        if bytes_:
            out.append(bytes(bytes_).decode("cp1252", "replace"))
            bytes_.clear()

    for m in RTF_TOKEN.finditer(source):
        word, arg, hexa, sym, brace, chunk = m.groups()
        if brace == "{":
            stack.append((skip, uc))
        elif brace == "}":
            if stack:
                skip, uc = stack.pop()
        elif sym is not None:
            if sym == "*":
                skip = True
            elif not skip and sym in "\\{}":
                flush()
                out.append(sym)
            elif not skip and sym == "~":
                flush()
                out.append(" ")
        elif hexa is not None:
            if pending:
                pending -= 1
            elif not skip:
                bytes_.append(int(hexa, 16))
        elif word is not None:
            if word in SKIPPED_RTF:
                skip = True
            elif word == "uc" and arg:
                uc = int(arg)
            elif word == "u" and arg and not skip:
                flush()
                code = int(arg)
                out.append(chr(code + 65536 if code < 0 else code))
                pending = uc
            elif not skip and word in ("par", "line", "sect", "page", "row"):
                flush()
                out.append("\n")
            elif not skip and word in ("tab", "cell"):
                flush()
                out.append("    ")
        elif chunk is not None:
            take = min(pending, len(chunk))
            pending -= take
            chunk = chunk[take:]
            if chunk and not skip:
                flush()
                out.append(chunk)
    flush()
    return "".join(out)


def rtf_html(data):
    return "".join(_block(_e(line) or "&nbsp;") for line in rtf_text(data).splitlines())


def body_html(path):
    ext = path.suffix.lower().lstrip(".")
    if ext == "docx":
        return docx_html(path)
    if ext == "odt":
        return odt_html(path)
    if ext == "rtf":
        return rtf_html(path.read_bytes())
    if ext in ("txt", "md"):
        return plain_html(path.read_bytes())
    raise ValueError(f"can't read .{ext}")


def to_pdf(body, out):
    import pymupdf

    story = pymupdf.Story(html=body, user_css=CSS)
    writer = pymupdf.DocumentWriter(str(out))
    page = pymupdf.paper_rect("a4")
    where = page + (MARGIN, MARGIN, -MARGIN, -MARGIN)
    more = 1
    while more:
        device = writer.begin_page(page)
        more, _ = story.place(where)
        story.draw(device)
        writer.end_page()
    writer.close()


def main(argv):
    source, out = Path(argv[1]), Path(argv[2])
    body = body_html(source)
    if not re.sub(r"<[^>]+>|&nbsp;|•|\s", "", body):
        print("empty")
        return 2
    to_pdf(body, out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
