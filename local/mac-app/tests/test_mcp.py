"""simeon-mcp, Simeon inside Claude and Codex (MCP/main.swift): the real server, over stdio as a client starts it, against
the template plan built into a test's own data folder and progress of the test's making. Never the real Simeon folder.

    python3 test_mcp.py <simeon-mcp binary> <the Simeon folder>
"""
import json, os, subprocess, sys, tempfile

BIN, ROOT = sys.argv[1], sys.argv[2]
TMP = tempfile.mkdtemp()
DATA, BACKUPS = os.path.join(TMP, "data"), os.path.join(TMP, "backups")
ENV = dict(os.environ, SIMEON_DATA_DIR=DATA, SIMEON_BACKUP_DIR=BACKUPS, SIMEON_TODAY="2026-05-01")
fails = 0


def check(what, ok):
    global fails
    print(("  ok   " if ok else "  FAIL ") + what)
    fails += 0 if ok else 1


def session(*msgs):
    """Every message to one server, as a client sends them; its replies by id."""
    lines = "".join(json.dumps(m) + "\n" for m in msgs)
    out = subprocess.run([BIN], input=lines, capture_output=True, text=True, env=ENV, timeout=30).stdout
    return {r.get("id"): r for r in map(json.loads, filter(None, out.splitlines()))}


def call(name, **args):
    r = session({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": args}})[1]["result"]
    return r["content"][0]["text"], r["isError"]


print("Simeon in Claude (simeon-mcp):")

# before any plans.json: it says what to do, as an error the assistant can relay
text, err = call("my_plans")
check("with no plans.json yet, it says to open the app", err and "Open the Simeon app" in text)

# the template plan, built as the app builds it but into the test's data folder
subprocess.run([sys.executable, os.path.join(ROOT, "src", "build_app.py"), "--subjects", "_template", "--out", os.path.join(TMP, "x.html")],
               env=ENV, check=True, capture_output=True)
plans = json.load(open(os.path.join(DATA, "plans.json")))
check("the build writes plans.json, readable only by the student", oct(os.stat(os.path.join(DATA, "plans.json")).st_mode & 0o777) == "0o600")
plan = plans["plans"][0]
q1 = next(q for q in plan["questions"] if q["id"] == "EX-1")
check("plans.json is plain text, no HTML", "<" not in json.dumps([q["prompt"] for q in plan["questions"]]))

# progress: EX-1 marked, 1 of 2 points; a recovery code that must never be passed on
os.makedirs(os.path.join(BACKUPS, "Progress"))
state = {"lang": "en", "recover": {"code": "SECRETRECOVERYCODE", "key": "SECRETKEY"},
         "courses": {"example": {"results": {"EX-1": {"hit": 1, "tot": 2, "hits": [True, False], "done": True, "at": "2026-05-01T09:00:00Z"}}}}}
json.dump(state, open(os.path.join(BACKUPS, "Progress", "Latest.json"), "w"))

r = session({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
            {"jsonrpc": "2.0", "id": 3, "method": "no/such"},
            {"jsonrpc": "2.0", "id": 4, "method": "ping"})
check("it answers initialize with the version asked for", r[1]["result"]["protocolVersion"] == "2025-06-18" and "tools" in r[1]["result"]["capabilities"])
check("a notification gets no reply", set(r) == {1, 2, 3, 4})
names = [t["name"] for t in r[2]["result"]["tools"]]
check("the eight tools (the course ones are off until the student turns them on)",
      names == ["my_plans", "today", "quiz_me", "reveal", "save_mark", "weakest_topics", "formula_sheet", "open_in_simeon"])
check("every tool only reads, but save_mark", all(t["annotations"]["readOnlyHint"] == (t["name"] != "save_mark") for t in r[2]["result"]["tools"]))
check("an unknown method is an error", r[3]["error"]["code"] == -32601)
check("ping", r[4]["result"] == {})

everything = []
text, err = call("my_plans"); everything.append(text)
check("my_plans lists the plan with what's marked", not err and "Example" in text and "1 of 4 questions marked" in text)

text, err = call("today"); everything.append(text)
check("today is day 1, with one of its three questions done", "Day 1 of 2" in text and "done, 1/2 marking points" in text and "2 of 3 left" in text)
pace = plan["minsPerMark"]
check("today's minutes are the page's (marks × the plan's pace, at least 3)", f"about {max(3, round(4 * pace)) + max(3, round(6 * pace))} minutes" in text)
check("today links to the day on the page", "x.html#/example/day/1" in text)

# the schedule the page wrote: today's minutes, none, and a schedule gone out of date
today_file = os.path.join(TMP, "today.json")
def with_schedule(date, days):
    json.dump({"date": date, "every": [{"id": "example", "today": {"day": 1}, "next": {"day": 1}}], "schedule": {"on": ["example"], "days": days}}, open(today_file, "w"))
    return call("today")[0]
check("today says what their schedule gives the plan", "about 45 minutes today" in with_schedule("2026-05-01", {"2026-05-01": {"example": 45}}) )
check("…or that it gives it nothing", "Nothing on their schedule" in with_schedule("2026-05-01", {"2026-05-01": {}}))
stale = with_schedule("2026-04-28", {"2026-05-01": {"example": 30}})
check("…from two weeks saved ahead, saying when it was worked out", "about 30 minutes today" in stale and "worked out on 2026-04-28" in stale)
check("…and says so when the page has been shut too long", "isn't known for today" in with_schedule("2026-04-01", {"2026-04-01": {"example": 30}}))
os.remove(today_file)

text, err = call("quiz_me"); everything.append(text)
check("quiz_me asks the next question not done", 'question_id: "example:EX-2"' in text)
q2 = next(q for q in plan["questions"] if q["id"] == "EX-2")
check("…without its model answer", q2["answer"][:40] not in text)
check("…or any of its marking points", not any(p in text for p in q2["points"]))

text, err = call("quiz_me", topic="annuities"); everything.append(text)
check("quiz_me by topic name", '"example:EX-M1"' in text)
text, err = call("quiz_me", topic="nonsense")
check("an unknown topic lists the plan's", "Present value" in text and "Annuities" in text)

text, err = call("reveal", question_id="example:EX-2"); everything.append(text)
check("reveal gives the answer and every marking point", q2["answer"][:40] in text and all(p in text for p in q2["points"]))
text, err = call("reveal", question_id="example:NOPE")
check("reveal of no such question is an error", err)

text, err = call("weakest_topics"); everything.append(text)
check("weakest_topics: present value at 50%, annuities not practised", "Present value" in text and "50% average over 1 marked" in text
      and "Not practised yet" in text and "Annuities" in text)
text, err = call("formula_sheet"); everything.append(text)
check("formula_sheet", not err and plan["formulas"][0][0] in text)
text, err = call("open_in_simeon", page="q", what="example:EX-1"); everything.append(text)
check("open_in_simeon to a question", text.endswith("x.html#/example/q/EX-1"))
text, err = call("today", plan="nope")
check("a plan that isn't there is an error that lists the plans", err and 'plan: "example"' in text)

check("the recovery code is never passed on", not any("SECRET" in t for t in everything))
check("reveal says how to keep the mark", "save_mark" in everything[4])

# a mark saved from the chat: a file in Marks/ for the app to hand to the page, and counted here at once
marks_dir = os.path.join(DATA, "Marks")
text, err = call("save_mark", question_id="example:EX-2", points_got=[1])
check("save_mark keeps it, and says so", not err and f"Saved: 1/{len(q2['points'])} marking points on example:EX-2" in text)
kept = [json.load(open(os.path.join(marks_dir, f))) for f in os.listdir(marks_dir)]
check("…as a file of its own: the plan, the question, which points, when and from where",
      len(kept) == 1 and kept[0]["plan"] == "example" and kept[0]["q"] == "EX-2" and kept[0]["hits"] == [True] + [False] * (len(q2["points"]) - 1)
      and kept[0]["at"].startswith("20") and kept[0]["via"] == "Claude" and os.listdir(marks_dir)[0] == kept[0]["id"] + ".json")
check("…only the student can read it", oct(os.stat(os.path.join(marks_dir, os.listdir(marks_dir)[0])).st_mode & 0o777) == "0o600")
text, err = call("my_plans")
check("…and it counts before the page has taken it", "2 of 4 questions marked" in text)
text, err = call("save_mark", question_id="example:EX-2", points_got=[len(q2["points"]) + 1])
check("a point that isn't there is an error, saving nothing", err and "numbered 1 to" in text and len(os.listdir(marks_dir)) == 1)
text, err = call("save_mark", question_id="example:NOPE", points_got=[])
check("…and so is a question that isn't", err and len(os.listdir(marks_dir)) == 1)
r = session({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "codex-mcp-client", "version": "1"}}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "save_mark", "arguments": {"question_id": "example:EX-1", "points_got": [1, 2], "answer": "PV = 100/1.05"}}})
newest = max((json.load(open(os.path.join(marks_dir, f))) for f in os.listdir(marks_dir)), key=lambda m: m["at"])
check("from Codex, it says Codex, and keeps their answer", not r[2]["result"]["isError"] and newest["via"] == "Codex" and newest["answer"] == "PV = 100/1.05")
for f in os.listdir(marks_dir): os.remove(os.path.join(marks_dir, f))

# set aside on the page: not in the list, but still found by name
state["hidden"] = ["example"]
json.dump(state, open(os.path.join(BACKUPS, "Progress", "Latest.json"), "w"))
text, err = call("my_plans")
check("a plan set aside isn't listed", "Example [" not in text and "1 more set aside" in text)
text, err = call("formula_sheet", plan="example")
check("…but can still be asked for", not err)

# the course tools: only when the student turned them on, reading the course library in the plan's own folder
lib = os.path.join(TMP, "src", "subjects", "example", "library")
os.makedirs(os.path.join(lib, "pages"))
json.dump({"plan": "example", "course": "Example Course", "code": "EX101", "built": "2026-05-01 09:00",
           "documents": [{"id": "l3", "title": "Lecture 3", "kind": "lecture", "module": "Week 1", "file": "Lecture 3.pdf", "unit": "slide",
                          "parts": 2, "status": "ok", "pictures": [{"page": 4, "why": "a diagram", "img": "pages/0-4.jpg",
                                                                   "about": "Three boxes: cash, stock, debtors, in a cycle."}]},
                         {"id": "s", "title": "Exam 2024 solutions", "kind": "solution", "file": "sol.pdf", "unit": "page", "parts": 1, "status": "ok"}],
           "passages": [{"d": 0, "loc": "slide 3", "t": "The cash conversion cycle is days inventory plus days receivables minus days payables."},
                        {"d": 0, "loc": "slide 4", "t": "[What the picture on this slide shows] Three boxes: cash, stock, debtors, in a cycle."},
                        {"d": 1, "loc": "page 1", "t": "Cash conversion cycle answer: 42 days."}],
           "modules": [{"name": "Week 1", "docs": [0, 1]}], "concepts": [{"name": "Cash conversion cycle", "papers": ["2024 Q2, 6 marks"]}]},
          open(os.path.join(lib, "library.json"), "w"))
json.dump({"course": "Example Course", "code": "EX101"}, open(os.path.join(lib, "about.json"), "w"))
open(os.path.join(lib, "pages", "0-4.jpg"), "wb").write(b"\xff\xd8\xff fake")
r = session({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
check("a map alone doesn't add the course tools", [t["name"] for t in r[2]["result"]["tools"]] == names)
open(os.path.join(DATA, "course-tools.on"), "w").close()
r = session({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
course_names = [t["name"] for t in r[2]["result"]["tools"]][len(names):]
check("turned on, the six course tools, all read-only", course_names == ["course_overview", "course_files", "search_course", "read_course", "course_concept", "look_at_page"]
      and all(t["annotations"]["readOnlyHint"] for t in r[2]["result"]["tools"][len(names):]))
text, err = call("search_course", query="cash conversion cycle")
check("search_course finds the passage, cited by file and slide", not err and "Lecture 3 · slide 3" in text)
check("…and leaves solutions out", "42 days" not in text)
text, err = call("search_course", query="debtors")
check("…a pictured slide is found by what the build saw on it", not err and "Lecture 3 · slide 4" in text)
text, err = (lambda r: (r["content"][0]["text"], r["isError"]))(
    session({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "course_concept", "arguments": {"name": "cash conversion cycle"}}})[1]["result"])
check("course_concept: the map's entry and where it's taught", not err and "2024 Q2, 6 marks" in text and "Lecture 3" in text)
r = session({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "look_at_page", "arguments": {"file": "Lecture 3", "page": "4"}}})[1]["result"]
check("look_at_page hands the picture over, with what the build saw", r["content"][1]["type"] == "image" and "Three boxes" in r["content"][0]["text"])
text, err = call("read_course", file="nope")
check("a file that isn't there is an error that says how to find one", err and "search_course" in text)
os.remove(os.path.join(DATA, "course-tools.on"))

# a copy elsewhere (the one packed into Claude's app) hands over to the app's own, which simeon-mcp.path names
pointer, newer = os.path.join(DATA, "simeon-mcp.path"), os.path.join(TMP, "newer-simeon-mcp")
with open(newer, "w") as f:
    f.write('#!/bin/sh\nread line\necho \'{"jsonrpc": "2.0", "id": 1, "result": {"newer": true}}\'\n')
os.chmod(newer, 0o755)
with open(pointer, "w") as f:
    f.write(newer + "\n")
check("a copy elsewhere hands over to the app's own", session({"jsonrpc": "2.0", "id": 1, "method": "ping"})[1].get("result") == {"newer": True})
with open(pointer, "w") as f:
    f.write(os.path.abspath(BIN) + "\n")
check("…and when it is the app's own, it answers itself", "result" in session({"jsonrpc": "2.0", "id": 1, "method": "ping"})[1])
os.remove(pointer)

# the skill that goes with it (MCP/SKILL.md): a skill's front matter, and every tool by name
skill = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MCP", "SKILL.md"), encoding="utf-8").read()
check("SKILL.md starts with its name and when to use it", skill.startswith("---\nname: simeon\ndescription: "))
check("SKILL.md names every tool", all(f"`{n}`" in skill for n in names + course_names))

print("\n" + ("All passed." if not fails else f"{fails} failed."))
sys.exit(1 if fails else 0)
