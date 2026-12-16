# -*- coding: utf-8 -*-
"""The student's own plans, back from their recovery code, and a plan's folder, to delete it.

    python3 src/import_plan.py restore "<plans.json>"               the student's own plans, back
                                                                    from their recovery code
    python3 src/import_plan.py where <id>                           a plan's folder, to delete it

`restore` is for a new Mac: the plans the student's recovery code kept ({"courses": [plan,
…]}, as the study page has them) go back as plans of their own: their notes, flashcards, summary,
history and missing list in their own files beside each, as a build writes them. A plan
already here is left as it is, unless the page marked it `"update": true`: a newer version of it
that another Mac with the same recovery code kept. Then the plan here is saved as a version first
(versions.py snapshot, so it can be put back), and replaced. Either way, its files get the time the
plan came with (`changed`), so it's no newer here than on the Mac it came from. Each comes back
through clean_plan: the box is outside this Mac.

Both commands print one JSON object; a failure is {"ok": false, "error": <code>}, and the Mac
app says what that means, in the student's language.

Plans shared by a friend (an older build_app.py --share) aren't added any more: each plan is
built from the student's own course (docs/features.md, Why there's no sharing).
"""
import argparse
import importlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

ID = re.compile(r"^[a-z0-9][a-z0-9-]*$")
# what test_subjects.js requires of every plan: without these the page can't show it
REQUIRED = ["id", "code", "subject", "title", "exam", "blurb", "planBlurb", "practiceBlurb",
            "refBlurb", "fallBehind", "highlightTitle"]

# ---- a plan from outside, cleaned before it joins this Simeon ----
# A recovered plan came back from the box, outside this Mac: its text is built into the student's own page, which the app's helper
# trusts (its key, PageKey), so nothing in it may run. Its HTML keeps only what plans are written in
# (src/subjects/README.md: bold, lists, tables, a block of working), with no event handlers, styles or
# scripts; the values the page puts inside its own code (ids, topic tags, page names) keep only plain
# characters. A plan built on this Mac never goes through this; one from a recovery always does.
ALLOWED_TAGS = {"b", "strong", "i", "em", "u", "s", "br", "sup", "sub", "p", "div", "span", "small", "ul", "ol", "li",
                "table", "thead", "tbody", "tfoot", "tr", "th", "td", "caption", "h3", "h4", "h5", "hr", "blockquote", "a", "img"}
DROP_WITH_CONTENT = {"script", "style", "iframe", "object", "embed", "svg", "math", "template", "noscript",
                     "textarea", "select", "form", "frameset", "frame", "applet", "base", "link", "meta", "title"}
SAFE_CLASS = re.compile(r"^[A-Za-z0-9 _-]{0,80}$")
SAFE_ID = re.compile(r"[^A-Za-z0-9_.:+-]")
ID_KEYS = {"id", "tag", "topic", "view", "v", "tags", "order", "twin", "kind", "made"}
# the numbers the page puts inside its own code (a day in go('day',{day:…}), a version in seenUpdate(…)): a number, or
# left out. Not inside a map of names (topics: "open" can be a topic's id there)
NUM_KEYS = {"day", "days", "open", "version", "marks", "hours", "minutes", "mins", "minsPerMark"}
MAPS = {"topics", "labels", "rename"}
# never a key: in the page's `const DATA = {…}` "__proto__" sets the object's prototype
BAD_KEYS = {"__proto__", "prototype", "constructor"}
# a figure inside a plan: an image carried in the plan itself, never one fetched from elsewhere
DATA_IMG = re.compile(r"^data:image/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=\s]+$")
SAFE_STYLE = re.compile(r"^(\s*[a-z-]+\s*:\s*[A-Za-z0-9#%.,\s-]*;?)*\s*$")


class _Clean(__import__("html.parser", fromlist=["HTMLParser"]).HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self.out, self.skip = [], 0

    def handle_starttag(self, tag, attrs):
        self._tag(tag, attrs, close=False)

    def handle_startendtag(self, tag, attrs):
        self._tag(tag, attrs, close=True)

    def _tag(self, tag, attrs, close):
        if tag in DROP_WITH_CONTENT:
            if not close:
                self.skip += 1
            return
        if self.skip or tag not in ALLOWED_TAGS:
            return
        kept = []
        for k, v in attrs:
            v = v or ""
            if k == "class" and SAFE_CLASS.match(v):
                kept.append(f' class="{v}"')
            elif k == "type" and tag == "ol" and v in ("1", "a", "A", "i", "I"):
                kept.append(f' type="{v}"')
            elif k in ("colspan", "rowspan") and v.isdigit() and len(v) < 3:
                kept.append(f' {k}="{v}"')
            elif k == "href" and tag == "a" and re.match(r"^https?://[^\s\"'<>`]+$", v):
                kept.append(f' href="{v}" target="_blank" rel="noopener noreferrer"')
            elif k == "src" and tag == "img" and DATA_IMG.match(v):
                kept.append(f' src="{v}"')
            elif k == "alt" and tag == "img":
                kept.append(' alt="' + v.replace("&", "&amp;").replace('"', "&quot;").replace("<", "&lt;").replace(">", "&gt;") + '"')
            elif k == "style" and SAFE_STYLE.match(v) and len(v) < 200:
                kept.append(f' style="{v}"')
        if tag == "img" and not any(a.startswith(" src=") for a in kept):
            return
        self.out.append(f"<{tag}{''.join(kept)}{' /' if close and tag in ('br', 'hr') else ''}>")

    def handle_endtag(self, tag):
        if tag in DROP_WITH_CONTENT:
            self.skip = max(0, self.skip - 1)
            return
        if not self.skip and tag in ALLOWED_TAGS and tag not in ("br", "hr"):
            self.out.append(f"</{tag}>")

    def handle_data(self, data):
        if not self.skip:
            self.out.append(data.replace("<", "&lt;").replace(">", "&gt;"))

    def handle_entityref(self, name):
        if not self.skip:
            self.out.append(f"&{name};")

    def handle_charref(self, name):
        if not self.skip:
            self.out.append(f"&#{name};")


def clean_html(text: str) -> str:
    """Only what a plan is written in: text with nothing tag-like in it ("a < b") is left exactly as it was."""
    if not re.search(r"<[A-Za-z!/?]", text):
        return text
    c = _Clean()
    c.feed(re.sub(r"&(?!#?[A-Za-z0-9]+;)", "&amp;", text))     # a bare & ("S&P 500") stays one, with no ";" put after it
    c.close()
    return "".join(c.out)


# in a flashcard deck a card's topic is one of the deck's topic names ("Grand challenges & robust action"), not an id:
# the page escapes it wherever it shows it, and quotes it with jsq in an onclick
CARD_IDS = frozenset(ID_KEYS - {"topic"})


_DROP = object()


def _number(v):
    """A number as it is; a number written as text, as a number; anything else left out."""
    if isinstance(v, bool) or v is None or isinstance(v, (dict, list)):
        return v
    if isinstance(v, (int, float)):
        return v if math.isfinite(v) else _DROP
    try:
        f = float(str(v).strip())
    except ValueError:
        return _DROP
    if not math.isfinite(f):
        return _DROP
    return int(f) if f.is_integer() else f


def clean_plan(value, key: str = "", ids: frozenset = frozenset(ID_KEYS), in_map: bool = False):
    """The whole plan, every string in it: ids and tags to plain characters, numbers the page puts in its code to
    numbers, the rest to safe HTML."""
    if isinstance(value, dict):
        out = {}
        for k, v in value.items():
            k = str(k)
            if k in BAD_KEYS:
                continue
            ck = SAFE_ID.sub("", k)[:100] if key == "topics" and ids is not CARD_IDS else k
            if ck in BAD_KEYS:
                continue
            c = clean_plan(v, k, CARD_IDS if k == "flashcards" else ids, key in MAPS)
            if c is not _DROP:
                out[ck] = c
        return out
    if isinstance(value, list):
        return [c for c in (clean_plan(v, key, ids, in_map) for v in value) if c is not _DROP]
    if key in NUM_KEYS and not in_map:
        value = _number(value)
        if value is _DROP or not isinstance(value, str):
            return value
    if isinstance(value, str):
        if key in ids and not in_map:
            return SAFE_ID.sub("", value)[:100]
        return clean_html(value)
    if isinstance(value, float) and not math.isfinite(value):
        return _DROP
    return value


class Problem(Exception):
    """A reason the file can't be added, as a code the Mac app turns into words."""


def have(subjects_dir: Path) -> dict:
    """Every plan already here: id → its folder."""
    sys.path.insert(0, str(subjects_dir.parent))
    import subjects
    found = {}
    for name in subjects.names():
        mod = importlib.import_module(f"subjects.{name}")
        sid = getattr(mod, "SUBJECT", {}).get("id")
        if sid:
            found[sid] = subjects_dir / name
    return found


RESTORED_INIT = '''"""A plan restored from the student's recovery code (src/import_plan.py restore).
subject.json is the plan as it was kept. Edit it like any other plan, or update it."""
import json
from pathlib import Path

ORDER = 90
SUBJECT = json.loads((Path(__file__).parent / "subject.json").read_text(encoding="utf-8"))
'''
# what the loader attaches from a file of its own beside the plan (src/subjects/__init__.py)
OWN_FILES = {"notes": "notes.json", "missing": "missing.json", "history": "history.json", "flashcards": "flashcards.json",
             "summary": "summary.json", "labels": "labels.json"}


def _stamp(folder: Path, when) -> None:
    """Every file in a plan put back gets the time the plan came with (subjects.changed reads it back)."""
    try:
        t = datetime.strptime(str(when), "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc).timestamp()
    except ValueError:
        return
    for f in folder.rglob("*"):
        if f.is_file():
            try:
                os.utime(f, (t, t))
            except OSError:
                pass


# what replacing a plan leaves in its folder: the course library and the Desk's files aren't the plan's
KEEP_ON_UPDATE = {"library", "desk"}


def restore(path: str, root: Path, build: bool) -> dict:
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        raise Problem("unreadable")
    plans = data.get("courses") if isinstance(data, dict) else None
    if not isinstance(plans, list) or not plans:
        raise Problem("broken")
    subjects_dir = root / "src" / "subjects"
    here = have(subjects_dir)
    added, updated, kept, broken, written = [], [], [], [], []
    backups = []                      # (folder, copy of it as it was): put back if the build fails
    for plan in plans:
        if (not isinstance(plan, dict) or not ID.match(str(plan.get("id", "")))
                or any(k not in plan for k in REQUIRED) or not isinstance(plan.get("questions"), list)):
            broken.append(str(plan.get("id", "?")) if isinstance(plan, dict) else "?")
            continue
        pid = plan["id"]
        update = plan.get("update") is True and pid in here and pid not in updated
        if (pid in here and not update) or pid in added:
            kept.append(pid)
            continue
        plan = clean_plan({k: v for k, v in plan.items() if k not in ("shared", "update")})
        own = {k: plan.pop(k) for k in list(OWN_FILES) if k in plan}
        if isinstance(own.get("history"), list):      # the page carries the versions; history.json holds {"versions": [...]}
            own["history"] = {"versions": own["history"]}
        if update:
            folder = here[pid]
            sys.path.insert(0, str(root / "src"))
            from versions import Plans
            try:
                Plans(str(subjects_dir)).snapshot(pid, quiet=True)      # the version here, to go back to
            except SystemExit:                                          # not saved, so not replaced
                kept.append(pid)
                continue
            copy = Path(tempfile.mkdtemp(prefix="simeon-update-")) / folder.name
            shutil.copytree(folder, copy, ignore=lambda d, names: [n for n in names if d == str(folder) and n in KEEP_ON_UPDATE])
            backups.append((folder, copy))
            for f in folder.iterdir():
                if f.name in KEEP_ON_UPDATE or (f.name == "history.json" and not own.get("history")):
                    continue
                shutil.rmtree(f) if f.is_dir() else f.unlink()
        else:
            base = pid.replace("-", "_")
            folder, n = subjects_dir / base, 2
            while folder.exists():
                folder = subjects_dir / f"{base}_{n}"
                n += 1
            folder.mkdir(parents=True)
            written.append(folder)
        (folder / "__init__.py").write_text(RESTORED_INIT, encoding="utf-8")
        (folder / "subject.json").write_text(json.dumps(plan, ensure_ascii=False, indent=1), encoding="utf-8")
        for k, v in own.items():
            if v:
                (folder / OWN_FILES[k]).write_text(json.dumps(v, ensure_ascii=False, indent=1), encoding="utf-8")
        _stamp(folder, plan.get("changed"))
        (updated if update else added).append(pid)
    if build and (added or updated):
        r = subprocess.run([sys.executable, str(root / "src" / "build_app.py")], cwd=root,
                           capture_output=True, text=True)
        if r.returncode != 0:
            for f in written:
                shutil.rmtree(f, ignore_errors=True)
            for folder, copy in backups:
                for f in folder.iterdir():
                    if f.name not in KEEP_ON_UPDATE:
                        shutil.rmtree(f, ignore_errors=True) if f.is_dir() else f.unlink()
                shutil.copytree(copy, folder, dirs_exist_ok=True)
            sys.stderr.write(r.stderr)
            raise Problem("build")
    for _, copy in backups:
        shutil.rmtree(copy.parent, ignore_errors=True)
    return {"ok": True, "added": added, "updated": updated, "kept": kept, "broken": broken}


def where(pid: str, root: Path) -> dict:
    """The folder a plan lives in, for the Mac app to move to the Bin when the student deletes
    it on the study page. Only a plan's own folder, never the template or anything outside."""
    sys.path.insert(0, str(root / "src"))
    import subjects
    found = {s["id"]: s for s in subjects.load(None)}
    folder = subjects.FOLDERS.get(pid)
    if pid not in found or not folder or folder.startswith(("_", ".")):
        raise Problem("no-plan")
    return {"ok": True, "id": pid, "folder": str(root / "src" / "subjects" / folder),
            "subject": found[pid].get("subject") or found[pid].get("code") or pid,
            "others": len(found) - 1}


def main() -> int:
    ap = argparse.ArgumentParser(description="Put the student's own plans back from their recovery code, or find a plan's folder.")
    ap.add_argument("command", choices=["restore", "where"])
    ap.add_argument("file", help="the plans file (for where: the plan's id)")
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent), help="the Simeon folder")
    ap.add_argument("--no-build", action="store_true", help="don't rebuild Simeon.html afterwards")
    a = ap.parse_args()
    root = Path(a.root).resolve()
    try:
        if a.command == "where":
            out = where(a.file, root)
        else:
            out = restore(a.file, root, not a.no_build)
    except Problem as p:
        out = {"ok": False, "error": str(p)}
    print(json.dumps(out, ensure_ascii=False))
    return 0 if out["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
