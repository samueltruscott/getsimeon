"""A plan's versions: src/versions.py, on a copy of the template plan in a temp folder.

Saving a version, recording an update (what it added and corrected), recording it again,
going back to an earlier version and forward again, and the log Simeon is handed. Nothing
here touches src/subjects.

    python3 tests/test_versions.py        (any Python 3.10+; the engine's venv will do)
"""
import sandbox  # noqa: F401  SIMEON_DATA_DIR in a temp folder, and a guard on the real one (B-7)
import json, os, shutil, subprocess, sys, tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
fails = 0


def ok(label, cond, detail=""):
    global fails
    print(("  PASS  " if cond else "  FAIL  ") + label + (f"  → {detail}" if detail else ""))
    fails += 0 if cond else 1


tmp = tempfile.mkdtemp(prefix="simeon-versions-")
subjects = os.path.join(tmp, "src", "subjects")
os.makedirs(subjects)
shutil.copy(os.path.join(ROOT, "src", "subjects", "__init__.py"), subjects)
for d in ("_lib", "_template"):
    shutil.copytree(os.path.join(ROOT, "src", "subjects", d), os.path.join(subjects, d),
                    ignore=shutil.ignore_patterns("__pycache__"))
plan = os.path.join(subjects, "demo")
shutil.copytree(os.path.join(subjects, "_template"), plan)
with open(os.path.join(plan, "__init__.py"), encoding="utf-8") as fh:
    init = fh.read()
with open(os.path.join(plan, "__init__.py"), "w", encoding="utf-8") as fh:
    fh.write(init.replace('id="example"', 'id="demo"'))


def v(*args):
    r = subprocess.run([sys.executable, os.path.join(ROOT, "src", "versions.py"), "--subjects-dir", subjects, *args],
                       capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def history():
    with open(os.path.join(plan, "history.json"), encoding="utf-8") as fh:
        return json.load(fh)["versions"]


def add_question(qid, change_first=False):
    with open(os.path.join(plan, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write(f'\nQ.append(dict(Q[0], id="{qid}", num="New"))\n')
        if change_first:
            fh.write('Q[0] = dict(Q[0], answer=Q[0]["answer"] + " (corrected)")\n')


def source(course_id="4242", export="Simeon - Demo.zip"):
    p = os.path.join(tmp, f"source-{export}.json")
    with open(p, "w", encoding="utf-8") as fh:
        json.dump({"format": 1, "course": "Demo", "code": "EX101", "export": export, "made": "2026-10-15",
                   "canvas": {"host": "school.instructure.com", "course_id": course_id},
                   "files": {"Files/Lecture 1.pdf": {"sha1": "ab", "size": 2}}}, fh)
    return p


try:
    print("A plan built before Simeon kept a history:")
    code, out = v("snapshot", "demo")
    ok("its current version is saved, as version 1", code == 0 and os.path.isdir(os.path.join(subjects, ".versions", "demo", "v1")), out.strip())
    code, out = v("snapshot", "demo")
    ok("…and saving it again changes nothing", "already saved" in out, out.strip())

    print("\nAn update:")
    add_question("EX-NEW-1", change_first=True)
    code, out = v("record", "demo", "--kind", "update", "--source", source(), "--summary", "Lecture 3 and a correction")
    ok("it's version 2, with what it added and corrected", code == 0 and "Version 2" in out
       and "added questions: EX-NEW-1" in out and "changed questions: EX-1" in out, out.strip().splitlines()[0] if out else "")
    h = history()
    ok("the log starts with how the plan was first built", h[0]["version"] == 1 and h[0]["kind"] == "build" and h[0]["date"] is None)
    ok("…and the update says what it came from", h[1]["export"] == "Simeon - Demo.zip" and h[1]["canvas"]["course_id"] == "4242"
       and h[1]["summary"] == "Lecture 3 and a correction")
    ok("the export's record is kept with the plan, for the next update",
       json.load(open(os.path.join(plan, "source.json")))["canvas"]["course_id"] == "4242")

    add_question("EX-NEW-2")
    code, out = v("record", "demo", "--kind", "update", "--source", source(), "--summary", "Lecture 3, a correction, one more")
    h = history()
    ok("recorded again after a fix, it redoes the same version", len(h) == 2 and h[1]["version"] == 2
       and h[1]["added"]["questions"] == ["EX-NEW-1", "EX-NEW-2"], [e["version"] for e in h])

    print("\nSimeon is handed the log:")
    r = subprocess.run([sys.executable, "-c", "import json, sys; sys.path.insert(0, sys.argv[1]); import subjects; "
                        "print(json.dumps(subjects.load(['demo'])[0].get('history')))", os.path.join(tmp, "src")],
                       capture_output=True, text=True)
    carried = json.loads(r.stdout or "null")
    ok("the plan carries its versions", isinstance(carried, list) and carried[-1]["kind"] == "update", r.stderr[-200:])
    ok("…but not the export's record", "source" not in r.stdout or "files" not in (carried[-1] if carried else {}))

    print("\nGoing back:")
    # a course library (course_context library) is the course, not the plan: never in a version, and a restore leaves it
    os.makedirs(os.path.join(plan, "library"))
    with open(os.path.join(plan, "library", "library.json"), "w", encoding="utf-8") as fh:
        fh.write("{}")
    code, out = v("restore", "demo", "1")
    ok("a restore leaves the plan's course library where it is", os.path.exists(os.path.join(plan, "library", "library.json")))
    ok("…and the version saved before it doesn't carry one",
       not os.path.exists(os.path.join(subjects, ".versions", "demo", "v2", "library")))
    qs = open(os.path.join(plan, "questions.py"), encoding="utf-8").read()
    ok("version 1 comes back", code == 0 and "EX-NEW-1" not in qs, out.strip())
    h = history()
    ok("…as a new version that says so", h[-1]["kind"] == "restore" and h[-1]["restored"] == 1 and h[-1]["version"] == 3)
    ok("…with the one it replaced saved first", os.path.isdir(os.path.join(subjects, ".versions", "demo", "v2")))
    code, out = v("list", "demo", "--json")
    info = json.loads(out)["demo"]
    ok("the plan still knows its Canvas course", (info["canvas"] or {}).get("course_id") == "4242", info["canvas"])
    code, out = v("restore", "demo", "2")
    qs = open(os.path.join(plan, "questions.py"), encoding="utf-8").read()
    ok("…and going forward again brings the update back", code == 0 and "EX-NEW-2" in qs, out.strip())
    code, out = v("restore", "demo", "9")
    ok("a version with no saved copy is refused, and says which there are", code != 0 and "saved:" in out, out.strip())

    print("\nA new plan's first version:")
    fresh = os.path.join(subjects, "fresh")
    shutil.copytree(os.path.join(subjects, "_template"), fresh, ignore=shutil.ignore_patterns("history.json", "source.json"))
    with open(os.path.join(fresh, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write(init.replace('id="example"', 'id="fresh"'))
    code, out = v("record", "fresh", "--kind", "build", "--source", source("7", "Simeon - Fresh.zip"), "--summary", "Lectures 1–2")
    h = json.load(open(os.path.join(fresh, "history.json")))["versions"]
    ok("it's version 1, a build, dated", code == 0 and len(h) == 1 and h[0]["kind"] == "build" and h[0]["date"], out.strip())
    ok("…with nothing listed as added: it's all new", "added" not in h[0])
    code, out = v("record", "fresh", "--kind", "build", "--source", source("7", "Simeon - Fresh.zip"), "--summary", "Lectures 1–3")
    h = json.load(open(os.path.join(fresh, "history.json")))["versions"]
    ok("recorded again (a build continued during its last step), it's still one version",
       code == 0 and [(e["version"], e["kind"]) for e in h] == [(1, "build")] and h[0]["summary"] == "Lectures 1–3", h)
    v("snapshot", "fresh")
    add_question("EX-FRESH-1")
    for _ in range(2):
        v("record", "fresh", "--kind", "update", "--summary", "an update")
    h = json.load(open(os.path.join(fresh, "history.json")))["versions"]
    ok("a build, a saved copy, then an update recorded twice: two versions", [(e["version"], e["kind"]) for e in h]
       == [(1, "build"), (2, "update")], h)
    v("snapshot", "fresh")
    code, out = v("record", "fresh", "--kind", "build", "--summary", "built again")
    h = json.load(open(os.path.join(fresh, "history.json")))["versions"]
    ok("…and a build after a saved copy is a new version", [(e["version"], e["kind"]) for e in h]
       == [(1, "build"), (2, "update"), (3, "build")], h)

    print("\nAn update that drops or renames a question (review X2-8):")
    keep = os.path.join(subjects, "keep")
    shutil.copytree(os.path.join(subjects, "_template"), keep, ignore=shutil.ignore_patterns("history.json", "source.json"))
    with open(os.path.join(keep, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write(init.replace('id="example"', 'id="keep"'))
    v("record", "keep", "--kind", "build", "--summary", "built")
    v("snapshot", "keep")
    with open(os.path.join(keep, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write('\nQ[:] = [dict(q, id="EX-1b") if q["id"] == "EX-1" else q for q in Q]\n')
    before = json.load(open(os.path.join(keep, "history.json")))["versions"]
    code, out = v("record", "keep", "--kind", "update", "--summary", "tidied the ids")
    after = json.load(open(os.path.join(keep, "history.json")))["versions"]
    ok("it's refused, naming the question", code != 0 and "EX-1" in out and "Nothing was recorded" in out, out.strip()[-160:])
    ok("…and nothing is recorded", before == after, after)
    code, out = v("record", "keep", "--kind", "update", "--allow-removed", "--summary", "really")
    ok("…unless it's said on purpose", code == 0, out.strip()[-160:])

    print("\nTrying an update again keeps the clean saved copy (review B-1):")
    again = os.path.join(subjects, "again")
    shutil.copytree(os.path.join(subjects, "_template"), again, ignore=shutil.ignore_patterns("history.json", "source.json"))
    with open(os.path.join(again, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write(init.replace('id="example"', 'id="again"'))
    v("record", "again", "--kind", "build", "--summary", "built")
    v("snapshot", "again")                                        # the update's first step
    v1 = os.path.join(subjects, ".versions", "again", "v1")
    clean = open(os.path.join(v1, "questions.py"), encoding="utf-8").read()
    with open(os.path.join(again, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write('\nQ[0] = dict(Q[0], prompt="HALF-UPDATED")\n')   # it stopped halfway, before record
    code, out = v("snapshot", "again")                            # Try again / Start over: saved again
    ok("the saved copy is still the plan from before the update",
       open(os.path.join(v1, "questions.py"), encoding="utf-8").read() == clean, out.strip())
    sides = [n for n in os.listdir(os.path.dirname(v1)) if n.startswith("v1-")]
    ok("…and the half-updated plan is kept beside it, not lost", len(sides) == 1 and "HALF-UPDATED" in
       open(os.path.join(os.path.dirname(v1), sides[0], "questions.py"), encoding="utf-8").read(), sides)
    code, out = v("restore", "again", "1")
    ok("…so a restore gives back the plan from before the update",
       "HALF-UPDATED" not in open(os.path.join(again, "questions.py"), encoding="utf-8").read(), out.strip())

    print("\nA restore keeps flashcards and a summary made since (review B-2):")
    cards = os.path.join(subjects, "cards")
    shutil.copytree(os.path.join(subjects, "_template"), cards, ignore=shutil.ignore_patterns("history.json", "source.json",
                                                                                               "flashcards.json", "summary.json"))
    with open(os.path.join(cards, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write(init.replace('id="example"', 'id="cards"'))
    v("record", "cards", "--kind", "build", "--summary", "built")
    v("snapshot", "cards")
    add_q = 'Q.append(dict(Q[0], id="EX-UPD-1", num="New"))\n'
    with open(os.path.join(cards, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write("\n" + add_q)
    v("record", "cards", "--kind", "update", "--summary", "an update")
    v("snapshot", "cards")                                        # an update that then found nothing: v2 saved
    shutil.copy(os.path.join(subjects, "_template", "flashcards.json"), os.path.join(cards, "flashcards.json"))
    with open(os.path.join(cards, "flashcards.json"), encoding="utf-8") as fh:
        deck = fh.read()
    with open(os.path.join(cards, "flashcards.json"), "w", encoding="utf-8") as fh:
        fh.write(deck.replace("{", '{"note": "MY NEW CARD", ', 1))
    with open(os.path.join(cards, "summary.json"), "w", encoding="utf-8") as fh:
        json.dump({"title": "MY SUMMARY", "sections": []}, fh)
    code, out = v("restore", "cards", "1")
    ok("the restore went back", code == 0 and "EX-UPD-1" not in open(os.path.join(cards, "questions.py"), encoding="utf-8").read(), out.strip())
    ok("…and the deck made since is still there", "MY NEW CARD" in open(os.path.join(cards, "flashcards.json"), encoding="utf-8").read())
    ok("…and the summary too", "MY SUMMARY" in open(os.path.join(cards, "summary.json"), encoding="utf-8").read())
    store = os.path.join(subjects, ".versions", "cards")
    ok("…and the plan as it was before the restore is saved whole, deck and all",
       any("MY NEW CARD" in open(os.path.join(store, n, "flashcards.json"), encoding="utf-8").read()
           for n in os.listdir(store) if os.path.isfile(os.path.join(store, n, "flashcards.json"))), os.listdir(store))

    print("\nThrowing away an update that stopped partway puts the plan back (review X1-4):")
    rv = os.path.join(subjects, "revert")
    shutil.copytree(os.path.join(subjects, "_template"), rv, ignore=shutil.ignore_patterns("history.json", "source.json"))
    with open(os.path.join(rv, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write(init.replace('id="example"', 'id="revert"'))
    v("record", "revert", "--kind", "build", "--summary", "built")
    v("snapshot", "revert")                                       # the update's first step: v1 saved
    clean = open(os.path.join(rv, "questions.py"), encoding="utf-8").read()
    with open(os.path.join(rv, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write('\nQ[0] = dict(Q[0], prompt="HALF-UPDATED")\n')   # stopped before it recorded anything
    with open(os.path.join(rv, "flashcards.json"), "w", encoding="utf-8") as fh:
        fh.write('{"cards": [], "note": "MY DECK"}')
    code, out = v("revert", "revert", "1")
    ok("the plan is as it was before the update", code == 0 and open(os.path.join(rv, "questions.py"), encoding="utf-8").read() == clean, out.strip())
    ok("…with no new version recorded: the update never happened", [e["version"] for e in json.load(open(os.path.join(rv, "history.json")))["versions"]] == [1])
    ok("…a deck made meanwhile is kept", "MY DECK" in open(os.path.join(rv, "flashcards.json"), encoding="utf-8").read())
    sides = [n for n in os.listdir(os.path.join(subjects, ".versions", "revert")) if n.startswith("v1-")]
    ok("…and the half-updated plan is kept beside the clean copy", len(sides) == 1 and "HALF-UPDATED" in
       open(os.path.join(subjects, ".versions", "revert", sides[0], "questions.py"), encoding="utf-8").read(), sides)
    with open(os.path.join(rv, "questions.py"), "a", encoding="utf-8") as fh:
        fh.write('\nQ.append(dict(Q[0], id="EX-REV-1", num="New"))\n')
    v("record", "revert", "--kind", "update", "--summary", "it got as far as recording")
    code, out = v("revert", "revert", "1")
    ok("one that had recorded its version is undone as a restore, logged",
       code == 0 and "EX-REV-1" not in open(os.path.join(rv, "questions.py"), encoding="utf-8").read()
       and json.load(open(os.path.join(rv, "history.json")))["versions"][-1]["kind"] == "restore", out.strip())
    code, out = v("revert", "revert", "9")
    ok("…and a version with no saved copy is refused", code != 0)

    print("\nA plan added from a friend's file, whose folder isn't its id:")
    shared = os.path.join(subjects, "be302b_2")
    os.makedirs(shared)
    with open(os.path.join(shared, "subject.json"), "w", encoding="utf-8") as fh:
        json.dump({"id": "be302b-2", "subject": "Weekend blast"}, fh)
    # the __init__.py import_plan.py writes for a shared plan: it reads subject.json
    with open(os.path.join(shared, "__init__.py"), "w", encoding="utf-8") as fh:
        fh.write('import json\nfrom pathlib import Path\nORDER = 90\n'
                 'SUBJECT = json.loads((Path(__file__).parent / "subject.json").read_text(encoding="utf-8"))\n')
    code, out = v("folder", "be302b-2")
    ok("found by its id", code == 0 and out.strip().endswith("be302b_2"), out.strip())
    code, out = v("snapshot", "be302b-2")
    ok("…and saved before an update, as any plan is", code == 0, out.strip())
    code, out = v("folder", "../escape")
    ok("…but never a path outside the plans", code != 0)
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("\n" + ("ALL VERSION TESTS PASSED" if fails == 0 else f"{fails} FAILURE(S)"))
sys.exit(0 if fails == 0 else 1)
