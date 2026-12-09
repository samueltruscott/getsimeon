# -*- coding: utf-8 -*-
"""A plan's versions: what each build and update did, and a copy of each to go back to.

A plan is built once from a Canvas export, then updated as the course goes on — new
lectures, a past paper, a moved exam (/update-subject). Each of those is a version:

- `src/subjects/<id>/history.json` — the plan's log, one entry per version: when, what
  from, and what it added and changed. It goes into Simeon with the plan, which shows the
  latest update as "What's new".
- `src/subjects/<id>/source.json` — the export the plan now reflects: its Canvas course and
  a fingerprint of every file (see local/course_context/changes.py). The next update is
  compared with it.
- `src/subjects/.versions/<id>/v<N>/` — a copy of the plan's folder as version N was, made
  just before it is changed. Restoring puts one back. (Folders starting with "." are never
  loaded as subjects, and git ignores this one.)

Progress is saved against the plan's `id` and each question's `id`, and none of this
changes either: an update adds, restoring a version takes back what it added, and the
marks on every question that's still there stay put.

    python3 src/versions.py snapshot <id>                 # before changing a plan
    python3 src/versions.py record <id> --kind update --source <scratch>/source.json \\
                                   --summary "Lectures 8–9 and the 2025 paper"
    python3 src/versions.py list [<id>] [--json]
    python3 src/versions.py restore <id> <version>
    python3 src/versions.py folder <id>          # where the plan lives (a shared plan's id may differ from its folder)
"""
import argparse, hashlib, json, os, re, shutil, subprocess, sys
from datetime import date, datetime

HERE = os.path.dirname(os.path.abspath(__file__))
SKIP = shutil.ignore_patterns("__pycache__", ".DS_Store")
# the course library (library.py) isn't part of a version: it's the course, made again from its export
LIBRARY = "library"
# nor are the Desk's files (the Mac app's Desk.swift): the student's own, not the plan's
DESK = "desk"
# nor the app's record of a build's checks (check.md, papers.json, checks.json): how it was checked, not the plan
BUILD = "build"
# What a restore never takes away: made by the student, or for them, beside the plan rather than by its build.
# A restore puts back the plan's questions and days; a deck of flashcards or a summary made since stays.
KEEP = ("history.json", LIBRARY, DESK, BUILD, "flashcards.json", "summary.json", "goal.json", "reports.md")


class Plans:
    """The subjects folder: src/subjects, or another one (the tests make their own)."""

    def __init__(self, subjects_dir=None):
        self.dir = os.path.abspath(subjects_dir or os.path.join(HERE, "subjects"))
        self.store = os.path.join(self.dir, ".versions")

    def folder(self, pid):
        """The plan's folder: src/subjects/<id>, or the one whose plan has that id (a plan added from a friend's
        shared file lives in a folder named for its id with - as _, be302b-2 in be302b_2)."""
        if pid.startswith(".") or "/" in pid or "\\" in pid:
            sys.exit(f"versions: no plan folder {pid!r} in {self.dir}")
        f = os.path.join(self.dir, pid)
        if os.path.isfile(os.path.join(f, "__init__.py")):
            return f
        for name in sorted(os.listdir(self.dir)):
            g = os.path.join(self.dir, name)
            if name.startswith(("_", ".")) or not os.path.isfile(os.path.join(g, "__init__.py")):
                continue
            if self._id_of(g) == pid:
                return g
        sys.exit(f"versions: no plan folder {pid!r} in {self.dir}")

    @staticmethod
    def _id_of(folder):
        """A folder's plan id, without running it: subject.json's (a shared plan), else the "id" in __init__.py."""
        j = os.path.join(folder, "subject.json")
        if os.path.isfile(j):
            try:
                with open(j, encoding="utf-8") as fh:
                    return json.load(fh).get("id")
            except (OSError, ValueError):
                return None
        try:
            with open(os.path.join(folder, "__init__.py"), encoding="utf-8") as fh:
                m = re.search(r"""(?:["']id["']\s*:|\bid\s*=)\s*["']([^"']+)["']""", fh.read())
            return m.group(1) if m else None
        except OSError:
            return None

    # ------------------------------------------------------------ the log

    def history(self, pid):
        p = os.path.join(self.folder(pid), "history.json")
        if os.path.isfile(p):
            with open(p, encoding="utf-8") as fh:
                return json.load(fh)
        return {"versions": []}

    def _save_history(self, pid, h):
        with open(os.path.join(self.folder(pid), "history.json"), "w", encoding="utf-8") as fh:
            json.dump(h, fh, ensure_ascii=False, indent=1)
            fh.write("\n")

    def current(self, pid):
        """The version the plan is at now. A plan built before Simeon kept a history is
        version 1, from before the log began."""
        v = self.history(pid)["versions"]
        return v[-1]["version"] if v else 1

    # ------------------------------------------------------------ what a plan holds

    def digest(self, pid):
        """Enough to tell two versions apart: each question's content, each step's title,
        the exam. Read through Simeon's own loader, in a fresh Python, so the plan is
        read exactly as build_app.py reads it."""
        code = ("import json, sys; sys.path.insert(0, sys.argv[1]); import subjects; "
                "s = subjects.load([sys.argv[2]])[0]; print(json.dumps(s, default=str))")
        r = subprocess.run([sys.executable, "-c", code, os.path.dirname(self.dir), os.path.basename(self.folder(pid))],
                           capture_output=True, text=True)
        if r.returncode:
            sys.exit(f"versions: couldn't load {pid}: {(r.stderr.strip().splitlines() or ['?'])[-1]}")
        s = json.loads(r.stdout)
        h = lambda x: hashlib.sha1(json.dumps(x, sort_keys=True, default=str).encode()).hexdigest()[:16]
        return {
            "questions": {q["id"]: h({k: q.get(k) for k in ("prompt", "answer", "points", "marks")})
                          for q in s.get("questions", [])},
            "days": {str(p["day"]): p.get("title", "") for p in s.get("plan", [])},
            "exam": s.get("examDate") or s.get("exam") or "",
        }

    def files(self, folder):
        """Every file of a plan's folder, by its bytes: what decides whether a copy already holds it."""
        out = {}
        for base, dirs, names in os.walk(folder):
            dirs[:] = sorted(d for d in dirs if d not in ("__pycache__", LIBRARY, DESK, BUILD) and not d.startswith("."))
            for n in sorted(names):
                if n in (".DS_Store", ".digest.json", ".files.json") or n.endswith(".pyc"):
                    continue
                p = os.path.join(base, n)
                with open(p, "rb") as fh:
                    out[os.path.relpath(p, folder).replace(os.sep, "/")] = hashlib.sha1(fh.read()).hexdigest()
        return out

    # ------------------------------------------------------------ copies

    def snapshot(self, pid, quiet=False):
        """Copy the plan as it is now, as its current version. Nothing is copied when the latest copy already
        holds every file as it is now, so running this twice is harmless. A copy is never overwritten: if the plan
        has changed since its version's copy was made (an update stopped halfway, then tried again; flashcards made
        since), that copy stays as it was, the clean one, and the plan as it is now is kept beside it."""
        v = self.current(pid)
        dest = os.path.join(self.store, pid, f"v{v}")
        files = self.files(self.folder(pid))
        if os.path.isdir(dest):
            have = os.path.join(dest, ".files.json")
            if os.path.isfile(have):
                with open(have, encoding="utf-8") as fh:
                    same = json.load(fh) == files
            else:                                # a copy from before .files.json: compare it as it is
                same = self.files(dest) == files
            if same:
                if not quiet:
                    print(f"version {v} of {pid} is already saved")
                return dest
            # keep the clean copy; put the plan as it is now beside it, so nothing is lost either way
            side = f"{dest}-{datetime.now().strftime('%Y%m%d-%H%M%S')}"
            n = 2
            while os.path.exists(side):
                side, n = f"{dest}-{datetime.now().strftime('%Y%m%d-%H%M%S')}-{n}", n + 1
            self._copy(pid, side, files)
            if not quiet:
                print(f"version {v} of {pid} is already saved, and the plan has changed since: that copy is kept as it "
                      f"was, and the plan as it is now is kept beside it → {os.path.relpath(side, os.path.dirname(self.dir))}")
            return dest
        self._copy(pid, dest, files)
        if not quiet:
            print(f"saved version {v} of {pid} → {os.path.relpath(dest, os.path.dirname(self.dir))}")
        return dest

    def _copy(self, pid, dest, files):
        shutil.copytree(self.folder(pid), dest,
                        ignore=shutil.ignore_patterns("__pycache__", ".DS_Store", LIBRARY, DESK, BUILD))
        with open(os.path.join(dest, ".digest.json"), "w", encoding="utf-8") as fh:
            json.dump(self.digest(pid), fh)
        with open(os.path.join(dest, ".files.json"), "w", encoding="utf-8") as fh:
            json.dump(files, fh)

    def saved(self, pid):
        d = os.path.join(self.store, pid)
        if not os.path.isdir(d):
            return []
        return sorted(int(n[1:]) for n in os.listdir(d) if n.startswith("v") and n[1:].isdigit())

    # ------------------------------------------------------------ recording a version

    def record(self, pid, kind, source=None, summary="", export=None, restored=None, allow_removed=False):
        """Log the plan as it is now as a new version, with what changed since the saved
        copy of the one before. `source` is the export's record from `course_context diff`.
        An update that removed or renamed a question is refused, and nothing is recorded: the student's
        marks are kept against each question's id (`allow_removed` for one that really must go)."""
        h = self.history(pid)
        # Recorded again before the next snapshot (a fix after the tests, or a build continued
        # during its last step): that is the same version, so its entry is redone rather than
        # a second one added. Once its copy is saved, a new record really is a new version.
        if h["versions"] and h["versions"][-1]["kind"] == kind \
                and h["versions"][-1]["version"] not in self.saved(pid):
            h["versions"].pop()
        first = not h["versions"]
        before = None
        prev = h["versions"][-1]["version"] if h["versions"] else 1
        copy = os.path.join(self.store, pid, f"v{prev}", ".digest.json")
        if not first or kind != "build":
            if os.path.isfile(copy):
                with open(copy, encoding="utf-8") as fh:
                    before = json.load(fh)
        now = self.digest(pid)
        if first and kind != "build":
            # a plan from before the log: its first entry stands for how it was built
            h["versions"].append({"version": 1, "date": None, "kind": "build",
                                  "summary": "Built before Simeon kept a history.",
                                  "totals": _totals(before or now)})
        entry = {"version": (h["versions"][-1]["version"] + 1) if h["versions"] else 1,
                 "date": date.today().isoformat(), "kind": kind}
        rec = None
        if source:
            with open(source, encoding="utf-8") as fh:
                rec = json.load(fh)
            entry["export"] = rec.get("export")
            if rec.get("canvas"):
                entry["canvas"] = rec["canvas"]
        elif export:
            entry["export"] = os.path.basename(export)
        if summary:
            entry["summary"] = summary.strip()
        if restored is not None:
            entry["restored"] = restored
        elif before is not None:
            bq, nq, bd, nd = before["questions"], now["questions"], before["days"], now["days"]
            entry["added"] = {"questions": [q for q in nq if q not in bq],
                              "days": sorted((int(d) for d in nd if d not in bd or nd[d] != bd[d]))}
            entry["changed"] = {"questions": [q for q in nq if q in bq and nq[q] != bq[q]]}
            entry["removed"] = {"questions": [q for q in bq if q not in nq]}
            if kind == "update" and entry["removed"]["questions"] and not allow_removed:
                gone = entry["removed"]["questions"]
                sys.exit(f"versions: this update removes or renames {len(gone)} question"
                         f"{'s' if len(gone) != 1 else ''} the plan had: {', '.join(gone[:20])}"
                         f"{' …' if len(gone) > 20 else ''}. Progress is saved against each question's id, so "
                         "an update keeps every question, with its id, and only adds or corrects. Put "
                         f"{'them' if len(gone) != 1 else 'it'} back. Nothing was recorded.")
            if before.get("exam") != now.get("exam"):
                entry["exam"] = {"was": before.get("exam"), "now": now.get("exam")}
        entry["totals"] = _totals(now)
        h["versions"].append(entry)
        self._save_history(pid, h)
        if rec is not None:
            with open(os.path.join(self.folder(pid), "source.json"), "w", encoding="utf-8") as fh:
                json.dump(rec, fh, ensure_ascii=False, indent=1)
                fh.write("\n")
        return entry

    # ------------------------------------------------------------ going back

    def restore(self, pid, version):
        if version not in self.saved(pid):
            sys.exit(f"versions: no saved copy of version {version} of {pid} "
                     f"(saved: {', '.join(map(str, self.saved(pid))) or 'none'})")
        self.snapshot(pid, quiet=True)                   # so the restore can be undone
        self._put_back(pid, version)
        return self.record(pid, "restore", restored=version)

    def revert(self, pid, version):
        """Throw away an update that stopped partway (review X1-4): the plan back as the copy saved when it began
        (`version`). Nothing recorded since, and nothing new is recorded: the update never happened. If it had
        recorded its version already, that's undone the usual way, as a restore. Either way the half-changed plan
        is kept beside the clean copy first (snapshot), so nothing is lost."""
        if version not in self.saved(pid):
            sys.exit(f"versions: no saved copy of version {version} of {pid} "
                     f"(saved: {', '.join(map(str, self.saved(pid))) or 'none'})")
        if self.current(pid) != version:
            return self.restore(pid, version)
        self.snapshot(pid, quiet=True)
        self._put_back(pid, version)
        return None

    def _put_back(self, pid, version):
        """The plan's folder as saved copy `version` holds it, keeping what's made apart from the plan (KEEP)."""
        src, folder = os.path.join(self.store, pid, f"v{version}"), self.folder(pid)
        h = self.history(pid)
        for name in os.listdir(folder):
            if name in KEEP:                             # flashcards, a summary, the goal… made since stay
                continue
            p = os.path.join(folder, name)
            shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)
        for name in os.listdir(src):
            if name in (".digest.json", ".files.json") or (name in KEEP and os.path.exists(os.path.join(folder, name))):
                continue
            s, d = os.path.join(src, name), os.path.join(folder, name)
            shutil.copytree(s, d, ignore=SKIP) if os.path.isdir(s) else shutil.copy2(s, d)
        self._save_history(pid, h)


def _totals(d):
    return {"questions": len(d["questions"]), "days": len(d["days"])}


def describe(e):
    """One line for a version, as the Mac app and the report show it."""
    when = datetime.fromisoformat(e["date"]).strftime("%-d %b %Y") if e.get("date") else "before the history"
    what = {"build": "built", "update": "updated", "restore": "restored"}.get(e["kind"], e["kind"])
    bits = []
    a = e.get("added") or {}
    if a.get("days"):
        bits.append(f"{len(a['days'])} new or changed day{'s' if len(a['days']) != 1 else ''}")
    if a.get("questions"):
        bits.append(f"{len(a['questions'])} new question{'s' if len(a['questions']) != 1 else ''}")
    c = (e.get("changed") or {}).get("questions")
    if c:
        bits.append(f"{len(c)} corrected")
    if e.get("exam"):
        bits.append("exam changed")
    if e["kind"] == "restore":
        return f"Version {e['version']} · back to version {e.get('restored', '?')}, {when}"
    tail = (" — " + ", ".join(bits)) if bits else ""
    return f"Version {e['version']} · {what} {when}{tail}"


def main(argv=None):
    ap = argparse.ArgumentParser(description="A plan's versions: save, record, list, restore.")
    ap.add_argument("--subjects-dir", help=argparse.SUPPRESS)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("snapshot"); s.add_argument("id")
    r = sub.add_parser("record"); r.add_argument("id")
    r.add_argument("--kind", choices=["build", "update"], required=True)
    r.add_argument("--source", help="the export's source.json, from `course_context diff`")
    r.add_argument("--export", help="the export's path, when there is no source.json")
    r.add_argument("--summary", default="", help="one line: what this version brought in")
    r.add_argument("--allow-removed", action="store_true", help=argparse.SUPPRESS)
    l = sub.add_parser("list"); l.add_argument("id", nargs="?"); l.add_argument("--json", action="store_true")
    x = sub.add_parser("restore"); x.add_argument("id"); x.add_argument("version", type=int)
    v = sub.add_parser("revert"); v.add_argument("id"); v.add_argument("version", type=int)
    f = sub.add_parser("folder"); f.add_argument("id")
    a = ap.parse_args(argv)
    plans = Plans(a.subjects_dir)

    if a.cmd == "folder":
        print(os.path.relpath(plans.folder(a.id), os.path.dirname(HERE)))
    elif a.cmd == "snapshot":
        plans.snapshot(a.id)
    elif a.cmd == "record":
        e = plans.record(a.id, a.kind, source=a.source, summary=a.summary, export=a.export, allow_removed=a.allow_removed)
        print(describe(e))
        for k in ("added", "changed", "removed"):
            for what, items in (e.get(k) or {}).items():
                if items:
                    print(f"  {k} {what}: {', '.join(map(str, items))}")
    elif a.cmd == "list":
        # by each plan's id, not its folder's name (a shared plan's differ: be302b-2 lives in be302b_2)
        ids = [a.id] if a.id else sorted(plans._id_of(os.path.join(plans.dir, n)) or n for n in os.listdir(plans.dir)
                                         if not n.startswith(("_", ".")) and
                                         os.path.isfile(os.path.join(plans.dir, n, "__init__.py")))
        out = {}
        for pid in ids:
            h = plans.history(pid)["versions"]
            src = os.path.join(plans.folder(pid), "source.json")
            canvas = None
            if os.path.isfile(src):
                with open(src, encoding="utf-8") as fh:
                    rec = json.load(fh)
                canvas = dict(rec.get("canvas") or {}, export=rec.get("export"), made=rec.get("made"))
            if not (canvas or {}).get("course_id"):
                # a restored copy from before the record: the course is still in the log
                known = next((e["canvas"] for e in reversed(h) if e.get("canvas")), None)
                if known:
                    canvas = dict(canvas or {}, **known)
            out[pid] = {"current": plans.current(pid), "saved": plans.saved(pid), "canvas": canvas,
                        "versions": [dict(e, line=describe(e)) for e in h]}
        if a.json:
            print(json.dumps(out, ensure_ascii=False))
        else:
            for pid, v in out.items():
                print(f"{pid}: version {v['current']}" + (f" · saved: {', '.join(map(str, v['saved']))}" if v["saved"] else ""))
                for e in v["versions"]:
                    print("  " + e["line"])
    elif a.cmd == "restore":
        e = plans.restore(a.id, a.version)
        print(describe(e))
    elif a.cmd == "revert":
        e = plans.revert(a.id, a.version)
        print(describe(e) if e else f"{a.id} is back as version {a.version} was")


if __name__ == "__main__":
    main()
