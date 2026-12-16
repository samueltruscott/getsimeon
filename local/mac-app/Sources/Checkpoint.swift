import Foundation

/// A plan half-built, kept so it can be finished later. Every build works in a folder of its
/// own in the Simeon folder (`.simeon-tmp/builds/<id>`, not in git), and the procedure keeps a
/// checkpoint there after each step (`PROGRESS.md`: what's done, what was decided, where the
/// drafts are). When a build stops partway (most often because the student's Claude or
/// ChatGPT usage ran out, or the student pressed Pause) the app keeps what it was asked to do, and **Continue building**
/// runs it again told to read the checkpoint and carry on, not start over. It survives
/// quitting the app; a finished build, or Start over, throws it away.
struct BuildCheckpoint: Codable, Equatable {
    var id: String
    var source: String
    var notes: String
    var notesFile: String
    var examDate: Date?
    var imageHeavy: Bool
    var extraChecks: Bool? = nil          // Extra checks (Advanced); nil in a checkpoint from before there were any
    var lectures: Bool? = nil             // Lecture by lecture (Advanced); nil in a checkpoint from before there was one
    var keepLibrary: Bool? = nil            // Make a course library; nil in a checkpoint from before there was one
    var goal: BuildGoal? = nil            // Your aim and the time it was sized to; nil in a checkpoint from before there was one
    var ownFiles: [String]
    var started: Date
    /// How far it got: the last "SIMEON STEP n/8" it printed (0 before the first).
    var step: Int = 0
    var of: Int = 8
    var stepLabel: String = ""
    /// It stopped because usage ran out, and when that resets, as the assistant said it.
    var usage: Bool = false
    var resets: String = ""
    /// The student paused it (Pause, while it ran); nil in a checkpoint from before there was one.
    var paused: Bool? = nil
    /// It finished, but Simeon's own check (PlanCheck) found these still to fix: the plan is kept, and Continue asks
    /// the assistant to fix them. nil when the check found nothing, or in a checkpoint from before there was one.
    var unchecked: [String]? = nil
    var isUnchecked: Bool { !(unchecked ?? []).isEmpty }
    /// The plan folders in src/subjects when it began (Reports.folders): what it made is what's there now and wasn't
    /// then, so a half-written plan can be named, continued and thrown away (review X1-3, X1-9). nil in an older one.
    var before: [String]? = nil

    static let key = "pendingBuild"

    /// A build that finished: when Simeon's check found nothing (or none ran), nothing to continue, so forgotten and
    /// its work folder removed; when it found things, kept with them (Continue fixes them, after a relaunch too).
    static func finished(_ c: BuildCheckpoint?, check: PlanCheck.Result?, simeonRoot: String,
                         _ d: UserDefaults = .standard) -> BuildCheckpoint? {
        guard let check, !check.ok, var p = c else { clear(simeonRoot: simeonRoot, d); return nil }
        p.unchecked = check.problems; p.paused = nil; p.usage = false; p.resets = ""
        p.save(d)
        return p
    }

    static func new(source: String, notes: String, notesFile: String, examDate: Date?,
                    imageHeavy: Bool, extraChecks: Bool = false, lectures: Bool = false, keepLibrary: Bool = false, ownFiles: [String],
                    goal: BuildGoal? = nil, before: [String]? = nil, now: Date = Date()) -> BuildCheckpoint {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        var c = BuildCheckpoint(id: f.string(from: now), source: source, notes: notes, notesFile: notesFile,
                                examDate: examDate, imageHeavy: imageHeavy, extraChecks: extraChecks, lectures: lectures, keepLibrary: keepLibrary, goal: goal, ownFiles: ownFiles, started: now)
        c.before = before
        return c
    }

    /// Has it got far enough that starting another would lose something: a step done, a checkpoint written, or paused.
    /// Starting a new build then asks first (review X1-7, F-2). One that finished and only has things to fix doesn't.
    func worthKeeping(simeonRoot: String) -> Bool {
        !isUnchecked && (step > 0 || paused == true || hasProgress(simeonRoot: simeonRoot) || !made(simeonRoot: simeonRoot).isEmpty)
    }

    /// The plan folders this build has made so far in src/subjects, newest first (none known in an older checkpoint).
    func made(simeonRoot: String) -> [URL] {
        guard let before else { return [] }
        return Reports.made(simeonRoot: simeonRoot, before: before)
    }

    /// The plan it's writing, by folder name, once step 6 has made it: for the resume prompt ("" before then).
    func planFolder(simeonRoot: String) -> String { made(simeonRoot: simeonRoot).first?.lastPathComponent ?? "" }

    /// Thrown away, as the student asked: the work folder, and the plan folders the build made in src/subjects, which
    /// a stop can leave half-written among the real ones (review X1-3). To the Bin (`toBin`), not deleted; a test
    /// deletes. Returns the plan folders that went.
    @discardableResult
    static func throwAway(simeonRoot: String, toBin: Bool = true, _ d: UserDefaults = .standard) -> [String] {
        let fm = FileManager.default
        var gone: [String] = []
        if let c = load(d), !c.isUnchecked {
            for u in c.made(simeonRoot: simeonRoot) {
                if toBin, (try? fm.trashItem(at: u, resultingItemURL: nil)) != nil { gone.append(u.lastPathComponent); continue }
                if (try? fm.removeItem(at: u)) != nil { gone.append(u.lastPathComponent) }
            }
        }
        clear(simeonRoot: simeonRoot, d)
        return gone
    }

    /// Its work folder, inside the Simeon folder (where the assistant may write).
    func folder(simeonRoot: String) -> String { simeonRoot + "/.simeon-tmp/builds/" + id }

    /// Has the procedure written a checkpoint yet? Without one there's nothing to continue from.
    func hasProgress(simeonRoot: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(simeonRoot: simeonRoot) + "/PROGRESS.md")
    }

    /// What the course is called, for the card: the export's own name.
    var courseName: String {
        let n = URL(fileURLWithPath: source).deletingPathExtension().lastPathComponent
        return n.hasPrefix("Simeon - ") ? String(n.dropFirst(9)) : n
    }

    static func load(_ d: UserDefaults = .standard) -> BuildCheckpoint? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(BuildCheckpoint.self, from: data)
    }

    func save(_ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }

    /// Done with: forgotten, and its work folder removed.
    static func clear(simeonRoot: String, _ d: UserDefaults = .standard) {
        if let c = load(d) { try? FileManager.default.removeItem(atPath: c.folder(simeonRoot: simeonRoot)) }
        d.removeObject(forKey: key)
    }

    // MARK: - usage running out

    /// The assistant stopped because the student's usage ran out, however each one words it.
    static func usageRanOut(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["usage limit", "hit your limit", "limit reached", "reached your limit", "out of extra usage",
                "rate limit", "rate_limit", "too many requests", "quota", "credit balance is too low",
                "upgrade to pro", "usage cap"].contains { t.contains($0) }
    }

    /// When it resets, as said ("resets 3pm", "try again in 2 hours", "try again at 3:05 PM"),
    /// or a time from the number Claude Code puts after "|"; "" when it doesn't say.
    static func resetsWhen(_ text: String, now: Date = Date()) -> String {
        if let r = text.range(of: #"\|(\d{10})\b"#, options: .regularExpression),
           let secs = TimeInterval(text[r].dropFirst()) {
            let f = DateFormatter(); f.timeStyle = .short
            f.dateStyle = Calendar.current.isDate(Date(timeIntervalSince1970: secs), inSameDayAs: now) ? .none : .short
            f.locale = Lang.locale
            return f.string(from: Date(timeIntervalSince1970: secs))
        }
        for p in [#"(?i)resets?\s+(at\s+)?[^.\n·|]{1,40}"#, #"(?i)try again (in|at|after)\s+[^.\n·|]{1,40}"#] {
            if let r = text.range(of: p, options: .regularExpression) {
                return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }
}

/// An update half-done, kept so it can be finished later: BuildCheckpoint's twin for /update-subject. The app
/// gives every update a work folder of its own (`.simeon-tmp/updates/<plan>-<time>`), the procedure keeps its
/// `PROGRESS.md` there, and **Continue updating** runs it again with what it was first asked, told to carry on.
/// The plan's version was saved before it began, so continuing never saves it again. A finished update, Start
/// over or Throw it away removes the folder. jobs::update_checkpoint on Windows.
struct UpdateCheckpoint: Codable, Equatable {
    var id: String
    var plan: String
    var export: String
    var notes: String
    var extraChecks: Bool
    var lectures: Bool
    var keepLibrary: Bool
    var libraryOnly: Bool
    var ownFiles: [String]
    var lastReport: String
    var goal: BuildGoal
    var started: Date
    var step: Int = 0
    var of: Int = 7
    var stepLabel: String = ""
    var usage: Bool = false
    var resets: String = ""
    var paused: Bool? = nil
    /// Finished, but Simeon's own check found these still to fix (as BuildCheckpoint's).
    var unchecked: [String]? = nil
    var isUnchecked: Bool { !(unchecked ?? []).isEmpty }
    /// The plan's version saved when it began (versions.py snapshot): Throw it away, or Start over, puts the plan back
    /// as that copy holds it before anything else (review X1-4, B-1). nil in an older checkpoint.
    var savedVersion: Int? = nil

    static let key = "pendingUpdate"

    /// An update that finished: forgotten when Simeon's check found nothing (or none ran), else kept with what it found.
    static func finished(_ c: UpdateCheckpoint?, check: PlanCheck.Result?, simeonRoot: String,
                         _ d: UserDefaults = .standard) -> UpdateCheckpoint? {
        guard let check, !check.ok, var p = c else { clear(simeonRoot: simeonRoot, d); return nil }
        p.unchecked = check.problems; p.paused = nil; p.usage = false; p.resets = ""
        p.save(d)
        return p
    }

    static func new(plan: String, export: String, notes: String, extraChecks: Bool, lectures: Bool, keepLibrary: Bool,
                    libraryOnly: Bool, ownFiles: [String], lastReport: String, goal: BuildGoal, now: Date = Date()) -> UpdateCheckpoint {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        return UpdateCheckpoint(id: f.string(from: now), plan: plan, export: export, notes: notes, extraChecks: extraChecks,
                                lectures: lectures, keepLibrary: keepLibrary, libraryOnly: libraryOnly, ownFiles: ownFiles,
                                lastReport: lastReport, goal: goal, started: now)
    }

    /// Its work folder, inside the Simeon folder (where the assistant may write).
    func folder(simeonRoot: String) -> String { simeonRoot + "/.simeon-tmp/updates/\(plan)-\(id)" }

    /// Has the procedure written a checkpoint yet, or printed a step, or did the student pause it? Without any
    /// of those there's nothing to continue from.
    func canContinue(simeonRoot: String) -> Bool {
        step > 0 || paused == true || isUnchecked || FileManager.default.fileExists(atPath: folder(simeonRoot: simeonRoot) + "/PROGRESS.md")
    }

    static func load(_ d: UserDefaults = .standard) -> UpdateCheckpoint? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(UpdateCheckpoint.self, from: data)
    }

    func save(_ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }

    /// Done with: forgotten, and its work folder removed.
    static func clear(simeonRoot: String, _ d: UserDefaults = .standard) {
        if let c = load(d) { try? FileManager.default.removeItem(atPath: c.folder(simeonRoot: simeonRoot)) }
        d.removeObject(forKey: key)
    }
}
