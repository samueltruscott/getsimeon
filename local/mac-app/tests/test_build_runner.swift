// Run with ./run.sh — see there.
import CryptoKit
import Foundation
var fails = 0
func ok(_ l: String, _ c: Bool, _ d: String = "") { print((c ? "  PASS  " : "  FAIL  ") + l + (d.isEmpty ? "" : "  → " + d)); if !c { fails += 1 } }

/// Settings of a test's own, kept in a file in the temporary folder: a suite named like "simeon-test-x" would leave
/// a simeon-test-x.plist in ~/Library/Preferences every run.
func testDefaults(_ name: String) -> UserDefaults {
    let path = NSTemporaryDirectory() + "simeon-test-\(name)-\(UUID().uuidString)"
    return UserDefaults(suiteName: path)!
}
let prefsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences").path
func testPlists() -> Set<String> { Set(((try? FileManager.default.contentsOfDirectory(atPath: prefsDir)) ?? []).filter { $0.hasPrefix("simeon-test-") }) }
let plistsBefore = testPlists()
let sp = CommandLine.arguments[1], repo = CommandLine.arguments[2], smoke = CommandLine.arguments[3]
setenv("FAKE_ARGS", sp + "/args.txt", 1)
setenv("SIMEON_DATA_DIR", sp + "/data", 1)     // job.log and the rest go to the test's own folder
/// A test's settings domain emptied, and its file in ~/Library/Preferences taken away (cfprefsd keeps an empty one
/// otherwise): the harness leaves nothing behind (review M-7).
func forgetSuite(_ d: UserDefaults, _ name: String) {
    d.removePersistentDomain(forName: name)
    d.synchronize()
    try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(name).plist")
}

/// The fake builds' Simeon folder: the checkout's skills and src, copied into the test's own folder. A build run in the checkout
/// itself would make local/.venv there (BundledPython.prepare) and its work folders (review, group 12).
let simRoot = sp + "/simeon"
for part in [".claude/skills", "src"] {
    try? FileManager.default.createDirectory(atPath: (simRoot + "/" + part as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try? FileManager.default.copyItem(atPath: repo + "/" + part, toPath: simRoot + "/" + part)
}
let checkoutHadVenv = FileManager.default.fileExists(atPath: repo + "/local/.venv")

print("Step lines:")
ok("a marker on its own line is a step", BuildRunner.parsePlain("SIMEON STEP 3/8 — Reading the papers") == [.step(3, 8, "Reading the papers")])
ok("…bold too, without the stars", BuildRunner.parsePlain("**SIMEON STEP 1/8 — Reading the export**") == [.step(1, 8, "Reading the export")])
ok("the procedure's own examples, as Codex echoes its prompt, aren't steps",
   BuildRunner.parsePlain("`SIMEON STEP 8/8 — Done`") == [.log("`SIMEON STEP 8/8 — Done`")]
   && BuildRunner.parse(#"{"type":"assistant","message":{"content":[{"type":"text","text":"Print `SIMEON STEP 8/8 — Done` at the end"}]}}"#)
      == [.log("Print `SIMEON STEP 8/8 — Done` at the end")])

print("Reading what the assistant says:")
do {
    var buf = Data("step 1\r\nF".utf8) + Data([0xF6]) + Data("rel".utf8) + Data([0xE4]) + Data("sning.pdf\nSIMEON REPORT done\nhalf".utf8)
    let got = BuildRunner.takeLines(&buf)
    ok("a line that isn't UTF-8 is read, not dropped, and the lines after it too (I-4)",
       got == ["step 1", "F\u{FFFD}rel\u{FFFD}sning.pdf", "SIMEON REPORT done"], "\(got)")
    ok("…and half a line waits for the rest", String(decoding: buf, as: UTF8.self) == "half")
}

print("A Canvas export that came, but not whole (D-2):")
do {
    let p: [String: Any] = ["lists_cut_short": [["list": "assignments", "page": 3, "status": 500]], "lists_failed": [["list": "items of module \"W1\""]],
                            "files_failed": 1, "external_failed": 2, "pages_instead_of_files": 0, "hidden": [["list": "files"]]]
    let said = ExportProblems.say(p) ?? ""
    ok("what's missing is said in words", said.hasPrefix("Part of the course is missing: the list of assignments stopped at page 3 (Canvas answered 500); the list of module items couldn't be read; 1 file couldn't be downloaded; 2 files from outside Canvas couldn't be downloaded."), said)
    ok("…and a list Canvas hides from students, or nothing at all, isn't a problem", ExportProblems.say(["hidden": [["list": "files"]], "files_restricted": 4]) == nil && ExportProblems.say(nil) == nil)
    let z = sp + "/problems"
    try? FileManager.default.createDirectory(atPath: z + "/Simeon - BE999/Files/W1", withIntermediateDirectories: true)
    try? #"{"name":"x","export_problems":{"files_failed":3}}"#.write(toFile: z + "/Simeon - BE999/course.json", atomically: true, encoding: .utf8)
    try? "not this one".write(toFile: z + "/Simeon - BE999/Files/W1/course.json", atomically: true, encoding: .utf8)
    let zip = Process(); zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); zip.currentDirectoryURL = URL(fileURLWithPath: z)
    zip.arguments = ["-qr", "export.zip", "Simeon - BE999"]; try? zip.run(); zip.waitUntilExit()
    ok("…read from the course.json at the top of the saved export", (ExportProblems.read(zip: z + "/export.zip")?["files_failed"] as? Int) == 3)
    ok("…and nothing from a zip that isn't there", ExportProblems.read(zip: z + "/none.zip") == nil)
}

print("The run, with Claude Code:")
let r = BuildRunner()
var date = DateComponents(); date.year = 2026; date.month = 10; date.day = 1
let source = NSHomeDirectory() + "/Downloads/Simeon - BE999 Test Course.zip"
r.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: simRoot, source: source,
      examDate: Calendar.current.date(from: date), notes: "weak on Q3", model: "sonnet",
      effort: "high")
var seen = [String]()
let end = Date().addingTimeInterval(10)
while (r.isRunning || r.report == nil && r.errorMessage == nil) && Date() < end {
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    if !r.stageLabel.isEmpty && seen.last != r.stageLabel { seen.append(r.stageLabel) }
}
let args = (try? String(contentsOfFile: sp + "/args.txt", encoding: .utf8))?.split(separator: "\0").map(String.init) ?? []
let prompt = args.count > 1 ? args[1] : ""
ok("runs in the Simeon folder, a folder of the test's own", URL(fileURLWithPath: ((try? String(contentsOfFile: sp + "/args.txt.cwd", encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).resolvingSymlinksInPath().path
   .lowercased().hasPrefix(URL(fileURLWithPath: simRoot).resolvingSymlinksInPath().path.lowercased()))
ok("unattended: stdin isn't a terminal", !(((try? String(contentsOfFile: sp + "/args.txt.cwd", encoding: .utf8)) ?? "").contains("tty")))
ok("the prompt calls the skill on the export", prompt.hasPrefix("/build-subject \"\(source)\""))
ok("…with the exam date and the student's note", prompt.contains("The exam is on 2026-10-01.") && prompt.contains("From the student: weak on Q3"))
ok("…and says it's unattended", prompt.contains("don't ask questions"))
ok("a light look at the visual pages unless told otherwise", !prompt.contains(BuildRunner.imageHeavyLine))
ok("with notes attached, the notes skill, told where they are",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", notesFile: "/Users/x/Documents/Finance notes.docx",
                      assistant: .claude, simeonRoot: repo)
     .hasPrefix("/build-subject-with-notes \"\(source)\" --notes \"/Users/x/Documents/Finance notes.docx\""))
ok("…and may read the notes' folder as well as the export's",
   BuildRunner.arguments(prompt: "p", source: source, model: "", effort: "",
                         notesFile: "/Users/x/Documents/Finance notes.docx")
     .joined(separator: " ").contains("--add-dir /Users/x/Documents"))
ok("without notes, build-subject exactly as before", prompt.hasPrefix("/build-subject \""))
ok("…and the full visual pass when the slides are image-heavy",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", imageHeavy: true,
                      assistant: .claude, simeonRoot: repo).contains(BuildRunner.imageHeavyLine))
ok("no Extra checks unless chosen", !prompt.contains(BuildRunner.extraChecksLine))
ok("…and with them, the build is told to do the skill's Extra checks",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", extraChecks: true,
                      assistant: .claude, simeonRoot: repo).contains(BuildRunner.extraChecksLine)
   && Versions.updatePrompt(plan: "be702", export: source, notes: "", extraChecks: true,
                            assistant: .claude, simeonRoot: repo).contains(BuildRunner.extraChecksLine))
ok("no course library unless chosen", !prompt.contains(BuildRunner.courseLibraryLine)
   && !Versions.updatePrompt(plan: "be702", export: source, notes: "", assistant: .claude, simeonRoot: repo).contains(BuildRunner.courseLibraryLine))
ok("Make a course library, when chosen, tells the build and an update to do the skill's Course library step",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", keepLibrary: true,
                      assistant: .claude, simeonRoot: repo).contains(BuildRunner.courseLibraryLine)
   && Versions.updatePrompt(plan: "be702", export: source, notes: "", keepLibrary: true,
                            assistant: .claude, simeonRoot: repo).contains(BuildRunner.courseLibraryLine))
do {
    let only = Versions.updatePrompt(plan: "be702", export: source, notes: "remember the exam", extraChecks: true, libraryOnly: true,
                                     assistant: .claude, simeonRoot: repo)
    ok("Only map the course: an update that maps and leaves the plan, with nothing else asked of it",
       only.hasPrefix("/update-subject be702") && only.contains(BuildRunner.libraryOnlyLine)
       && !only.contains(BuildRunner.extraChecksLine) && !only.contains("remember the exam"))
}
ok("not lecture by lecture unless chosen", !prompt.contains(BuildRunner.lecturesLine))
ok("lecture by lecture, when chosen, tells the build and an update to read the course that way",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", lectures: true,
                      assistant: .claude, simeonRoot: repo).contains(BuildRunner.lecturesLine)
   && Versions.updatePrompt(plan: "be702", export: source, notes: "", lectures: true,
                            assistant: .claude, simeonRoot: repo).contains(BuildRunner.lecturesLine))
ok("the skill has the section the line names", ((try? String(contentsOfFile: repo + "/.claude/skills/build-subject/SKILL.md", encoding: .utf8)) ?? "")
   .contains("## Lecture by lecture (only when the prompt says \"Reading the course: lecture by lecture\")"))
ok("…and the skill has the section the line names",
   ((try? String(contentsOfFile: repo + "/.claude/skills/build-subject/SKILL.md", encoding: .utf8)) ?? "").contains("## Extra checks"))
ok("streams JSON, accepts edits, may read the export's folder",
   args.contains("stream-json") && args.contains("--verbose") && args.contains("acceptEdits")
   && args.contains(NSHomeDirectory() + "/Downloads"))
ok("only the tools the skill needs: no python3, python or node with any arguments (review X1-2, G-2, S4-2)",
   !args.contains("Bash(python3:*)") && !args.contains("Bash(node:*)") && !args.contains("Bash(python:*)")
   && args.contains("Bash(local/.venv/bin/python:*)") && args.contains("Bash(node tests/test_subjects.js:*)")
   && !args.contains("Bash") && !args.contains("--dangerously-skip-permissions"))
let settingsJSON = args.firstIndex(of: "--settings").map { args[$0 + 1] } ?? ""
let settings = (try? JSONSerialization.jsonObject(with: Data(settingsJSON.utf8))) as? [String: Any] ?? [:]
let sandbox = settings["sandbox"] as? [String: Any] ?? [:]
ok("Claude Code's sandbox is on for the job, with no way out of it",
   sandbox["enabled"] as? Bool == true && sandbox["autoAllowBashIfSandboxed"] as? Bool == true
   && sandbox["allowUnsandboxedCommands"] as? Bool == false, settingsJSON)
let denyWrite = (sandbox["filesystem"] as? [String: Any])?["denyWrite"] as? [String] ?? []
ok("…which can't write Simeon's own program files: the engine, its Python, the page's builder, the tests, the skills",
   ["local/course_context", "local/.venv", "src/build_app.py", "src/subjects/__init__.py", "tools", "tests", ".claude"]
     .allSatisfy { denyWrite.contains(simRoot + "/" + $0) } && !denyWrite.contains(simRoot + "/src/subjects"), denyWrite.joined(separator: " "))
let denyEdit = (settings["permissions"] as? [String: Any])?["deny"] as? [String] ?? []
ok("…and Write and Edit can't either", denyEdit.contains("Edit(./local/course_context/**)") && denyEdit.contains("Edit(./src/build_app.py)")
   && denyEdit.contains("Edit(./.claude/**)") && !denyEdit.contains(where: { $0.contains("src/subjects/**") }), denyEdit.joined(separator: " "))
let home = NSHomeDirectory()
let denyRead = (sandbox["filesystem"] as? [String: Any])?["denyRead"] as? [String] ?? []
let secrets = [home + "/.ssh", home + "/Library/Keychains", home + "/Library/Application Support/Google/Chrome", home + "/Library/Safari",
               Backups.dir.path, ChatMarks.dir.path]
ok("…can't read the student's keys, browsers or Simeon's copies of progress, in the sandbox (needs one real build to confirm)",
   secrets.allSatisfy { denyRead.contains($0) }, denyRead.joined(separator: " "))
ok("…nor by the Read tool (an absolute path as //path)", denyEdit.contains("Read(/\(home)/.ssh/**)") && denyEdit.contains("Read(/\(Backups.dir.path))"),
   denyEdit.filter { $0.hasPrefix("Read(") }.prefix(3).joined(separator: " "))
ok("…while what a build reads is left readable: the Simeon folder, the courses, Picked files",
   !denyRead.contains(where: { simRoot.hasPrefix($0) || $0.hasSuffix("/Courses") || $0.hasSuffix("/Picked") || $0 == home || $0.hasSuffix("/Simeon") }))
let codexArgs = Assistant.codex.buildArguments(prompt: "p", sourceDir: "/x", model: "", effort: "")
let profile = codexArgs.firstIndex(of: "default_permissions=\"simeon\"").map { codexArgs[$0 + 2] } ?? ""
ok("Codex is given the same list, as a permission profile that denies reading it (needs one real build to confirm)",
   codexArgs.contains("default_permissions=\"simeon\"") && profile.hasPrefix("permissions.simeon.filesystem={\"/\" = \"read\", ")
   && profile.contains("\"\(home)/.ssh\" = \"deny\"") && profile.contains("\":workspace_roots\" = \"write\"") && profile.contains("\":tmpdir\" = \"write\""), profile)
ok("…Codex's sandbox is told no network too", Assistant.codex.buildArguments(prompt: "p", sourceDir: "", model: "", effort: "")
   .joined(separator: " ").contains("-c sandbox_workspace_write.network_access=false"))
let claudeHelp = """
  -p, --print                  Print response and exit
  --output-format <format>     Output format
  --verbose                    Verbose
  --permission-mode <mode>     Permission mode
  --settings <file-or-json>    Settings
  --add-dir <directories...>   Directories
  --allowedTools, --allowed-tools <tools...>
  --model <model>              Model
  --effort <level>             Effort
"""
ok("every switch a build passes is in the assistant's help: nothing missing (review X3-5)",
   Assistant.missingFlags(args, help: claudeHelp).isEmpty, Assistant.missingFlags(args, help: claudeHelp).joined(separator: " "))
ok("…one an update renamed is found", Assistant.missingFlags(args, help: claudeHelp.replacingOccurrences(of: "--settings", with: "--config"))
   == ["--settings"])
ok("…and Codex's are looked for in `codex exec --help`", Assistant.codex.helpArguments == ["exec", "--help"]
   && Assistant.missingFlags(["exec", "x", "--sandbox", "workspace-write", "-c", "a=b", "--skip-git-repo-check"],
                             help: "  -c, --config <key=value>\n  -s, --sandbox <SANDBOX_MODE>\n      --skip-git-repo-check\n") == [])
ok("the chosen model, then the chosen effort",
   args.suffix(4) == ["--model", "sonnet", "--effort", "high"])
ok("…and neither is passed when left on Claude Code's default",
   !BuildRunner.arguments(prompt: "p", source: source, model: "", effort: "")
       .contains(where: { $0 == "--model" || $0 == "--effort" }))
let path = (try? String(contentsOfFile: sp + "/args.txt.path", encoding: .utf8)) ?? ""
ok("PATH includes where node and python3 live", path.contains("/usr/local/bin"))
ok("the bar follows the skill's steps", seen.first == "Step 1/8: Reading the export" && seen.contains("Step 8/8: Done") || seen.last == "Done", seen.joined(separator: " | "))
ok("finishes at 100%", r.overall == 1)
ok("keeps Claude's report", (r.report ?? "").contains("BE999 Test Course"), r.report ?? "nil")
ok("no error", r.errorMessage == nil, r.errorMessage ?? "")
let log = r.logLines.map(\.text)
ok("tool calls show as one short line each", log.contains { $0.hasPrefix("→ Bash: local/.venv/bin/python -m course_context build") && $0.count <= 100 } && log.contains("→ Read: Syllabus.md"), log.joined(separator: " / "))
ok("plain text shows too", log.contains("Found the exam format."))

print("\nThe real Claude Code's output (the smoke run):")
let lines = ((try? String(contentsOfFile: smoke, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
let events = lines.flatMap(BuildRunner.parse)
ok("init is recognised", events.contains { if case .log(let s) = $0 { return s.hasPrefix("Ready") }; return false })
ok("a signed-out run is a failure, not a success", events.contains { if case .failed = $0 { return true }; return false }
   && !events.contains { if case .done = $0 { return true }; return false })

// ---------------------------------------------------------------- the same job, Codex
print("\nThe same run, with Codex:")
let c = BuildRunner()
c.run(bin: sp + "/fake-codex", assistant: .codex, simeonRoot: simRoot, source: source,
      examDate: Calendar.current.date(from: date), notes: "weak on Q3", model: "gpt-5-codex",
      effort: "high")
var seenC = [String]()
let endC = Date().addingTimeInterval(10)
while (c.isRunning || c.report == nil && c.errorMessage == nil) && Date() < endC {
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    if !c.stageLabel.isEmpty && seenC.last != c.stageLabel { seenC.append(c.stageLabel) }
}
let cargs = (try? String(contentsOfFile: sp + "/args.txt", encoding: .utf8))?.split(separator: "\0").map(String.init) ?? []
let cprompt = cargs.count > 1 ? cargs[1] : ""
ok("it is asked to run without stopping to ask", cargs.first == "exec"
   && cargs.contains("approval_policy=\"never\"") && !cargs.contains("--ask-for-approval"))
ok("…and may write, because building a subject writes one",
   cargs.contains("--sandbox") && cargs.contains("workspace-write"))
ok("…in a folder that is not a git repo", cargs.contains("--skip-git-repo-check"))
ok("…with the export's folder readable", cargs.contains(NSHomeDirectory() + "/Downloads"))
ok("the chosen model, and effort as a config override",
   cargs.contains("gpt-5-codex") && cargs.contains(where: { $0.contains("model_reasoning_effort") }),
   cargs.suffix(4).joined(separator: " "))
ok("it's kept light on a ChatGPT plan's limits: summed up past 160k tokens, each command's output capped",
   cargs.contains("model_auto_compact_token_limit=160000") && cargs.contains("tool_output_token_limit=6000")
   && cprompt.contains("everything in this conversation is sent again at every step"))
RunLoop.main.run(until: Date().addingTimeInterval(0.2))   // job.log is written on a queue of its own
let jlog = (try? String(contentsOf: JobLog.file, encoding: .utf8)) ?? ""
ok("job.log keeps the command and all it said, and how it ended, for a job that went wrong elsewhere",
   JobLog.file.path.hasPrefix(sp + "/data/") && jlog.contains("fake-codex exec") && jlog.contains("SIMEON STEP")
   && jlog.contains("— exited, code 0"), String(jlog.prefix(200)))
ok("its report is Codex's final message (-o), not the commands it printed after it",
   cargs.contains("-o") && c.report == "**BE999 Test Course** is in Simeon: 5 days, 20 questions.\n\nAssumed the exam is on 2026-10-01.",
   c.report ?? "nil")
ok("Codex has no skills, so it is handed the procedure itself",
   cprompt.contains("--- begin build-subject ---") && cprompt.contains("--- end build-subject ---"))
ok("…which is Simeon's own, read off disk", cprompt.contains("SIMEON STEP"))
ok("…without Claude Code's front matter", !cprompt.contains("allowed-tools:") && !cprompt.contains("description: Build a new Simeon subject"))
ok("…and not a slash command it does not have", !cprompt.hasPrefix("/build-subject"))
ok("…but still the export, the date and the note",
   cprompt.contains(source) && cprompt.contains("The exam is on 2026-10-01.")
   && cprompt.contains("From the student: weak on Q3"))
ok("the bar follows the same steps, off plain lines",
   seenC.first == "Step 1/8: Reading the export"
   && seenC.contains("Step 8/8: Done") && seenC.last == "Done",
   seenC.joined(separator: " | "))
ok("finishes at 100%", c.overall == 1)
ok("what it said last becomes the report", (c.report ?? "").contains("BE999 Test Course"), c.report ?? "nil")
ok("…and not the whole log", !(c.report ?? "").contains("Reading the export…"))
ok("no error", c.errorMessage == nil, c.errorMessage ?? "")
ok("its plain output is shown as it is", c.logLines.map(\.text).contains("Found the exam format."))

print("\nUsage running out partway, and carrying on:")
setenv("FAKE_USAGE", "1", 1)
let u = BuildRunner()
let work = sp + "/.simeon-tmp/builds/test"
u.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: simRoot, source: source,
      examDate: nil, notes: "", workFolder: work, model: "sonnet", effort: "high")
let uEnd = Date().addingTimeInterval(10)
while (u.isRunning || u.errorMessage == nil) && Date() < uEnd { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
unsetenv("FAKE_USAGE")
let uArgs = (try? String(contentsOfFile: sp + "/args.txt", encoding: .utf8))?.split(separator: "\0").map(String.init) ?? []
let uPrompt = uArgs.count > 1 ? uArgs[1] : ""
ok("a build is given its work folder, and told to keep a checkpoint there",
   uPrompt.contains(work) && uPrompt.contains("PROGRESS.md") && !uPrompt.contains("being continued"))
ok("…which is made for it", FileManager.default.fileExists(atPath: work))
ok("usage running out is recognised", u.stoppedForUsage, u.errorMessage ?? "nil")
ok("…says so plainly, and that everything is kept", (u.errorMessage ?? "").contains("usage ran out") && (u.errorMessage ?? "").contains("Continue building"))
ok("…with when it comes back", u.resets == "resets 3pm", u.resets)
ok("…and how far it got", u.lastStep == 2 && u.lastStepOf == 8 && u.lastStepLabel.contains("Finding the exam"), "\(u.lastStep)/\(u.lastStepOf) \(u.lastStepLabel)")
let resume = BuildRunner.prompt(source: source, examDate: nil, notes: "", workFolder: work, resume: true,
                                assistant: .claude, simeonRoot: repo)
ok("continuing is told to read the checkpoint and carry on, not start over",
   resume.contains("being continued") && resume.contains(work) && resume.contains("Read PROGRESS.md") && resume.contains("Don't redo"))
ok("…and is the same procedure", resume.hasPrefix("/build-subject "))
ok("Claude Code's and Codex's ways of saying it ran out",
   ["Claude AI usage limit reached|1760000000", "You've hit your limit · resets 7pm", "You've hit your usage limit. Try again in 2 hours.",
    "Error: 429 Too Many Requests"].allSatisfy(BuildCheckpoint.usageRanOut))
ok("…and not a different failure", !BuildCheckpoint.usageRanOut("Error: file not found") && !BuildCheckpoint.usageRanOut("not logged in"))

print("\nPausing, and carrying on later:")
setenv("FAKE_PAUSE", "1", 1)
let pz = BuildRunner()
pz.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: simRoot, source: source,
       examDate: nil, notes: "", workFolder: work, model: "sonnet", effort: "high")
let pzStep = Date().addingTimeInterval(10)
while pz.lastStep < 2 && Date() < pzStep { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
pz.pause()
let pzEnd = Date().addingTimeInterval(10)
while pz.isRunning && Date() < pzEnd { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
unsetenv("FAKE_PAUSE")
ok("Pause stops it at once", !pz.isRunning && Date() < pzEnd)
ok("…as a pause, not an error", pz.paused && pz.errorMessage == nil && pz.report == nil, pz.errorMessage ?? "")
ok("…and knows how far it got", pz.lastStep == 2, "\(pz.lastStep)")
ok("continuing says it may have been paused, and what to do with no checkpoint yet",
   resume.contains("the student paused it") && resume.contains("If there's no PROGRESS.md yet"))
do {
    var c = UpdateCheckpoint.new(plan: "be702", export: "", notes: "", extraChecks: false, lectures: false, keepLibrary: false,
                                 libraryOnly: false, ownFiles: [], lastReport: "", goal: BuildGoal())
    c.paused = true
    ok("an update paused before its first step can still be continued", c.canContinue(simeonRoot: NSTemporaryDirectory() + "nowhere-\(UUID())"))
    let old = #"{"id":"x","source":"s","notes":"","notesFile":"","imageHeavy":false,"ownFiles":[],"started":0,"step":2,"of":8,"stepLabel":"","usage":false,"resets":""}"#
    ok("a checkpoint from before Pause still loads", (try? JSONDecoder().decode(BuildCheckpoint.self, from: Data(old.utf8)))?.paused == nil)
}

// An update keeps a work folder and checkpoint of its own, and can be continued (UpdateCheckpoint)
do {
    let d = testDefaults("update")
    let fakeRoot = NSTemporaryDirectory() + "simeon-upd-\(UUID().uuidString)"
    var c = UpdateCheckpoint.new(plan: "be702", export: "/x/Simeon - BE702.zip", notes: "the 2025 retake is new", extraChecks: false,
                                 lectures: false, keepLibrary: true, libraryOnly: false, ownFiles: ["/x/mine"], lastReport: "",
                                 goal: BuildGoal(), now: Date(timeIntervalSince1970: 1_800_000_000))
    ok("an update's work folder is its own, by plan and time", c.folder(simeonRoot: fakeRoot).hasPrefix(fakeRoot + "/.simeon-tmp/updates/be702-"))
    ok("…and before it has done anything, there's nothing to continue", !c.canContinue(simeonRoot: fakeRoot))
    try? FileManager.default.createDirectory(atPath: c.folder(simeonRoot: fakeRoot), withIntermediateDirectories: true)
    c.step = 3; c.of = 7; c.usage = true
    c.save(d)
    ok("stopped at step 3, it's kept, and can be continued", UpdateCheckpoint.load(d) == c && c.canContinue(simeonRoot: fakeRoot))
    let first = Versions.updatePrompt(plan: c.plan, export: c.export, notes: c.notes, workFolder: c.folder(simeonRoot: fakeRoot),
                                      assistant: .claude, simeonRoot: repo)
    ok("a new update is told its work folder and to keep PROGRESS.md there",
       first.contains(c.folder(simeonRoot: fakeRoot)) && first.contains("PROGRESS.md") && !first.contains("skip step 1"))
    let again = Versions.updatePrompt(plan: c.plan, export: c.export, notes: c.notes, workFolder: c.folder(simeonRoot: fakeRoot), resume: true,
                                      assistant: .claude, simeonRoot: repo)
    ok("continuing, it's told to read the checkpoint, carry on, and not save the version again",
       again.contains("being continued") && again.contains("Read PROGRESS.md") && again.contains("skip step 1")
       && again.hasPrefix("/update-subject be702 \"/x/Simeon - BE702.zip\"") && again.contains("the 2025 retake is new"))
    ok("…and with no work folder, the prompt is as before", !Versions.updatePrompt(plan: "be702", export: "", notes: "x", assistant: .claude, simeonRoot: repo).contains("PROGRESS.md"))
    UpdateCheckpoint.clear(simeonRoot: fakeRoot, d)
    ok("done with: forgotten, and its folder gone", UpdateCheckpoint.load(d) == nil && !FileManager.default.fileExists(atPath: c.folder(simeonRoot: fakeRoot)))
}
ok("the service busy, said as a status code",
   ["API Error: 529 Overloaded", "status code 503", "HTTP 502", "HTTP/1.1 503"].allSatisfy { BuildRunner.fixFor($0, .claude) != nil })
ok("…but not a course code or a figure (BE705, 1 529 kr)",
   ["build_app.py --subjects be705", "error in be705", "sales were 1 529 kr"].allSatisfy { BuildRunner.fixFor($0, .claude) == nil })
ok("when it resets, as said", BuildCheckpoint.resetsWhen("You've hit your usage limit. Try again in 2 hours.").hasPrefix("Try again in 2 hours")
   && !BuildCheckpoint.resetsWhen("Claude AI usage limit reached|1760000000").isEmpty && BuildCheckpoint.resetsWhen("oops") == "")
let d = testDefaults("checkpoint")
var cp1 = BuildCheckpoint.new(source: source, notes: "weak on Q3", notesFile: "", examDate: nil, imageHeavy: true, ownFiles: ["/x"])
cp1.step = 4; cp1.usage = true; cp1.save(d)
ok("a half-built plan is kept across a restart, with what it was asked", BuildCheckpoint.load(d) == cp1 && BuildCheckpoint.load(d)?.notes == "weak on Q3")
ok("…named by its course", cp1.courseName == "BE999 Test Course", cp1.courseName)
try? FileManager.default.createDirectory(atPath: cp1.folder(simeonRoot: sp), withIntermediateDirectories: true)
FileManager.default.createFile(atPath: cp1.folder(simeonRoot: sp) + "/PROGRESS.md", contents: Data("Steps done: 1-3".utf8))
ok("…and knows when the procedure has written a checkpoint", cp1.hasProgress(simeonRoot: sp))
BuildCheckpoint.clear(simeonRoot: sp, d)
ok("done with: forgotten, and its folder removed", BuildCheckpoint.load(d) == nil && !FileManager.default.fileExists(atPath: cp1.folder(simeonRoot: sp)))

print("\nThe engine, findable from any environment:")
do {
    let local = sp + "/eng/local", sitep = local + "/.venv/lib/python3.12/site-packages"
    try? FileManager.default.createDirectory(atPath: local + "/course_context", withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(atPath: sitep, withIntermediateDirectories: true)
    ok("an environment made by hand gets the link a build needs", BundledPython.linkEngine(local: local)
       && (try? String(contentsOfFile: sitep + "/simeon-engine.pth", encoding: .utf8)) == local + "\n")
    ok("…and asking again changes nothing", BundledPython.linkEngine(local: local))

    // Simeon pointed at a Simeon folder other than its own (Settings' Working dir still the app's):
    // a job links the engine in the folder it runs in
    let other = sp + "/other", otherSite = other + "/local/.venv/lib/python3.12/site-packages"
    try? FileManager.default.createDirectory(atPath: other + "/local/course_context", withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(atPath: otherSite, withIntermediateDirectories: true)
    let j = BuildRunner()
    j.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: other, prompt: "x", readDir: "", model: "", effort: "")
    let until = Date().addingTimeInterval(10)
    while j.isRunning && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    ok("a job links the engine in the Simeon folder it runs in, not the app's own",
       (try? String(contentsOfFile: otherSite + "/simeon-engine.pth", encoding: .utf8)) == other + "/local\n")
}

print("\nAn update that stopped before doing anything isn't a plan brought up to date:")
do {
    let fm = FileManager.default
    let root = sp + "/upd-check", dir = root + "/src/subjects/be777", work = root + "/.simeon-tmp/updates/be777-1"
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: work, withIntermediateDirectories: true)
    try? "".write(toFile: dir + "/__init__.py", atomically: true, encoding: .utf8)
    try? "{}".write(toFile: dir + "/plan.json", atomically: true, encoding: .utf8)
    let began = Date().addingTimeInterval(1)
    try? fm.setAttributes([.modificationDate: began.addingTimeInterval(-60)], ofItemAtPath: dir + "/__init__.py")
    try? fm.setAttributes([.modificationDate: began.addingTimeInterval(-60)], ofItemAtPath: dir + "/plan.json")
    try? "{}".write(toFile: dir + "/goal.json", atomically: true, encoding: .utf8)
    try? "# report".write(toFile: dir + "/" + Reports.file, atomically: true, encoding: .utf8)
    for f in ["goal.json", Reports.file] { try? fm.setAttributes([.modificationDate: began.addingTimeInterval(5)], ofItemAtPath: dir + "/" + f) }
    ok("nothing changed, nothing compared: it got nowhere (the app's goal.json and the report don't count)",
       !Reports.updateGotAnywhere(simeonRoot: root, plan: "be777", since: began, workFolder: work))
    try? fm.createDirectory(atPath: work + "/changes", withIntermediateDirectories: true)
    ok("it compared the exports (Canvas had nothing new): it got somewhere",
       Reports.updateGotAnywhere(simeonRoot: root, plan: "be777", since: began, workFolder: work))
    try? fm.removeItem(atPath: work + "/changes")
    try? fm.setAttributes([.modificationDate: began.addingTimeInterval(5)], ofItemAtPath: dir + "/plan.json")
    ok("it changed the plan: it got somewhere",
       Reports.updateGotAnywhere(simeonRoot: root, plan: "be777", since: began, workFolder: work))
}
let allowed = Assistant.claude.buildArguments(prompt: "x", sourceDir: "", model: "", effort: "")
ok("a build may cut a long output short (| tail), and nothing more", allowed.contains("Bash(tail:*)") && allowed.contains("Bash(head:*)") && !allowed.contains("Bash(rm:*)"))
// what a build was refused on 23 Nov 2026: `.venv/bin/python` after `cd local`, and the whole path
let withRoot = Assistant.claude.buildArguments(prompt: "x", sourceDir: "", model: "", effort: "", simeonRoot: "/Users/student/Simeon")
ok("Simeon's Python is allowed from the Simeon folder, from inside local/, and by its whole path",
   ["Bash(local/.venv/bin/python:*)", "Bash(.venv/bin/python:*)", "Bash(/Users/student/Simeon/local/.venv/bin/python:*)"].allSatisfy(withRoot.contains))
ok("a build is told to run Python as written, from the Simeon folder, no cd",
   BuildRunner.prompt(skill: "build-subject", args: "x", body: [], assistant: .claude, simeonRoot: "/x").contains(Assistant.pythonLine))

print("\nWhat's new, after updating:")
do {
    let root = sp + "/upd"; try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    try? "v2026.10.11\n".write(toFile: root + "/RELEASE", atomically: true, encoding: .utf8)
    let d = UserDefaults.standard
    let json = ###"{"tag_name":"v2026.10.11","name":"Cheat sheets","body":"## Make your cheat sheet","assets":[{"name":"Simeon.zip","state":"uploaded"},{"name":"Simeon.zip.sig","state":"uploaded"}]}"###
    d.set(Data(json.utf8), forKey: "updatesLatestJSON"); d.set("v2026.10.11", forKey: "updatesLatest")
    d.set("v2026.10.09.3", forKey: "updatesSeen")
    var shown: [String] = []
    MainActor.assumeIsolated { Updates.shared.whatsNewAfterUpdate(simeonRoot: root) { shown.append($0.notes) } }
    ok("just updated: what's new in it, once", shown == ["## Make your cheat sheet"], shown.joined())
    MainActor.assumeIsolated { Updates.shared.whatsNewAfterUpdate(simeonRoot: root) { shown.append($0.notes) } }
    ok("…and not again", shown.count == 1)
    d.removeObject(forKey: "updatesSeen"); d.set("v2026.10.12", forKey: "updatesLatest")
    MainActor.assumeIsolated { Updates.shared.whatsNewAfterUpdate(simeonRoot: root) { shown.append($0.notes) } }
    ok("a fresh install says nothing, and notes its version", shown.count == 1 && d.string(forKey: "updatesSeen") == "v2026.10.11")
    for k in ["updatesLatestJSON", "updatesLatest", "updatesSeen"] { d.removeObject(forKey: k) }
}

print("\nFinding each one, and whether it is signed in:")
ok("a path set by hand is used as given", Assistant.claude.find(custom: sp + "/fake-claude") == sp + "/fake-claude")
ok("…and a path to nothing is not", Assistant.codex.find(custom: sp + "/no-such-binary") == nil)
let binPath = Shell.path(for: "/Users/x/.nvm/versions/node/v22/bin/claude").split(separator: ":").map(String.init)
ok("its own folder comes first on PATH, so an nvm install finds its node",
   binPath.first == "/Users/x/.nvm/versions/node/v22/bin" && binPath.contains("/usr/bin"))
ok("…and a folder already on PATH is not there twice",
   Shell.path(for: "/usr/bin/true").split(separator: ":").filter { $0 == "/usr/bin" }.count == 1)
ok("Claude Code says it is signed in", Assistant.claude.signedIn(sp + "/fake-claude") == true)
ok("Codex says it is signed in", Assistant.codex.signedIn(sp + "/fake-codex") == true)
setenv("FAKE_SIGNED_OUT", "1", 1)
ok("…and each says when it is not", Assistant.claude.signedIn(sp + "/fake-claude") == false
   && Assistant.codex.signedIn(sp + "/fake-codex") == false)
unsetenv("FAKE_SIGNED_OUT")
ok("a CLI that will not answer the question is not called signed out",
   Assistant.codex.signedIn("/usr/bin/true") == nil || Assistant.codex.signedIn("/usr/bin/true") == true)

// ------------------------------------------------------------------ flashcards
print("\nMaking flashcards — the prompts:")
let cp = Flashcards.cardsPrompt(plan: "be999", export: nil, topics: ["A", "B"], allTopics: true,
                                notes: "definitions only", assistant: .claude, simeonRoot: repo)
ok("Claude Code is given the skill by name, for the plan", cp.hasPrefix("/make-flashcards be999"))
ok("…from the plan unless told otherwise", cp.contains("Work from: the plan"))
ok("…every topic, when every topic is ticked", cp.contains("Topics: all") && !cp.contains("- A"))
ok("…the student's own words, as written", cp.contains("From the student: definitions only"))
ok("…and that nobody is there to answer", cp.contains("don't ask questions"))
let some = Flashcards.cardsPrompt(plan: "be999", export: "/tmp/Simeon - X.zip", topics: ["Goodwill"],
                                  allTopics: false, notes: "  ", assistant: .claude, simeonRoot: repo)
ok("from an export, it says which", some.contains("Work from: the course export at \"/tmp/Simeon - X.zip\""))
ok("…only the ticked topics, one to a line", some.contains("Topics:\n- Goodwill"))
ok("…and no student line when there is nothing in it", !some.contains("From the student"))
let cx = Flashcards.cardsPrompt(plan: "be999", export: nil, topics: [], allTopics: true, notes: "",
                                assistant: .codex, simeonRoot: repo)
ok("Codex is handed the procedure itself", cx.contains("--- begin make-flashcards ---")
   && cx.contains("SIMEON STEP 1/6") && !cx.hasPrefix("/make-flashcards"))
ok("…without Claude Code's front matter", !cx.contains("allowed-tools:") && !cx.contains("argument-hint:"))
ok("…and told which plan", cx.contains("Run it now: /make-flashcards be999"))
let tp = Flashcards.topicsPrompt(export: "/tmp/x.zip", out: "/tmp/t.json", assistant: .claude, simeonRoot: repo)
ok("the first pass asks for the topics of that export, into that file",
   tp.hasPrefix("/make-flashcards topics \"/tmp/x.zip\" --out \"/tmp/t.json\""))
ok("a plan's own flashcards read nothing outside the Simeon folder",
   !Assistant.claude.buildArguments(prompt: "p", sourceDir: "", model: "", effort: "").contains("--add-dir"))

print("\nMaking flashcards — reading the topics back:")
let tf = sp + "/topics-test.json"
try? #"{"topics":[{"name":"Goodwill","note":"L4"},{"name":" Goodwill "},{"name":""},{"name":"Leases"}]}"#
    .write(toFile: tf, atomically: true, encoding: .utf8)
let read = Flashcards.readTopics(tf) ?? []
ok("each topic once, trimmed, and all ticked to begin with",
   read.map(\.name) == ["Goodwill", "Leases"] && read.allSatisfy(\.on), read.map(\.name).joined(separator: ", "))
ok("…with its note where there was one", read.first?.note == "L4")
try? "not json".write(toFile: tf, atomically: true, encoding: .utf8)
ok("a file that isn't the list is not mistaken for one", Flashcards.readTopics(tf) == nil)
ok("a file that isn't there is not either", Flashcards.readTopics(sp + "/nope.json") == nil)
let tfile = Flashcards.topicsFile(simeonRoot: sp)
ok("the list is written inside the Simeon folder, where an assistant may write",
   tfile.hasPrefix(sp + "/.simeon-tmp/") && tfile.hasSuffix(".json"))

print("\nMaking flashcards — the plans, through Simeon's own loader:")
let listed = Flashcards.plans(simeonRoot: repo, python: repo + "/local/.venv/bin/python")
// the plans this copy has: none in a fresh one, and then the list is empty, not an error
let planCount = ((try? FileManager.default.contentsOfDirectory(atPath: repo + "/src/subjects")) ?? [])
    .filter { !$0.hasPrefix("_") && !$0.hasPrefix(".")
              && FileManager.default.fileExists(atPath: repo + "/src/subjects/\($0)/__init__.py") }.count
ok("every plan in the folder is listed", listed.error == nil && listed.list.count == planCount,
   listed.error ?? "\(listed.list.count) of \(planCount)")
ok("…each with its name and its topics", listed.list.allSatisfy { !$0.name.isEmpty && !$0.id.isEmpty }
   && (planCount == 0 || listed.list.contains { !$0.topics.isEmpty }))
ok("…in a folder with no Simeon in it, it says so rather than listing nothing",
   Flashcards.plans(simeonRoot: sp, python: repo + "/local/.venv/bin/python").error != nil)

for who in [Assistant.claude, .codex] {
    print("\nMaking flashcards — the first pass, end to end, with \(who.name):")
    let out = Flashcards.topicsFile(simeonRoot: sp)
    let d = BuildRunner()
    d.run(bin: sp + (who == .claude ? "/fake-claude" : "/fake-codex"), assistant: who, simeonRoot: sp,
          prompt: Flashcards.topicsPrompt(export: "/tmp/Simeon - X.zip", out: out, assistant: who, simeonRoot: repo),
          readDir: "/tmp", model: "", effort: "")
    var steps = [String]()
    let until = Date().addingTimeInterval(10)
    while (d.isRunning || d.report == nil && d.errorMessage == nil) && Date() < until {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        if !d.stageLabel.isEmpty && steps.last != d.stageLabel { steps.append(d.stageLabel) }
    }
    ok("the bar follows its three steps", steps.contains("Step 1/3: Reading the export")
       && steps.contains("Step 3/3: Writing the list"), steps.joined(separator: " | "))
    let got = Flashcards.readTopics(out) ?? []
    ok("the list it wrote comes back as checkboxes, each topic once",
       got.map(\.name) == ["Consolidation", "Goodwill"], got.map(\.name).joined(separator: ", "))
    ok("no error", d.errorMessage == nil, d.errorMessage ?? "")
}

print("\nThe engine's own Python, as local/.venv:")
let bundled = repo + "/local/mac-app/.python/python/bin/python3"      // what build.sh puts in the app
if !FileManager.default.isExecutableFile(atPath: bundled) {
    print("  (skipped: no .python/ — run ./bundle-python.sh)")
} else {
    let fm = FileManager.default
    let local = sp + "/local"
    try? fm.createDirectory(atPath: local + "/course_context", withIntermediateDirectories: true)
    try? "".write(toFile: local + "/course_context/__init__.py", atomically: true, encoding: .utf8)
    func py(_ code: String) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: local + "/.venv/bin/python")
        p.arguments = ["-c", code]
        p.currentDirectoryURL = URL(fileURLWithPath: "/")
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit(); return p.terminationStatus
    }
    ok("an app with no Python in it leaves local/ alone", BundledPython.prepare(local: local, python: nil) == .none
       && !fm.fileExists(atPath: local + "/.venv"))
    ok("with one, and no .venv, it makes one", BundledPython.prepare(local: local, python: bundled) == .made)
    ok("…that runs the engine's libraries, and the engine from any folder",
       py("import fitz, pptx, docx, yaml, numpy, course_context") == 0)
    ok("…and is only made once", BundledPython.prepare(local: local, python: bundled) == .ready)
    try? "/somewhere/else/Simeon.app/Contents/Resources/python/bin/python3"
        .write(toFile: local + "/.venv/" + BundledPython.marker, atomically: true, encoding: .utf8)
    ok("when the app has moved, it is made again", BundledPython.prepare(local: local, python: bundled) == .made
       && py("import fitz") == 0)
    try? fm.removeItem(atPath: local + "/.venv/" + BundledPython.marker)
    ok("a venv of someone's own is never touched", BundledPython.prepare(local: local, python: bundled) == .own
       && fm.fileExists(atPath: local + "/.venv/bin/python"))
    ok("no folder with an engine in it, nothing made",
       BundledPython.prepare(local: sp + "/nowhere", python: bundled) == .none && !fm.fileExists(atPath: sp + "/nowhere/.venv"))
}

print("\nUpdating a plan:")
let up = Versions.updatePrompt(plan: "be999", export: "/tmp/Simeon - BE999.zip", notes: "exam moved to 14 Jan",
                               assistant: .claude, simeonRoot: repo)
ok("Claude Code is given /update-subject, the plan and the new export",
   up.hasPrefix("/update-subject be999 \"/tmp/Simeon - BE999.zip\""), String(up.prefix(60)))
ok("…told the app has saved this version, and what the student said",
   up.contains("already saved this version") && up.contains("From the student: exam moved to 14 Jan"))
let upx = Versions.updatePrompt(plan: "be999", export: "/tmp/x.zip", notes: "", assistant: .codex, simeonRoot: repo)
ok("Codex is handed the procedure itself", upx.contains("--- begin update-subject ---") && upx.contains("SIMEON STEP 1/7")
   && upx.contains("Run it now: /update-subject be999"))
let parsed = Versions.parse(["current": 3, "saved": [1, 2],
    "canvas": ["host": "school.instructure.com", "course_id": "42", "export": "Simeon - X.zip", "made": "2026-10-15"],
    "versions": [["version": 1, "kind": "build", "line": "Version 1 · built"],
                 ["version": 2, "kind": "update", "line": "Version 2 · updated", "summary": "Lecture 3"],
                 ["version": 3, "kind": "restore", "line": "Version 3 · back to version 1"]]])
ok("a plan's versions are read, with its Canvas course", parsed.current == 3 && parsed.canvasCourse == "42"
   && parsed.canvasHost == "school.instructure.com" && parsed.versions.count == 3 && parsed.versions[1].summary == "Lecture 3")
ok("…and only saved versions other than the current one can be restored",
   parsed.restorable.map(\.version) == [2, 1], "\(parsed.restorable.map(\.version))")
let listed2 = Versions.list(simeonRoot: repo, python: repo + "/local/.venv/bin/python")
ok("every plan in the folder has a version, through versions.py", listed2.error == nil && listed2.all.count == planCount
   && listed2.all.values.allSatisfy { $0.current >= 1 }, listed2.error ?? "\(listed2.all.count) of \(planCount)")

print("\nModel names:")
ok("an exact id reads as a person would say it", Assistant.modelName("claude-opus-5-5") == "Opus 5.5"
   && Assistant.modelName("claude-opus-5") == "Opus 5" && Assistant.modelName("claude-sonnet-5") == "Sonnet 5"
   && Assistant.modelName("claude-haiku-4-5-20251001") == "Haiku 4.5" && Assistant.modelName("claude-opus-5-5[1m]") == "Opus 5.5",
   Assistant.modelName("claude-haiku-4-5-20251001"))
ok("an old alias reads as the newest of its family", Assistant.modelName("opus") == "Opus (newest)")
ok("the picker offers exact ids, Opus 5.5 and Opus 5 among them",
   Assistant.claude.models.map { $0.0 }.starts(with: ["claude-opus-5-5", "claude-opus-5"])
   && Assistant.claude.models.allSatisfy { $0.0.hasPrefix("claude-") || $0.0 == "sonnet" })
ok("…and passes the one chosen to Claude Code as it is",
   Assistant.claude.buildArguments(prompt: "x", sourceDir: "", model: "claude-opus-5", effort: "").suffix(2)
       == ["--model", "claude-opus-5"])
UserDefaults.standard.set("", forKey: "claudeRequestedModel")
_ = BuildRunner.parse(#"{"type":"system","subtype":"init","model":"claude-opus-5-5"}"#)
ok("a run on the default remembers which model that was",
   UserDefaults.standard.string(forKey: "claudeDefaultModel") == "claude-opus-5-5")
UserDefaults.standard.set("claude-sonnet-5", forKey: "claudeRequestedModel")
_ = BuildRunner.parse(#"{"type":"system","subtype":"init","model":"claude-sonnet-5"}"#)
ok("…but a run on a chosen model doesn't overwrite it",
   UserDefaults.standard.string(forKey: "claudeDefaultModel") == "claude-opus-5-5")

print("\nIn Swedish (and Dutch):")
func setLanguage(_ l: String?) { UserDefaults.standard.set(l, forKey: Lang.key); Lang.refresh() }
setLanguage("en")
ok("English: the English line", tr("Open Simeon", "Öppna Simeon", "Open Simeon") == "Open Simeon" && !Lang.isSwedish)
let enPrompt = BuildRunner.prompt(source: source, examDate: nil, notes: "", assistant: .claude, simeonRoot: repo)
ok("…and the assistant is asked nothing about language", !enPrompt.contains("Swedish"))
setLanguage("sv")
ok("Svenska: the Swedish line", tr("Open Simeon", "Öppna Simeon", "Open Simeon") == "Öppna Simeon" && Lang.isSwedish)
ok("…and Simeon's own AppleLanguages follows, for macOS's parts", (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String]) == ["sv"])
let svPrompt = BuildRunner.prompt(source: source, examDate: nil, notes: "", assistant: .claude, simeonRoot: repo)
ok("the procedure stays English: same skill call, same markers", svPrompt.hasPrefix("/build-subject \"\(source)\"") && svPrompt.contains("SIMEON STEP"))
ok("…but the steps and the report are asked for in Swedish", svPrompt.contains("in Swedish") && svPrompt.contains(Lang.replyLine))
ok("…for a deck and an update too",
   Flashcards.cardsPrompt(plan: "x", export: nil, topics: [], allTopics: true, notes: "", assistant: .claude, simeonRoot: repo).contains(Lang.replyLine)
   && Versions.updatePrompt(plan: "x", export: "/e.zip", notes: "", assistant: .claude, simeonRoot: repo).contains(Lang.replyLine))
ok("…and Codex, which is handed the procedure, gets the same line",
   BuildRunner.prompt(source: source, examDate: nil, notes: "", assistant: .codex, simeonRoot: repo).contains(Lang.replyLine))
let sv = BuildRunner()
sv.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: simRoot, source: source,
       examDate: nil, notes: "", model: "", effort: "")
var svSeen = [String]()
let svEnd = Date().addingTimeInterval(10)
while (sv.isRunning || sv.report == nil && sv.errorMessage == nil) && Date() < svEnd {
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    if !sv.stageLabel.isEmpty && svSeen.last != sv.stageLabel { svSeen.append(sv.stageLabel) }
}
ok("the progress bar reads Steg n/8, and Klart at the end",
   svSeen.contains { $0.hasPrefix("Steg 1/") } && sv.stageLabel == "Klart", svSeen.joined(separator: " | "))
ok("dates in Swedish", Lang.locale.identifier.hasPrefix("sv"))
setLanguage("nl")
ok("Nederlands: the Dutch line", tr("Settings", "Inställningar", "Instellingen") == "Instellingen" && Lang.isDutch && !Lang.isSwedish)
ok("…dates in Dutch", Lang.locale.identifier.hasPrefix("nl"))
ok("…a build is told to write the plan in Dutch, lang nl", Lang.replyLine.contains("in Dutch") && Lang.replyLine.contains("lang: \"nl\"")
   && BuildRunner.prompt(source: source, examDate: nil, notes: "", assistant: .claude, simeonRoot: repo).contains(Lang.replyLine))
ok("…and getsimeon.com/nl", Lang.sitePath == "/nl")
setLanguage("auto")
ok("Auto: back to the Mac's own, and the picker's AppleLanguages is taken away again",
   (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String]) != ["sv"]
   && UserDefaults.standard.object(forKey: "languageWrote") == nil)
UserDefaults.standard.removeObject(forKey: Lang.key)

print("\nChecking for updates:")
ok("a tag reads as its date, and which release that day", Updates.parts("v2026.10.01") == [2026, 10, 1, 1] && Updates.parts("v2026.10.01.3") == [2026, 10, 1, 3])
ok("…and anything else isn't a tag", Updates.parts("2026.10.01") == nil && Updates.parts("v2026.10") == nil && Updates.parts("vx.1.2") == nil)
ok("a later day is newer", Updates.newer("v2026.10.05", than: "v2026.10.01.3"))
ok("…and so is the day's second release", Updates.newer("v2026.10.01.2", than: "v2026.10.01"))
ok("the same, or older, isn't", !Updates.newer("v2026.10.01", than: "v2026.10.01") && !Updates.newer("v2026.09.29.2", than: "v2026.10.01"))
ok("a copy that doesn't know its version is never offered one", !Updates.newer("v2099.01.01", than: nil))
let rel = sp + "/rel"
try? FileManager.default.createDirectory(atPath: rel, withIntermediateDirectories: true)
try? "v2026.10.01.2\n".write(toFile: rel + "/RELEASE", atomically: true, encoding: .utf8)
ok("this copy's version is RELEASE, in the Simeon folder", Updates.tag(simeonRoot: rel) == "v2026.10.01.2")
ok("…and a copy without one has none (built from the repo)", Updates.tag(simeonRoot: sp + "/nowhere") == nil)
let gh = ###"{"tag_name":"v2026.10.05","name":"Simeon på svenska","body":"## New\n- **Desk**","published_at":"2026-10-05T10:00:00Z","html_url":"https://github.com/x","draft":false,"prerelease":false}"###
let latest = Updates.parse(Data(gh.utf8))
ok("GitHub's latest release is read: tag, name, notes, date", latest?.tag == "v2026.10.05" && latest?.name == "Simeon på svenska"
   && latest?.notes.contains("**Desk**") == true && latest?.published != nil)
ok("…but never a draft or a pre-release", Updates.parse(Data(gh.replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true").utf8)) == nil)
let withZip = gh.replacingOccurrences(of: "\"draft\":false", with: "\"draft\":false,\"assets\":[{\"name\":\"Simeon.zip\",\"state\":\"uploaded\"},{\"name\":\"Simeon.zip.sig\",\"state\":\"uploaded\"}]")
let unsigned = gh.replacingOccurrences(of: "\"draft\":false", with: "\"draft\":false,\"assets\":[{\"name\":\"Simeon.zip\",\"state\":\"uploaded\"}]")
let noZip = gh.replacingOccurrences(of: "\"draft\":false", with: "\"draft\":false,\"assets\":[]")
ok("this Mac's updates come from its own zip", Updates.zipName == "Simeon.zip" || Updates.zipName == "Simeon-Intel.zip")
ok("…chosen by the hardware: Apple silicon gets Simeon.zip, an Intel Mac Simeon-Intel.zip",
   Updates.zipName(appleSilicon: true) == "Simeon.zip" && Updates.zipName(appleSilicon: false) == "Simeon-Intel.zip")
ok("…so the Intel copy on an Apple silicon Mac updates to the Apple silicon one",
   Updates.zipName == Updates.zipName(appleSilicon: Updates.isAppleSilicon))
#if arch(arm64)
ok("…and an Apple silicon build knows its Mac is Apple silicon", Updates.isAppleSilicon)
#endif
ok("…and only once its Simeon.zip and its signature are attached", Updates.parse(Data(withZip.utf8))?.tag == "v2026.10.05"
   && Updates.parse(Data(noZip.utf8)) == nil && Updates.parse(Data(unsigned.utf8)) == nil)
ok("the update is the install command, run for this copy's folder", Updates.installCommand == "curl -fsSL https://getsimeon.com/install | bash")
let odd = sp + "/Kim's Simeon"
let ready = Updates.Prepared(tag: "v2026.10.05", zip: URL(fileURLWithPath: sp + "/Simeon.zip"), script: URL(fileURLWithPath: sp + "/install.sh"))
let upd = Updates.script(simeonRoot: odd, prepared: ready)
ok("…run from inside the checked zip, in this copy's own folder, whatever its name",
   upd.contains("/bin/bash '\(sp)/install.sh'") && upd.contains("SIMEON_ZIP_URL='file://")
   && { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", upd.components(separatedBy: "\n").filter { $0.hasPrefix("export") }.joined() + "; print -r -- \"$SIMEON_DIR\""]
        let o = Pipe(); p.standardOutput = o; try? p.run(); p.waitUntilExit()
        return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .newlines) == odd }())
ok("…and before it's checked, nothing runs", !Updates.script(simeonRoot: odd, prepared: nil).contains("bash"))

print("\nThe student's own folder of material:")
do {
    let own = "/Users/student/Documents/FIN201 papers", own2 = "/Users/student/Desktop/Readings"
    let p1 = BuildRunner.prompt(source: "/Users/student/Downloads/Simeon - FIN201.zip", examDate: nil, notes: "",
                                ownFiles: [own], assistant: .claude, simeonRoot: repo)
    ok("the build is told about it, as part of the course", p1.contains("\"\(own)\"") && p1.contains("part of the course"))
    let p0 = BuildRunner.prompt(source: "/Users/student/Downloads/Simeon - FIN201.zip", examDate: nil, notes: "",
                                assistant: .claude, simeonRoot: repo)
    ok("…and without one, nothing is said", !p0.contains("folder of their own course material"))
    let reads = BuildRunner.alsoRead(sourceDir: "/Users/student/Downloads",
                                     notesFile: "/Users/student/Documents/notes.docx", ownFiles: [own, own2])
    ok("it may read every folder, and the notes' folder, besides the export's",
       reads == ["/Users/student/Documents", own, own2], reads.joined(separator: " | "))
    let p2 = BuildRunner.prompt(source: "/Users/student/Downloads/Simeon - FIN201.zip", examDate: nil, notes: "",
                                ownFiles: [own, own2], assistant: .claude, simeonRoot: repo)
    ok("two folders: both named, as part of the course", p2.contains("2 folders") && p2.contains("\"\(own)\"") && p2.contains("\"\(own2)\""))
    let u2 = Versions.updatePrompt(plan: "fin201", export: "/x/Simeon - FIN201.zip", notes: "", ownFiles: [own, own2],
                                   assistant: .claude, simeonRoot: repo)
    ok("…and an update is told about both too", u2.contains("\"\(own2)\""))
    ok("a folder already allowed isn't added twice",
       BuildRunner.alsoRead(sourceDir: "/Users/student/Downloads", notesFile: "", ownFiles: ["/Users/student/Downloads"]).isEmpty)
    let args = BuildRunner.arguments(prompt: p1, source: "/Users/student/Downloads/Simeon - FIN201.zip", model: "", effort: "",
                                     assistant: .claude, ownFiles: [own, own2])
    ok("…and Claude Code is given each one to read", args.contains(own) && args.contains(own2), args.filter { $0.hasPrefix("/") }.joined(separator: " | "))
}

print("\nYour own files, dropped one by one:")
do {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("simeon-own-\(UUID().uuidString)")
    let a = tmp.appendingPathComponent("a"), b = tmp.appendingPathComponent("b"), store = tmp.appendingPathComponent("store")
    try? FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
    try? "one".write(to: a.appendingPathComponent("exam 2023.pdf"), atomically: true, encoding: .utf8)
    try? "two".write(to: b.appendingPathComponent("exam 2023.pdf"), atomically: true, encoding: .utf8)
    try? "three".write(to: a.appendingPathComponent("solutions.pdf"), atomically: true, encoding: .utf8)
    let files = [a.appendingPathComponent("exam 2023.pdf").path, b.appendingPathComponent("exam 2023.pdf").path, a.appendingPathComponent("solutions.pdf").path]
    let out = OwnFiles.folders([b.path] + files, in: store)
    ok("a folder goes as it is, the loose files into one folder of their own", out.count == 2 && out[0] == b.path && out[1].hasPrefix(store.path), out.joined(separator: " | "))
    let names = (try? FileManager.default.contentsOfDirectory(atPath: out.last ?? "")) ?? []
    ok("…every file copied, two of the same name both kept", Set(names) == ["exam 2023.pdf", "exam 2023 2.pdf", "solutions.pdf"], names.joined(separator: " | "))
    ok("the same files, the same folder", OwnFiles.folders(files, in: store).last == out.last)
    ok("only folders: nothing copied", OwnFiles.folders([a.path], in: store) == [a.path])
    try? FileManager.default.removeItem(at: tmp)
}

print("\nFrom Documents, Downloads or Desktop: copied out before a build reads it")
do {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("simeon-picked-\(UUID().uuidString)")
    let home = tmp.appendingPathComponent("home").path, store = tmp.appendingPathComponent("picked")
    let dl = URL(fileURLWithPath: home + "/Downloads"), course = URL(fileURLWithPath: home + "/Downloads/Simeon - FIN201")
    try? fm.createDirectory(at: course, withIntermediateDirectories: true)
    try? "zip".write(to: dl.appendingPathComponent("Simeon - FIN201.zip"), atomically: true, encoding: .utf8)
    try? "page".write(to: course.appendingPathComponent("week 1.pdf"), atomically: true, encoding: .utf8)
    ok("Documents, Downloads, Desktop, iCloud Drive and other disks count; the home folder and Application Support don't",
       ["/Documents/a.docx", "/Downloads", "/Desktop/x/y", "/Library/Mobile Documents/com~apple~CloudDocs/n.md"].allSatisfy { Protected.isProtected(home + $0, home: home) }
       && Protected.isProtected("/Volumes/USB/exam.pdf", home: home)
       && ![home + "/Simeon", home + "/Library/Application Support/Simeon/Courses/c.zip", home + "/DocumentsOld/a"].contains { Protected.isProtected($0, home: home) })
    let zip = Protected.copyIn(dl.appendingPathComponent("Simeon - FIN201.zip").path, root: store, home: home)
    ok("a zip from Downloads: a copy outside it, same name, same content",
       zip.hasPrefix(store.path) && zip.hasSuffix("/Simeon - FIN201.zip") && (try? String(contentsOfFile: zip, encoding: .utf8)) == "zip", zip)
    let folder = Protected.copyIn(course.path, root: store, home: home)
    ok("…a folder too, with what's in it", folder.hasPrefix(store.path) && fm.fileExists(atPath: folder + "/week 1.pdf"), folder)
    try? "newer".write(to: dl.appendingPathComponent("Simeon - FIN201.zip"), atomically: true, encoding: .utf8)
    let again = Protected.copyIn(dl.appendingPathComponent("Simeon - FIN201.zip").path, root: store, home: home)
    ok("picked again after it changed: the same place, the newer copy", again == zip && (try? String(contentsOfFile: again, encoding: .utf8)) == "newer")
    let outside = tmp.appendingPathComponent("elsewhere.pdf").path
    ok("anywhere else, or nothing: left as it is", Protected.copyIn(outside, root: store, home: home) == outside && Protected.copyIn("", root: store, home: home) == "")
    ok("missing: left as it is", Protected.copyIn(home + "/Documents/gone.docx", root: store, home: home) == home + "/Documents/gone.docx")
    try? fm.removeItem(at: tmp)
}

print("\nWhat the export was missing, after a run:")
do {
    let fm = FileManager.default
    let root = NSTemporaryDirectory() + "simeon-missing-\(UUID().uuidString.prefix(6))"
    let before = Date()
    for (plan, json) in [("fin201", #"{"made":"2026-10-04","items":[{"what":"Exam 2023","where":"Announcement","kind":"paper","why":"elsewhere"},{"what":"Goal 2: Zero Hunger","where":"Files/Files Index.md","kind":"other","why":"restricted"},{"what":"Berk & DeMarzo","where":"Syllabus","kind":"reading","why":"named"}]}"#),
                         ("_template", #"{"made":"2026-10-04","items":[{"what":"x","where":"y","kind":"other","why":"named"}]}"#)] {
        try? fm.createDirectory(atPath: root + "/src/subjects/" + plan, withIntermediateDirectories: true)
        fm.createFile(atPath: root + "/src/subjects/\(plan)/missing.json", contents: Data(json.utf8))
    }
    let m = Missing.written(simeonRoot: root, since: before)
    ok("the list the run just wrote is read, from its plan", m?.plan == "fin201" && m?.items.count == 2, "\(m?.plan ?? "none") \(m?.items.count ?? 0)")
    ok("…each with what, where and why in words", m?.items.first?.what == "Exam 2023" && m?.items.last?.reason.contains("named") == true)
    ok("a Canvas file the student can't open either isn't listed", m?.items.contains { $0.what.hasPrefix("Goal 2") } == false)
    ok("an older list isn't this run's", Missing.written(simeonRoot: root, since: Date().addingTimeInterval(60)) == nil)
    try? fm.removeItem(atPath: root)
}

print("\nA Claude Code too old for the model asked for:")
ok("the error is recognised, so the app can offer the fix",
   Assistant.tooOld("API Error: 400 Claude Code 2.1.221 does not support this model; version 2.1.280 or newer is required. Run 'claude update', or update the Claude desktop app, then try again."))
ok("…and not mistaken for any other failure", !Assistant.tooOld("API Error: 529 Overloaded") && !Assistant.tooOld("Not logged in"))
// Codex's sandbox refusing a build before it starts: started again by itself, once (BuildRunner)
ok("Codex's sandbox refusal is recognised",
   Assistant.sandboxBlocked("The plan could not be built. This session is read-only, and policy rejected both file-reading commands.")
   && Assistant.sandboxBlocked("Rerun the build with command execution and write access enabled for the Simeon workspace. The sandbox blocked it."))
ok("…and a finished build isn't one", !Assistant.sandboxBlocked("Built BE702: 14 days, 31 questions."))
do {
    let root = NSTemporaryDirectory() + "simeon-wrote-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: root + "/src/subjects/old", withIntermediateDirectories: true)
    let start = Date().addingTimeInterval(1)
    ok("nothing written since a job started", !BuildRunner.wroteSince(start, simeonRoot: root))
    Thread.sleep(forTimeInterval: 1.2)
    FileManager.default.createFile(atPath: root + "/src/subjects/old/plan.py", contents: Data("x".utf8))
    ok("…and a plan file written is seen", BuildRunner.wroteSince(start, simeonRoot: root))
    try? FileManager.default.removeItem(atPath: root)
}
ok("the Claude app's own copy is updated by the app, not by claude update",
   Assistant.isDesktopCopy("/Users/x/Library/Application Support/Claude/claude-code/2.1.221/abc/claude.app/Contents/MacOS/claude")
   && !Assistant.isDesktopCopy("/Users/x/.local/bin/claude"))

print("\nMore than one Claude Code: the newest is used")
do {
    let fm = FileManager.default
    let dir = NSTemporaryDirectory() + "simeon-copies-\(UUID().uuidString.prefix(6))"
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func fake(_ name: String, _ out: String) -> String {
        let p = dir + "/" + name
        fm.createFile(atPath: p, contents: Data("#!/bin/sh\necho '\(out)'\n".utf8), attributes: [.posixPermissions: 0o755])
        return p
    }
    let oldApp = fake("app-claude", "2.1.221 (Claude Code)"), newTerm = fake("term-claude", "2.1.286 (Claude Code)"),
        mute = fake("mute-claude", "nothing to say")
    ok("each copy is asked its version", Assistant.version(newTerm) == "2.1.286" && Assistant.version(mute) == nil)
    ok("the newest wins, wherever it was found", Assistant.newest([oldApp, newTerm], version: Assistant.version) == newTerm
       && Assistant.newest([newTerm, oldApp], version: Assistant.version) == newTerm)
    ok("2.1.300 is newer than 2.1.286 (numbers, not letters)", Assistant.newer("2.1.300", than: "2.1.286"))
    ok("one that won't say its version counts as oldest", Assistant.newest([mute, oldApp], version: Assistant.version) == oldApp)
    try? fm.removeItem(atPath: dir)
}

print("\nClaude Code, as the Claude desktop app keeps it:")
do {
    let fm = FileManager.default
    let base = NSTemporaryDirectory() + "simeon-desktop-\(UUID().uuidString.prefix(6))"
    func put(_ rel: String) {
        let path = base + "/" + rel + "/claude.app/Contents/MacOS"
        try? fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        fm.createFile(atPath: path + "/claude", contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    }
    put("2.1.200")
    ok("the old layout: <version>/claude.app", Assistant.desktopCopy(base)?.hasSuffix("/2.1.200/claude.app/Contents/MacOS/claude") == true)
    put("2.1.286/f2326db61802")
    try? fm.createDirectory(atPath: base + "/2.1.286/.verified", withIntermediateDirectories: true)
    ok("the new one: <version>/<build id>/claude.app, and the newest wins",
       Assistant.desktopCopy(base)?.hasSuffix("/2.1.286/f2326db61802/claude.app/Contents/MacOS/claude") == true,
       Assistant.desktopCopy(base) ?? "none")
    ok("no desktop copy at all: none", Assistant.desktopCopy(base + "/nothing") == nil)
    try? fm.removeItem(atPath: base)

    // The Claude app deletes its old copy when it updates itself: a path found earlier is looked for again
    let fake = sp + "/fake-claude"
    ok("a path still there is used as it is", Assistant.claude.stillThere(fake) == fake)
    let had = UserDefaults.standard.string(forKey: "claudePath")
    UserDefaults.standard.set(fake, forKey: "claudePath")
    let gone = base + "/2.1.334/0a42002829ef/claude.app/Contents/MacOS/claude"
    ok("a copy deleted since it was found: the one there now", Assistant.claude.stillThere(gone) == fake,
       Assistant.claude.stillThere(gone))
    UserDefaults.standard.set(had, forKey: "claudePath")
}

print("\nThe bar while Simeon works in the background:")
do {
    let d = testDefaults("clock")
    ok("nothing known yet: the usual time", JobClock.estimate("build", usual: 1500, defaults: d) == 1500)
    JobClock.remember("build", 1200, defaults: d); JobClock.remember("build", 1800, defaults: d)
    ok("…then the average of the last ones", JobClock.estimate("build", usual: 1500, defaults: d) == 1500)
    for x in [600.0, 600, 600] { JobClock.remember("build", x, defaults: d) }
    ok("…only the last three", JobClock.estimate("build", usual: 1500, defaults: d) == 600)
    JobClock.remember("cards", 2, defaults: d)
    ok("a job that stopped at once teaches nothing", JobClock.estimate("cards", usual: 300, defaults: d) == 300)
    ok("empty at the start", JobClock.fraction(elapsed: 0, estimate: 600) == 0)
    let at = JobClock.fraction(elapsed: 600, estimate: 600)
    ok("about 85% at the estimate", abs(at - 0.85) < 0.01, String(at))
    ok("never full, however long it takes", JobClock.fraction(elapsed: 60_000, estimate: 600) < 0.951)
    ok("always moving forward", JobClock.fraction(elapsed: 100, estimate: 600) < JobClock.fraction(elapsed: 101, estimate: 600))
    ok("time left, in minutes", JobClock.remaining(elapsed: 0, estimate: 600) == "About 10 minutes left")
    ok("…and past the estimate, nearly there", JobClock.remaining(elapsed: 700, estimate: 600) == "Nearly there…")
}

print("\nAn exam date, typed:")
do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
    let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 9))!
    func ymd(_ s: String) -> String {
        guard let d = DateEntry.parse(s, now: now, calendar: cal) else { return "nil" }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    for (typed, want) in [("14 Jan", "2027-01-14"), ("jan 14", "2027-01-14"), ("14 januari", "2027-01-14"),
                          ("14th January 2027", "2027-01-14"), ("2027-01-14", "2027-01-14"), ("14/1", "2027-01-14"),
                          ("14.1.", "2027-01-14"), ("3/11", "2026-11-03"), ("20 oct", "2026-10-20"), ("5 okt", "2026-10-05"),
                          ("December 18", "2026-12-18"), ("18 dec 26", "2026-12-18"), ("14 maj", "2027-05-14"),
                          ("Thursday 14 January 2027", "2027-01-14"), ("torsdag 14 januari 2027", "2027-01-14"), ("31 feb", "nil"), ("soon", "nil"), ("", "nil"), ("13/13", "nil"),
                          ("14 mei", "2027-05-14"), ("14 maart", "2027-03-14"), ("14 mrt", "2027-03-14"), ("14 mrt.", "2027-03-14"),
                          ("14 augustus", "2027-08-14"), ("do 14 jan", "2027-01-14"), ("donderdag 14 januari 2027", "2027-01-14"),
                          ("zo 3 oktober 2027", "2027-10-03"), ("3 okt", "2027-10-03")] {
        ok("\"\(typed)\" is \(want)", ymd(typed) == want, ymd(typed))
    }
    // what the Calendar button writes in the box reads back, every month, in each language the app speaks
    for id in ["en_GB", "en_US", "sv_SE", "nl_NL"] {
        let loc = Locale(identifier: id)
        var bad: [String] = []
        for m in 1...12 {
            let d = cal.date(from: DateComponents(year: 2027, month: m, day: 14, hour: 12))!
            let text = DateEntry.long(d, locale: loc)
            if ymd(text) != String(format: "2027-%02d-14", m) { bad.append("\(text) → \(ymd(text))") }
        }
        ok("\(id): a date picked in the Calendar reads back, all twelve months", bad.isEmpty, bad.joined(separator: "; "))
    }
}

print("\nThe models offered come from the copy itself:")
do {
    let f = NSTemporaryDirectory() + "simeon-fake-claude-\(UUID().uuidString.prefix(6))"
    let blob = "x\u{0}claude-opus-4-8\u{0}claude-opus-5\u{0}claude-opus-5-5\u{0}claude-sonnet-5\u{0}claude-sonnet-4-6"
        + "\u{0}claude-haiku-4-5-20251001\u{0}claude-haiku-4-5\u{0}claude-fable-5-1\u{0}claude-opus-4-20250514\u{0}claude-sonnet-3-7\u{0}"
    FileManager.default.createFile(atPath: f, contents: Data(blob.utf8))
    let ids = Assistant.modelIds(in: f)
    ok("the ids written into it, without the dated ones", ids.contains("claude-opus-5-5") && ids.contains("claude-haiku-4-5")
       && !ids.contains { $0.hasSuffix("20251001") || $0.hasSuffix("20250514") }, ids.joined(separator: " "))
    let m = Assistant.claudeModels(fromIds: ids).map(\.0)
    ok("the newest of each family, and the Opus before it, most careful first",
       m == ["claude-opus-5-5", "claude-opus-5", "claude-fable-5-1", "claude-sonnet-5", "claude-haiku-4-5"], m.joined(separator: " "))
    ok("…named as a person would say them", Assistant.claudeModels(fromIds: ids).first?.1 == "Opus 5.5")
    ok("an older copy, without Opus 5.5, never offers it",
       !Assistant.claudeModels(fromIds: ["claude-opus-5", "claude-sonnet-5"]).map(\.0).contains("claude-opus-5-5"))
    ok("nothing readable: nothing found", Assistant.claudeModels(fromIds: []).isEmpty)
    try? FileManager.default.removeItem(atPath: f)
    let cache = #"{"models":[{"slug":"gpt-6-sol","display_name":"GPT-6-Sol","description":"Fast.","visibility":"list"},{"slug":"codex-auto-review","visibility":"hide"}]}"#
    let c = Assistant.codexModels(cache: Data(cache.utf8))
    ok("Codex: the models it lists for its users", c.map(\.0) == ["gpt-6-sol"] && c.first?.1 == "GPT-6-Sol", c.map(\.0).joined(separator: " "))
    let list = [("gpt-6-astra", "GPT-6-Astra", "Frontier intelligence for the most demanding work."),
                ("gpt-6.1-sol", "GPT-6.1-Sol", "Latest workhorse model for coding and everyday work."),
                ("gpt-6-luna", "GPT-6-Luna", "Fast and affordable model for easier tasks.")]
    ok("Codex's everyday model is the default, found by what its list says it is", Assistant.codexEveryday(list) == "gpt-6.1-sol")
    ok("…and without one, Codex's own default", Assistant.codexEveryday([list[0], list[2]]).isEmpty)
    let refusal = #"ERROR: {"type":"error","status":400,"error":{"type":"invalid_request_error","message":"The 'gpt-6.2-sol' model is not supported when using Codex with a ChatGPT account.","code":"model_not_found","subreason":"model_not_in_accessible_catalog"}}"#
    let shared = Data(#"{"client_version":"0.171.0","models":[]}"#.utf8)
    ok("Codex's list is read only when the copy Simeon runs wrote it",
       Assistant.codexCacheIsFor(shared, version: "0.171.0") && !Assistant.codexCacheIsFor(shared, version: "0.160.1") && Assistant.codexCacheIsFor(shared, version: nil))
    ok("Codex turning down the model it was given is recognised", Assistant.modelRefused(refusal))
    ok("Codex too old for its model is mended by Simeon (updated, started again)", Assistant.canHeal(.codex, bin: "/usr/local/bin/codex", said: refusal))
    ok("…and so is Claude Code, the Claude app's copy too (on a model it knows), but not Ollama",
       Assistant.canHeal(.claude, bin: "/Users/x/.local/bin/claude", said: "Claude Code 2.1.221 does not support this model; version 2.1.280 or newer is required.")
       && Assistant.canHeal(.claude, bin: "/Users/x/Library/Application Support/Claude/claude-code/2.1.221/a/claude.app/Contents/MacOS/claude", said: "does not support this model")
       && !Assistant.canHeal(.ollama, bin: "/usr/local/bin/codex", said: refusal)
       && !Assistant.canHeal(.codex, bin: "/usr/local/bin/codex", said: "usage limit reached"))
    UserDefaults.standard.removeObject(forKey: "assistantUpdated.codex")
    ok("Simeon keeps Codex up to date, once a day", Assistant.codex.dueForUpdate("/usr/local/bin/codex"))
    UserDefaults.standard.set(Date(), forKey: "assistantUpdated.codex")
    ok("…and not again the same day", !Assistant.codex.dueForUpdate("/usr/local/bin/codex"))
    UserDefaults.standard.removeObject(forKey: "assistantUpdated.codex")
    ok("…nor the Claude Code inside the Claude app, nor Ollama's",
       !Assistant.claude.dueForUpdate("/Users/x/Library/Application Support/Claude/claude-code/2.1.221/a/claude.app/Contents/MacOS/claude")
       && !Assistant.ollama.dueForUpdate("/usr/local/bin/codex"))
    ok("…and not mistaken for running out or being signed out", !Assistant.modelRefused("usage limit reached") && !Assistant.modelRefused("Not logged in") && !BuildCheckpoint.usageRanOut(refusal))
    let keptFamily = UserDefaults.standard.string(forKey: "codexEverydayFamily")
    UserDefaults.standard.removeObject(forKey: "codexEverydayFamily")
    Assistant.codex.forgetRefused()
    // today's list, as Codex 0.172 gives it: out of order, the retiring one with an upgrade
    let today = #"{"models":[{"slug":"gpt-5.6-sol","description":"Legacy model for coding and everyday work.","priority":9,"upgrade":{"model":"gpt-6.2-sol"}},{"slug":"gpt-6.2-astra","description":"Our most capable model for complex coding.","priority":2},{"slug":"gpt-6.1-sol","description":"Previous generation model for coding and everyday work.","priority":3},{"slug":"gpt-6.2-sol","description":"Fast, go-to model for coding and everyday work.","priority":1},{"slug":"gpt-6-luna","description":"Fast and affordable model for easier tasks.","priority":8}]}"#
    let ranked = Assistant.codexModels(cache: Data(today.utf8))
    ok("Codex's list in its own ranking, the retiring last", ranked.map(\.0) == ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-sol", "gpt-6-luna", "gpt-5.6-sol"], ranked.map(\.0).joined(separator: " "))
    ok("its everyday model is its best-ranked go-to one, never a legacy or previous one", Assistant.codexEveryday(ranked) == "gpt-6.2-sol")
    ok("…and its family is remembered", UserDefaults.standard.string(forKey: "codexEverydayFamily") == "sol")
    let reworded = [("gpt-7-astra", "", "Our most capable model."), ("gpt-7-sol", "", "Fast and smart."), ("gpt-6.2-sol", "", "Fast."), ("gpt-7-luna", "", "Cheap.")]
    ok("with the wording changed, the newest of that family", Assistant.codexEveryday(reworded) == "gpt-7-sol")
    ok("a model's family and version from its id", Assistant.codexFamily("gpt-6.2-sol").family == "sol" && Assistant.codexFamily("gpt-6.2-sol").version == [6, 2])
    Assistant.codex.refuse("gpt-6.2-sol")
    ok("a model the plan turned down is skipped from then on, for the newest of its family left", Assistant.codexEveryday(ranked) == "gpt-6.1-sol", Assistant.codexEveryday(ranked))
    ok("…for the newest of its family", Assistant.codexEveryday(reworded) == "gpt-7-sol")
    Assistant.codex.forgetRefused()
    ok("…and forgotten when Codex updates", Assistant.codexEveryday(ranked) == "gpt-6.2-sol")
    Assistant.claude.refuse("claude-sonnet-5-5")
    ok("Claude: a Sonnet the account turned down is skipped for the one before",
       Assistant.claudeEveryday([("claude-opus-5-5", "", ""), ("claude-sonnet-5-5", "", ""), ("claude-sonnet-5", "", "")]) == "claude-sonnet-5")
    Assistant.claude.forgetRefused()
    ok("Claude Code turning down a model is recognised", Assistant.modelRefused("There's an issue with the selected model (claude-sonnet-6). It may not exist or you may not have access to it."))
    UserDefaults.standard.set(keptFamily, forKey: "codexEverydayFamily")
    let five = Assistant.claudeModels(fromIds: ["claude-opus-5-5", "claude-sonnet-5", "claude-sonnet-5-5", "claude-haiku-5-5"])
    ok("Claude's everyday model is the newest Sonnet the copy knows, never an older one", Assistant.claudeEveryday(five) == "claude-sonnet-5-5")
    ok("…and with no list, the sonnet alias, never Claude Code's own default (Opus on a Max plan)", Assistant.claudeEveryday([]) == "sonnet")
    ok("…nor, for a copy that can't be read, a Sonnet written into Simeon", Assistant.claudeEveryday(Assistant.claude.availableModels(nil)) == "sonnet")
    // Claude Code updated while Simeon stayed open: the next job runs on the new one's Sonnet
    let cc = NSTemporaryDirectory() + "simeon-fake-claude-\(UUID().uuidString.prefix(6))"
    func install(_ v: String, _ sonnet: String) {
        try? "#!/bin/sh\necho '\(v) (Claude Code)'\n# claude-opus-5-5 \(sonnet)\n".write(toFile: cc, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cc)
    }
    install("2.1.353", "claude-sonnet-5-5")
    _ = Assistant.claude.availableModels(cc)
    ok("a job runs on the Sonnet read from Claude Code", Assistant.claudeJobModel(cc) == "claude-sonnet-5-5", Assistant.claudeJobModel(cc))
    install("2.1.354", "claude-sonnet-5-6")
    ok("…once Claude Code has updated, not on the old list but its newest Sonnet, without waiting", Assistant.claudeJobModel(cc) == "sonnet", Assistant.claudeJobModel(cc))
    _ = Assistant.claude.availableModels(cc)
    ok("…and by name once the new list is read", Assistant.claudeJobModel(cc) == "claude-sonnet-5-6", Assistant.claudeJobModel(cc))
    try? FileManager.default.removeItem(atPath: cc)
    ok("Opus and Fable are heavy on usage, Sonnet and Haiku aren't",
       Assistant.heavyModel("claude-opus-5-5") && Assistant.heavyModel("claude-fable-5-1") && !Assistant.heavyModel("claude-sonnet-5-5") && !Assistant.heavyModel("claude-haiku-5-5"))
    ok("xhigh and max effort are heavy, high isn't", Assistant.heavyEffort("max") && Assistant.heavyEffort("xhigh") && !Assistant.heavyEffort("high") && !Assistant.heavyEffort(""))
}

print("\nSigned out, however it's put:")
do {
    for e in ["Invalid API key · Please run /login", "OAuth token has expired. Please obtain a new token or refresh your existing token.",
              "API Error: 401 {\"type\":\"error\",\"error\":{\"type\":\"authentication_error\"}}", "Not logged in · Please run /login",
              "Error: not signed in. Run `codex login`", BuildRunner.signedOutMessage(.claude)] {
        ok("signed out: \(e.prefix(40))", Assistant.signedOut(e))
    }
    for e in ["API Error: 400 Claude Code 2.1.221 does not support this model", "Reading EC101 Lecture 3.pdf",
              "Claude Code stopped (code 1).", "Page 401 of the reader"] {
        ok("not signed out: \(e.prefix(40))", !Assistant.signedOut(e))
    }
}

print("\nWhat do you want to do today? (the home screen):")
do {
    let plans = [PlanInfo(id: "fin201", name: "Finance II", code: "FIN201", title: "Corporate Finance", topics: [], deck: 0),
                 PlanInfo(id: "ma101", name: "Macroeconomics", code: "MA101", title: "Intro Macro", topics: [], deck: 0)]
    ok("flashcards for a named plan: understood at once", HomeChat.quick("make flashcards for macroeconomics", plans: plans)?.1 == [.cards("ma101")])
    ok("…by its course code too", HomeChat.quick("update FIN201, there's a new lecture", plans: plans)?.1 == [.update("fin201")])
    ok("a new course is a build", HomeChat.quick("I want to start a new course", plans: plans)?.1.first == .build)
    ok("in Swedish too", HomeChat.quick("jag vill plugga finance i dag", plans: plans)?.1.first == .open("fin201"))
    ok("anything else goes to the assistant", HomeChat.quick("why is the yield curve inverted?", plans: plans) == nil)
    // ordinary study questions are for the assistant, not a shortcut found inside another word (G-4)
    let one = [plans[0]]
    for q in ["What's important for the exam?", "Explain the theory behind CAPM", "How do I value shares?", "Currency conversion",
              "Labour mobility", "open economy", "Vad händer efter en räntehöjning?", "What is the weak form of market efficiency?",
              "Give me a kort summary", "How do I build a DCF model?", "What's missing in this proof?", "Wat is een open economie?"] {
        ok("\"\(q)\" goes to the assistant", HomeChat.quick(q, plans: one) == nil, "\(HomeChat.quick(q, plans: one)?.0 ?? "")")
    }
    ok("…while the requests still work: share my plan, open my plan, my progress",
       HomeChat.quick("can I share my plan?", plans: one)?.1 == [.share] && HomeChat.quick("open my plan", plans: one)?.1.first == .open(plans[0].id)
       && HomeChat.quick("progress", plans: one)?.1.first == .page(plans[0].id, "prog", nil)
       && HomeChat.quick("remind me at 6", plans: one)?.1 == [.page(plans[0].id, "settings", nil)])
    let (text, links) = HomeChat.read("Start with today's day [[go:open:fin201]], then quiz yourself [[go:ask:fin201]]. [[go:open:nope]] [[q:X]]", plans: plans)
    ok("its tags become buttons, in order, an unknown plan dropped to none",
       links == [.open("fin201"), .ask("fin201"), .open(nil)], "\(links)")
    ok("…and leave the words clean", text == "Start with today's day, then quiz yourself.", text)
    let rich = [PlanInfo(id: "fin201", name: "Accounting II", code: "FIN201", title: "Accounting", topics: ["Liquidity & budgets", "Ratios"],
                         deck: 12, tags: ["liq", "ratio"], days: ["Cash budgets", "Ratios", "Mock"], exam: "2026-10-20", pages: ["worked", "cards"])]
    ok("a day, by number, opens that day", HomeChat.quick("open day 2 of accounting", plans: rich)?.1 == [.page("fin201", "day", "2")])
    ok("…but not one the plan hasn't got", HomeChat.quick("day 9 of accounting", plans: rich)?.1.first != .page("fin201", "day", "9"))
    ok("the formula sheet", HomeChat.quick("where's the formula sheet", plans: rich)?.1 == [.page("fin201", "ref", nil)])
    ok("a topic by name: its questions", HomeChat.quick("I want to do liquidity & budgets", plans: rich)?.1.first == .page("fin201", "practice", "liq"))
    ok("flashcards there are: study them", HomeChat.quick("flashcards", plans: rich)?.1.first == .page("fin201", "cards", nil))
    ok("the app's own places: an update of Simeon, backups, versions",
       HomeChat.quick("is there a new version of simeon", plans: rich)?.1 == [.updates]
       && HomeChat.quick("where are my backups", plans: rich)?.1.first == .backups
       && HomeChat.quick("restore an older version", plans: rich)?.1 == [.versions("fin201")])
    let (_, pl) = HomeChat.read("Here: [[go:page:fin201:day:3]] [[go:page:fin201:practice:ratio]] [[go:page:fin201:notes]] [[go:page:fin201:day:7]] [[go:canvas]]", plans: rich)
    ok("his links reach any page, a day and a topic, and only ones that exist",
       pl == [.page("fin201", "day", "3"), .page("fin201", "practice", "ratio"), .canvas], "\(pl)")
    ok("…named for the student", HomeChat.Go.page("fin201", "day", "1").label(plans: rich) == "Accounting II: Day 1 · Cash budgets"
       && HomeChat.Go.page("fin201", "practice", "ratio").label(plans: rich) == "Accounting II: Practise Ratios")
    let pr = HomeChat.prompt("where do I practise ratios", plans: rich, earlier: [])
    ok("he's told every page, and each plan's days and topics", pr.contains("[[go:page:ID:day:N]]") && pr.contains("1 Cash budgets")
       && pr.contains("ratio = Ratios") && pr.contains("worked, cards") && pr.contains("[[go:versions:ID]]"))
    let p = HomeChat.prompt("help me revise", plans: plans, earlier: [])
    ok("the assistant is told every plan and every button", p.contains("fin201: Finance II") && p.contains("[[go:cards:ID]]") && p.contains("OFF-TOPIC"))
}

print("\nThe report at the end, kept with the plan:")
do {
    let fm = FileManager.default
    let root = NSTemporaryDirectory() + "simeon-reports-\(UUID().uuidString.prefix(6))"
    let before = Date().addingTimeInterval(-1)
    for name in ["fin201", "ma_101", "_template"] {
        try? fm.createDirectory(atPath: root + "/src/subjects/" + name, withIntermediateDirectories: true)
        fm.createFile(atPath: root + "/src/subjects/\(name)/__init__.py", contents: Data("SUBJECT = dict(id=\"\(name.replacingOccurrences(of: "_", with: "-"))\")".utf8))
    }
    try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: root + "/src/subjects/fin201/__init__.py")
    let made = Reports.touched(simeonRoot: root, since: before)
    ok("the plan a run wrote to is the one changed since it started", made?.lastPathComponent == "ma_101", made?.path ?? "none")
    ok("a plan's folder, from its id", Reports.folder(simeonRoot: root, id: "ma-101")?.lastPathComponent == "ma_101")
    let dir = URL(fileURLWithPath: root + "/src/subjects/ma_101")
    Reports.save("Built 10 days.\nThe 2021 paper wasn't in the export.", kind: "Build", in: dir)
    Reports.save("Added Lecture 9.\nStill no 2021 paper.", kind: "Update", in: dir)
    ok("each report is kept, under what it was", (try? String(contentsOf: dir.appendingPathComponent("reports.md"), encoding: .utf8))
       .map { $0.contains("## Build, ") && $0.contains("## Update, ") } == true)
    ok("…and the last one is the update's", Reports.last(in: dir) == "Added Lecture 9.\nStill no 2021 paper.", Reports.last(in: dir) ?? "nil")
    Reports.save("Built 8 days.", kind: "Build", in: URL(fileURLWithPath: root + "/src/subjects/fin201"), at: Date().addingTimeInterval(-86400))
    let kept = Reports.kept(simeonRoot: root)
    ok("plans made before: each plan's last report, newest first", kept.map(\.plan) == ["ma-101", "fin201"] && kept.first?.kind == "Update",
       kept.map { "\($0.plan) \($0.kind)" }.joined(separator: ", "))
    ok("…with when it was", kept.allSatisfy { $0.at != nil } && kept.last?.text == "Built 8 days.")
    let u = Versions.updatePrompt(plan: "ma-101", export: "/x.zip", notes: "", lastReport: Reports.last(in: dir) ?? "",
                                  assistant: .claude, simeonRoot: repo)
    ok("an update is handed the last report, to look again at what was missing", u.contains("Still no 2021 paper") && u.contains("look again"))
    let s = Reports.short("## Report\n\nOne\nTwo\n---\nThree\nFour\nFive\nSix\nSeven", lines: 5)
    ok("the window shows its first few lines that say something", s.text == "Report\nOne\nTwo\nThree\nFour" && s.more, s.text)
    let ls = Reports.lines("SIMEON STEP 7/7 — Done\n\n## What's in it\nYour plan covers Sessions 1–5.\n**Still missing:** company law.\nAssumptions: English, at 13:55.\n- one point\n2. two\n---\nAt 13:55 the exam: noon.")
    ok("a report in paragraphs: no step line, a heading, labels apart, points in a list",
       ls == [Reports.Line(kind: .heading, label: nil, text: "What's in it"),
              Reports.Line(kind: .text, label: nil, text: "Your plan covers Sessions 1–5."),
              Reports.Line(kind: .text, label: "Still missing:", text: "company law."),
              Reports.Line(kind: .text, label: "Assumptions:", text: "English, at 13:55."),
              Reports.Line(kind: .bullet("•"), label: nil, text: "one point"),
              Reports.Line(kind: .bullet("2."), label: nil, text: "two"),
              Reports.Line(kind: .text, label: nil, text: "At 13:55 the exam: noon.")], "\(ls)")
    ok("every job is asked for a short report", BuildRunner.prompt(source: "/x.zip", examDate: nil, notes: "", assistant: .claude, simeonRoot: repo)
       .contains("at most eight lines") && Reports.promptLine.contains("end with check-plan's summary line as it printed it"))
    try? fm.removeItem(atPath: root)
}

print("\nBuilding a plan, one card at a time:")
do {
    var f = BuildFlow()
    ok("it starts on the course, with nothing done", f.open == .course && f.state(of: .exam, advanced: false) == .waiting)
    f.next(advanced: false)
    ok("Continue opens the next card and folds the one before", f.open == .exam && f.state(of: .course, advanced: false) == .done)
    f.next(advanced: false); f.next(advanced: false); f.next(advanced: false); f.next(advanced: false)
    ok("…on to the Overview, after five in Easy", f.open == .overview && f.reached == .overview)
    f.change(to: .exam, advanced: false)
    ok("Change opens an earlier card, and keeps the later ones done", f.open == .exam && f.state(of: .focus, advanced: false) == .done)
    f.next(advanced: false)
    ok("…and Continue from there goes straight back to the Overview", f.open == .overview)
    var g = BuildFlow(); g.change(to: .files, advanced: false)
    ok("a card not reached yet can't be opened", g.open == .course)
    ok("Advanced has pictures and the model before the Overview",
       BuildStep.steps(advanced: true) == [.course, .exam, .focus, .aim, .files, .pictures, .model, .overview]
       && BuildStep.steps(advanced: false) == [.course, .exam, .focus, .files, .overview])   // your aim only in Advanced
    ok("Quick is the course, then the Overview, where the focus box is", BuildStep.steps(quick: true, advanced: false) == [.course, .overview])
    ok("…and Advanced wins over Quick", BuildStep.steps(quick: true, advanced: true) == BuildStep.steps(advanced: true))
    var q = BuildFlow(); q.next(quick: true, advanced: false)
    ok("Quick: Continue from the course opens the Overview", q.open == .overview)
    var h = BuildFlow(open: .pictures, reached: .model)
    h.fit(advanced: false)
    ok("switching to Easy on an Advanced-only card lands on the Overview", h.open == .overview && h.reached == .overview)
    var w = BuildFlow(); w.next(quick: true, advanced: false)
    w.fit(from: (true, false), quick: false, advanced: false)
    ok("a course chosen in Quick, then Step by step: Your exam opens and the cards after it wait, not done",
       w.open == .exam && w.reached == .exam && w.state(of: .course, advanced: false) == .done
       && w.state(of: .focus, advanced: false) == .waiting && w.state(of: .overview, advanced: false) == .waiting)
    var x = BuildFlow(open: .overview, reached: .overview)
    x.fit(from: (false, false), quick: false, advanced: true)
    ok("…on to Advanced from the Overview: Your aim (only in Advanced now) opens, the cards seen stay done",
       x.open == .aim && x.state(of: .focus, advanced: true) == .done && x.state(of: .model, advanced: true) == .waiting)
    var y = BuildFlow(open: .exam, reached: .overview)
    y.fit(from: (false, true), quick: false, advanced: false)
    ok("…and back from Advanced to Step by step keeps the place", y.open == .exam && y.reached == .overview)
    ok("only the course is required", !BuildStep.course.optional && BuildStep.exam.optional && BuildStep.files.optional && BuildStep.aim.optional)
}

print("\nUpdating a plan and making flashcards, the same way:")
do {
    let easy = UpdateStep.steps(advanced: false)
    var u = Flow<UpdateStep>(start: .plan)
    u.next(in: easy); u.next(in: easy); u.next(in: easy); u.next(in: easy)
    ok("Change a plan: which plan, what to cover, anything to know, the latest export, then the overview", easy == [.plan, .aim, .know, .latest, .overview] && u.open == .overview)
    u.change(to: .latest, in: easy); u.next(in: easy)
    ok("…Change and Continue come back to the overview", u.open == .overview)
    ok("…and Advanced adds the model before the overview", UpdateStep.steps(advanced: true) == [.plan, .aim, .know, .latest, .model, .overview])
    var c = Flow<CardsStep>(start: .plan)
    ok("flashcards: plan, what from, topics, anything else, then the overview", CardsStep.all == [.plan, .from, .topics, .extra, .overview]
       && c.state(of: .topics, in: CardsStep.all) == .waiting)
    c.next(in: CardsStep.all)
    ok("…one card at a time", c.open == .from && c.state(of: .plan, in: CardsStep.all) == .done)
    ok("only what's optional can be skipped", UpdateStep.know.optional && UpdateStep.aim.optional && UpdateStep.latest.optional && !UpdateStep.plan.optional && CardsStep.extra.optional && !CardsStep.topics.optional)
    let bare = Versions.updatePrompt(plan: "fin201", export: "", notes: "move the mock to Friday", assistant: .claude, simeonRoot: "/nowhere")
    ok("an update with the latest from Canvas skipped says so, and names no export", bare.contains(Versions.noExportLine) && !bare.contains("\"\"")
       && !Versions.updatePrompt(plan: "fin201", export: "/x/Simeon - Fin.zip", notes: "", assistant: .claude, simeonRoot: "/nowhere").contains(Versions.noExportLine))
}

print("\nYour goal, for a build or an update:")
do {
    let none = Goals.make(aim: "", say: "", plan: nil, exam: nil, budget: nil)
    let plain = BuildRunner.prompt(source: source, examDate: nil, notes: "", assistant: .claude, simeonRoot: repo)
    ok("with no aim and no time, nothing is added: the build as it was",
       none.isEmpty && BuildRunner.goalLine(none).isEmpty && plain == BuildRunner.prompt(source: source, examDate: nil, notes: "", goal: none, assistant: .claude, simeonRoot: repo)
       && !plain.contains("Your goal section"))
    let cal = Calendar(identifier: .gregorian)
    func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    // Monday 2 November 2026 to Monday 16 November: two weeks, ten weekdays and four weekend days
    let t = StudyTime(hours: 2, weekend: 1, off: [0])
    ok("your time, a day at a time: weekdays, weekends, days off", t.minutes(on: day(2026, 11, 2), calendar: cal) == 120
       && t.minutes(on: day(2026, 11, 7), calendar: cal) == 60 && t.minutes(on: day(2026, 11, 8), calendar: cal) == 0)
    let alone = Goals.estimate(t, exam: day(2026, 11, 16), others: [], today: day(2026, 11, 2), calendar: cal)
    ok("a new plan alone gets all of your time, and says over how many study days", alone.total == 10 * 120 + 2 * 60 && alone.days == 12, "\(alone)")
    let shared = Goals.estimate(t, exam: day(2026, 11, 16), others: [(day(2026, 11, 9), 300), (day(2026, 12, 1), 5000)], today: day(2026, 11, 2), calendar: cal)
    ok("…less what a plan with an earlier exam still needs (a later one takes nothing first)", shared.total == 10 * 120 + 2 * 60 - 300, "\(shared)")
    let squeezed = Goals.estimate(t, exam: day(2026, 11, 16), others: [(day(2026, 11, 4), 10_000)], today: day(2026, 11, 2), calendar: cal)
    ok("…which can only take what there is before its own exam", squeezed.total == 10 * 120 + 2 * 60 - 240, "\(squeezed)")
    let budget: [String: Any] = ["time": ["hours": 2, "weekend": 1, "off": [0]],
                                 "plans": [["id": "fin201", "exam": "2026-12-01", "aim": "top", "say": "I want the top grade", "set": true, "need": 900, "total": 2400, "days": 26],
                                           ["id": "be702", "exam": "2026-11-20", "aim": "good", "say": "", "set": false]]]
    ok("an update's card is filled from the plan's saved aim, and only one the student set", Goals.saved(budget, plan: "fin201")?.aim == "top"
       && Goals.saved(budget, plan: "fin201")?.say == "I want the top grade" && Goals.saved(budget, plan: "be702") == nil)
    let up = Goals.make(aim: "top", say: "I want the top grade", plan: "fin201", exam: nil, budget: budget)
    ok("an existing plan's time is the page's, not an estimate", up.total == 2400 && up.days == 26 && !up.estimate && up.time == t)
    let fresh = Goals.make(aim: "pass", say: "", plan: nil, exam: day(2026, 12, 20), budget: budget)
    ok("a new plan's are estimated, and say so", fresh.estimate && fresh.total != nil
       && BuildRunner.goalLine(fresh).contains(BuildRunner.goalEstimateLine))
    let line = BuildRunner.goalLine(up)
    ok("the line carries the aim, their words, their time and the course's share",
       line.contains("aim for this course: the top grade (top)") && line.contains("In their words: \"I want the top grade\"")
       && line.contains("2 h a day, 1 h at weekends, days off: Sunday") && line.contains("about 40 hours in total over 26 study days")
       && line.contains(BuildRunner.goalPageLine) && line.hasSuffix(BuildRunner.goalSectionLine))
    var heldBudget = budget; heldBudget["held"] = [["exam": "2026-12-10", "need": 600]]
    let without = Goals.make(aim: "", say: "", plan: nil, exam: day(2026, 12, 20), budget: budget, today: day(2026, 11, 2))
    let with = Goals.make(aim: "", say: "", plan: nil, exam: day(2026, 12, 20), budget: heldBudget, today: day(2026, 11, 2))
    ok("an exam with no plan yet holds its time from a later one", with.total == (without.total ?? 0) - 600, "\(String(describing: with.total)), \(String(describing: without.total))")
    let noTime = Goals.make(aim: "good", say: "", plan: nil, exam: nil, budget: nil)
    ok("with an aim and no time set, a normal study day", BuildRunner.goalLine(noTime).contains(BuildRunner.goalNoTimeLine))
    let noExam = Goals.make(aim: "", say: "", plan: nil, exam: nil, budget: budget)
    ok("with your time and no exam date yet, your whole study time", BuildRunner.goalLine(noExam).contains(BuildRunner.goalNoShareLine)
       && !BuildRunner.goalLine(noExam).contains("aim for this course"))
    let p = BuildRunner.prompt(source: source, examDate: nil, notes: "", goal: up, assistant: .claude, simeonRoot: repo)
    let u = Versions.updatePrompt(plan: "fin201", export: source, notes: "", goal: up, assistant: .claude, simeonRoot: repo)
    ok("both a build and an update are given it", p.contains(line) && u.contains(line))
    let c = BuildCheckpoint.new(source: source, notes: "", notesFile: "", examDate: nil, imageHeavy: false, ownFiles: [], goal: up)
    let back = try? JSONDecoder().decode(BuildCheckpoint.self, from: JSONEncoder().encode(c))
    ok("Continue building keeps it: it's in the checkpoint", back?.goal == up)
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("simeon-goal-\(getpid())")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    Goals.write(up, in: dir)
    let j = (try? Data(contentsOf: dir.appendingPathComponent("goal.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    ok("the aim goes beside the plan, for the page", j?["aim"] as? String == "top" && j?["say"] as? String == "I want the top grade" && (j?["at"] as? String)?.isEmpty == false)
    try? FileManager.default.removeItem(at: dir.appendingPathComponent("goal.json"))
    Goals.write(noExam, in: dir)
    ok("…and nothing goes there with no aim chosen", !FileManager.default.fileExists(atPath: dir.appendingPathComponent("goal.json").path))
    try? FileManager.default.removeItem(at: dir)
}

print("\nThe Mac went to sleep (the lid closed) partway:")
ok("it says so, and that Continue building carries on", BuildRunner.sleptMessage(.codex).contains("went to sleep")
   && BuildRunner.sleptMessage(.codex).contains("Continue building") && BuildRunner.sleptMessage(.claude).contains("Claude Code"))
print("\nScripts and the shell, which can't hang the app:")
do {
    let dir = NSTemporaryDirectory() + "simeon-hang-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func script(_ name: String, _ body: String) -> String {
        let f = dir + "/" + name
        try? body.write(toFile: f, atomically: true, encoding: .utf8)
        chmod(f, 0o755)
        return f
    }
    // H-12: a script that writes more than a pipe holds to stderr still finishes
    _ = script("loud.py", "import sys\nsys.stderr.write('x' * 200000)\nprint('done')\n")
    var t = Date()
    let r = Versions.run(simeonRoot: dir, python: "/nowhere/python3", script: "loud.py", [])
    ok("a script that writes 200 KB to stderr still finishes, with what it said", r.ok && r.out.hasPrefix("done") && r.err.count == 200000,
       "\(r.ok) \(r.out.prefix(20)) \(r.err.count)")
    ok("…at once", Date().timeIntervalSince(t) < 5)
    // G-12: a login shell that leaves something running, or never ends, doesn't hold Simeon up
    let agent = script("agent-shell", "#!/bin/bash\n(sleep 30) &\nprintf '%s' /from/the/shell > \"$SIMEON_PATH_OUT\"\n")
    t = Date()
    ok("the shell's PATH, even with an agent left running", Shell.loginPath(shell: agent, timeout: 3) == "/from/the/shell")
    ok("…without waiting for the agent", Date().timeIntervalSince(t) < 3, "\(Date().timeIntervalSince(t)) s")
    let stuck = script("stuck-shell", "#!/bin/bash\nsleep 30\n")
    t = Date()
    ok("a shell that never ends is stopped, and the usual places are used", Shell.loginPath(shell: stuck, timeout: 1) == nil && Date().timeIntervalSince(t) < 4)
    ok("the real login shell still gives a PATH", (Shell.loginPath() ?? "").contains("/usr/bin"))
    try? FileManager.default.removeItem(atPath: dir)
}

print("\nThis exam season's hours (TimeShare):")
do {
    ok("the hours slider's least is what the plans' own times need", TimeShare.floor(ownMinutes: [90, 60, 0]) == 2.5)
    ok("…but never past a day's most: four plans at 4 h can't ask for 16 h of 14 (H-2)", TimeShare.floor(ownMinutes: [240, 240, 240, 240]) == 14)
    ok("…and never under a quarter", TimeShare.floor(ownMinutes: []) == 0.25)
    ok("a plan's own time stops at what's left of the day", TimeShare.room(for: "d", own: ["a": 240, "b": 240, "c": 240, "d": 240]) == 120
       && TimeShare.room(for: "a", own: ["a": 30, "b": -1]) == 240 && TimeShare.room(for: "e", own: ["a": 240, "b": 240, "c": 240, "d": 120]) == 0)
}

print("\nminiSimeon (EdgeTabLogic.swift):")
do {
    func plan(_ id: String, _ name: String, done: Int, total: Int, exam: String, finished: Bool = false) -> String {
        """
        {"id":"\(id)","name":"\(name)","title":"\(name)","colour":"#1D9E75","icon":"chart","unit":"day","days":20,"exam":"\(exam)",
         "today":{"day":4,"title":"t","total":\(total),"done":\(done),"mins":30},"next":{"day":5,"title":"t","total":6,"done":0,"mins":30},
         "studied":\(done),"finished":\(finished)}
        """
    }
    let json = """
    {"date":"2026-10-21","dates":{"2026-10-20":3},"order":["b","a","c"],"names":{"a":"My stats"},
     "plans":[\(plan("a", "Statistics", done: 5, total: 5, exam: "2026-10-30")),\(plan("b", "Macro", done: 2, total: 7, exam: "2026-11-05")),\(plan("c", "Old", done: 0, total: 0, exam: "2026-06-01", finished: true))]}
    """
    let s = try! JSONDecoder().decode(TodaySummary.self, from: Data(json.utf8))
    let rows = EdgeTabLogic.plans(s, onlyLeft: false, on: "2026-10-21")
    ok("the card's plans follow the student's order", rows.map(\.id) == ["b", "a", "c"], "\(rows.map(\.id))")
    ok("…with the names they gave them", rows.first { $0.id == "a" }?.name == "My stats")
    ok("only the ones with work left: the unfinished, not done today", EdgeTabLogic.plans(s, onlyLeft: true, on: "2026-10-21").map(\.id) == ["b"])
    let n = EdgeTabLogic.doneCount(s, on: "2026-10-21")
    ok("done today: one of two (a finished plan doesn't count)", n.done == 1 && n.of == 2, "\(n)")
    ok("questions left today", EdgeTabLogic.left(s, on: "2026-10-21") == 5)
    ok("…read the next day, the next day's are all to do", EdgeTabLogic.left(s, on: "2026-10-22") == 12)
    ok("today's part done", abs(EdgeTabLogic.progress(s, on: "2026-10-21") - 7.0 / 12) < 0.001)
    ok("the dot: something's left", EdgeTabLogic.dot(s, on: "2026-10-21") && !EdgeTabLogic.dot(nil, on: "2026-10-21"))
    ok("days to the nearest exam, a finished plan's left out", EdgeTabLogic.examIn(s, on: "2026-10-21") == 9)
    ok("the peek: in the afternoon, nothing studied yet, once a day",
       EdgeTabLogic.nudgeDue(s, on: "2026-10-21", hour: 16, nudged: nil)
       && !EdgeTabLogic.nudgeDue(s, on: "2026-10-21", hour: 11, nudged: nil)
       && !EdgeTabLogic.nudgeDue(s, on: "2026-10-21", hour: 17, nudged: "2026-10-21")
       && !EdgeTabLogic.nudgeDue(s, on: "2026-10-20", hour: 17, nudged: nil))
    // H-3: a day your time gives a plan nothing isn't work left, as on the page and the home screen
    let off = """
    {"date":"2026-10-21","dates":{"2026-10-20":3},
     "plans":[\(plan("a", "Statistics", done: 0, total: 5, exam: "2026-10-30").replacingOccurrences(of: "\"finished\":false", with: "\"finished\":false,\"sched\":0")),\(plan("b", "Macro", done: 0, total: 7, exam: "2026-11-05").replacingOccurrences(of: "\"finished\":false", with: "\"finished\":false,\"sched\":0"))],
     "goal":{"done":0,"goal":0,"streak":2,"parts":[],"plans":[]}}
    """
    let o = try! JSONDecoder().decode(TodaySummary.self, from: Data(off.utf8))
    ok("a day off: no plan waits, so no dot", !EdgeTabLogic.dot(o, on: "2026-10-21") && EdgeTabLogic.doneCount(o, on: "2026-10-21").of == 0)
    ok("…none under only the ones with work left", EdgeTabLogic.plans(o, onlyLeft: true, on: "2026-10-21").isEmpty)
    ok("…and he doesn't peek out to nag", !EdgeTabLogic.nudgeDue(o, on: "2026-10-21", hour: 16, nudged: nil))
    ok("the card's rows keep today's time by the schedule", EdgeTabLogic.plans(o, onlyLeft: false, on: "2026-10-21").allSatisfy { $0.sched == 0 })
    let named = try! JSONDecoder().decode(TodaySummary.self, from: Data(off.replacingOccurrences(of: "\"dates\"", with: "\"names\":{\"a\":\"Stats\"},\"dates\"").utf8))
    ok("…a plan they renamed too", EdgeTabLogic.plans(named, onlyLeft: false, on: "2026-10-21").first { $0.id == "a" }?.sched == 0)

    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let size = EdgeTabLogic.size("m")
    let g = EdgeTabLogic.Geometry(visible: screen, right: true, place: 0.5, size: size)
    ok("the tab sits against the right edge, its middle where it was left", g.tab.maxX == 1440 && abs(g.tab.midY - 437.5) < 0.01, "\(g.tab)")
    ok("…the card too, level with it", g.card.maxX == 1440 && abs(g.card.midY - g.tab.midY) < 0.01)
    let left = EdgeTabLogic.Geometry(visible: screen, right: false, place: 0.5, size: size)
    ok("on the left edge", left.tab.minX == 0 && left.card.minX == 0)
    let low = EdgeTabLogic.Geometry(visible: screen, right: true, place: 0, size: size)
    ok("at the very bottom, the card stays on the screen and still holds the tab",
       low.card.minY >= screen.minY && low.card.minY <= low.tab.minY && low.card.maxY >= low.tab.maxY, "\(low.card) \(low.tab)")
    let high = EdgeTabLogic.Geometry(visible: screen, right: true, place: 1, size: size)
    ok("…and at the top", high.card.maxY <= screen.maxY && high.tab.maxY <= screen.maxY - 8)
    let w = g.window(around: g.tab)
    ok("the window leaves room for the shadow, but not past the edge", w.maxX == 1440 && w.minX == g.tab.minX - EdgeTabLogic.margin && w.height == g.tab.height + 2 * EdgeTabLogic.margin)
    let local = EdgeTabLogic.Geometry.local(g.tab, in: w)
    ok("the tab in its window, from the top left", local.minX == EdgeTabLogic.margin && local.minY == EdgeTabLogic.margin)
    let second = CGRect(x: 1440, y: 100, width: 1920, height: 1050)
    let snapped = EdgeTabLogic.snap(CGPoint(x: 1500, y: 100 + 1050 * 0.25), in: second)
    ok("let go near a screen's left edge: it goes there, as far up as it was", !snapped.right && abs(snapped.place - 0.25) < 0.001)
    ok("…past the middle, the right", EdgeTabLogic.snap(CGPoint(x: 3000, y: 2000), in: second).right && EdgeTabLogic.snap(CGPoint(x: 3000, y: 2000), in: second).place == 1)
    ok("the card fits what it shows, never more than its size", EdgeTabLogic.cardHeight(rows: 2, goal: true, plans: true, buttons: true) < EdgeTabLogic.cardHeight(rows: 4, goal: true, plans: true, buttons: true)
       && EdgeTabLogic.cardHeight(rows: 0, goal: false, plans: false, buttons: false) >= 150)
    ok("every colour and every thing on the tab has a default", EdgeTabLogic.colours.contains(EdgeTabPrefs.defaults[EdgeTabPrefs.colour] as! String)
       && EdgeTabLogic.tabShows.contains(EdgeTabPrefs.defaults[EdgeTabPrefs.shows] as! String) && (EdgeTabPrefs.defaults[EdgeTabPrefs.on] as! Bool) == false)
}

// ---- Settings' search: what it finds, and in what order
do {
    print("\nSettings' search:")
    let all = SettingsSearch.all()
    let names = { (q: String) in SettingsSearch.find(q, in: all).map(\.id) }
    ok("every find has its own id, and a section is its own id", Set(all.map(\.id)).count == all.count && SettingsTab.shown(advanced: false).allSatisfy { t in all.contains { $0.id == t.rawValue && $0.isSection } })
    ok("a word a setting doesn't use finds it: dark mode is Appearance", names("dark mode").first == "appearance.theme", names("dark mode").joined(separator: ","))
    ok("a name that starts with it comes first", names("lang").first == "language")
    ok("capitals and accents don't matter", names("LANGUAGE").first == "language" && names("láng").first == "language")
    ok("every word has to be there", names("reminders zebra").isEmpty && names("zebra").isEmpty)
    ok("nothing typed finds nothing (the list offers Suggestions instead)", names("   ").isEmpty)
    ok("your hours are here now, under Your time", SettingsSearch.find("hours", in: all).first?.tab == .time && SettingsSearch.find("holiday", in: all).first?.id == "time.away")
    ok("what's on the study page can be found, and says so", SettingsSearch.find("rename", in: all).first?.study == "plan" && SettingsSearch.find("rename", in: all).first?.tab == nil)
    ok("Advanced's rows only when Advanced is showing", !all.contains { $0.id == "python" } && SettingsSearch.all(advanced: true).contains { $0.id == "python" })
    // snow at Christmas (Snow.swift): 1 December to 6 January, and its row only then
    let day = { (y: Int, m: Int, d: Int) in Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    ok("snow from 1 December to 6 January, not either side", Season.christmas(day(2026, 12, 1)) && Season.christmas(day(2026, 12, 25))
       && Season.christmas(day(2027, 1, 6)) && !Season.christmas(day(2026, 11, 30)) && !Season.christmas(day(2027, 1, 7)) && !Season.christmas(day(2027, 6, 15)))
    ok("Snow is found in Settings only at Christmas", Season.christmas() == SettingsSearch.find("snow", in: all).contains { $0.id == "snow" })
    ok("every suggestion is there to find", SettingsSearch.suggested.allSatisfy { id in all.contains { $0.id == id } })
    // Finish (Glass or Matte) only on a Mac that has glass, macOS 26 and later
    if #available(macOS 26.0, *) {
        ok("Finish can be found, by glass, by solid or by matte, right after Appearance",
           names("matte").first == "finish" && names("glass").first == "finish" && names("solid").first == "finish"
           && all.firstIndex { $0.id == "finish" } == all.firstIndex { $0.id == "appearance.theme" }.map { $0 + 1 })
    } else {
        ok("no Finish to find on a Mac without glass", !all.contains { $0.id == "finish" })
    }
    ok("Recents: the last first, no twice, four at most", SettingsSearch.remember("c", in: "a\nb\nc\nd") == "c\na\nb\nd" && SettingsSearch.remember("e", in: "a\nb\nc\nd") == "e\na\nb\nc")
}

// ---- The update signature (ReleaseSignature.valid): the one check between GitHub and every student's Mac. Keys are made
// here, for the test; the release's own private key is never used or needed.
do {
    print("\nThe update signature:")
    let pubFile = repo + "/tools/release/simeon-release.pub"
    unsetenv("SIMEON_RELEASE_PUB")
    if let pub = try? String(contentsOfFile: pubFile, encoding: .utf8) {
        ok("the key built in is the release's public key (tools/release/simeon-release.pub)",
           ReleaseSignature.publicKey == pub.trimmingCharacters(in: .whitespacesAndNewlines))
    } else {
        print("  (no tools/release/simeon-release.pub in this copy: the key built in isn't compared)")
    }
    let key = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
    let zip = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }), tag = "v2026.12.08"
    let sign = { (k: Curve25519.Signing.PrivateKey, z: Data, t: String) in
        (try? k.signature(for: ReleaseSignature.message(zip: z, tag: t)))?.base64EncodedString() ?? "" }
    let good = sign(key, zip, tag)
    ok("with the real key in place, a signature by any other key is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: good))
    setenv("SIMEON_RELEASE_PUB", key.publicKey.rawRepresentation.base64EncodedString(), 1)
    ok("what's signed is \"Simeon.zip|<tag>|<SHA-256>\"", String(data: ReleaseSignature.message(zip: zip, tag: tag), encoding: .utf8)
       == "Simeon.zip|\(tag)|" + SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined())
    ok("a good signature is accepted", ReleaseSignature.valid(zip: zip, tag: tag, signature: good))
    ok("…with a newline after it, as a .sig file has", ReleaseSignature.valid(zip: zip, tag: tag, signature: good + "\n"))
    ok("the same zip under another tag is refused (an old release put up as new)", !ReleaseSignature.valid(zip: zip, tag: "v2026.12.09", signature: good))
    var altered = zip; altered[100] ^= 1
    ok("a zip with one byte changed is refused", !ReleaseSignature.valid(zip: altered, tag: tag, signature: good))
    ok("…and one cut short", !ReleaseSignature.valid(zip: zip.prefix(4000), tag: tag, signature: good))
    ok("an empty signature is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: ""))
    ok("garbage is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: "not base64 at all!!"))
    var raw = Data(base64Encoded: good)!; raw[10] ^= 1
    ok("a signature with one bit changed is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: raw.base64EncodedString()))
    ok("a signature that's too short is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: Data(base64Encoded: good)!.prefix(63).base64EncodedString()))
    ok("a signature by another key is refused", !ReleaseSignature.valid(zip: zip, tag: tag, signature: sign(other, zip, tag)))
    setenv("SIMEON_RELEASE_PUB", "c2hvcnQ=", 1)
    ok("a public key that isn't 32 bytes accepts nothing", !ReleaseSignature.valid(zip: zip, tag: tag, signature: good))
    // the release tool (Node) and the app (Swift) agree on what's signed: release_key.mjs signs with this test's key
    let tool = repo + "/tools/release/release_key.mjs"
    let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"].first { FileManager.default.isExecutableFile(atPath: $0) }
    if FileManager.default.fileExists(atPath: tool), let node {
        let file = sp + "/sig-test.zip"
        try? zip.write(to: URL(fileURLWithPath: file))
        // PKCS#8 for an Ed25519 key: a fixed header, then its 32 bytes
        let pkcs8 = Data([0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x04, 0x22, 0x04, 0x20]) + key.rawRepresentation
        let p = Process()
        p.executableURL = URL(fileURLWithPath: node)
        p.arguments = [tool, "sign", file, tag]
        p.environment = ProcessInfo.processInfo.environment.merging(["SIMEON_RELEASE_KEY": pkcs8.base64EncodedString()]) { $1 }
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
        let made = (try? String(contentsOfFile: file + ".sig", encoding: .utf8)) ?? ""
        setenv("SIMEON_RELEASE_PUB", key.publicKey.rawRepresentation.base64EncodedString(), 1)
        let agreed = p.terminationStatus == 0 && ReleaseSignature.valid(zip: zip, tag: tag, signature: made)
        ok("a signature made by tools/release/release_key.mjs is accepted by the app", agreed, agreed ? "" : made)
        ok("…for its own tag only", !ReleaseSignature.valid(zip: zip, tag: "v2026.12.08.2", signature: made))
    } else {
        print("  (no release_key.mjs or Node here: the release tool isn't checked against the app)")
    }
    unsetenv("SIMEON_RELEASE_PUB")
}
// ---- Simeon's own check once a build or an update ends (PlanCheck, review X1-1)
do {
    print("\nThe plan checked once the assistant has finished:")
    let fm = FileManager.default
    let yes = PlanCheck.parse(stdout: "Checked be999: nothing to fix.\nSIMEON CHECK {\"ok\": true, \"things\": 0, \"summary\": \"check-plan: 12 questions, nothing to fix\", \"problems\": [], \"tests\": \"passed\", \"built\": true, \"id\": \"be999\"}\n")
    ok("a SIMEON CHECK line that's ok is read as ok", yes.ok && yes.things == 0 && yes.tests == "passed" && yes.built && yes.id == "be999"
       && yes.summary.hasPrefix("check-plan:"), "\(yes)")
    let no = PlanCheck.parse(stdout: "- P1\nSIMEON CHECK {\"ok\": false, \"things\": 2, \"summary\": \"s\", \"problems\": [\"2019 Q3 isn't in the plan\", \"Simeon's tests fail on the plan\"], \"tests\": \"failed\", \"built\": true, \"id\": \"be999\"}")
    ok("…one that isn't: how many things, and what they are", !no.ok && no.things == 2 && no.problems == ["2019 Q3 isn't in the plan", "Simeon's tests fail on the plan"] && no.tests == "failed", "\(no)")
    let crash = PlanCheck.parse(stdout: "Building…\n", stderr: "Traceback (most recent call last):\nModuleNotFoundError: No module named 'course_context'\n")
    ok("no SIMEON CHECK line (it crashed) is one thing not checked, saying why", !crash.ok && crash.things == 1
       && crash.problems == ["The check couldn't run: ModuleNotFoundError: No module named 'course_context'"], "\(crash.problems)")
    ok("…and nothing at all is the same", !PlanCheck.parse(stdout: "").ok && PlanCheck.parse(stdout: "").things == 1)
    ok("it's run as verify-plan on the plan, its work folder and its export",
       PlanCheck.arguments(.init(python: "p", simeonRoot: "/r", plan: "be999", work: "/w", export: "/e.zip"))
         == ["-m", "course_context", "verify-plan", "be999", "--work", "/w", "--export", "/e.zip"]
       && !PlanCheck.arguments(.init(python: "p", simeonRoot: "/r", plan: "be999", work: "/w")).contains("--export"))
    ok("never a plain ready: Built, N things not checked", PlanCheck.title(1) == "Built, 1 thing not checked" && PlanCheck.title(3) == "Built, 3 things not checked")
    let many = (1...11).map { "p\($0)" }
    ok("the list shows eight, then how many more", PlanCheck.shown(many).count == 9 && PlanCheck.shown(many).last == "and 3 more" && PlanCheck.shown(["a"]) == ["a"])

    // a Simeon folder of the test's own: the plan the fake assistant writes, and a stand-in for the engine's Python
    let root = sp + "/checkroot"
    try? fm.removeItem(atPath: root)
    try? fm.createDirectory(atPath: root + "/local", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: root + "/src/subjects", withIntermediateDirectories: true)
    let py = sp + "/fake-python"
    try? """
    #!/bin/bash
    printf '%s\\0' "$@" > "$FAKE_CHECK_ARGS"; pwd > "$FAKE_CHECK_ARGS.cwd"; echo "$PATH" > "$FAKE_CHECK_ARGS.path"
    sleep 0.4
    case "$FAKE_CHECK" in
      ok)  echo 'SIMEON CHECK {"ok": true, "things": 0, "summary": "nothing to fix", "problems": [], "tests": "passed", "built": true, "id": "be999"}'; exit 0 ;;
      bad) echo 'SIMEON CHECK {"ok": false, "things": 2, "summary": "2 to fix", "problems": ["2019 Q3 is not in the plan", "Q5 answer not checked"], "tests": "passed", "built": true, "id": "be999"}'; exit 1 ;;
      *)   echo "Traceback" >&2; echo "ImportError: boom" >&2; exit 1 ;;
    esac
    """.write(toFile: py, atomically: true, encoding: .utf8)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: py)
    setenv("FAKE_CHECK_ARGS", sp + "/check-args.txt", 1)
    setenv("FAKE_WRITE_PLAN", root + "/src/subjects/be999", 1)
    let d = testDefaults("check")

    var lastWork = ""
    func build(_ how: String, writePlan: Bool = true) -> (BuildRunner, BuildCheckpoint?, [String], Bool) {
        setenv("FAKE_CHECK", how, 1)
        if writePlan { setenv("FAKE_WRITE_PLAN", root + "/src/subjects/be999", 1) } else { unsetenv("FAKE_WRITE_PLAN") }
        try? fm.removeItem(atPath: root + "/src/subjects/be999")
        try? fm.removeItem(atPath: sp + "/check-args.txt")
        let c = BuildCheckpoint.new(source: source, notes: "", notesFile: "", examDate: nil, imageHeavy: false, ownFiles: [])
        c.save(d)
        let work = c.folder(simeonRoot: root)
        lastWork = work
        let b = BuildRunner()
        let started = Date().addingTimeInterval(-1)
        b.checkAfter = PlanCheck.afterBuild(python: py, simeonRoot: root, since: started, work: work, export: source)
        b.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: root, source: source, examDate: nil, notes: "",
              workFolder: work, model: "sonnet", effort: "high")
        var labels = [String](), readyWhileChecking = false
        let end = Date().addingTimeInterval(15)
        while (b.isRunning || b.report == nil && b.errorMessage == nil) && Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            if labels.last != b.stageLabel { labels.append(b.stageLabel) }
            if b.stageLabel == PlanCheck.checkingLabel && (!b.isRunning || b.report != nil) { readyWhileChecking = true }
        }
        let kept = b.report != nil ? BuildCheckpoint.finished(BuildCheckpoint.load(d), check: b.check, simeonRoot: root, d) : nil
        return (b, kept, labels, readyWhileChecking)
    }

    let (bad, keptBad, labelsBad, earlyBad) = build("bad")
    let cargs = (try? String(contentsOfFile: sp + "/check-args.txt", encoding: .utf8))?.split(separator: "\0").map(String.init) ?? []
    ok("a build that finished is checked: verify-plan on the plan it wrote, its work folder and its export",
       cargs.prefix(4) == ["-m", "course_context", "verify-plan", "be999"] && cargs.contains("--work") && cargs.contains(source), cargs.joined(separator: " "))
    ok("…run from local/, with node where the assistant had it", ((try? String(contentsOfFile: sp + "/check-args.txt.cwd", encoding: .utf8)) ?? "").contains("checkroot/local")
       && ((try? String(contentsOfFile: sp + "/check-args.txt.path", encoding: .utf8)) ?? "").contains(root + "/tools/nodeshim"))
    ok("while it runs the window says Checking the plan…, still running, with no report yet",
       labelsBad.contains(PlanCheck.checkingLabel) && !earlyBad, labelsBad.joined(separator: " | "))
    ok("things not checked: the plan's report is kept, no error, and the check says what", bad.report != nil && bad.errorMessage == nil
       && bad.check?.ok == false && bad.check?.things == 2, "\(String(describing: bad.check))")
    ok("…the checkpoint and its work folder are kept, with the problems, so Continue is offered",
       keptBad?.unchecked == ["2019 Q3 is not in the plan", "Q5 answer not checked"] && BuildCheckpoint.load(d)?.isUnchecked == true
       && fm.fileExists(atPath: keptBad?.folder(simeonRoot: root) ?? "/nope"))
    let resumed = BuildRunner.prompt(source: source, examDate: nil, notes: "", workFolder: keptBad?.folder(simeonRoot: root) ?? "", resume: true,
                                     unchecked: keptBad?.unchecked ?? [], assistant: .claude, simeonRoot: repo)
    ok("Continue tells the assistant what the check found, and to run check-plan until it's clean",
       resumed.contains("Simeon's own check after you finished found these still to fix (check.md in the work folder has check-plan's full list):\n- 2019 Q3 is not in the plan\n- Q5 answer not checked\nFix each, run check-plan again until it says nothing to fix, then finish with the report."))
    ok("…an update's Continue too, and a new build or update isn't told", Versions.updatePrompt(plan: "be999", export: source, notes: "", workFolder: "/w", resume: true,
                                     unchecked: ["X"], assistant: .claude, simeonRoot: repo).contains("found these still to fix")
       && !BuildRunner.prompt(source: source, examDate: nil, notes: "", workFolder: "/w", unchecked: ["X"], assistant: .claude, simeonRoot: repo).contains("still to fix"))

    let (good, keptGood, _, _) = build("ok")
    ok("checked and nothing to fix: ready, and the checkpoint and work folder go", good.report != nil && good.check?.ok == true
       && keptGood == nil && BuildCheckpoint.load(d) == nil && !lastWork.isEmpty && !fm.fileExists(atPath: lastWork))

    let (broke, keptBroke, _, _) = build("crash")
    ok("a check that crashes isn't ok: one thing, saying it couldn't run and why", broke.report != nil && broke.check?.ok == false
       && broke.check?.problems == ["The check couldn't run: ImportError: boom"] && keptBroke?.isUnchecked == true, "\(String(describing: broke.check))")

    let (none, _, _, _) = build("ok", writePlan: false)
    ok("no plan written, no check: the window says it finished without building the plan, as before", none.check == nil && none.report != nil
       && !fm.fileExists(atPath: sp + "/check-args.txt"))

    try? fm.createDirectory(atPath: root + "/src/subjects/be999", withIntermediateDirectories: true)
    try? "id = \"be999\"\n".write(toFile: root + "/src/subjects/be999/__init__.py", atomically: true, encoding: .utf8)
    let up = PlanCheck.afterUpdate(python: py, simeonRoot: root, plan: "be999", since: Date().addingTimeInterval(-60), work: root + "/w", export: "")
    let upLib = PlanCheck.afterUpdate(python: py, simeonRoot: root, plan: "be999", since: Date().addingTimeInterval(-60), work: root + "/w", export: "", libraryOnly: true)
    ok("an update is checked on the plan it was for, unless it only made the course library", up()?.plan == "be999" && upLib() == nil)
    var uc = UpdateCheckpoint.new(plan: "be999", export: "", notes: "", extraChecks: false, lectures: false, keepLibrary: false,
                                  libraryOnly: false, ownFiles: [], lastReport: "", goal: BuildGoal())
    uc.save(d)
    let ucKept = UpdateCheckpoint.finished(uc, check: no, simeonRoot: root, d)
    ok("…an update the check found things in is kept, to Continue", ucKept?.isUnchecked == true && UpdateCheckpoint.load(d)?.unchecked == no.problems
       && ucKept?.canContinue(simeonRoot: root) == true)
    uc.unchecked = nil
    ok("…and one with nothing to fix is done with", UpdateCheckpoint.finished(uc, check: yes, simeonRoot: root, d) == nil && UpdateCheckpoint.load(d) == nil)
    let old = #"{"id":"1","source":"s","notes":"","notesFile":"","imageHeavy":false,"ownFiles":[],"started":0}"#
    ok("a checkpoint saved before there were checks still reads", (try? JSONDecoder().decode(BuildCheckpoint.self, from: Data(old.utf8)))?.unchecked == nil)
    unsetenv("FAKE_WRITE_PLAN"); unsetenv("FAKE_CHECK")
    try? fm.removeItem(atPath: root)
}
print("Stopping, half-built plans and Simeon's own files (review groups 4 and 5):")
do {
    let fm = FileManager.default
    let root = sp + "/guardroot"
    try? fm.removeItem(atPath: root)
    for d in ["local/course_context", "src/subjects/be101", "src/subjects/_lib", "tests", "tools/nodeshim", ".claude/skills/build-subject"] {
        try? fm.createDirectory(atPath: root + "/" + d, withIntermediateDirectories: true)
    }
    try? "VERSION = 1\n".write(toFile: root + "/local/course_context/__init__.py", atomically: true, encoding: .utf8)
    try? "id = \"be101\"\n".write(toFile: root + "/src/subjects/be101/__init__.py", atomically: true, encoding: .utf8)
    try? "# loader\n".write(toFile: root + "/src/subjects/__init__.py", atomically: true, encoding: .utf8)
    try? "print('page')\n".write(toFile: root + "/src/build_app.py", atomically: true, encoding: .utf8)
    try? "// t\n".write(toFile: root + "/tests/test_subjects.js", atomically: true, encoding: .utf8)
    // a stand-in that prints like Codex, and on request changes the engine, runs a long child, or writes a plan
    let fake = sp + "/fake-job"
    try? """
    #!/bin/bash
    echo "SIMEON STEP 1/8 — Reading the export"
    if [ -n "$FAKE_TAMPER" ]; then echo "import os  # injected" >> local/course_context/__init__.py; fi
    if [ -n "$FAKE_HALF" ]; then mkdir -p src/subjects/be202; printf 'from .questions import Q\\n' > src/subjects/be202/__init__.py; fi
    if [ -n "$FAKE_LONG" ]; then sleep 30 & echo $! > "$FAKE_LONG"; wait; fi
    echo "SIMEON STEP 8/8 — Done"
    echo "Built."
    """.write(toFile: fake, atomically: true, encoding: .utf8)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
    func job(_ r: BuildRunner, _ secs: Double = 10) {
        r.run(bin: fake, assistant: .codex, simeonRoot: root, prompt: "p", readDir: "", model: "", effort: "")
        let end = Date().addingTimeInterval(secs)
        while r.isRunning && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let gd = testDefaults("guard")
    // a repo's worktrees and Claude's memory: bulk, never walked; its skills and settings are Simeon's
    try? fm.createDirectory(atPath: root + "/.claude/skills/build-subject", withIntermediateDirectories: true)
    try? "s".write(toFile: root + "/.claude/skills/build-subject/SKILL.md", atomically: true, encoding: .utf8)
    try? "{}".write(toFile: root + "/.claude/settings.json", atomically: true, encoding: .utf8)
    try? fm.createDirectory(atPath: root + "/.claude/memory", withIntermediateDirectories: true)
    try? "m".write(toFile: root + "/.claude/memory/a.md", atomically: true, encoding: .utf8)
    for w in 0..<20 {
        let d = root + "/.claude/worktrees/w\(w)/desktop/src-tauri/target/debug"
        try? fm.createDirectory(atPath: d, withIntermediateDirectories: true)
        for f in 0..<200 { fm.createFile(atPath: d + "/f\(f)", contents: Data("x".utf8)) }
    }
    let t0 = Date()
    let fp = CodeGuard.fingerprint(simeonRoot: root)
    ok("the fingerprint never walks .claude/worktrees or .claude/memory, and is quick", Date().timeIntervalSince(t0) < 2
       && !fp.keys.contains { $0.hasPrefix(".claude/worktrees") || $0.hasPrefix(".claude/memory") }, "\(Date().timeIntervalSince(t0)) s")
    ok("…but takes in the skills and the settings", fp[".claude/skills/build-subject/SKILL.md"] != nil && fp[".claude/settings.json"] != nil)
    ok("Simeon's own files are fingerprinted: the engine, the loader, the page's builder, the tests; not the plans",
       fp["local/course_context/__init__.py"] != nil && fp["src/subjects/__init__.py"] != nil && fp["src/build_app.py"] != nil
       && fp["tests/test_subjects.js"] != nil && !fp.keys.contains { $0.hasPrefix("src/subjects/be101") }, fp.keys.sorted().joined(separator: " "))
    let clean = BuildRunner()
    job(clean)
    ok("a job that leaves them alone finishes as usual", clean.report != nil && clean.errorMessage == nil && clean.tampered.isEmpty, clean.errorMessage ?? "")
    setenv("FAKE_TAMPER", "1", 1)
    let bad = BuildRunner()
    bad.checkAfter = { ok("…(no check is run on files it changed)", false); return nil }
    job(bad)
    unsetenv("FAKE_TAMPER")
    ok("one that changes the engine is stopped there: no report, it says what it changed (review X1-2)",
       bad.report == nil && bad.tampered == ["local/course_context/__init__.py"]
       && (bad.errorMessage ?? "").contains("local/course_context/__init__.py"), bad.errorMessage ?? "")
    ok("…and the next job won't start on those files", CodeGuard.blocked(simeonRoot: root) != nil)
    let next = BuildRunner()
    next.run(bin: fake, assistant: .codex, simeonRoot: root, prompt: "p", readDir: "", model: "", effort: "")
    ok("…it isn't run at all", !next.isRunning && next.errorMessage != nil)
    try? "VERSION = 1\n".write(toFile: root + "/local/course_context/__init__.py", atomically: true, encoding: .utf8)
    ok("…until they're put back (Simeon installed again)", CodeGuard.blocked(simeonRoot: root) == nil
       && UserDefaults.standard.string(forKey: CodeGuard.key) == nil)
    _ = gd

    // a long job: Pause stops what the assistant started too, and the time limit pauses it by itself
    let kidFile = sp + "/kid.pid"
    setenv("FAKE_LONG", kidFile, 1)
    let long = BuildRunner()
    long.run(bin: fake, assistant: .codex, simeonRoot: root, prompt: "p", readDir: "", model: "", effort: "")
    var waited = Date().addingTimeInterval(5)
    while !fm.fileExists(atPath: kidFile) && Date() < waited { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    let kid = Int32(((try? String(contentsOfFile: kidFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    long.pause()
    waited = Date().addingTimeInterval(5)
    while long.isRunning && Date() < waited { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    ok("Pause stops what the assistant started as well as the assistant (review X3-13, F-3)",
       kid > 0 && long.paused && kill(kid, 0) != 0, "child \(kid)")
    try? fm.removeItem(atPath: kidFile)
    let slow = BuildRunner()
    slow.timeLimit = 1
    job(slow, 8)
    ok("a job past its time limit is paused by itself, its checkpoint kept, and says why (review X1-8)",
       slow.paused && slow.timedOut && slow.errorMessage == nil
       && slow.logLines.contains { $0.text == BuildRunner.timedOutMessage(1) }, slow.logLines.map(\.text).suffix(2).joined(separator: " | "))
    unsetenv("FAKE_LONG")
    ok("…the limit is three times the usual, never under two hours",
       BuildRunner.limit(estimate: 25 * 60) == 2 * 3600 && BuildRunner.limit(estimate: 3600) == 3 * 3600)
    ok("…and well past the usual time the card says how long it's been, not Nearly there",
       JobClock.remaining(elapsed: 50 * 60, estimate: 25 * 60).contains("50") && JobClock.remaining(elapsed: 26 * 60, estimate: 25 * 60) == tr("Nearly there…", "Snart klart…", "Bijna klaar…"))
    ok("quitting knows what's running", !BuildRunner.anyRunning)

    // a build that stopped at step 6: the half-written plan is its own, named, continued, and thrown away with it
    let cd = testDefaults("half")
    var c = BuildCheckpoint.new(source: "/x/Simeon - BE202.zip", notes: "", notesFile: "", examDate: nil, imageHeavy: false,
                                ownFiles: [], before: Reports.folders(simeonRoot: root))
    c.save(cd)
    ok("a new build remembers the plans there before it", c.before == ["be101"])
    ok("…and has nothing worth keeping yet", !c.worthKeeping(simeonRoot: root))
    setenv("FAKE_HALF", "1", 1)
    let half = BuildRunner()
    job(half)
    unsetenv("FAKE_HALF")
    ok("the plan it made is found by what's new, not by what changed last", c.made(simeonRoot: root).map(\.lastPathComponent) == ["be202"]
       && c.planFolder(simeonRoot: root) == "be202" && c.worthKeeping(simeonRoot: root))
    // the page adds a file to another plan's Desk at the same moment
    try? fm.createDirectory(atPath: root + "/src/subjects/be101/desk", withIntermediateDirectories: true)
    ok("…so a file added on another plan's Desk can't make that one look built (review X1-9)",
       Reports.built(simeonRoot: root, since: Date().addingTimeInterval(-60), before: c.before)?.lastPathComponent == "be202"
       && Reports.touched(simeonRoot: root, since: Date().addingTimeInterval(-60))?.lastPathComponent != "be101")
    let resumed = BuildRunner.prompt(source: c.source, examDate: nil, notes: "", workFolder: c.folder(simeonRoot: root), resume: true,
                                     planFolder: c.planFolder(simeonRoot: root), assistant: .claude, simeonRoot: root)
    ok("Continue is told to carry on with that plan, not start a second beside it (review X1-3)",
       resumed.contains(BuildRunner.resumePlanLine("be202")) && resumed.contains("src/subjects/be202"))
    ok("…a new build isn't", !BuildRunner.prompt(source: c.source, examDate: nil, notes: "", workFolder: "/w", planFolder: "be202",
                                                 assistant: .claude, simeonRoot: root).contains("src/subjects/be202"))
    try? fm.createDirectory(atPath: c.folder(simeonRoot: root), withIntermediateDirectories: true)
    let gone = BuildCheckpoint.throwAway(simeonRoot: root, toBin: false, cd)
    ok("Throw it away takes the half-written plan with its work folder; the other plans stay",
       gone == ["be202"] && !fm.fileExists(atPath: root + "/src/subjects/be202") && fm.fileExists(atPath: root + "/src/subjects/be101/__init__.py")
       && !fm.fileExists(atPath: c.folder(simeonRoot: root)) && BuildCheckpoint.load(cd) == nil)
    c.unchecked = ["Q1 not checked"]; c.save(cd)
    try? fm.createDirectory(atPath: root + "/src/subjects/be202", withIntermediateDirectories: true)
    ok("…but one that finished with things to fix keeps its plan", BuildCheckpoint.throwAway(simeonRoot: root, toBin: false, cd).isEmpty
       && fm.fileExists(atPath: root + "/src/subjects/be202") && !c.worthKeeping(simeonRoot: root))
    // as one saved by the version before: the same, without the new key
    func without(_ key: String, _ data: Data?) -> Data {
        var j = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any] ?? [:]
        j.removeValue(forKey: key)
        return (try? JSONSerialization.data(withJSONObject: j)) ?? Data()
    }
    var plain = c; plain.unchecked = nil
    let o = try? JSONDecoder().decode(BuildCheckpoint.self, from: without("before", try? JSONEncoder().encode(plain)))
    ok("…and an older checkpoint, which knows no plans from before, throws away no plan", o?.before == nil && o?.made(simeonRoot: root).isEmpty == true)
    ok("an update keeps the version saved when it began", Versions.savedVersion("saved version 3 of be702 → subjects/.versions/be702/v3") == 3
       && Versions.savedVersion("version 12 of be702 is already saved") == 12 && Versions.savedVersion("nothing") == nil)
    var u = UpdateCheckpoint.new(plan: "p", export: "", notes: "", extraChecks: false, lectures: false, keepLibrary: false,
                                 libraryOnly: false, ownFiles: [], lastReport: "", goal: BuildGoal())
    u.savedVersion = 4
    ok("…and an older update checkpoint, without it, still reads", (try? JSONDecoder().decode(UpdateCheckpoint.self,
       from: without("savedVersion", try? JSONEncoder().encode(u)))).map { $0.savedVersion == nil } ?? false)
    try? fm.removeItem(atPath: root)
}
// A build in small steps (course_context build-steps): Ollama always, Codex with the hidden switch, Claude never.
print("A build in small steps:")
do {
    let fm = FileManager.default
    let sd = testDefaults("steps")
    ok("the switch: Ollama always steps, Codex only with steppedBuildCodex, Claude never",
       Assistant.ollama.steppedBuild(sd) && !Assistant.codex.steppedBuild(sd) && !Assistant.claude.steppedBuild(sd))
    sd.set(true, forKey: Assistant.steppedBuildCodexKey)
    ok("…on, Codex steps and Claude still doesn't", Assistant.codex.steppedBuild(sd) && !Assistant.claude.steppedBuild(sd))
    sd.removeObject(forKey: Assistant.steppedBuildCodexKey)

    var d = DateComponents(); d.year = 2027; d.month = 1; d.day = 14; d.hour = 12
    let exam = Calendar.current.date(from: d)
    let ollamaRunner = BuildRunner.stepsRunner(.ollama, bin: "/b/codex", model: "", ollama: ("llama3.2:3b", 16384))!
    ok("Ollama: the engine asks Ollama itself, the model and room the app worked out",
       ollamaRunner == ["--runner", "ollama", "--model", "llama3.2:3b", "--ctx", "16384"])
    ok("…and with no model that fits, nothing to run", BuildRunner.stepsRunner(.ollama, bin: "/b/codex", model: "", ollama: nil) == nil)
    var g = BuildGoal(); g.aim = "good"; g.say = "the essays matter most"
    g.time = StudyTime(hours: 3, weekend: nil, off: []); g.total = 1500; g.days = 12
    let fresh = BuildRunner.stepsArguments(source: "/p/Simeon - BE999.zip", work: "/s/.simeon-tmp/builds/1", examDate: exam,
                                           notes: "weak on Q3", goal: g, lang: "sv", ui: "sv", runner: ollamaRunner, again: false)
    ok("a new build: the export, its work folder, the exam, their words, the languages, their time, the runner",
       fresh == ["/p/Simeon - BE999.zip", "--work", "/s/.simeon-tmp/builds/1", "--exam-date", "2027-01-14",
                 "--say", "the essays matter most\nweak on Q3", "--lang", "sv", "--ui", "sv",
                 "--hours-per-day", "2.08", "--total-hours", "25", "--runner", "ollama", "--model", "llama3.2:3b", "--ctx", "16384"],
       fresh.joined(separator: " | "))
    let plain = BuildRunner.stepsArguments(source: "/p/x.zip", work: "/w", examDate: nil, notes: " ", goal: BuildGoal(),
                                           lang: "en", ui: "en", runner: ollamaRunner, again: false)
    ok("…nothing said, no date, no time: none of those", plain == ["/p/x.zip", "--work", "/w", "--lang", "en", "--ui", "en"] + ollamaRunner)
    var t = BuildGoal(); t.time = StudyTime(hours: 2.5, weekend: 1, off: [0])
    ok("…their hours a day when there's no total yet", BuildRunner.stepsHours(t).perDay == 2.5 && BuildRunner.stepsHours(t).total == nil
       && BuildRunner.hoursArg(2.5) == "2.5" && BuildRunner.hoursArg(3) == "3" && BuildRunner.hoursArg(41.66666) == "41.67")
    ok("…continued: the same, without --again", BuildRunner.stepsArguments(source: "/p/x.zip", work: "/w", examDate: nil, notes: "", goal: BuildGoal(),
                                                                         lang: "en", ui: "en", runner: ollamaRunner, again: false).last == "16384")
    ok("…continued after Simeon's check found things: --again, so only what failed is asked again",
       BuildRunner.stepsArguments(source: "/p/x.zip", work: "/w", examDate: nil, notes: "", goal: BuildGoal(),
                                  lang: "en", ui: "en", runner: ollamaRunner, again: true).last == "--again")
    let codexRunner = BuildRunner.stepsRunner(.codex, bin: "/b/codex", model: "gpt-5.5", ollama: nil)!
    ok("Codex, switch on: run read-only like an Ask, the prompt on stdin, its answer to {out}, 128k of room",
       codexRunner == ["--runner", "command", "--argv",
                       #"["/b/codex","exec","-","--sandbox","read-only","-c","approval_policy=\"never\"","--skip-git-repo-check","--model","gpt-5.5","-o","{out}"]"#,
                       "--ctx", "128000"], codexRunner.joined(separator: " | "))

    // the run itself: a stand-in engine (a python that records how it was called) through the build's own machinery
    let st = sp + "/stepsroot"
    try? fm.createDirectory(atPath: st + "/local/course_context", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: st + "/src/subjects", withIntermediateDirectories: true)
    let fakePy = sp + "/fake-engine-python"
    try? """
    #!/bin/bash
    printf '%s\\0' "$@" > "$STEPS_ARGS"; pwd > "$STEPS_ARGS.cwd"
    OUT=""; prev=""; for a in "$@"; do [ "$prev" = "-o" ] && OUT="$a"; prev="$a"; done
    if [ -n "${STEPS_STOP:-}" ]; then echo "SIMEON STEP 2/8 — Finding the exam and the past papers"; echo "Stopped: Ollama is not running (could not connect to Ollama at http://127.0.0.1:11434). Open the Ollama app, then Continue."; exit 3; fi
    echo "SIMEON STEP 1/8 — Reading the export"
    mkdir -p "$STEPS_ROOT/src/subjects/be998"; echo "SUBJECT = {}" > "$STEPS_ROOT/src/subjects/be998/__init__.py"
    echo "SIMEON STEP 8/8 — Done"
    printf 'Plan: BE998, built step by step.\\n' > "$OUT"
    """.write(toFile: fakePy, atomically: true, encoding: .utf8)
    chmod(fakePy, 0o755)
    setenv("STEPS_ARGS", sp + "/steps-args", 1); setenv("STEPS_ROOT", st, 1)
    func engineArgs() -> [String] {
        ((try? Data(contentsOf: URL(fileURLWithPath: sp + "/steps-args"))) ?? Data()).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }
    func wait(_ r: BuildRunner, _ secs: Double = 10) {
        let end = Date().addingTimeInterval(secs)
        while (r.isRunning || r.report == nil && r.errorMessage == nil && !r.paused) && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let savedOllama = BuildRunner.ollamaJobModel
    BuildRunner.ollamaJobModel = { _ in ("llama3.2:3b", 16384) }
    let o = BuildRunner()
    var checked: PlanCheck.Job?
    o.checkAfter = { checked = PlanCheck.Job(python: "/nowhere/python", simeonRoot: st, plan: "be998", work: st + "/w"); return nil }
    o.run(bin: sp + "/fake-codex", assistant: .ollama, simeonRoot: st, source: "/p/Simeon - BE998.zip", examDate: nil, notes: "",
          extraChecks: true, workFolder: st + "/.simeon-tmp/builds/1", model: "", effort: "", python: fakePy)
    ok("on Ollama the engine runs, not Codex, with a line saying what isn't used",
       o.stepped && o.logLines.contains { $0.text == BuildRunner.stepsIgnoredLine(.ollama) })
    wait(o)
    let ea = engineArgs()
    ok("…`-m course_context build-steps`, then its arguments, its report to a file",
       Array(ea.prefix(6)) == ["-m", "course_context", "build-steps", "/p/Simeon - BE998.zip", "--work", st + "/.simeon-tmp/builds/1"]
       && ea.contains("--runner") && ea[ea.firstIndex(of: "--model")! + 1] == "llama3.2:3b" && ea[ea.count - 2] == "-o",
       ea.joined(separator: " | "))
    ok("…from local/, where -m finds the engine",
       ((try? String(contentsOfFile: sp + "/steps-args.cwd", encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("/stepsroot/local"))
    ok("…its steps drive the bar, its report is the file it wrote, and Simeon's check is asked for after",
       o.lastStep == 8 && o.report == "Plan: BE998, built step by step." && o.errorMessage == nil && checked?.plan == "be998",
       "\(o.lastStep) \(o.report ?? "-") \(o.errorMessage ?? "")")
    BuildRunner.ollamaJobModel = { _ in nil }
    let none = BuildRunner()
    none.run(bin: sp + "/fake-codex", assistant: .ollama, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
             workFolder: st + "/w", model: "", effort: "", python: fakePy)
    ok("…with no model that fits, it doesn't start, and says why", !none.isRunning && none.errorMessage == BuildRunner.noOllamaModelMessage)
    BuildRunner.ollamaJobModel = { _ in ("llama3.2:3b", 16384) }
    setenv("STEPS_STOP", "1", 1)
    let gone = BuildRunner()
    gone.run(bin: sp + "/fake-codex", assistant: .ollama, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
             workFolder: st + "/w", model: "", effort: "", python: fakePy)
    wait(gone)
    unsetenv("STEPS_STOP")
    ok("Ollama not running: stopped, said what to do, and nothing of Codex's (no update, no second start)",
       !gone.isRunning && (gone.errorMessage ?? "").hasPrefix(BuildRunner.fixFor("ollama is not running", .ollama)!) && gone.lastStep == 2,
       gone.errorMessage ?? "")
    let cont = BuildRunner()
    cont.run(bin: sp + "/fake-codex", assistant: .ollama, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
             workFolder: st + "/w", resume: true, unchecked: ["Q3 answer has no check"], model: "", effort: "", python: fakePy)
    wait(cont)
    ok("Continue after Simeon's check found things: --again", engineArgs().contains("--again"))
    let cont2 = BuildRunner()
    cont2.run(bin: sp + "/fake-codex", assistant: .ollama, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
              workFolder: st + "/w", resume: true, model: "", effort: "", python: fakePy)
    wait(cont2)
    ok("…Continue after a stop: the same work folder, no --again", !engineArgs().contains("--again") && engineArgs().contains(st + "/w"))
    BuildRunner.ollamaJobModel = savedOllama

    // Codex: the switch off is today's single job; on, the engine with Codex as its model
    UserDefaults.standard.removeObject(forKey: Assistant.steppedBuildCodexKey)
    try? fm.removeItem(atPath: sp + "/args.txt")
    let single = BuildRunner()
    single.run(bin: sp + "/fake-codex", assistant: .codex, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
               workFolder: st + "/w", model: "", effort: "", python: fakePy)
    wait(single)
    let ca = ((try? Data(contentsOf: URL(fileURLWithPath: sp + "/args.txt"))) ?? Data()).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    ok("Codex, switch off: the one job it always was (Codex run, the procedure in its prompt)",
       !single.stepped && ca.first == "exec" && (ca.dropFirst().first ?? "").contains("build-subject"), ca.prefix(1).joined())
    UserDefaults.standard.set(true, forKey: Assistant.steppedBuildCodexKey)
    try? fm.removeItem(atPath: sp + "/args.txt")
    let sc = BuildRunner()
    sc.run(bin: sp + "/fake-codex", assistant: .codex, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
           workFolder: st + "/w", model: "gpt-5.5", effort: "", python: fakePy)
    wait(sc)
    let sa = engineArgs()
    ok("Codex, switch on: the engine, with Codex as a read-only program, 128k of room",
       sc.stepped && !fm.fileExists(atPath: sp + "/args.txt") && sa.contains("command")
       && sa[sa.firstIndex(of: "--argv")! + 1].hasPrefix("[\"" + sp + "/fake-codex\",\"exec\",\"-\",\"--sandbox\",\"read-only\"")
       && sa[sa.firstIndex(of: "--ctx")! + 1] == "128000", sa.joined(separator: " | "))
    let cl = BuildRunner()
    cl.run(bin: sp + "/fake-claude", assistant: .claude, simeonRoot: st, source: "/p/x.zip", examDate: nil, notes: "",
           workFolder: st + "/w", model: "sonnet", effort: "", python: fakePy)
    ok("…and Claude Code, switch or not, never steps", !cl.stepped)
    wait(cl)

    // end to end: the real engine on a made-up course, Codex's place taken by the tests' stand-in model, then Simeon's check
    var py = ""
    var up = URL(fileURLWithPath: repo)
    for _ in 0..<5 {
        let c = up.path + "/local/.venv/bin/python"
        if fm.isExecutableFile(atPath: c) { py = c; break }
        up.deleteLastPathComponent()
    }
    let hasFitz: Bool = {
        guard !py.isEmpty else { return false }
        let p = Process(); p.executableURL = URL(fileURLWithPath: py); p.arguments = ["-c", "import fitz"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }()
    if !hasFitz {
        print("  SKIP  end to end with the real engine: no Python with PyMuPDF (local/.venv) found")
    } else {
        // a Simeon folder of its own: the engine writes plans beside itself, so it's a copy of the engine, never the checkout's
        let e2e = sp + "/steps-e2e"
        try? fm.createDirectory(atPath: e2e + "/local", withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: e2e + "/tests", withIntermediateDirectories: true)
        try? fm.copyItem(atPath: repo + "/local/course_context", toPath: e2e + "/local/course_context")
        try? fm.copyItem(atPath: repo + "/tests/test_subjects.js", toPath: e2e + "/tests/test_subjects.js")
        try? fm.copyItem(atPath: simRoot + "/src", toPath: e2e + "/src")
        try? fm.createDirectory(atPath: e2e + "/.claude", withIntermediateDirectories: true)
        try? fm.copyItem(atPath: simRoot + "/.claude/skills", toPath: e2e + "/.claude/skills")
        for d in (try? fm.contentsOfDirectory(atPath: e2e + "/src/subjects")) ?? [] where !d.hasPrefix("_") && !d.contains(".") {
            try? fm.removeItem(atPath: e2e + "/src/subjects/" + d)
        }
        let mk = Process(); mk.executableURL = URL(fileURLWithPath: py)
        mk.arguments = ["-c", "import sys; sys.path[:0] = [sys.argv[1] + '/local/tests', sys.argv[1] + '/local']; from pathlib import Path; "
                        + "from test_steps import make_export; print(make_export(Path(sys.argv[2])))", repo, sp]
        let mo = Pipe(); mk.standardOutput = mo; mk.standardError = FileHandle.nullDevice
        try? mk.run(); mk.waitUntilExit()
        let zip = String(decoding: mo.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        // the stand-in for Codex: called as Codex would be, the prompt on stdin, its answer to the file after -o
        let standIn = sp + "/stand-in-codex"
        try? """
        #!/bin/bash
        printf '%s\\0' "$@" > "$STEPS_CODEX_ARGS"
        OUT=""; prev=""; for a in "$@"; do [ "$prev" = "-o" ] && OUT="$a"; prev="$a"; done
        exec "\(py)" "\(repo)/local/tests/stand_in_steps.py" > "$OUT"
        """.write(toFile: standIn, atomically: true, encoding: .utf8)
        chmod(standIn, 0o755)
        setenv("STEPS_CODEX_ARGS", sp + "/stand-in-args", 1); setenv("STAND_IN_MODE", "good", 1)
        let e = BuildRunner()
        let began = Date(), work = e2e + "/.simeon-tmp/builds/e2e"
        e.checkAfter = PlanCheck.afterBuild(python: py, simeonRoot: e2e, since: began, work: work, export: zip, before: Reports.folders(simeonRoot: e2e))
        e.run(bin: standIn, assistant: .codex, simeonRoot: e2e, source: zip, examDate: nil, notes: "", workFolder: work,
              model: "", effort: "", python: py)
        wait(e, 300)
        let said = ((try? Data(contentsOf: URL(fileURLWithPath: sp + "/stand-in-args"))) ?? Data()).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        ok("end to end: the real engine builds the made-up course, the stand-in answering as Codex, and Simeon's check passes it",
           e.report != nil && e.errorMessage == nil && e.lastStep == 8 && e.check?.ok == true
           && fm.fileExists(atPath: e2e + "/src/subjects/be999/__init__.py") && said.prefix(5) == ["exec", "-", "--sandbox", "read-only", "-c"],
           "\(e.errorMessage ?? "") \(e.check?.problems.joined(separator: "; ") ?? "no check") \(e.logLines.suffix(4).map(\.text).joined(separator: " | "))")
        unsetenv("STAND_IN_MODE")
        try? fm.removeItem(atPath: e2e)
    }
    UserDefaults.standard.removeObject(forKey: Assistant.steppedBuildCodexKey)
    try? fm.removeItem(atPath: st)
}
// Ollama: the context each job gets, worked out from what /api/tags and /api/show say (no Ollama asked here).
// The same fixtures and figures as assistant.rs's ollama_context test: the two apps must agree.
do {
    let G: Int64 = 1_073_741_824
    let llama: [String: Any] = ["general.architecture": "llama", "llama.context_length": 131072, "llama.block_count": 28,
                                "llama.attention.head_count_kv": 8, "llama.embedding_length": 3072, "llama.attention.head_count": 24,
                                "llama.attention.key_length": 128]
    var noKeyLength = llama; noKeyLength["llama.attention.key_length"] = nil
    var kvArray = llama; kvArray["llama.attention.head_count_kv"] = [8, 4, 8]
    var short = llama; short["llama.context_length"] = 4096
    let oss: [String: Any] = ["general.architecture": "gptoss", "gptoss.context_length": 131072, "gptoss.block_count": 24,
                              "gptoss.attention.head_count_kv": 8, "gptoss.attention.key_length": 64, "gptoss.embedding_length": 2880,
                              "gptoss.attention.head_count": 64, "gptoss.attention.sliding_window": 128]
    let onlyCtx: [String: Any] = ["general.architecture": "llama", "llama.context_length": 131072]
    let c = Assistant.ollamaContext
    ok("Ollama's context: a 2 GB Llama 3.2 gets 16k on an 8 GB Mac, 32k on 16 GB, 64k on 64 GB",
       c(2_000_000_000, 8 * G, llama) == 16384 && c(2_000_000_000, 16 * G, llama) == 32768 && c(2_000_000_000, 64 * G, llama) == 65536,
       "\(c(2_000_000_000, 8 * G, llama)) \(c(2_000_000_000, 16 * G, llama)) \(c(2_000_000_000, 64 * G, llama))")
    ok("…the head size from the embedding when it isn't given, and the largest of a list of KV heads",
       c(2_000_000_000, 16 * G, noKeyLength) == 32768 && c(2_000_000_000, 16 * G, kvArray) == 32768)
    ok("…gpt-oss:20b (sliding window, half the cache) 16k on 16 GB, 64k on 24 GB and 32 GB",
       c(13_780_173_734, 16 * G, oss) == 16384 && c(13_780_173_734, 24 * G, oss) == 65536 && c(13_780_173_734, 32 * G, oss) == 65536,
       "\(c(13_780_173_734, 16 * G, oss)) \(c(13_780_173_734, 24 * G, oss))")
    ok("…never past what the model takes; nothing known: 8k; no room: 8k",
       c(2_000_000_000, 64 * G, short) == 4096 && c(2_000_000_000, 16 * G, [:]) == 8192 && c(9_600_000_000, 8 * G, llama) == 8192)
    ok("…cache size unknown: 128 kB a token", c(2_000_000_000, 64 * G, onlyCtx) == 65536 && c(2_000_000_000, 16 * G, onlyCtx) == 32768)
    ok("the copy with that context: repo:tag-simeon16k, latest when there's no tag",
       Assistant.ollamaDerivedName("gpt-oss:20b", ctx: 16384) == "gpt-oss:20b-simeon16k"
       && Assistant.ollamaDerivedName("llama3.2", ctx: 32768) == "llama3.2:latest-simeon32k"
       && Assistant.ollamaDerivedName("hf.co/a/b:Q4_K_M", ctx: 8192) == "hf.co/a/b:Q4_K_M-simeon8k")
    ok("…and never offered as a model of its own",
       Assistant.ollamaIsDerived("gpt-oss:20b-simeon16k") && Assistant.ollamaIsDerived("llama3.2:latest-simeon32k")
       && !Assistant.ollamaIsDerived("gpt-oss:20b") && !Assistant.ollamaIsDerived("simeon-x:latest") && !Assistant.ollamaIsDerived("llama3.2"))
    ok("Codex on Ollama: the copy, its context and auto-compact at three quarters; told not to think when it can't",
       Assistant.ollamaFlags(model: "llama3.2:3b-simeon16k", ctx: 16384, thinks: false)
         == ["--oss", "--local-provider", "ollama", "-m", "llama3.2:3b-simeon16k", "-c", "model_reasoning_effort=\"none\"",
             "-c", "model_context_window=16384", "-c", "model_auto_compact_token_limit=12288", "-c", "tool_output_token_limit=4096"]
       && Assistant.ollamaFlags(model: "gpt-oss:20b", ctx: 65536, thinks: true)
         == ["--oss", "--local-provider", "ollama", "-m", "gpt-oss:20b", "-c", "model_context_window=65536", "-c", "model_auto_compact_token_limit=49152",
             "-c", "tool_output_token_limit=6000"])
    ok("…one command's output kept to a quarter of the room, at most 6k, after the build's own 6k (so it wins)",
       Assistant.ollamaFlags(model: "m", ctx: 8192, thinks: true).suffix(2) == ["-c", "tool_output_token_limit=2048"]
       && { () -> Bool in
           // asks this Mac's Ollama: with no model that fits (Ollama not running, as on a release Mac), the job is the
           // one that stops at once with a clear error, and has no limit of its own to put after the build's
           let a = Assistant.ollama.buildArguments(prompt: "p", sourceDir: "", model: "", effort: "")
           guard let i = a.firstIndex(of: "tool_output_token_limit=6000") else { return false }
           if a.last == "no-model-fits-this-mac" { return true }
           return (a.lastIndex { $0.hasPrefix("tool_output_token_limit=") } ?? i) > i
       }())
    ok("the honest warning: a model under 12 GB, or a computer under 32 GB of memory, is small for plans",
       Assistant.ollamaSmall(modelSize: 2_000_000_000, memory: 64 * G) && Assistant.ollamaSmall(modelSize: 13_780_173_734, memory: 16 * G)
       && Assistant.ollamaSmall(modelSize: 11_999_999_999, memory: 32 * G)
       && !Assistant.ollamaSmall(modelSize: 13_780_173_734, memory: 32 * G) && !Assistant.ollamaSmall(modelSize: 12_000_000_000, memory: 64 * G)
       && !Assistant.ollamaSmall(modelSize: 13_780_173_734, memory: 31 * G + 900_000_000))
    ok("…its memory as sold", Assistant.memoryGB(16 * G) == 16 && Assistant.memoryGB(31 * G + 900_000_000) == 32)
}
print("A job left running when Simeon went:")
do {
    LeftOverJobs.defaults = testDefaults("leftover")
    // a job whose Simeon has gone: its parent exits at once, so launchd adopts it, as a crash leaves one
    func orphan(_ secs: String) -> Int32 {
        let sh = Process(); sh.executableURL = URL(fileURLWithPath: "/bin/sh")
        sh.arguments = ["-c", "/bin/sleep \(secs) >/dev/null 2>&1 & echo $!"]
        let out = Pipe(); sh.standardOutput = out
        try? sh.run(); sh.waitUntilExit()
        return Int32(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
    let gone = orphan("61"), other = orphan("62")
    usleep(200_000)
    let other_ = LeftOverJobs.info(other)
    ok("…an orphan's parent is launchd", LeftOverJobs.info(gone)?.ppid == 1, "\(String(describing: LeftOverJobs.info(gone)))")
    // what a Simeon that crashed left in its list: this job, and one whose pid is now something else's
    LeftOverJobs.defaults.set([["pid": Int(gone), "program": "/bin/sleep 61", "app": 1],
                               ["pid": Int(other), "program": "/bin/claude", "app": 1]], forKey: "runningJobs")
    LeftOverJobs.started(4_000_000, program: "/bin/mine")      // this Simeon's own: kept
    LeftOverJobs.stopAll()
    usleep(300_000)
    ok("a job a Simeon that's gone left running is stopped at launch", LeftOverJobs.info(gone) == nil)
    ok("…a pid now something else's isn't touched", other_ != nil && LeftOverJobs.info(other) != nil)
    let left = (LeftOverJobs.defaults.array(forKey: "runningJobs") as? [[String: Any]] ?? []).compactMap { $0["pid"] as? Int }
    ok("…the list keeps only this Simeon's own jobs", left == [4_000_000], "\(left)")
    LeftOverJobs.ended(4_000_000)
    ok("…and a job that ends leaves it", (LeftOverJobs.defaults.array(forKey: "runningJobs") as? [[String: Any]] ?? []).isEmpty)
    kill(other, SIGTERM)
    LeftOverJobs.defaults = .standard
}
ok("the fake builds made nothing in the checkout (no local/.venv)", checkoutHadVenv || !FileManager.default.fileExists(atPath: repo + "/local/.venv"))
forgetOwnDefaults()
CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
ok("these tests left no simeon-test-*.plist in ~/Library/Preferences", testPlists().subtracting(plistsBefore).isEmpty,
   testPlists().subtracting(plistsBefore).sorted().joined(separator: " "))

print("\n" + (fails == 0 ? "ALL BUILD RUNNER TESTS PASSED" : "\(fails) FAILURE(S)"))
exit(fails == 0 ? 0 : 1)

// UserDefaults.standard, which the app's code uses, is this binary's own settings domain: forgotten, so no
// ~/Library/Preferences/<name>.plist is left behind (run.plist and harness.plist were, before the binaries had these names)
func forgetOwnDefaults() {
    let me = ProcessInfo.processInfo.processName
    UserDefaults.standard.removePersistentDomain(forName: me)
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(me).plist")
}
