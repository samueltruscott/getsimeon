"""After a build or an update: the app's own check of the plan, with no AI (review X1-1, X2-1, X3-2).

    python -m course_context verify-plan <id> --work "<work folder>" [--export "<export>"]

The assistant is asked to run Simeon's checks itself (build-subject's step 7), but its word isn't what decides
whether a plan is ready. The Simeon apps run this once it has finished, before the work folder is cleared:

1. builds the one plan into a page of its own (`build_app.py --subjects <id> --out <tmp>`)
2. runs `tests/test_subjects.js` on that page (`node` from PATH: Node.js, or Simeon's stand-in)
3. runs `check-plan` against the work folder (plancheck.py)
4. after a stepped build (Ollama, steps.py), adds what its own checks left unchecked (`steps/unchecked.json`)

and keeps the record beside the plan, in `src/subjects/<folder>/build/`: `check.json` (what the app shows),
`check.md`, `tests.txt`, and the work folder's `papers.json`, `checks.json` and `traces_raw.json`, so what was
checked survives the work folder. That folder isn't part of a version (versions.py) and new plans aren't in git.

Its last line is `SIMEON CHECK {json}`: {"ok", "things", "summary", "problems", "tests", "built"}. `things` is how
many things weren't checked: check-plan's problems, plus one for tests that failed or couldn't run, plus one for a
plan that won't build. It exits 0 when there's nothing, 1 when there are things to fix. The apps keep the plan
either way, and show "Built, N things not checked", with Continue, when there are any.
"""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

from . import plancheck

ROOT = plancheck.ROOT
KEPT = ("papers.json", "checks.json", "traces_raw.json", "check.md")


def _folder(subject: str) -> Path | None:
    try:
        sys.path.insert(0, str(ROOT / "src"))
        from versions import Plans
        return Path(Plans().folder(subject))
    except (Exception, SystemExit):  # noqa: BLE001
        return None


def _tail(s: str, n: int = 4000) -> str:
    return s if len(s) <= n else "…" + s[-n:]


def verify(subject: str, work: str, export: str | None = None) -> dict:
    w = Path(work)
    problems: list[str] = []
    built, tests, summary, tests_out = False, "not run", "", ""
    with tempfile.TemporaryDirectory() as t:
        page = Path(t) / "plan.html"
        r = subprocess.run([sys.executable, str(ROOT / "src" / "build_app.py"), "--subjects", subject, "--out", str(page)],
                           capture_output=True, text=True, cwd=str(ROOT))
        if r.returncode != 0 or not page.exists():
            problems.append("The plan doesn't build: " + ((r.stderr or r.stdout).strip().splitlines() or ["?"])[-1][:300])
        else:
            built = True
            node = shutil.which("node")
            if node is None:
                tests = "couldn't run"
                problems.append("Simeon's tests couldn't run: no node (Node.js, or Simeon's stand-in in tools/).")
            else:
                try:
                    tr = subprocess.run([node, str(ROOT / "tests" / "test_subjects.js"), str(page)], capture_output=True,
                                        text=True, cwd=str(ROOT), timeout=600)
                    tests_out = (tr.stdout or "") + (tr.stderr or "")
                    tests = "passed" if tr.returncode == 0 else "failed"
                    if tr.returncode != 0:
                        fails = [ln.strip()[6:].strip() for ln in tests_out.splitlines() if ln.strip().startswith("FAIL")]
                        problems.append("Simeon's tests fail on the plan" + (": " + "; ".join(fails[:5]) if fails else "")
                                        + (" …" if len(fails) > 5 else ""))
                except subprocess.TimeoutExpired:
                    tests = "couldn't run"
                    problems.append("Simeon's tests took more than ten minutes, and were stopped.")
    if built:
        code, r = plancheck.report(subject, work, export)
        summary = r["summary"] if r else ""
        if code == 2:
            problems.append("check-plan couldn't check the plan: " + (r["why"] if r else "?"))
        elif r:
            problems += r["problems"]
    # a stepped build's own record (steps.py): jobs whose answers didn't pass its checks after three tries, that
    # check-plan can't see (a model answer's form, a paper whose questions couldn't be listed)
    un = w / "steps" / "unchecked.json"
    if un.is_file():
        try:
            for u in json.loads(un.read_text(encoding="utf-8")):
                if isinstance(u, dict) and not u.get("seen") and not any(str(u.get("what")) in x for x in problems):
                    problems.append(f"{u.get('what')}: " + " ".join(str(x) for x in u.get("why") or []))
        except (OSError, ValueError):
            pass
    out = {"ok": not problems, "things": len(problems), "summary": summary, "problems": problems, "tests": tests,
           "built": built, "id": subject, "date": datetime.now().isoformat(timespec="seconds")}
    folder = _folder(subject)
    if folder is not None and folder.is_dir():
        keep = folder / "build"
        keep.mkdir(exist_ok=True)
        for name in KEPT:
            if (w / name).is_file():
                shutil.copy2(w / name, keep / name)
        (keep / "tests.txt").write_text(_tail(tests_out, 20000) + "\n", encoding="utf-8")
        (keep / "check.json").write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        out["kept"] = str(keep)
    return out


def run(subject: str, work: str, export: str | None = None) -> int:
    try:
        r = verify(subject, work, export)
    except Exception as e:  # noqa: BLE001
        r = {"ok": False, "things": 1, "summary": "", "problems": [f"The check couldn't run: {type(e).__name__}: {e}"],
             "tests": "not run", "built": False, "id": subject}
    print(f"Checked {subject}: " + ("nothing to fix." if r["ok"] else f"{r['things']} things not checked."), flush=True)
    for p in r["problems"]:
        print(f"- {p}", flush=True)
    print("SIMEON CHECK " + json.dumps(r, ensure_ascii=False), flush=True)
    return 0 if r["ok"] else 1
