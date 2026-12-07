"""Copies made from other files are current: rebuilt here, in a temporary folder, and compared with what's in git.

    python3 tests/test_stale.py

- the public demo (site/app.html) and the phone page (site/phone.html), as site/build_site.py makes them from today's
  src/ (only the time each was built may differ); a fix to the study page has to reach them by a rebuild and a push
- help, in three languages (site/help.html, sv-help.html, nl-help.html), from site/help.py and its translations
- the Windows app's copy of Simeon runs (desktop/ui/run-game.html) and of his sprite (desktop/ui/simeon-sprite.js),
  as desktop/make_ui_assets.py makes them

On a failure it names the command that brings the copy up to date. Nothing in the repo is touched.
"""
import contextlib, io, json, os, re, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "site"))
fails = passes = 0


def ok(label, cond, fix=""):
    global fails, passes
    if cond:
        passes += 1
    else:
        fails += 1
    print(f"  {'PASS' if cond else 'FAIL'}  {label}{'' if cond else '  → ' + fix}")


def same_page(a: str, b: str) -> bool:
    """Two builds of the study page, alike but for when each was made."""
    built = re.compile(r'const PAGE_BUILT = Number\("\d+"\)')
    return built.sub("", a) == built.sub("", b)


with contextlib.redirect_stdout(io.StringIO()):
    import build_site                                   # site/build_site.py: only its functions, nothing written

print("The site's pages made from the study page:")
with tempfile.TemporaryDirectory() as tmp:
    for name, make in (("app.html", build_site.demo_page), ("phone.html", build_site.phone_page)):
        out = os.path.join(tmp, name)
        with contextlib.redirect_stdout(io.StringIO()):
            make(out)
        ok(f"site/{name} is today's src/", same_page(Path(out).read_text(encoding="utf-8"),
                                                    (ROOT / "site" / name).read_text(encoding="utf-8")),
           "python3 site/build_site.py, then push")

print("\nHelp:")
import help as helpcentre                               # site/help.py
for lang, name in (("en", "help.html"), ("sv", "sv-help.html"), ("nl", "nl-help.html")):
    ok(f"site/{name} is site/help.py's", helpcentre.render(build_site.FAVICON, lang) == (ROOT / "site" / name).read_text(encoding="utf-8"),
       "python3 site/build_site.py, then push")

print("\nThe Windows app's copies:")
ok("desktop/ui/run-game.html is game/run.html", (ROOT / "desktop/ui/run-game.html").read_bytes() == (ROOT / "game/run.html").read_bytes(),
   "python3 desktop/make_ui_assets.py")
frames = json.loads((ROOT / "src/simeon_frames.json").read_text())
pal = eval(re.search(r"PALETTE = (\{.*?\})", (ROOT / "src/squirrel.py").read_text(), re.S).group(1))
sprite = {"frames": {k: frames[k] for k in ("idleA", "idleB", "runA", "runB")}, "pal": pal}
have = re.search(r"window\.SIMEON_SPRITE = (.*);\s*$", (ROOT / "desktop/ui/simeon-sprite.js").read_text(), re.S)
ok("desktop/ui/simeon-sprite.js is src/'s frames and colours", bool(have) and json.loads(have.group(1)) == sprite,
   "python3 desktop/make_ui_assets.py")

print(f"\n{passes} checks passed, {fails} failed.")
sys.exit(1 if fails else 0)
