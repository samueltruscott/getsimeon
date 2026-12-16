"""A build in a git worktree never writes the student's Simeon folder (8 Dec 2026: a plain `python3 src/build_app.py`
in .claude/worktrees/… rewrote the owner's real plans.json, pointing simeon-mcp at that worktree's page and plans).
A copy of src/ is built here three ways, with HOME in a temporary folder, so the real Simeon folder is never in reach:
laid out as a worktree (.git a file), as the main checkout (.git a folder) and as a student's copy (no .git)."""
import sandbox  # noqa: F401  (first: SIMEON_DATA_DIR in a temp folder, and a guard on the real one)
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails = 0


def ok(label, cond, more=""):
    global fails
    fails += 0 if cond else 1
    print(f"  {'PASS' if cond else 'FAIL'}  {label}{'  → ' + more if more and not cond else ''}")


def keep_only_template(d, names):
    if os.path.basename(d) == "subjects":
        return [n for n in names if n not in ("__init__.py", "README.md", "_template", "_lib")]
    return [n for n in names if n in ("__pycache__", "build")]


tmp = tempfile.mkdtemp(prefix="simeon-worktree-")
try:
    for kind in ("worktree", "checkout", "student"):
        copy, home = os.path.join(tmp, kind), os.path.join(tmp, kind + "-home")
        shutil.copytree(os.path.join(ROOT, "src"), os.path.join(copy, "src"), ignore=keep_only_template)
        os.makedirs(home)
        if kind == "worktree":
            open(os.path.join(copy, ".git"), "w").write("gitdir: /nowhere/.git/worktrees/x\n")
        elif kind == "checkout":
            os.makedirs(os.path.join(copy, ".git"))
        env = {k: v for k, v in os.environ.items() if k not in ("SIMEON_DATA_DIR", "SIMEON_TEST_COPY")}
        env["HOME"] = home
        r = subprocess.run([sys.executable, os.path.join(copy, "src", "build_app.py"), "--subjects", "_template"],
                           env=env, capture_output=True, text=True, timeout=300)
        data = os.path.join(home, "Library", "Application Support", "Simeon") if sys.platform == "darwin" \
            else os.path.join(home, ".local", "share", "Simeon")
        built = r.returncode == 0 and os.path.exists(os.path.join(copy, "Simeon.html"))
        plans = os.path.join(data, "plans.json")
        if kind == "worktree":
            ok("a plain build in a git worktree builds its page", built, r.stderr[-300:])
            ok("…and writes no plans.json or page key in the Simeon folder",
               not os.path.exists(plans) and not os.path.exists(os.path.join(data, "page-key")), str(os.listdir(data)) if os.path.isdir(data) else "")
            ok("…and says so", "git worktree" in r.stderr, r.stderr[-300:])
        else:
            ok(f"a plain build in {'the main checkout' if kind == 'checkout' else 'a student’s copy'} still writes plans.json, pointing at its page",
               built and os.path.exists(plans) and os.path.join(copy, "Simeon.html") in open(plans, encoding="utf-8").read(), r.stderr[-300:])
finally:
    shutil.rmtree(tmp, ignore_errors=True)
print(f"\n{'ALL PASSED' if not fails else str(fails) + ' FAILED'}")
sys.exit(1 if fails else 0)
