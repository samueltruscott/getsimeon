"""What changed in a Canvas course since a plan was built — with no model.

A plan remembers the export it was built from as `source.json`: which Canvas course it
came from, and every file in the export with a fingerprint of its contents (a hash, not
the file). A later export of the same course is compared with that:

- **added**: new lectures, readings, past papers, announcements, assignments
- **changed**: the same file with different contents (a page edited, slides re-uploaded,
  a due date moved — assignments carry theirs in the text)
- **removed**: gone from Canvas, or hidden again
- **moved**: the same contents under a new name or folder

It needs nothing but the two: the old export is not kept. `--against` also takes an older
export itself, zip or folder, and then compares the same way.

    python -m course_context diff "<new export>" --against src/subjects/<id>/source.json -o <scratch>

That writes `source.json` for the new export (the plan's record, once the update is
done), `changes.json` and `CHANGES.md`. Without `--against` everything is "added", which
is how a first build records its source.
"""

from __future__ import annotations

import hashlib
import json
import re
import zipfile
from datetime import date
from pathlib import Path

from .utils import linked

FORMAT = 1
# The one line an export writes differently every time, whatever the course did.
VOLATILE = re.compile(r"(?m)^created: .*\n")
CANVAS_URL = re.compile(r"https://([^/\s)]+)/courses/(\d+)")
KINDS = ("Files", "Pages", "Assignments", "Modules", "Announcements", "Discussions")


def manifest(source: str | Path) -> dict:
    """The record of one export: where it came from, and every file's fingerprint."""
    src = Path(source).expanduser()
    files: dict[str, dict] = {}
    index = ""
    for rel, data in _walk(src):
        if rel.endswith(".md"):
            data = VOLATILE.sub("", data.decode("utf-8", errors="replace"), count=1).encode("utf-8")
        elif rel == "course.json":                # the export's own data: its time changes every export
            data = re.sub(rb'"exported_at":\s*"[^"]*",?', b"", data)
        files[rel] = {"sha1": hashlib.sha1(data).hexdigest(), "size": len(data)}
        if rel == "Course Index.md":
            index = data.decode("utf-8", errors="replace")
    if not files:
        raise ValueError(f"Nothing to read in {src} — is it a Simeon course export?")
    title = next((l[2:].strip() for l in index.splitlines() if l.startswith("# ")), "")
    code = (re.search(r"\*\*Code:\*\*\s*(.+?)\s*$", index, re.M) or [None, ""])[1]
    url = CANVAS_URL.search(index)
    return {
        "format": FORMAT,
        "course": title or _course_name(src),
        "code": "" if code == "—" else code,
        "canvas": {"host": url.group(1), "course_id": url.group(2)} if url else None,
        "export": src.name,
        "made": date.today().isoformat(),
        "files": dict(sorted(files.items())),
    }


def compare(new: dict, old: dict | None) -> dict:
    """Two records → what was added, changed, removed and moved."""
    if old is None:
        return {"baseline": False, "added": sorted(new["files"]), "changed": [], "removed": [],
                "moved": [], "unchanged": 0}
    a, b = old["files"], new["files"]
    added = [p for p in b if p not in a]
    removed = [p for p in a if p not in b]
    changed = [p for p in b if p in a and a[p]["sha1"] != b[p]["sha1"]]
    # the same contents under a new path is a move, not a loss and a gain
    gone = {}
    for p in removed:
        gone.setdefault(a[p]["sha1"], []).append(p)
    moved = []
    for p in list(added):
        olds = gone.get(b[p]["sha1"])
        if olds:
            was = olds.pop(0)
            moved.append([was, p])
            added.remove(p)
            removed.remove(was)
    return {"baseline": True, "added": sorted(added), "changed": sorted(changed),
            "removed": sorted(removed), "moved": sorted(moved),
            "unchanged": sum(1 for p in b if p in a and a[p]["sha1"] == b[p]["sha1"])}


def write_changes(source: str | Path, out_dir: str | Path, against: str | Path | None = None) -> dict:
    new = manifest(source)
    old = _load_against(against) if against else None
    ch = compare(new, old)
    if old and old.get("canvas") and new.get("canvas") and \
            old["canvas"].get("course_id") != new["canvas"].get("course_id"):
        ch["other_course"] = True
    ch["old"] = {k: old.get(k) for k in ("course", "code", "export", "made")} if old else None
    ch["new"] = {k: new.get(k) for k in ("course", "code", "export", "made")}
    out = Path(out_dir).expanduser()
    out.mkdir(parents=True, exist_ok=True)
    (out / "source.json").write_text(json.dumps(new, ensure_ascii=False, indent=1), encoding="utf-8")
    (out / "changes.json").write_text(json.dumps(ch, ensure_ascii=False, indent=1), encoding="utf-8")
    (out / "CHANGES.md").write_text(_markdown(ch), encoding="utf-8")
    return ch


# ---------------------------------------------------------------- reading an export

def _walk(src: Path):
    """(path inside the export, bytes) for every file, whichever way it came: the zip,
    the zip unpacked, or a folder holding one of those. Paths are relative to the
    export's own top folder ("Simeon - <course>/"), so two exports line up."""
    if src.is_file() and src.suffix.lower() == ".zip":
        with zipfile.ZipFile(src) as z:
            names = [n for n in z.namelist() if not n.endswith("/") and not _junk(n)]
            root = _common_root(names)
            for n in names:
                yield n[len(root):], z.read(n)
        return
    if src.is_dir():
        paths = [p for p in src.rglob("*") if p.is_file() and not linked(p, src)
                 and not _junk(p.relative_to(src).as_posix())]
        rels = [p.relative_to(src).as_posix() for p in paths]   # as a zip names them, on Windows too
        root = _common_root(rels)
        for p, rel in zip(paths, rels):
            yield rel[len(root):], p.read_bytes()
        return
    raise ValueError(f"{src} is not a zip or a folder.")


def _junk(rel: str) -> bool:
    parts = rel.split("/")
    return any(p.startswith(".") or p == "__MACOSX" for p in parts)


def _common_root(rels: list[str]) -> str:
    """"Simeon - X/" when every path starts with the same top folder, else ""."""
    tops = {r.split("/", 1)[0] for r in rels if "/" in r}
    if len(tops) == 1 and all("/" in r for r in rels):
        return tops.pop() + "/"
    return ""


def _course_name(src: Path) -> str:
    name = src.stem if src.suffix.lower() == ".zip" else src.name
    return name.removeprefix("Simeon - ").removeprefix("SuperCanvas - ")


def _load_against(against: str | Path) -> dict:
    p = Path(against).expanduser()
    if p.suffix.lower() == ".json":
        rec = json.loads(p.read_text(encoding="utf-8"))
        if "files" not in rec:
            raise ValueError(f"{p} is not a source record (no files in it).")
        return rec
    return manifest(p)


# ---------------------------------------------------------------- the readable report

def _kind(rel: str) -> str:
    top = rel.split("/", 1)[0]
    return top if top in KINDS else "Course"


def _markdown(ch: dict) -> str:
    n = {k: len(ch[k]) for k in ("added", "changed", "removed", "moved")}
    lines = ["# What changed in the course", ""]
    if not ch["baseline"]:
        lines += ["No record of an earlier export, so everything below is listed as new. "
                  "Compare it with the plan itself: what the plan's days and questions already "
                  "cover is not new.", ""]
    else:
        old, new = ch["old"] or {}, ch["new"]
        lines += [f"From `{old.get('export', '?')}` ({old.get('made', '?')}) to `{new['export']}` ({new['made']}).", ""]
        if ch.get("other_course"):
            lines += ["**These are exports of two different Canvas courses.** Check before going on.", ""]
        lines += [f"{n['added']} added · {n['changed']} changed · {n['removed']} removed · "
                  f"{n['moved']} moved or renamed · {ch['unchanged']} the same", ""]
        if not any(n.values()):
            lines += ["**Nothing has changed.** The plan is up to date with Canvas.", ""]

    def group(title: str, paths: list[str], note: str = ""):
        if not paths:
            return
        lines.append(f"## {title} ({len(paths)})")
        if note:
            lines.append(note)
        lines.append("")
        for kind in (*KINDS, "Course"):
            mine = [p for p in paths if _kind(p) == kind]
            if mine:
                lines.append(f"**{kind}**")
                lines.extend(f"- `{p}`" for p in mine)
                lines.append("")

    group("Added", ch["added"])
    group("Changed", ch["changed"], "The same file, with different contents. Read the new version.")
    group("Removed", ch["removed"], "No longer in the export: taken down, hidden, or not included this time.")
    if ch["moved"]:
        lines += [f"## Moved or renamed ({n['moved']})", ""]
        lines += [f"- `{a}` → `{b}`" for a, b in ch["moved"]]
        lines.append("")
    return "\n".join(lines)
