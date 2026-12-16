import Foundation

/// Updating a plan, the app's half. The plan's versions are src/versions.py's: its log
/// (history.json), the record of the export it reflects (source.json), and the saved
/// copies to go back to. The update itself is the /update-subject skill, run by whichever
/// assistant Settings names, exactly as /build-subject is.

/// One version of a plan, as `versions.py list --json` describes it.
struct PlanVersion: Identifiable, Equatable {
    let version: Int
    let kind: String            // build | update | restore
    let line: String            // "Version 2 · updated 23 Sep 2026 — 3 new questions"
    let summary: String
    var date: String = ""       // YYYY-MM-DD
    var id: Int { version }
}

/// A plan's history, and the Canvas course it came from when that is known.
struct PlanHistory: Equatable {
    let current: Int
    let saved: [Int]            // versions with a copy to go back to
    let versions: [PlanVersion]
    let canvasHost: String?
    let canvasCourse: String?   // the course's id on Canvas, to export it again
    let export: String?         // the export the plan now reflects
    let made: String?           // …and when that record was made

    /// For the pickers, once a plan has been updated: "v2 · updated 18 Oct". nil for a plan as it was built.
    var badge: String? {
        guard current > 1 else { return nil }
        let last = versions.last { $0.version == current }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let day = last.flatMap { f.date(from: $0.date) }.map { d -> String in
            let o = DateFormatter(); o.locale = Lang.locale; o.setLocalizedDateFormatFromTemplate("d MMM"); return o.string(from: d)
        }
        guard let day else { return "v\(current)" }
        return last?.kind == "restore"
            ? tr("v\(current) · restored \(day)", "v\(current) · återställd \(day)", "v\(current) · hersteld \(day)")
            : tr("v\(current) · updated \(day)", "v\(current) · uppdaterad \(day)", "v\(current) · bijgewerkt \(day)")
    }

    /// Versions the plan can go back to: saved, and not the one it's at.
    var restorable: [PlanVersion] {
        versions.filter { saved.contains($0.version) && $0.version != current }.reversed()
    }
}

enum Versions {

    /// src/versions.py (or another of Simeon's scripts), run with the engine's Python in the
    /// Simeon folder.
    static func run(simeonRoot: String, python: String, script: String = "src/versions.py",
                    _ args: [String]) -> (ok: Bool, out: String, err: String) {
        let bin = FileManager.default.isExecutableFile(atPath: python) ? python : "/usr/bin/env"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = (bin == python ? [] : ["python3"]) + [script] + args
        p.currentDirectoryURL = URL(fileURLWithPath: simeonRoot)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Shell.path
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (false, "", tr("Couldn't run Python: ", "Kunde inte köra Python: ", "Kon Python niet uitvoeren: ") + error.localizedDescription) }
        // stderr is read at the same time, on a thread of its own: a script that writes a lot of it (a traceback
        // loop, warnings) would otherwise fill its pipe and wait on it for ever, while this waits on stdout
        var errData = Data()
        let errDone = DispatchGroup()
        errDone.enter()
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); errDone.leave() }
        let o = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        errDone.wait()
        let e = String(decoding: errData, as: UTF8.self)
        p.waitUntilExit()
        return (p.terminationStatus == 0, o, e)
    }

    /// Every plan's history, by plan id.
    static func list(simeonRoot: String, python: String) -> (all: [String: PlanHistory], error: String?) {
        let r = run(simeonRoot: simeonRoot, python: python, ["list", "--json"])
        guard r.ok, let data = r.out.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]] else {
            let why = r.err.split(separator: "\n").last.map(String.init) ?? ""
            return ([:], why.isEmpty ? tr("Couldn't read the plans' versions.", "Kunde inte läsa planernas versioner.", "Kon de versies van de plannen niet lezen.") : why)
        }
        return (obj.mapValues(parse), nil)
    }

    static func parse(_ d: [String: Any]) -> PlanHistory {
        let canvas = d["canvas"] as? [String: Any]
        let versions = ((d["versions"] as? [[String: Any]]) ?? []).compactMap { e -> PlanVersion? in
            guard let v = e["version"] as? Int else { return nil }
            return PlanVersion(version: v, kind: e["kind"] as? String ?? "", line: e["line"] as? String ?? "Version \(v)",
                               summary: e["summary"] as? String ?? "", date: e["date"] as? String ?? "")
        }
        return PlanHistory(current: d["current"] as? Int ?? 1, saved: d["saved"] as? [Int] ?? [],
                           versions: versions,
                           canvasHost: canvas?["host"] as? String, canvasCourse: canvas?["course_id"] as? String,
                           export: canvas?["export"] as? String, made: canvas?["made"] as? String)
    }

    /// Save the plan as it is, before the assistant touches it. The skill does this too;
    /// doing it here first means a copy exists even if the assistant never gets that far.
    static func snapshot(simeonRoot: String, python: String, plan: String) -> String? {
        saved(simeonRoot: simeonRoot, python: python, plan: plan).error
    }

    /// The same, and which version it saved ("saved version 3 of …", "version 3 of … is already saved"): an update
    /// keeps it, to put the plan back if it's thrown away.
    static func saved(simeonRoot: String, python: String, plan: String) -> (error: String?, version: Int?) {
        let r = run(simeonRoot: simeonRoot, python: python, ["snapshot", plan])
        guard r.ok else {
            return (r.err.split(separator: "\n").last.map(String.init) ?? tr("Couldn't save the plan first.", "Kunde inte spara planen först.", "Kon het plan niet eerst bewaren."), nil)
        }
        return (nil, savedVersion(r.out))
    }

    static func savedVersion(_ said: String) -> Int? {
        guard let m = said.range(of: #"version (\d+) of"#, options: .regularExpression) else { return nil }
        return Int(said[m].dropFirst(8).dropLast(3))
    }

    /// An update thrown away (review X1-4): the plan back as the copy saved when it began, with no new version when
    /// it recorded none (versions.py revert). The half-changed plan is kept beside that copy.
    static func revert(simeonRoot: String, python: String, plan: String, version: Int) -> String? {
        let r = run(simeonRoot: simeonRoot, python: python, ["revert", plan, String(version)])
        return r.ok ? nil : (r.err.split(separator: "\n").last.map(String.init) ?? tr("Couldn't put the plan back.", "Kunde inte återställa planen.", "Kon het plan niet terugzetten."))
    }

    /// Put a saved version back. The one it's at now is saved first, so this can be undone.
    static func restore(simeonRoot: String, python: String, plan: String, version: Int) -> (line: String?, error: String?) {
        let r = run(simeonRoot: simeonRoot, python: python, ["restore", plan, String(version)])
        guard r.ok else { return (nil, r.err.split(separator: "\n").last.map(String.init) ?? tr("Couldn't restore it.", "Kunde inte återställa den.", "Kon het niet herstellen.")) }
        return (r.out.trimmingCharacters(in: .whitespacesAndNewlines), nil)
    }

    /// Simeon's page again, so it shows the plan as it is now.
    static func rebuild(simeonRoot: String, python: String) -> String? {
        let r = run(simeonRoot: simeonRoot, python: python, script: "src/build_app.py", [])
        return r.ok ? nil : (r.err.split(separator: "\n").last.map(String.init) ?? tr("Couldn't rebuild Simeon.", "Kunde inte bygga om Simeon.", "Kon Simeon niet opnieuw maken."))
    }

    // MARK: - the prompt

    /// An update the student started without a new export: only their own files, words and aim.
    static let noExportLine = "No new export: the student skipped pulling the course from Canvas. Do the procedure's No new export section."

    /// An update's work folder and checkpoint (UpdateCheckpoint), and, when it's being continued, to carry on from
    /// it. jobs::UPDATE_WORK_LINE and UPDATE_RESUME_LINE on Windows: the same words (cargo test checks).
    static func updateWorkLine(_ folder: String, resume: Bool) -> String {
        guard !folder.isEmpty else { return "" }
        if resume {
            return "This update was stopped partway (the student paused it, their usage ran out, or the computer slept) "
                + "and is now being continued. The plan's version was saved before it began: skip step 1. Read PROGRESS.md in the work "
                + "folder first: trust what it says is done, use the drafts it points to, and carry on from the step it names; anything "
                + "from the step it was stopped in may be unfinished, so check it before you use it. If there's no PROGRESS.md yet, begin "
                + "at step 2, using whatever is already in the folder. Don't redo "
                + "a finished step, and don't extract the export or compare it again if those files are there. Keep updating PROGRESS.md "
                + "as you go. The work folder: \"\(folder)\""
        }
        return "Use this work folder for this update as the procedure's scratch dir, and keep the "
            + "checkpoint there as the procedure says (PROGRESS.md, after every step), so the update can be continued if it's stopped. "
            + "The work folder: \"\(folder)\""
    }

    static func updatePrompt(plan: String, export: String, notes: String, imageHeavy: Bool = false, extraChecks: Bool = false,
                             lectures: Bool = false, keepLibrary: Bool = false, libraryOnly: Bool = false,
                             ownFiles: [String] = [], lastReport: String = "", goal: BuildGoal = BuildGoal(),
                             workFolder: String = "", resume: Bool = false, unchecked: [String] = [],
                             assistant: Assistant, simeonRoot: String) -> String {
        var body: [String] = []
        let work = updateWorkLine(workFolder, resume: resume)
        if !work.isEmpty { body.append(work) }
        if resume, !unchecked.isEmpty { body.append(PlanCheck.resumeLine(unchecked)) }
        if libraryOnly {
            body.append(BuildRunner.libraryOnlyLine)
            return BuildRunner.prompt(skill: "update-subject", args: "\(plan) \"\(export)\"", body: body,
                                      assistant: assistant, simeonRoot: simeonRoot)
        }
        if imageHeavy { body.append(BuildRunner.imageHeavyLine) }
        if extraChecks { body.append(BuildRunner.extraChecksLine) }
        if lectures { body.append(BuildRunner.lecturesLine) }
        if keepLibrary { body.append(BuildRunner.courseLibraryLine) }
        let own = BuildRunner.ownFilesLine(ownFiles)
        if !own.isEmpty { body.append(own) }
        body.append("The Simeon Mac app has already saved this version of the plan.")
        let last = lastReport.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty {
            body.append("What the last build or update of this plan reported, for context (check it against the course, "
                + "don't take it on trust). Where it says something was missing or assumed, look again:\n\n"
                + String(last.prefix(4000)))
        }
        let g = BuildRunner.goalLine(goal)
        if !g.isEmpty { body.append(g) }
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { body.append("From the student: \(n)") }
        if export.isEmpty {
            body.append(noExportLine)
            return BuildRunner.prompt(skill: "update-subject", args: plan, body: body, assistant: assistant, simeonRoot: simeonRoot)
        }
        return BuildRunner.prompt(skill: "update-subject", args: "\(plan) \"\(export)\"", body: body,
                                  assistant: assistant, simeonRoot: simeonRoot)
    }
}


// MARK: - what the export was missing

/// One thing the course names that its Canvas export didn't have (missing.json, written by
/// /build-subject and kept up to date by /update-subject).
struct MissingItem: Identifiable, Equatable {
    let id: Int
    let what: String
    let place: String           // where the course names it
    let why: String             // failed | elsewhere | named (restricted, from older builds, is left out)

    var reason: String {
        switch why {
        case "failed":     return tr("wouldn't download", "gick inte att ladda ner", "wilde niet downloaden")
        case "elsewhere":  return tr("on another site", "på en annan webbplats", "op een andere site")
        default:           return tr("named, with no file", "nämnd, utan fil", "genoemd, zonder bestand")
        }
    }
}

struct MissingFound: Equatable {
    let plan: String            // the plan's folder in src/subjects
    let items: [MissingItem]
}

enum Missing {
    /// The list a build or an update just wrote: the newest missing.json in src/subjects
    /// written since it started. nil when there's none, or nothing is missing.
    static func written(simeonRoot: String, since: Date) -> MissingFound? {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: simeonRoot).appendingPathComponent("src/subjects")
        var best: (Date, URL)?
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !name.hasPrefix(".") && !name.hasPrefix("_") {
            let f = dir.appendingPathComponent(name).appendingPathComponent("missing.json")
            guard let at = (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date,
                  at >= since.addingTimeInterval(-2) else { continue }
            if best == nil || at > best!.0 { best = (at, f) }
        }
        guard let f = best?.1, let found = read(f) else { return nil }
        return found.items.isEmpty ? nil : found
    }

    static func read(_ file: URL) -> MissingFound? {
        guard let d = try? Data(contentsOf: file),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let rows = o["items"] as? [[String: Any]] else { return nil }
        // A Canvas file the student can't open either isn't theirs to find: an older build listed them, so leave them out.
        let items = rows.filter { ($0["why"] as? String) != "restricted" }.enumerated().compactMap { i, r -> MissingItem? in
            guard let what = r["what"] as? String, !what.isEmpty else { return nil }
            return MissingItem(id: i, what: what, place: r["where"] as? String ?? "", why: r["why"] as? String ?? "named")
        }
        return MissingFound(plan: file.deletingLastPathComponent().lastPathComponent, items: items)
    }
}
