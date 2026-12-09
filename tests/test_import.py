"""src/import_plan.py, in a Simeon folder of the test's own: the student's own plans back from a recovery code
(cleaned, since the box is outside this Mac), finding a plan's folder to delete it, and that a friend's shared plan
can't be made or added any more (each plan is built from the student's own course).
Run: python3 tests/test_import.py"""
import sandbox  # noqa: F401  SIMEON_DATA_DIR in a temp folder, and a guard on the real one (B-7)
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
fails = passes = 0


def ok(label, cond, detail=""):
    global fails, passes
    if cond:
        passes += 1
    else:
        fails += 1
    print(f"  {'PASS' if cond else 'FAIL'}  {label}{'  → ' + str(detail) if detail else ''}")


def run(*args):
    r = subprocess.run([sys.executable, *args], capture_output=True, text=True)
    try:
        return json.loads(r.stdout.strip().splitlines()[-1])
    except (IndexError, json.JSONDecodeError):
        return {"ok": False, "error": "no-json", "stderr": r.stderr[-400:]}


tmp = Path(tempfile.mkdtemp(prefix="simeon-import-"))
try:
    # a Simeon with one plan, the template's: the code, the template and nothing else
    home = tmp / "Simeon"
    shutil.copytree(ROOT / "src", home / "src", ignore=shutil.ignore_patterns("__pycache__", ".versions"))
    subs = home / "src" / "subjects"
    for d in subs.iterdir():
        if d.is_dir() and d.name not in ("_template", "_lib"):
            shutil.rmtree(d)
    shutil.copytree(subs / "_template", subs / "example")
    imp = str(home / "src" / "import_plan.py")
    build = str(home / "src" / "build_app.py")
    subprocess.run([sys.executable, build], cwd=home, check=True, capture_output=True)
    built = (home / "Simeon.html").read_text(encoding="utf-8")
    data = json.JSONDecoder().raw_decode(built, built.index("const DATA = ") + 13)[0]

    print("No sharing:")
    r = subprocess.run([sys.executable, build, "--share", "example", "--out", str(tmp / "x.html")], cwd=home, capture_output=True)
    ok("build_app.py makes no shared file", r.returncode != 0 and not (tmp / "x.html").exists())
    ok("…and the page has no Add a friend's plan, no Share this plan, no Add to my Simeon",
       not any(x in built for x in ("simeon://import", "simeon://share", "importSend", "Add a friend", "sharedNote", "/handover")))
    ok("…but Tell a friend about Simeon, which sends getsimeon.com", "Tell a friend about Simeon" in built)
    ok("import_plan.py adds no friend's plan", run(imp, "add", str(tmp / "x.html"), "--root", str(home)).get("error") == "no-json")

    print("\nPlans back from a recovery code, on a new Mac:")
    mine = dict(data["courses"][0]); mine["id"] = "restored"
    kept = tmp / "kept.json"
    kept.write_text(json.dumps({"v": 1, "courses": [data["courses"][0], mine, {"id": "x"}]}), encoding="utf-8")
    r = run(imp, "restore", str(kept), "--root", str(home))
    ok("the ones not here are added, one already here is left as it is", r.get("ok") and r["added"] == ["restored"]
       and r["kept"] == ["example"] and r["broken"] == ["x"], r)
    rf = subs / "restored"
    ok("…as the student's own", rf.is_dir() and (rf / "subject.json").exists() and not (rf / "shared.json").exists())
    ok("…its flashcards in their own file, as a build writes them", (rf / "flashcards.json").exists()
       and "flashcards" not in json.loads((rf / "subject.json").read_text()))
    b2 = (home / "Simeon.html").read_text(encoding="utf-8")
    ok("…and Simeon is rebuilt with it", '"id": "restored"' in b2 or '"id":"restored"' in b2)
    shutil.rmtree(rf)

    versioned = dict(data["courses"][0]); versioned["id"] = "versioned"
    versioned["history"] = [{"v": 1, "at": "2026-11-01", "what": "built"}, {"v": 2, "at": "2026-11-08", "what": "updated"}]
    vf = tmp / "versioned.json"
    vf.write_text(json.dumps({"v": 1, "courses": [versioned]}), encoding="utf-8")
    r = run(imp, "restore", str(vf), "--root", str(home))
    ok("a plan with versions (the page carries them as a list) is put back, and Simeon builds with it",
       r.get("ok") and r["added"] == ["versioned"], r)
    h = subs / "versioned" / "history.json"
    ok("…its history.json as a build writes it", h.exists() and len(json.loads(h.read_text()).get("versions", [])) == 2)
    h.write_text(json.dumps(versioned["history"]), encoding="utf-8")
    r2 = subprocess.run([sys.executable, build], cwd=home, capture_output=True, text=True)
    ok("…and one an older restore left as a bare list still builds", r2.returncode == 0, r2.stderr[-300:])
    shutil.rmtree(subs / "versioned")
    subprocess.run([sys.executable, build], cwd=home, check=True, capture_output=True)

    carded = dict(data["courses"][0]); carded["id"] = "carded"
    carded["flashcards"] = {"topics": ["Grand challenges & robust action"],
                            "cards": [{"id": "fc-001", "topic": "Grand challenges & robust action", "front": "Q", "back": "A"}]}
    cf = tmp / "carded.json"
    cf.write_text(json.dumps({"v": 1, "courses": [carded]}), encoding="utf-8")
    r = run(imp, "restore", str(cf), "--root", str(home), "--no-build")
    fc = json.loads((subs / "carded" / "flashcards.json").read_text()) if r.get("ok") else {}
    ok("a flashcard's topic comes back as the deck's topic name, not squeezed like an id",
       fc.get("cards", [{}])[0].get("topic") == fc.get("topics", [None])[0] == "Grand challenges & robust action", fc)
    # one restored before the fix: its file has every card's topic squeezed; loaded, they're the deck's names again
    (subs / "carded" / "flashcards.json").write_text(json.dumps({
        "topics": ["Grand challenges & robust action", "Hybrid organisations"],
        "cards": [{"id": "fc-001", "topic": "Grandchallengesrobustaction", "front": "Q", "back": "A"},
                  {"id": "fc-002", "topic": "Hybridorganisations", "front": "Q", "back": "A"},
                  {"id": "fc-003", "topic": "Something else", "front": "Q", "back": "A"}]}), encoding="utf-8")
    r = subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, 'src'); import json, subjects; "
                        "print(json.dumps([k['topic'] for k in subjects.load(['carded'])[0]['flashcards']['cards']]))"],
                       cwd=home, capture_output=True, text=True)
    ok("a deck restored before that fix gets its topics back when Simeon loads it (and nothing else changes)",
       r.returncode == 0 and json.loads(r.stdout.strip().splitlines()[-1])
       == ["Grand challenges & robust action", "Hybrid organisations", "Something else"], r.stdout + r.stderr[-300:])
    shutil.rmtree(subs / "carded", ignore_errors=True)

    print("\nA newer version of a plan this Mac has (another Mac with the same code updated it):")
    ex = subs / "example"
    (ex / "library").mkdir(exist_ok=True); (ex / "library" / "keep.txt").write_text("the course library", encoding="utf-8")
    newer = json.loads(json.dumps(data["courses"][0]))
    newer["title"] = "The newer version"; newer["changed"] = "2026-11-10T16:22:22Z"
    nf = tmp / "newer.json"
    nf.write_text(json.dumps({"v": 1, "courses": [newer]}), encoding="utf-8")
    r = run(imp, "restore", str(nf), "--root", str(home), "--no-build")
    ok("without update: true, the plan here is left as it is", r.get("ok") and r["kept"] == ["example"] and not r["updated"], r)
    newer["update"] = True
    nf.write_text(json.dumps({"v": 1, "courses": [newer]}), encoding="utf-8")
    r = run(imp, "restore", str(nf), "--root", str(home))
    ok("with update: true, it's replaced", r.get("ok") and r["updated"] == ["example"] and not r["added"], r)
    sj = json.loads((ex / "subject.json").read_text()) if (ex / "subject.json").exists() else {}
    ok("…by the newer version, without the update mark", sj.get("title") == "The newer version" and "update" not in sj)
    ok("…the old one saved as a version first, to go back to", any((subs / ".versions" / "example").glob("v*/__init__.py")))
    ok("…the course library left where it was", (ex / "library" / "keep.txt").exists())
    r = subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, 'src'); import subjects; "
                        "print(subjects.load(['example'])[0].get('changed'))"], cwd=home, capture_output=True, text=True)
    ok("…and it's no newer here than where it came from (its files get the time it came with)",
       r.stdout.strip() == "2026-11-10T16:22:22Z", r.stdout + r.stderr[-200:])
    b3 = (home / "Simeon.html").read_text(encoding="utf-8")
    ok("…and Simeon is rebuilt with it", "The newer version" in b3)
    shutil.rmtree(ex); shutil.copytree(subs / "_template", ex); shutil.rmtree(subs / ".versions", ignore_errors=True)
    subprocess.run([sys.executable, build], cwd=home, check=True, capture_output=True)

    print("\nDeleting a plan (the Mac app asks where it is, and bins that folder):")
    w = run(imp, "where", "example", "--root", str(home))
    ok("a plan's folder is found by its id", w.get("ok") and Path(w["folder"]) == (subs / "example").resolve(), w)
    ok("…not one that isn't here", run(imp, "where", "nope", "--root", str(home)).get("error") == "no-plan")
    ok("…and never the template", run(imp, "where", "_template", "--root", str(home)).get("error") == "no-plan")

    print("\nA recovered plan someone has tampered with (it joins this Simeon's own page, which the app trusts):")
    evil = json.loads(json.dumps(data["courses"][0]))
    evil["id"] = "evil"
    evil["blurb"] = 'Fine <b>bold</b> <img src=x onerror="alert(1)"> and <script>steal()</script>end'
    evil["title"] = 'A title" onmouseover="alert(1)'
    q0 = evil["questions"][0]
    q0["id"] = "q1');alert(1);('"
    q0["answer"] = '<div class="eq">PV = 863.84</div><a href="javascript:alert(1)">x</a><svg onload=alert(1)></svg>'
    if isinstance(evil.get("topics"), dict) and evil["topics"]:
        k = next(iter(evil["topics"]))
        evil["topics"]["x'+alert(1)+'"] = evil["topics"].pop(k)
    tampered = tmp / "tampered.json"
    tampered.write_text(json.dumps({"v": 1, "courses": [evil]}), encoding="utf-8")
    t = run(imp, "restore", str(tampered), "--root", str(home), "--no-build")
    ok("it's put back", t.get("ok") and t["added"] == ["evil"], t)
    kept = (subs / "evil" / "subject.json").read_text(encoding="utf-8")
    plan = json.loads(kept)
    ok("…with nothing that runs: no script, no event handler, no javascript: link, no svg",
       not any(x in kept.lower() for x in ("<script", "onerror", "onload", "onmouseover=\"", "javascript:", "<svg")), kept[:300])
    ok("…but what plans are written in kept (bold, a block of working)",
       "<b>bold</b>" in plan["blurb"] and '<div class="eq">PV = 863.84</div>' in plan["questions"][0]["answer"])
    ok("…ids and topic tags only plain characters", all(set(x) <= set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.:+-")
       for x in [q["id"] for q in plan["questions"]] + list((plan.get("topics") or {}).keys())), plan["questions"][0]["id"])
    ok("…and a quote in plain text stays text (the page escapes it in every attribute)", plan["title"] == evil["title"])
    shutil.rmtree(subs / "evil", ignore_errors=True)

    print("\nThe same course built twice, the second keeping the first's id (an older build):")
    shutil.copytree(subs / "_template", subs / "zz2")
    shutil.copytree(subs / "_template", subs / "zz1")
    r = subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, 'src'); import json, subjects; "
                        "print(json.dumps([s['id'] for s in subjects.load(['zz1', 'zz2'])]))"],
                       cwd=home, capture_output=True, text=True)
    ok("both build, the second going by its folder's name (so their progress stays apart)",
       r.returncode == 0 and json.loads(r.stdout.strip().splitlines()[-1]) == ["example", "zz2"], r.stdout + r.stderr)
    shutil.rmtree(subs / "zz1"); shutil.rmtree(subs / "zz2")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print(f"\n{'ALL RESTORE TESTS PASSED' if not fails else str(fails) + ' FAILED'} ({passes} passed)")
sys.exit(1 if fails else 0)
