import Foundation

/// Making flashcards, the app's half. The work itself is the /make-flashcards skill, run
/// by whichever assistant Settings names, exactly as /build-subject is; this file only
/// knows what plans there are, how to ask for a deck, and how to read the topics back.

/// One plan in the Simeon folder, as Simeon's own subject loader sees it.
struct PlanInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let code: String
    let title: String
    let topics: [String]       // the plan's own topic labels, in its order
    let deck: Int              // cards it already has; 0 for none
    // for the home chat, so it can send the student anywhere in the plan
    var tags: [String] = []    // the topics' own tags, in the same order as topics
    var days: [String] = []    // each day's title, day 1 first
    var exam: String = ""      // the exam date, YYYY-MM-DD, when the plan knows it
    var pages: [String] = []   // the pages it has beyond every plan's (worked, cards, notes…)
    var summary = false        // it has a summary of the whole course (summary.json)
}

/// A topic the student can tick. From the plan, or from a first pass over the export.
struct TopicPick: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let note: String
    var on: Bool
}

enum Flashcards {

    // MARK: - the plans

    /// Every plan, read through src/subjects' own loader — the same one build_app.py
    /// uses — so the list is exactly what Simeon shows, flashcards included.
    static func plans(simeonRoot: String, python: String) -> (list: [PlanInfo], error: String?) {
        let script = """
        import json, sys
        sys.path.insert(0, "src")
        import subjects
        print(json.dumps([{"id": s["id"], "name": s.get("subject") or s.get("code", s["id"]),
                           "code": s.get("code", ""), "title": s.get("title", ""),
                           "topics": list((s.get("topics") or {}).values()),
                           "deck": len((s.get("flashcards") or {}).get("cards", [])),
                           "summary": bool((s.get("summary") or {}).get("topics")),
                           "tags": list((s.get("topics") or {}).keys()),
                           "days": [str(p.get("title", "")) for p in s.get("plan") or []],
                           "exam": s.get("examDate") or "",
                           "pages": [e.get("v") for e in s.get("extras") or [] if isinstance(e, dict) and e.get("v")]
                                    + (["cards"] if (s.get("flashcards") or {}).get("cards") else [])
                                    + (["summary"] if (s.get("summary") or {}).get("topics") else [])
                                    + (["notes"] if (s.get("notes") or {}).get("sections") else [])}
                          for s in subjects.load(None)]))
        """
        let bin = FileManager.default.isExecutableFile(atPath: python) ? python : "/usr/bin/env"
        let args = bin == python ? ["-c", script] : ["python3", "-c", script]
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: simeonRoot)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Shell.path
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return ([], tr("Couldn't run Python: ", "Kunde inte köra Python: ", "Kon Python niet uitvoeren: ") + error.localizedDescription) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            let why = e.split(separator: "\n").last.map(String.init) ?? ""
            return ([], why.isEmpty ? tr("Couldn't read the plans in the Simeon folder.", "Kunde inte läsa planerna i Simeon-mappen.", "Kon de plannen in de Simeon-map niet lezen.") : why)
        }
        // the names the student gave plans on the study page, over the courses' own, in the order they put them in
        let today = TodayStore.load()
        let renamed = today?.names ?? [:]
        let place = Dictionary((today?.order ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return (rows.compactMap { r -> PlanInfo? in
            guard let id = r["id"] as? String else { return nil }
            let own = renamed[id]?.trimmingCharacters(in: .whitespaces) ?? ""
            return PlanInfo(id: id, name: own.isEmpty ? (r["name"] as? String ?? id) : String(own.prefix(80)), code: r["code"] as? String ?? "",
                            title: r["title"] as? String ?? "", topics: r["topics"] as? [String] ?? [],
                            deck: r["deck"] as? Int ?? 0, tags: r["tags"] as? [String] ?? [],
                            days: r["days"] as? [String] ?? [], exam: r["exam"] as? String ?? "",
                            pages: r["pages"] as? [String] ?? [], summary: r["summary"] as? Bool ?? false)
        }.enumerated().sorted { (place[$0.element.id] ?? Int.max, $0.offset) < (place[$1.element.id] ?? Int.max, $1.offset) }.map(\.element), nil)
    }

    // MARK: - the topics, from a first pass over the export

    /// Where the first pass writes its list: one file per run, in .simeon-tmp/ inside the
    /// Simeon folder (git ignores it). Inside, because an unattended assistant may only
    /// write where it is working — Claude Code refuses anywhere else, and Codex's sandbox
    /// is the working folder too — and a temp file elsewhere would simply never appear.
    static func topicsFile(simeonRoot: String) -> String {
        let dir = URL(fileURLWithPath: simeonRoot).appendingPathComponent(".simeon-tmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("topics-\(UUID().uuidString.prefix(8)).json").path
    }

    /// {"topics": [{"name": "…", "note": "…"}]} → ticked checkboxes. nil if the file is not
    /// there or not that shape; an empty list if it is, with nothing in it.
    static func readTopics(_ path: String) -> [TopicPick]? {
        guard let data = FileManager.default.contents(atPath: path),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = obj["topics"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        return rows.compactMap { r in
            guard let n = (r["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !n.isEmpty, seen.insert(n).inserted else { return nil }
            return TopicPick(name: n, note: (r["note"] as? String) ?? "", on: true)
        }
    }

    // MARK: - the prompts

    static func topicsPrompt(export: String, out: String,
                             assistant: Assistant, simeonRoot: String) -> String {
        BuildRunner.prompt(skill: "make-flashcards",
                           args: "topics \"\(export)\" --out \"\(out)\"",
                           body: ["Write only that file, and nothing else in the Simeon folder."],
                           assistant: assistant, simeonRoot: simeonRoot)
    }

    /// `topics` is the ticked ones; when every topic is ticked it says "all", so the deck
    /// is not held to a list that happens to be the whole course.
    static func cardsPrompt(plan: String, export: String?, topics: [String], allTopics: Bool,
                            notes: String, assistant: Assistant, simeonRoot: String) -> String {
        var body = [export.map { "Work from: the course export at \"\($0)\"" } ?? "Work from: the plan"]
        body.append(allTopics || topics.isEmpty ? "Topics: all"
                    : "Topics:\n" + topics.map { "- \($0)" }.joined(separator: "\n"))
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { body.append("From the student: \(n)") }
        return BuildRunner.prompt(skill: "make-flashcards", args: plan, body: body,
                                  assistant: assistant, simeonRoot: simeonRoot)
    }

    /// A summary of the whole course (the /make-summary skill), for the day before the exam: from the plan or the
    /// export, and what the student wants it to focus on, as they wrote it. It never leaves a topic out.
    static func summaryPrompt(plan: String, export: String?, focus: String,
                              assistant: Assistant, simeonRoot: String) -> String {
        var body = [export.map { "Work from: the course export at \"\($0)\"" } ?? "Work from: the plan"]
        let f = focus.trimmingCharacters(in: .whitespacesAndNewlines)
        if !f.isEmpty { body.append("From the student: \(f)") }
        return BuildRunner.prompt(skill: "make-summary", args: plan, body: body,
                                  assistant: assistant, simeonRoot: simeonRoot)
    }
}
