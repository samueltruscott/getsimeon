import AppKit
import Combine
import Foundation

/// Runs Simeon's build-subject procedure in the Simeon folder, unattended, with whichever
/// assistant is chosen, and turns its output into progress for the window. Either way the
/// procedure prints "SIMEON STEP n/8 — …" at each step, and those drive the bar — which is
/// what makes one progress bar work for two different programs.
final class BuildRunner: ObservableObject {
    private static let maxLogLines = 500
    /// What this runner does, for the anonymous counts (Counts.swift): build, plan_update or cards.
    let job: String
    private var startedAt = Date()
    init(job: String = "build") { self.job = job }

    @Published var isRunning = false
    @Published var logLines: [LogLine] = []
    @Published var overall: Double = 0
    @Published var stageLabel = ""
    @Published var errorMessage: String?
    @Published var report: String?          // Claude's final report, when it finishes
    /// How far it got: the last step it announced, n of "SIMEON STEP n/8", and its words.
    @Published var lastStep = 0
    @Published var lastStepOf = 8
    @Published var lastStepLabel = ""
    /// It stopped because the student's usage ran out (and when that resets, if it said).
    @Published var stoppedForUsage = false
    @Published var resets = ""
    /// The student paused it (Pause): stopped on purpose, not an error. Its checkpoint is kept and
    /// Continue building (or updating) carries on from the last step it finished.
    @Published var paused = false
    private var pausing = false

    private var nextLogID = 0
    /// The Mac went to sleep while it ran (the lid closed: Simeon holds off idle sleep, but
    /// nothing can hold off that). If it stops after, that's why, and it carries on from the checkpoint.
    private var slept = false
    /// This job already started again once on another model (Codex turned the first down); `retrying` carries that into run.
    private var retriedModel = false, retrying = false
    /// This job already started again once because Codex's sandbox refused it before it wrote anything.
    private var retriedSandbox = false, retryingSandbox = false
    private var sleepWatch: NSObjectProtocol?
    private var process: Process?
    private var buffer = Data()
    /// Everything the assistant says, as it said it, in job.log beside the backups (as on Windows): the window
    /// keeps only the last lines, and nothing once it's closed, so a job that went wrong can still say why.
    private let rawLog = JobLog()
    private var assistant: Assistant = .claude
    /// Codex has no "here is my final answer" event, so the end of what it said is kept
    /// as it goes and becomes the report when it exits cleanly.
    private var tail: [String] = []
    private static let maxTailLines = 24

    /// The prompt: the procedure, the export, and whatever the student told the app.
    ///
    /// Claude Code loads the procedure itself — `/build-subject` is one of its skills.
    /// Codex has no skills, so the same file is read off disk and handed over in the
    /// prompt. One procedure, in one place, either way.
    /// The line that switches the skill to its full visual pass. Without it the skill
    /// still takes a light look at the course's most visual pages.
    static let imageHeavyLine = "The slides in this course are image-heavy: do the full visual pass."
    /// Extra checks (Advanced): a second solver and a strict examiner, each a fresh helper (the skill's Extra checks
    /// section). Longer, and more of the student's usage, for a plan checked twice.
    static let extraChecksLine = "Extra checks: yes. Do the procedure's Extra checks section: a second solver and a strict examiner, each a helper that starts fresh."
    /// Lecture by lecture (Advanced, new): each teaching file read on its own into a card, a concept map weighted by the
    /// past papers, and the plan designed from those (the skill's Lecture by lecture section). Mostly for big courses.
    static let lecturesLine = "Reading the course: lecture by lecture. Do the procedure's Lecture by lecture section: a card for every teaching file, a concept map weighted by the past papers, and the plan designed from them."

    /// Make a course library (the build's Files step, or an update's): the build ends by keeping the course, organised, in the
    /// plan's folder for Ask Simeon's Reference the course and the assistant's course tools (the skill's Course library
    /// step). Without it, nothing of the course is kept.
    static let courseLibraryLine = "Make the course library: yes. Do the procedure's Course library step at the end."
    /// Make a course library on its own, for a plan built without it: an update that only makes the map.
    static let libraryOnlyLine = "Make the course library only: leave the plan as it is. Do the procedure's Library only section, and nothing else."

    /// The student's goal (Your aim, and the time they set on the page): the aim, their words, their time and this
    /// course's time in total, then the procedure's Your goal section. "" with no aim and no time: the build as it was.
    /// jobs::goal_line in the Windows app says the same.
    static let goalSectionLine = "Do the procedure's Your goal section: keep the whole plan within that time, and weight the plan by the aim."
    static let goalNoTimeLine = "They haven't set their study time: size the days to a normal study day."
    static let goalNoShareLine = "There is no exam date yet: the plan's total length has no limit, and their study day is the most a day of the plan can hold."
    static let goalPageLine = "from Simeon's page, after what their nearer exams need"
    static let goalEstimateLine = "an estimate: their time less what their plans with earlier exams still need"
    static func goalLine(_ g: BuildGoal) -> String {
        guard !g.isEmpty else { return "" }
        var s: [String] = []
        let names = ["pass": "just pass", "good": "a good grade", "top": "the top grade"]
        if let n = names[g.aim] { s.append("The student's aim for this course: \(n) (\(g.aim)).") }
        let say = g.say.trimmingCharacters(in: .whitespacesAndNewlines)
        if !say.isEmpty { s.append("In their words: \"\(String(say.prefix(300)))\"") }
        if let t = g.time {
            s.append("Their study time: \(timeText(t)).")
            if let m = g.total, let n = g.days {
                s.append("This course's time: about \((m + 30) / 60) hours in total over \(n) study days before its exam (\(g.estimate ? goalEstimateLine : goalPageLine)).")
            } else { s.append(goalNoShareLine) }
        } else { s.append(goalNoTimeLine) }
        s.append(goalSectionLine)
        return s.joined(separator: " ")
    }
    /// Your time in words, for the assistant: "2 h a day, 1 h at weekends, days off: Sunday".
    static func timeText(_ t: StudyTime) -> String {
        func h(_ x: Double) -> String { x == x.rounded() ? "\(Int(x)) h" : String(format: "%.1f h", x) }
        var s = "\(h(t.hours)) a day"
        if let w = t.weekend, w != t.hours { s += ", \(h(w)) at weekends" }
        let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let off = [1, 2, 3, 4, 5, 6, 0].filter { t.off.contains($0) }.map { days[$0] }
        if !off.isEmpty { s += ", days off: " + off.joined(separator: ", ") }
        return s
    }

    /// With a notes file, the build is /build-subject-with-notes; without one, /build-subject
    /// exactly as it was.
    /// The student's own folders of course material — papers the lecturer only named, or
    /// shared somewhere other than Canvas — read as part of the course. "" for none.
    static func ownFilesLine(_ folders: [String]) -> String {
        let list = folders.filter { !$0.isEmpty }
        guard !list.isEmpty else { return "" }
        let named = list.map { "\"\($0)\"" }.joined(separator: ", ")
        let one = list.count == 1
        return "The student has also added \(one ? "a folder" : "\(list.count) folders") of their own course material: \(named). "
        + "\(one ? "It is" : "They are") part of the course, alongside the export: extract \(one ? "it" : "each one") the same way "
        + "(course_context build on the folder, the same stages) and use everything in \(one ? "it" : "them"). "
        + "Past papers and solutions in \(one ? "it" : "them") are past papers like any other."
    }

    /// Where a build keeps its work and its checkpoint (BuildCheckpoint), and, when it's being
    /// continued, to read that checkpoint and carry on rather than start over.
    static func workLine(_ folder: String, resume: Bool) -> String {
        guard !folder.isEmpty else { return "" }
        if resume {
            return "This build was stopped partway (the student paused it, their usage ran out, or the computer slept) and is now being continued. "
                + "Your work so far is in \"\(folder)\". Read PROGRESS.md there first: trust what it says is done, "
                + "use the drafts it points to, and carry on from the step it names; anything from the step it was stopped in may be "
                + "unfinished, so check it before you use it. If there's no PROGRESS.md yet, it was stopped in the first step: begin "
                + "there, using whatever is already in the folder. Don't redo a finished step, and don't "
                + "extract the export again if the extracted text is there. Keep updating PROGRESS.md as you go."
        }
        return "Your work folder for this build is \"\(folder)\". Use it as the scratch folder, and keep the checkpoint "
            + "there as the procedure says (PROGRESS.md, after every step), so the build can be continued if it's stopped."
    }

    static func prompt(source: String, examDate: Date?, notes: String, imageHeavy: Bool = false, extraChecks: Bool = false,
                       lectures: Bool = false, keepLibrary: Bool = false, notesFile: String = "", ownFiles: [String] = [], workFolder: String = "", resume: Bool = false,
                       goal: BuildGoal = BuildGoal(), assistant: Assistant, simeonRoot: String) -> String {
        var body: [String] = []
        let work = workLine(workFolder, resume: resume)
        if !work.isEmpty { body.append(work) }
        if imageHeavy { body.append(imageHeavyLine) }
        if extraChecks { body.append(extraChecksLine) }
        if lectures { body.append(lecturesLine) }
        if keepLibrary { body.append(courseLibraryLine) }
        let own = ownFilesLine(ownFiles)
        if !own.isEmpty { body.append(own) }
        if let d = examDate {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            body.append("The exam is on \(f.string(from: d)).")
        }
        let g = goalLine(goal)
        if !g.isEmpty { body.append(g) }
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { body.append("From the student: \(n)") }
        if !notesFile.isEmpty {
            return prompt(skill: "build-subject-with-notes",
                          args: "\"\(source)\" --notes \"\(notesFile)\"", body: body,
                          assistant: assistant, simeonRoot: simeonRoot)
        }
        return prompt(skill: "build-subject", args: "\"\(source)\"", body: body,
                      assistant: assistant, simeonRoot: simeonRoot)
    }

    /// Any of Simeon's skills, the same way: Claude Code is given the slash command and
    /// loads the skill itself; Codex, which has no skills, is handed the procedure. What
    /// follows is the job's own detail, then the note that nobody is there to answer.
    static func prompt(skill: String, args: String, body: [String],
                       assistant: Assistant, simeonRoot: String) -> String {
        var s = ""
        if assistant.needsSkillInlined, let text = skillText(skill, simeonRoot: simeonRoot) {
            s += "Follow this procedure exactly. It is Simeon's own, and the app is "
               + "watching for the progress lines it tells you to print.\n\n"
               + "--- begin \(skill) ---\n\(text)\n--- end \(skill) ---\n\n"
               + "Run it now: /\(skill) \(args)"
        } else {
            s += "/\(skill) \(args)"
        }
        for line in body + [Names.line, Lang.replyLine, Reports.promptLine, Assistant.pythonLine, assistant == .codex ? Assistant.codexLightLine : ""] where !line.isEmpty { s += "\n\n" + line }
        s += "\n\nYou are running unattended from the Simeon Mac app: don't ask questions. "
           + "Make sensible assumptions and list them in your final report."
        return s
    }

    /// The skill as written, without its front matter, which is Claude Code's own routing
    /// and means nothing to anyone else.
    static func skillText(_ skill: String = "build-subject", simeonRoot: String) -> String? {
        let path = simeonRoot + "/.claude/skills/\(skill)/SKILL.md"
        guard var text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        if text.hasPrefix("---"), let end = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    static func arguments(prompt: String, source: String, model: String, effort: String,
                          assistant: Assistant = .claude, notesFile: String = "", ownFiles: [String] = []) -> [String] {
        let sourceDir = URL(fileURLWithPath: source).deletingLastPathComponent().path
        return assistant.buildArguments(prompt: prompt, sourceDir: sourceDir,
                                        alsoRead: alsoRead(sourceDir: sourceDir, notesFile: notesFile, ownFiles: ownFiles),
                                        model: model, effort: effort)
    }

    /// Folders the build may read besides the export's: the notes' folder, when they were
    /// downloaded somewhere else, and the student's own folders of material.
    static func alsoRead(sourceDir: String, notesFile: String, ownFiles: [String]) -> [String] {
        let notesDir = notesFile.isEmpty ? "" : URL(fileURLWithPath: notesFile).deletingLastPathComponent().path
        var out: [String] = []
        for d in [notesDir] + ownFiles where !d.isEmpty && d != sourceDir && !out.contains(d) { out.append(d) }
        return out
    }

    func run(bin: String, assistant: Assistant = .claude, simeonRoot: String, source: String,
             examDate: Date?, notes: String, imageHeavy: Bool = false, extraChecks: Bool = false, lectures: Bool = false, keepLibrary: Bool = false,
             notesFile: String = "", ownFiles: [String] = [], workFolder: String = "", resume: Bool = false, goal: BuildGoal = BuildGoal(), model: String, effort: String) {
        let sourceDir = URL(fileURLWithPath: source).deletingLastPathComponent().path
        if !workFolder.isEmpty { try? FileManager.default.createDirectory(atPath: workFolder, withIntermediateDirectories: true) }
        run(bin: bin, assistant: assistant, simeonRoot: simeonRoot,
            prompt: Self.prompt(source: source, examDate: examDate, notes: notes,
                                imageHeavy: imageHeavy, extraChecks: extraChecks, lectures: lectures, keepLibrary: keepLibrary, notesFile: notesFile, ownFiles: ownFiles,
                                workFolder: workFolder, resume: resume, goal: goal,
                                assistant: assistant, simeonRoot: simeonRoot),
            readDir: sourceDir, alsoRead: Self.alsoRead(sourceDir: sourceDir, notesFile: notesFile, ownFiles: ownFiles),
            model: model, effort: effort)
    }

    /// Run a prompt already made, in the Simeon folder. `readDir` is a folder outside it
    /// the assistant may read — where the export was downloaded — or "" for none.
    func run(bin: String, assistant: Assistant, simeonRoot: String, prompt: String,
             readDir: String, alsoRead: [String] = [], model: String, effort: String) {
        guard !isRunning else { return }
        // the engine, in the folder the job runs in: `local/.venv/bin/python -m course_context` from there.
        // Not the Working dir setting's folder: Simeon can be pointed at a Simeon folder other than its own
        BundledPython.prepare(local: simeonRoot + "/local")
        isRunning = true
        startedAt = Date()
        Counts.event(job + "_start", ["a": assistant.rawValue])
        if assistant == .claude { UserDefaults.standard.set(model, forKey: "claudeRequestedModel") }
        logLines = []; nextLogID = 0
        overall = 0; stageLabel = ""; errorMessage = nil; report = nil
        lastStep = 0; lastStepOf = 8; lastStepLabel = ""; stoppedForUsage = false; resets = ""
        paused = false; pausing = false
        buffer = Data()
        self.assistant = assistant
        tail = []
        slept = false
        retriedModel = retrying; retrying = false
        retriedSandbox = retryingSandbox; retryingSandbox = false
        if let w = sleepWatch { NSWorkspace.shared.notificationCenter.removeObserver(w) }
        sleepWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.slept = true
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        var args = assistant.buildArguments(prompt: prompt, sourceDir: readDir, alsoRead: alsoRead,
                                            model: model, effort: effort, simeonRoot: simeonRoot)
        // Codex prints its own commands and their output after the last step, so its report is
        // the final message it writes to a file (-o), not what scrolled past last
        let lastMessage = FileManager.default.temporaryDirectory
            .appendingPathComponent("simeon-codex-report-\(UUID().uuidString.prefix(8)).txt").path
        if assistant != .claude { args += ["-o", lastMessage] }
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: simeonRoot)
        // job.log starts again with each job: the command first (the prompt cut short), then all it says
        rawLog.start("\(Date()) \(bin) " + args.map { $0.count > 300 ? String($0.prefix(300)) + "…" : $0 }.joined(separator: " "))
        var env = ProcessInfo.processInfo.environment
        // last: Simeon's stand-in for node (tools/nodeshim), for a Mac without Node.js, which neither
        // assistant's installer brings; a build's checks need it, and a real node anywhere comes first
        env["PATH"] = Shell.path(for: bin) + ":" + simeonRoot + "/tools/nodeshim"
        if assistant == .ollama { env["CODEX_HOME"] = Assistant.ollamaCodexHome }   // never signed in: nothing to chatgpt.com
        p.environment = env

        let pipe = Pipe()
        p.standardInput = FileHandle.nullDevice     // unattended: nothing will ever be typed
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            self?.consume(data)
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRunning = false
                pipe.fileHandleForReading.readabilityHandler = nil
                self.rawLog.finish("— exited, code \(proc.terminationStatus)")
                if let w = self.sleepWatch { NSWorkspace.shared.notificationCenter.removeObserver(w); self.sleepWatch = nil }
                let said = (try? String(contentsOfFile: lastMessage, encoding: .utf8))?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                try? FileManager.default.removeItem(atPath: lastMessage)
                // Paused: stopped on purpose, so however it ended (a signal, or a clean exit on being told to stop) and
                // whatever it said as it went isn't an error. Unless it had already finished, it's paused.
                if self.pausing && self.report == nil {
                    self.paused = true; self.errorMessage = nil
                    Counts.event(self.job + "_fail", ["a": assistant.rawValue, "r": "stopped"])
                    return
                }
                if proc.terminationStatus == 0 && self.report == nil && self.errorMessage == nil {
                    // Nothing announced itself finished, so exiting cleanly is the signal: the report
                    // is Codex's final message, or what came after the last step
                    self.overall = 1
                    self.stageLabel = tr("Done", "Klart", "Klaar")
                    self.report = said.isEmpty ? self.tail.joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines) : said
                }
                // Too old for the model it was given: Codex turning it down (its list, shared with the Codex app's newer
                // copy, named one this copy can't use) or Claude Code saying a newer version is needed. Simeon updates it
                // itself and starts the same job again on the same model; if the update changes nothing, Codex's model is
                // remembered and skipped and the job goes again on the next everyday one. Once a job: a second time it's shown.
                let everything = self.tail.joined(separator: "\n")
                if proc.terminationStatus != 0 && proc.terminationReason != .uncaughtSignal && !model.isEmpty
                    && !self.retriedModel && self.report == nil
                    && Assistant.canHeal(assistant, bin: bin, said: everything) {
                    self.heal(bin: bin, assistant: assistant, simeonRoot: simeonRoot, prompt: prompt,
                              readDir: readDir, alsoRead: alsoRead, model: model, effort: effort)
                    return
                }
                // Codex's sandbox refusing a build before it wrote anything ("This session is read-only, and policy
                // rejected …"): it happens on a Mac's first build, and the same job again, unchanged, goes through. So
                // Simeon starts it again by itself, once, rather than leaving the student to press Build again.
                if assistant != .claude && proc.terminationReason != .uncaughtSignal && !self.retriedSandbox
                    && Assistant.sandboxBlocked(said.isEmpty ? (self.report ?? "") : said)
                    && !Self.wroteSince(self.startedAt, simeonRoot: simeonRoot) {
                    self.report = nil; self.errorMessage = nil
                    self.retryingSandbox = true
                    self.run(bin: bin, assistant: assistant, simeonRoot: simeonRoot, prompt: prompt,
                             readDir: readDir, alsoRead: alsoRead, model: model, effort: effort)
                    self.appendLog(tr("\(assistant.name)'s sandbox wouldn't let it start, so Simeon started again.",
                                      "\(assistant.name)s sandlåda lät den inte börja, så Simeon började om.",
                                      "De sandbox van \(assistant.name) liet hem niet beginnen, dus Simeon begon opnieuw."))
                    return
                }
                if proc.terminationStatus != 0 && self.errorMessage == nil && self.report == nil {
                    // what it said last is usually why: kept, so it can be read, copied and recognised
                    let last = self.tail.suffix(3).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if proc.terminationReason == .uncaughtSignal {
                        self.errorMessage = tr("Stopped.", "Stoppad.", "Gestopt.")
                    } else if BuildCheckpoint.usageRanOut(last) {
                        self.usageStop(last)
                    } else if Assistant.signedOut(last) {
                        self.errorMessage = Self.signedOutMessage(assistant)
                    } else if self.slept {
                        self.errorMessage = Self.sleptMessage(assistant)
                    } else {
                        // a known problem says what to do about it; what it said last stays under that
                        let fix = Self.fixFor(self.tail.joined(separator: "\n"), assistant).map { $0 + "\n" } ?? ""
                        self.errorMessage = fix + tr("\(assistant.name) stopped (code \(proc.terminationStatus)).",
                                               "\(assistant.name) stannade (kod \(proc.terminationStatus)).", "\(assistant.name) is gestopt (code \(proc.terminationStatus)).")
                            + (last.isEmpty ? "" : "\n" + last)
                    }
                }
                // the anonymous counts: how it ended, and roughly how long it took or why it stopped
                if self.report != nil && self.errorMessage == nil {
                    Counts.event(self.job + "_done", ["a": assistant.rawValue, "t": Counts.took(Date().timeIntervalSince(self.startedAt))])
                    if self.job == "build" { Counts.once("first_plan", ["a": assistant.rawValue]) }
                } else if self.errorMessage != nil {
                    let why = proc.terminationReason == .uncaughtSignal ? "stopped" : self.stoppedForUsage ? "usage"
                        : Assistant.signedOut(self.tail.suffix(3).joined(separator: "\n")) ? "signin" : self.slept ? "sleep" : "other"
                    Counts.event(self.job + "_fail", ["a": assistant.rawValue, "r": why])
                }
            }
        }
        process = p
        appendLog(tr("Starting \(assistant.name) in \(URL(fileURLWithPath: simeonRoot).lastPathComponent)…",
                     "Startar \(assistant.name) i \(URL(fileURLWithPath: simeonRoot).lastPathComponent)…", "\(assistant.name) starten in \(URL(fileURLWithPath: simeonRoot).lastPathComponent)…"))
        do { try p.run() } catch {
            isRunning = false
            errorMessage = tr("Couldn't start \(assistant.name): \(error.localizedDescription)",
                              "Kunde inte starta \(assistant.name): \(error.localizedDescription)", "Kon \(assistant.name) niet starten: \(error.localizedDescription)")
        }
    }

    func cancel() { healStopped = true; process?.terminate() }
    /// Pause: stop now, keeping everything. A build or an update keeps a checkpoint after every step (PROGRESS.md
    /// in its work folder), so Continue carries on from the last one it finished; the step it was in is begun again.
    func pause() {
        pausing = true
        if process?.isRunning == true { cancel() }
        else if isRunning { healStopped = true }          // between runs (updating the assistant): heal sees it
    }
    /// Stop pressed while the assistant was being updated (heal): it isn't started again.
    private var healStopped = false

    /// Usage ran out partway: said plainly, with when it comes back if the assistant said.
    private func usageStop(_ said: String) {
        stoppedForUsage = true
        resets = BuildCheckpoint.resetsWhen(said)
        errorMessage = Self.usageMessage(assistant, resets: resets)
    }

    /// A 502, 503 or 529 said as a status ("API Error: 529", "status code 503", "HTTP/1.1 502"), not a course code
    /// (BE502) or a figure (1 529). On lower-cased text. assistant::busy_code on Windows: the same pattern.
    static func busyCode(_ t: String) -> Bool {
        t.range(of: #"(?:error|status|code|http)(?:/\d\.\d)?[^a-z0-9]{0,6}(?:502|503|529)\b"#, options: .regularExpression) != nil
    }

    /// What to do about a job that stopped, when what it said is a known problem (no internet, the service busy,
    /// the disk full, a file it couldn't open, Ollama not running); nil when it isn't one. assistant::fix_for on Windows.
    /// Update the assistant (`codex update`, `claude update`), then the same job again: on the same model when the
    /// update brought a new version, else (Codex) on the next everyday model, with the one it refused remembered.
    private func heal(bin: String, assistant: Assistant, simeonRoot: String, prompt: String,
                      readDir: String, alsoRead: [String], model: String, effort: String) {
        isRunning = true
        healStopped = false
        stageLabel = tr("Updating \(assistant.name)…", "Uppdaterar \(assistant.name)…", "\(assistant.name) bijwerken…")
        appendLog(tr("\(assistant.name) is too old for \(model). Simeon is updating it, then starting again.",
                     "\(assistant.name) är för gammalt för \(model). Simeon uppdaterar det och börjar sedan om.",
                     "\(assistant.name) is te oud voor \(model). Simeon werkt hem bij en begint dan opnieuw."))
        DispatchQueue.global(qos: .userInitiated).async {
            let before = Assistant.version(bin)
            // the Claude Code inside the Claude app updates only with the app
            if !(assistant == .claude && Assistant.isDesktopCopy(bin)) { _ = Assistant.capture(bin, ["update"], timeout: 300) }
            let after = Assistant.version(bin)
            let next: String
            if let after, after != before {
                assistant.forgetRefused()   // a newer copy may take what the old one didn't
                next = model
            } else {
                // not updated: this model remembered and skipped, and the next everyday one (Codex's, or the newest
                // Sonnet this Claude Code knows), else the assistant's own default
                assistant.refuse(model)
                let e = assistant == .codex ? Assistant.codexEveryday(Assistant.codex.availableModels(bin))
                    : Assistant.claudeEveryday(Assistant.claude.availableModels(bin))
                next = e == model ? "" : e
            }
            DispatchQueue.main.async {
                self.isRunning = false
                if self.healStopped {
                    if self.pausing { self.paused = true } else { self.errorMessage = tr("Stopped.", "Stoppad.", "Gestopt.") }
                    return
                }
                self.retrying = true
                self.run(bin: bin, assistant: assistant, simeonRoot: simeonRoot, prompt: prompt,
                         readDir: readDir, alsoRead: alsoRead, model: next, effort: effort)
                let on = next.isEmpty ? tr("its own default model", "sin egen standardmodell", "zijn eigen standaardmodel") : next
                self.appendLog(after != nil && after != before
                    ? tr("Updated \(assistant.name) to \(after!). Started again on \(on).", "Uppdaterade \(assistant.name) till \(after!). Började om med \(on).", "\(assistant.name) bijgewerkt naar \(after!). Opnieuw begonnen met \(on).")
                    : tr("\(assistant.name) couldn't be updated, so Simeon started again on \(on).", "\(assistant.name) gick inte att uppdatera, så Simeon började om med \(on).", "\(assistant.name) kon niet worden bijgewerkt, dus Simeon begon opnieuw met \(on)."))
            }
        }
    }

    /// Whether a job wrote anything in the plans since it started: a subject's folder, or a file in one, changed.
    static func wroteSince(_ start: Date, simeonRoot: String) -> Bool {
        let fm = FileManager.default, root = simeonRoot + "/src/subjects"
        for d in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            let dir = root + "/" + d
            for f in [""] + ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).map({ "/" + $0 }) {
                if let m = (try? fm.attributesOfItem(atPath: dir + f))?[.modificationDate] as? Date, m > start { return true }
            }
        }
        return false
    }

    static func fixFor(_ text: String, _ a: Assistant) -> String? {
        let t = text.lowercased()
        func has(_ ws: [String]) -> Bool { ws.contains { t.contains($0) } }
        let again = tr("then try again: what's done so far is kept.", "försök sedan igen: det som är gjort hittills sparas.", "probeer het dan opnieuw: wat al gedaan is blijft bewaard.")
        if a.local && has(["econnrefused", "connection refused", "11434", "could not connect to ollama", "ollama is not running"]) {
            return tr("Ollama isn't running. Open the Ollama app,", "Ollama körs inte. Öppna Ollama-appen,", "Ollama draait niet. Open de Ollama-app,") + " " + again
        }
        if has(["enospc", "no space left", "disk full", "not enough space"]) {
            return tr("Your Mac's disk is full. Free up some space (empty the Bin, delete big downloads you don't need),",
                      "Macens disk är full. Frigör lite utrymme (töm papperskorgen, radera stora nedladdningar du inte behöver),",
                      "De schijf van je Mac is vol. Maak wat ruimte vrij (leeg de prullenmand, verwijder grote downloads die je niet nodig hebt),") + " " + again
        }
        if has(["enotfound", "getaddrinfo", "could not resolve host", "network error", "fetch failed", "econnreset", "etimedout",
                "connection error", "unable to connect", "network is unreachable", "no internet"]) {
            return tr("The internet dropped out partway. Check your Wi-Fi,", "Internet försvann på vägen. Kolla ditt wifi,", "Het internet viel halverwege weg. Controleer je wifi,") + " " + again
        }
        if has(["overloaded", "service unavailable", "internal server error", "api error: 500", "bad gateway"]) || busyCode(t) {
            let c = a.company.isEmpty ? a.name : a.company
            return tr("\(c)'s service was busy or down for a moment. Nothing's wrong at your end: wait a few minutes,",
                      "\(c)s tjänst var upptagen eller nere en stund. Inget är fel hos dig: vänta några minuter,",
                      "De dienst van \(c) was even druk of onbereikbaar. Bij jou is er niets mis: wacht een paar minuten,") + " " + again
        }
        if has(["permission denied", "eacces", "eperm", "operation not permitted"]) {
            return tr("\(a.name) wasn't allowed to open a file it needed. Close anything that has the course's files open (Word, Excel, Preview),",
                      "\(a.name) fick inte öppna en fil den behövde. Stäng det som har kursens filer öppna (Word, Excel, Förhandsvisning),",
                      "\(a.name) mocht een bestand dat hij nodig had niet openen. Sluit wat de bestanden van de cursus open heeft (Word, Excel, Voorvertoning),") + " " + again
        }
        return nil
    }

    static func sleptMessage(_ a: Assistant) -> String {
        tr("Your Mac went to sleep, so \(a.name) had to stop. Everything so far is kept: press Continue building and he carries on from there.",
           "Din Mac gick i viloläge, så \(a.name) fick stanna. Allt hittills är sparat: tryck på Fortsätt bygga så fortsätter han därifrån.",
           "Je Mac ging slapen, dus \(a.name) moest stoppen. Alles tot nu toe is bewaard: kies Verder maken en hij gaat daar verder.")
    }

    static func usageMessage(_ a: Assistant, resets: String) -> String {
        tr("Your \(a.account) usage ran out partway, so \(a.name) had to stop. Everything so far is kept: press Continue building once it's back"
           + (resets.isEmpty ? "." : " (\(resets))."),
           "Din \(a.account)-användning tog slut på vägen, så \(a.name) fick stanna. Allt hittills är sparat: tryck på Fortsätt bygga när den är tillbaka"
           + (resets.isEmpty ? "." : " (\(resets))."),
           "Je \(a.account)-gebruik raakte halverwege op, dus \(a.name) moest stoppen. Alles tot nu toe is bewaard: kies Verder maken zodra het terug is"
           + (resets.isEmpty ? "." : " (\(resets))."))
    }

    /// The words for a build that stopped because the assistant is signed out. The window
    /// recognises them (Assistant.signedOut) and offers Sign in.
    static func signedOutMessage(_ a: Assistant) -> String {
        tr("\(a.name) is signed out (not logged in), so Simeon had to stop.",
           "\(a.name) är utloggat (not logged in), så Simeon fick stanna.", "\(a.name) is uitgelogd (niet ingelogd), dus Simeon moest stoppen.")
    }

    private func appendLog(_ text: String) {
        logLines.append(LogLine(id: nextLogID, text: text))
        nextLogID += 1
        if logLines.count > Self.maxLogLines { logLines.removeFirst(logLines.count - Self.maxLogLines) }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = String(data: buffer.subdata(in: buffer.startIndex..<nl), encoding: .utf8) ?? ""
            buffer.removeSubrange(buffer.startIndex...nl)
            rawLog.add(line.count > 2000 ? String(line.prefix(2000)) + "…" : line)
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            let events = assistant.streamsJSON ? Self.parse(t) : Self.parsePlain(t)
            DispatchQueue.main.async { events.forEach(self.apply) }
        }
    }

    // MARK: - stream-json → events

    enum Event: Equatable {
        case log(String)
        case step(Int, Int, String)
        case done(String)
        case failed(String)
    }

    /// Only a line that is the marker counts (bold or a heading allowed), not one that quotes it: Codex prints
    /// its prompt first, and the procedure in it shows every marker as an example, 1/8 to 8/8, in backticks.
    /// Read as steps, the bar showed "Step 8/8" for a moment before the real first step.
    /// Same pattern as `step_re` in desktop/src-tauri/src/jobs.rs.
    private static let stepRE = try! NSRegularExpression(pattern: #"^[*_#>\s]*SIMEON STEP (\d+)/(\d+)\s*[—-]\s*(.+?)[*_\s]*$"#)

    /// One line of plain output, for an assistant that just prints what it is doing.
    /// Deliberately not a parse of anybody's event schema: a printed line is the one
    /// thing about a CLI that does not change shape between releases.
    static func parsePlain(_ line: String) -> [Event] {
        let s = line.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return [] }
        let r = NSRange(s.startIndex..., in: s)
        if let m = stepRE.firstMatch(in: s, range: r),
           let n = Int(s[Range(m.range(at: 1), in: s)!]),
           let of = Int(s[Range(m.range(at: 2), in: s)!]) {
            return [.step(n, of, String(s[Range(m.range(at: 3), in: s)!]))]
        }
        return [.log(s)]
    }

    /// One line of Claude Code's stream-json output, as zero or more events. Anything that
    /// isn't JSON (a warning, say) is shown as it is.
    static func parse(_ line: String) -> [Event] {
        guard let d = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let type = obj["type"] as? String
        else { return [.log(line)] }

        switch type {
        case "system":
            if obj["subtype"] as? String == "init" {
                // Which model "Claude Code's default" really is, so Settings can say
                if let m = obj["model"] as? String, !m.isEmpty,
                   (UserDefaults.standard.string(forKey: "claudeRequestedModel") ?? "").isEmpty {
                    UserDefaults.standard.set(m, forKey: "claudeDefaultModel")
                }
                return [.log(tr("Ready", "Redo", "Klaar") + ((obj["model"] as? String).map { " — \(Assistant.modelName($0))" } ?? ""))]
            }
            return []
        case "assistant":
            let blocks = ((obj["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? []
            return blocks.flatMap { b -> [Event] in
                switch b["type"] as? String {
                case "text":
                    return ((b["text"] as? String) ?? "").split(separator: "\n").compactMap { raw -> Event? in
                        let s = String(raw).trimmingCharacters(in: .whitespaces)
                        if s.isEmpty { return nil }
                        let r = NSRange(s.startIndex..., in: s)
                        if let m = stepRE.firstMatch(in: s, range: r),
                           let n = Int(s[Range(m.range(at: 1), in: s)!]),
                           let of = Int(s[Range(m.range(at: 2), in: s)!]) {
                            return .step(n, of, String(s[Range(m.range(at: 3), in: s)!]))
                        }
                        return .log(s)
                    }
                case "tool_use":
                    return [.log("→ " + describe(tool: b["name"] as? String ?? "tool",
                                                 input: b["input"] as? [String: Any] ?? [:]))]
                default:
                    return []
                }
            }
        case "result":
            let text = (obj["result"] as? String) ?? ""
            if (obj["is_error"] as? Bool) == true || (obj["subtype"] as? String ?? "success") != "success" {
                return [.failed(text.isEmpty ? tr("Stopped: ", "Stoppad: ", "Gestopt: ") + (obj["subtype"] as? String ?? "error") : text)]
            }
            return [.done(text)]
        default:
            return []
        }
    }

    /// "Bash: python3 src/build_app.py", "Read: Syllabus.md" — one short line per tool call.
    static func describe(tool: String, input: [String: Any]) -> String {
        if let cmd = input["command"] as? String {
            let one = cmd.replacingOccurrences(of: "\n", with: " ")
            return "\(tool): " + (one.count > 90 ? String(one.prefix(90)) + "…" : one)
        }
        if let path = (input["file_path"] ?? input["path"]) as? String {
            return "\(tool): " + URL(fileURLWithPath: path).lastPathComponent
        }
        if let pattern = input["pattern"] as? String { return "\(tool): \(pattern)" }
        if let skill = (input["skill"] ?? input["command"]) as? String { return "\(tool): \(skill)" }
        return tool
    }

    private func apply(_ e: Event) {
        switch e {
        case .log(let s):
            appendLog(s)
            tail.append(s)
            if tail.count > Self.maxTailLines { tail.removeFirst(tail.count - Self.maxTailLines) }
        case .step(let n, let of, let what):
            stageLabel = tr("Step \(n)/\(of): \(what)", "Steg \(n)/\(of): \(what)", "Stap \(n)/\(of): \(what)")
            lastStep = n; lastStepOf = of > 0 ? of : 8; lastStepLabel = what
            overall = of > 0 ? Double(n - 1) / Double(of) : overall
            appendLog("== \(what)")
            tail = []                       // the report is what comes after the last step
        case .done(let text):
            overall = 1
            report = text
            stageLabel = tr("Done", "Klart", "Klaar")
        case .failed(let text):
            if BuildCheckpoint.usageRanOut(text) { usageStop(text) }
            else { errorMessage = Assistant.signedOut(text) ? Self.signedOutMessage(assistant) : text }
        }
    }
}

/// Your own files, as the student added them: folders, and files dropped or chosen one by one. A build reads
/// folders, so the loose files are copied into one of their own under `dir`, the same folder for the same files;
/// folders go as they are. Copies over a month old are cleared when a new one is made.
enum OwnFiles {
    static var dir: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_OWN_FILES_DIR"] { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Simeon/Your files", isDirectory: true)
    }

    static func isFolder(_ path: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
    }

    /// What the build is given: every folder, then one folder holding copies of the loose files (if any).
    static func folders(_ paths: [String], in root: URL = dir) -> [String] {
        let fm = FileManager.default
        let files = paths.filter { !$0.isEmpty && fm.fileExists(atPath: $0) && !isFolder($0) }
        var out = paths.filter { !$0.isEmpty && isFolder($0) }
        guard !files.isEmpty else { return out }
        // the same files, the same folder: a name from their paths (FNV-1a, stable across launches)
        var h: UInt64 = 0xcbf29ce484222325
        for b in files.sorted().joined(separator: "\n").utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        let folder = root.appendingPathComponent(String(h, radix: 16), isDirectory: true)
        if !fm.fileExists(atPath: folder.path) {
            // a month on, the old copies go
            let old = Date().addingTimeInterval(-30 * 86400)
            for u in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            where ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture) < old {
                try? fm.removeItem(at: u)
            }
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var taken = Set<String>()
        for f in files {
            let src = URL(fileURLWithPath: f)
            // two files of the same name from different folders: the second is "name 2.pdf"
            var name = src.lastPathComponent, n = 2
            while taken.contains(name.lowercased()) {
                name = src.deletingPathExtension().lastPathComponent + " \(n)" + (src.pathExtension.isEmpty ? "" : "." + src.pathExtension); n += 1
            }
            taken.insert(name.lowercased())
            let dst = folder.appendingPathComponent(name)
            try? fm.removeItem(at: dst)                    // a file changed since: the newer copy
            try? fm.copyItem(at: src, to: dst)              // a clone on APFS: no extra space
        }
        out.append(folder.path)
        return out
    }
}

/// The folders macOS asks about before an app may read them: Documents, Downloads, Desktop, iCloud Drive and
/// other disks. A file the student picks or drops there is Simeon's to read, but Claude Code or Codex opening it
/// by itself can bring up "Simeon would like to access files in…", and with Simeon's signature that comes back
/// after every update. So what a build or update is given from there is copied first, by Simeon, into
/// Application Support → Simeon → Picked (a clone on APFS: instant, no extra space), and the build reads the copy.
enum Protected {
    static var dir: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_PICKED_DIR"] { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Simeon/Picked", isDirectory: true)
    }

    static func isProtected(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        let roots = ["/Documents", "/Downloads", "/Desktop", "/Library/Mobile Documents"].map { home + $0 } + ["/Volumes"]
        return roots.contains { p == $0 || p.hasPrefix($0 + "/") }
    }

    /// The path a build should read: the same one when it's outside those folders (or empty), else a fresh copy.
    /// A copy that can't be made leaves the original, as before.
    static func copyIn(_ path: String, root: URL = dir, home: String = NSHomeDirectory()) -> String {
        guard !path.isEmpty, isProtected(path, home: home) else { return path }
        let fm = FileManager.default
        let src = URL(fileURLWithPath: path)
        guard fm.fileExists(atPath: src.path) else { return path }
        // one folder per picked path (FNV-1a, stable across launches); a month on, the old copies go
        var h: UInt64 = 0xcbf29ce484222325
        for b in src.standardizedFileURL.path.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        let old = Date().addingTimeInterval(-30 * 86400)
        for u in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture) < old {
            try? fm.removeItem(at: u)
        }
        let folder = root.appendingPathComponent(String(h, radix: 16), isDirectory: true)
        let dst = folder.appendingPathComponent(src.lastPathComponent)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
            if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }   // changed since: the newer copy
            try fm.copyItem(at: src, to: dst)
            return dst.path
        } catch {
            return path
        }
    }
}

/// job.log in ~/Library/Application Support/Simeon (SIMEON_DATA_DIR in a test), beside the backups, as on Windows:
/// a job's command, then everything it said, as it said it. The window keeps only its last lines, and none once
/// it's closed, so a job that went wrong on a Mac that isn't here can still say why. One queue writes it, so a line
/// read after the job ended never meets a closed file.
final class JobLog {
    static var file: URL { PageKey.folder.appendingPathComponent("job.log") }
    private let queue = DispatchQueue(label: "simeon.joblog")
    private var handle: FileHandle?

    /// A new job: the file starts again with its command.
    func start(_ header: String) {
        queue.async {
            try? self.handle?.close()
            try? FileManager.default.createDirectory(at: PageKey.folder, withIntermediateDirectories: true)
            try? Data((header + "\n").utf8).write(to: Self.file)
            self.handle = try? FileHandle(forWritingTo: Self.file)
            _ = try? self.handle?.seekToEnd()
        }
    }

    func add(_ line: String) {
        queue.async { try? self.handle?.write(contentsOf: Data((line + "\n").utf8)) }
    }

    /// How it ended. The file stays open until the next job: what was still on its way when it exited goes in too.
    func finish(_ line: String) { add(line) }
}
