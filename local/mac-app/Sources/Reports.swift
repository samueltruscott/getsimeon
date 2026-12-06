import Foundation

/// What Claude Code or Codex reported at the end of a build or an update, kept with the plan
/// it was about: `reports.md` in the plan's folder, newest last, each under a dated heading.
/// The next update of that plan is handed the last one, so what was assumed or missing the
/// first time is looked at again rather than forgotten.
enum Reports {
    static let file = "reports.md"

    /// The plan folder a run wrote to: the one in src/subjects with the newest file changed
    /// since it started. A build doesn't say which plan it made; this is how the app knows.
    static func touched(simeonRoot: String, since: Date) -> URL? {
        let fm = FileManager.default
        let subjects = URL(fileURLWithPath: simeonRoot).appendingPathComponent("src/subjects")
        var best: (URL, Date)?
        for name in (try? fm.contentsOfDirectory(atPath: subjects.path)) ?? []
            where !name.hasPrefix("_") && !name.hasPrefix(".") {
            let dir = subjects.appendingPathComponent(name)
            guard fm.fileExists(atPath: dir.appendingPathComponent("__init__.py").path) else { continue }
            for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f != file {
                if let at = (try? fm.attributesOfItem(atPath: dir.appendingPathComponent(f).path))?[.modificationDate] as? Date,
                   at >= since, at > (best?.1 ?? .distantPast) {
                    best = (dir, at)
                }
            }
        }
        return best?.0
    }

    /// Did an update get anywhere? Its plan's folder changed since it began (the plan, its version record,
    /// a course library), or it compared the exports (`changes/` in its work folder: Canvas had nothing new,
    /// or another course). Neither, and it stopped before doing anything, whatever its last message says.
    /// The app's own writes at the start (goal.json) and this file don't count.
    static func updateGotAnywhere(simeonRoot: String, plan: String, since: Date, workFolder: String) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: workFolder + "/changes") { return true }
        guard let dir = folder(simeonRoot: simeonRoot, id: plan) else { return false }
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f != file && f != "goal.json" {
            if let at = (try? fm.attributesOfItem(atPath: dir.appendingPathComponent(f).path))?[.modificationDate] as? Date,
               at >= since { return true }
        }
        return false
    }

    /// The folder of the plan with this id: by its usual name, or by reading the plan.
    static func folder(simeonRoot: String, id: String) -> URL? {
        let fm = FileManager.default
        let subjects = URL(fileURLWithPath: simeonRoot).appendingPathComponent("src/subjects")
        let usual = subjects.appendingPathComponent(id.replacingOccurrences(of: "-", with: "_"))
        if fm.fileExists(atPath: usual.appendingPathComponent("__init__.py").path) { return usual }
        for name in (try? fm.contentsOfDirectory(atPath: subjects.path)) ?? [] where !name.hasPrefix("_") && !name.hasPrefix(".") {
            let dir = subjects.appendingPathComponent(name)
            for f in ["subject.json", "__init__.py"] {
                if let t = try? String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8),
                   t.contains("\"id\": \"\(id)\"") || t.contains("id=\"\(id)\"") || t.contains("\"id\":\"\(id)\"") { return dir }
            }
        }
        return nil
    }

    /// The id of the plan in this folder, as the page knows it (`#/<id>/dash`): from the plan
    /// itself, or the folder's name when it says none.
    static func planId(in folder: URL) -> String {
        for f in ["subject.json", "__init__.py"] {
            guard let t = try? String(contentsOf: folder.appendingPathComponent(f), encoding: .utf8) else { continue }
            let r = NSRange(t.startIndex..., in: t)
            if let m = try? NSRegularExpression(pattern: #"(?:\bid\s*=\s*|"id"\s*:\s*)["']([A-Za-z0-9_\-]+)["']"#).firstMatch(in: t, range: r),
               let g = Range(m.range(at: 1), in: t) { return String(t[g]) }
        }
        return folder.lastPathComponent.replacingOccurrences(of: "_", with: "-")
    }

    /// Kept: added to the plan's reports.md, under what it was and when.
    @discardableResult
    static func save(_ report: String, kind: String, in folder: URL, at: Date = Date()) -> URL? {
        let text = report.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.range(of: #"^[*_#>\s]*SIMEON STEP \d+/\d+"#, options: .regularExpression) == nil }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        let url = folder.appendingPathComponent(file)
        var all = (try? String(contentsOf: url, encoding: .utf8)) ?? "# What Simeon reported\n"
        all += "\n## \(kind), \(f.string(from: at))\n\n\(text)\n"
        return (try? all.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
    }

    /// The last one kept for a plan, without its heading.
    static func last(in folder: URL) -> String? { lastKept(in: folder)?.text }

    /// One kept report: what it was (Build or Update), when, and what it said.
    struct Kept: Identifiable {
        let plan: String           // the plan's id, as the page knows it
        let folder: URL
        let kind: String
        let at: Date?
        let text: String
        var id: String { plan }
    }

    /// The last report kept in a plan's folder, with its heading read.
    static func lastKept(in folder: URL) -> Kept? {
        guard let all = try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8),
              let r = all.range(of: "\n## ", options: .backwards) else { return nil }
        let after = all[r.upperBound...]
        guard let nl = after.firstIndex(of: "\n") else { return nil }
        let body = after[nl...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        let head = after[..<nl].split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        return Kept(plan: planId(in: folder), folder: folder, kind: head.first ?? "",
                    at: head.count > 1 ? f.date(from: head[1]) : nil, text: body)
    }

    /// Every plan's last report, newest first: for the build screen's list of plans made before.
    static func kept(simeonRoot: String) -> [Kept] {
        let subjects = URL(fileURLWithPath: simeonRoot).appendingPathComponent("src/subjects")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: subjects.path)) ?? []
        return names.filter { !$0.hasPrefix("_") && !$0.hasPrefix(".") }
            .compactMap { lastKept(in: subjects.appendingPathComponent($0)) }
            .sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
    }

    /// The report as the window first shows it: its first few lines that say something.
    static func short(_ report: String, lines: Int = 5) -> (text: String, more: Bool) {
        let all = report.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces).drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.allSatisfy { "-=*#_".contains($0) } && !$0.hasPrefix("SIMEON STEP ") }
        return (all.prefix(lines).joined(separator: "\n"), all.count > lines)
    }

    /// One paragraph of a report, as the window lays it out: a heading, a point in a list, or a line of
    /// its own; a line that opens on a short label ("Still missing:", "Assumptions:") has it apart, to stand out.
    struct Line: Equatable {
        enum Kind: Equatable { case heading, bullet(String), text }
        let kind: Kind
        let label: String?
        let text: String
    }

    /// The report in paragraphs, without what isn't for the student: the build's own step lines,
    /// rules, and empty lines (the window spaces the paragraphs itself).
    static func lines(_ report: String) -> [Line] {
        report.split(separator: "\n", omittingEmptySubsequences: true).compactMap { raw in
            var s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.allSatisfy({ "-=*#_".contains($0) }) { return nil }
            if s.range(of: #"^[*_#>\s]*SIMEON STEP \d+/\d+"#, options: .regularExpression) != nil { return nil }
            if s.hasPrefix("#") {
                s = s.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if s.hasPrefix("**") && s.hasSuffix("**") && s.count > 4 { s = String(s.dropFirst(2).dropLast(2)) }
                return s.isEmpty ? nil : Line(kind: .heading, label: nil, text: s)
            }
            var kind = Line.Kind.text
            if let r = s.range(of: #"^([-*•]|\d{1,2}[.)])\s+"#, options: .regularExpression) {
                let mark = s[r].trimmingCharacters(in: .whitespaces)
                kind = .bullet("-*•".contains(mark) ? "•" : mark)
                s = String(s[r.upperBound...])
            }
            // "Still missing: …" or "**Assumptions:** …": a label of up to four words, no figures (not "13:55")
            if let r = s.range(of: #"^(\*\*)?[\p{L}][\p{L} '’/&-]{1,30}:(\*\*)?\s+"#, options: .regularExpression) {
                let label = s[r].replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
                let rest = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if label.split(separator: " ").count <= 4 && !rest.isEmpty {
                    return Line(kind: kind, label: label, text: rest)
                }
            }
            return Line(kind: kind, label: nil, text: s)
        }
    }

    /// What every build, update and deck is asked for at the end, for the window to show.
    static let promptLine = "Finish with a short report for the student, in plain words, at most six lines: what the plan now covers, "
        + "anything the course names that you couldn't find, and any assumptions you made. Leave out tools, tests, checks and "
        + "file names, unless a problem with one changes what the student should trust. No headings and no tables."
}
