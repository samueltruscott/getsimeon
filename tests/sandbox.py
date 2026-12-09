"""Keeps a Python suite out of the student's real Simeon data folder (~/Library/Application Support/Simeon).

    import sandbox            # first, before anything that builds a page or runs src/*.py
    sandbox.env()             # the environment to hand a subprocess (already os.environ's own)

On import it points SIMEON_DATA_DIR at a temporary folder of this run's own (unless it already names one that
isn't the real folder), so every build_app.py, import_plan.py and versions.py the suite starts writes its
plans.json and page-key there. It also notes the real folder's plans.json and page-key, and if either changes
while the suite runs, the suite fails loudly at exit: during the review of 8 Dec 2026 a run of test_import.py
replaced the owner's real plans.json. tests/sandbox.js is the same for the node suites.
"""
import atexit
import os
import shutil
import sys
import tempfile

WATCHED = ("plans.json", "page-key")


def real_folder():
    home = os.path.expanduser("~")
    if sys.platform == "win32":
        return os.path.join(os.environ.get("APPDATA") or home, "Simeon")
    if sys.platform == "darwin":
        return os.path.join(home, "Library", "Application Support", "Simeon")
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share"), "Simeon")


def _same(a, b):
    return os.path.normcase(os.path.realpath(a)) == os.path.normcase(os.path.realpath(b))


def _stamp(folder):
    out = {}
    for name in WATCHED:
        try:
            st = os.stat(os.path.join(folder, name))
            out[name] = (st.st_mtime_ns, st.st_size)
        except OSError:
            out[name] = None
    return out


REAL = real_folder()
_before = _stamp(REAL)
_made = None
_given = os.environ.get("SIMEON_DATA_DIR")
if _given and _same(_given, REAL):
    sys.exit(f"sandbox: SIMEON_DATA_DIR is the real Simeon folder ({REAL}); a test must never write there")
if not _given:
    _made = tempfile.mkdtemp(prefix="simeon-test-data-")
    os.environ["SIMEON_DATA_DIR"] = _made
DATA = os.environ["SIMEON_DATA_DIR"]


def env(**extra):
    """os.environ (with the sandboxed SIMEON_DATA_DIR) plus any extra variables, for subprocess.run(env=…)."""
    e = dict(os.environ)
    e.update({k: str(v) for k, v in extra.items()})
    return e


def check():
    """True unless a test has written to the real folder (see _written_by_a_test)."""
    return _written_by_a_test() is None


def _written_by_a_test():
    """What changed, if a test did it: the page-key (nothing but a build without SIMEON_DATA_DIR makes one when it's
    there already), or a plans.json pointing at a page in a temporary folder. A plans.json pointing at a real
    Simeon.html is a real build (the Simeon app, or a build in another checkout) that happened meanwhile."""
    now = _stamp(REAL)
    if now["page-key"] != _before["page-key"]:
        return "page-key"
    if now["plans.json"] != _before["plans.json"]:
        try:
            import json
            page = json.load(open(os.path.join(REAL, "plans.json"), encoding="utf-8")).get("page", "")
        except (OSError, ValueError):
            return "plans.json (unreadable now)"
        tmp = os.path.realpath(tempfile.gettempdir())
        if not page or not os.path.exists(page) or os.path.realpath(page).startswith(tmp) or "/simeon-" in page:
            return f"plans.json (its page is now {page})"
        sys.stderr.write(f"\nsandbox: the real plans.json was rewritten meanwhile by a build of {page}, not by this suite.\n")
    return None


@atexit.register
def _at_exit():
    if _made:
        shutil.rmtree(_made, ignore_errors=True)
    what = _written_by_a_test()
    if what:
        sys.stderr.write(f"\nGUARD FAIL: a test wrote to the real Simeon folder ({REAL}): {what}.\n")
        sys.stdout.flush(); sys.stderr.flush()
        os._exit(1)
