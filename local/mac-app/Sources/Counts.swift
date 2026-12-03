import Foundation

/// Anonymous counts, only if the student says yes (asked once, on the home screen; Settings →
/// General after that). What goes: the name of something that happened ("a Mac opened Simeon
/// today", "a plan was built", "flashcards were made") and, with some of them, a plain category
/// (Claude or Codex, the app's language, the macOS version, roughly how long a build took, why
/// one stopped). Never an ID, a name, a course, a plan or progress: nothing that tells one Mac
/// from another. getsimeon.com/api/count keeps only running totals, by day.
///
/// Only the Mac app sends them; the study page, the phone page and shared files never do. A copy
/// without RELEASE (the repo's) never sends, and SIMEON_NO_COUNT stops it too.
enum Counts {
    nonisolated static var url: URL {
        URL(string: ProcessInfo.processInfo.environment["SIMEON_COUNT_URL"] ?? "https://getsimeon.com/api/count")!
    }
    /// "yes", "no", or nil until asked.
    nonisolated static let choiceKey = "countsChoice"
    nonisolated static var choice: Bool? {
        switch UserDefaults.standard.string(forKey: choiceKey) {
        case "yes": return true
        case "no": return false
        default: return nil
        }
    }
    nonisolated static func choose(_ yes: Bool) {
        UserDefaults.standard.set(yes ? "yes" : "no", forKey: choiceKey)
        let waiting = UserDefaults.standard.array(forKey: waitingKey) as? [[String: String]] ?? []
        UserDefaults.standard.removeObject(forKey: waitingKey)
        guard yes else { return }
        opened()
        for w in waiting { if let n = w["e"] { var a = w; a["e"] = nil; event(n, a) } }
    }
    /// The first steps (the walk-through, connecting) happen before the student is asked: they
    /// wait here, on this Mac, and go only if the answer is yes. A no forgets them.
    nonisolated static let waitingKey = "countsWaiting"
    /// A copy that can count: a release, not switched off for tests.
    nonisolated static var canCount: Bool {
        ProcessInfo.processInfo.environment["SIMEON_NO_COUNT"] == nil && release != nil
    }
    /// Whether to ask: a copy that can count, and nobody has answered yet.
    nonisolated static var shouldAsk: Bool { canCount && choice == nil }
    nonisolated static var on: Bool { canCount && choice == true }

    /// This copy's release (RELEASE in its Simeon folder, as Updates reads it); nil in the repo's.
    nonisolated static var release: String? {
        let f = URL(fileURLWithPath: Defaults.simeonRoot).appendingPathComponent("RELEASE")
        guard let t = (try? String(contentsOf: f, encoding: .utf8))?.split(whereSeparator: \.isNewline).first
        else { return nil }
        let tag = t.trimmingCharacters(in: .whitespaces)
        return tag.range(of: #"^v\d{4}\.\d{2}\.\d{2}(\.\d+)?$"#, options: .regularExpression) != nil ? tag : nil
    }
    nonisolated static var assistant: String {
        Assistant.from(UserDefaults.standard.string(forKey: "assistant") ?? "claude").rawValue
    }

    /// One thing that happened, with its categories. Nothing is sent when it's off.
    nonisolated static func event(_ names: [String], _ attrs: [String: String] = [:]) {
        guard on, !names.isEmpty else { return }
        var body: [String: Any] = ["e": names]
        for (k, v) in attrs { body[k] = v }
        send(body)
    }
    nonisolated static func event(_ name: String, _ attrs: [String: String] = [:]) { event([name], attrs) }

    /// At most once a day for this Mac (kept here, never sent): how often a feature is used,
    /// not how much.
    nonisolated static func daily(_ name: String, _ attrs: [String: String] = [:]) {
        guard on, firstTime(name, period: today()) else { return }
        event(name, attrs)
    }
    /// Once ever (the first plan, the first sign-in).
    nonisolated static func once(_ name: String, _ attrs: [String: String] = [:]) {
        if shouldAsk {
            guard firstTime(name, period: "ever") else { return }
            var w = UserDefaults.standard.array(forKey: waitingKey) as? [[String: String]] ?? []
            var a = attrs; a["e"] = name
            w.append(a); UserDefaults.standard.set(w, forKey: waitingKey)
            return
        }
        guard on, firstTime(name, period: "ever") else { return }
        event(name, attrs)
    }

    /// Simeon opened: once a day, once a week and once a month, with the categories that say
    /// what to test on. And, the first time a new release opens, that an update went in.
    nonisolated static func opened() {
        guard on else { return }
        let d = today()
        var names: [String] = []
        let activeBand = noteDay(d)
        if firstTime("open", period: d) { names.append("open") }
        if firstTime("open_week", period: week()) {
            names.append("open_week")
            if let band = activeBand { activeWeek(band) }
        }
        if firstTime("open_month", period: String(d.prefix(7))) { names.append("open_month") }
        let r = release ?? ""
        let seen = UserDefaults.standard.string(forKey: "countsRelease")
        if seen != r {
            if seen != nil { names.append("update_ok") }
            UserDefaults.standard.set(r, forKey: "countsRelease")
        }
        guard !names.isEmpty else { return }
        let os = String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        // which of the three apps: this one, for Apple silicon or Intel (the Windows app says win)
        #if arch(x86_64)
        let p = "mac-intel"
        #else
        let p = "mac"
        #endif
        event(names, ["a": assistant, "l": Lang.code, "os": os, "v": r, "p": p])
    }

    /// The days this Mac opened Simeon, kept here (the last 21, never sent). Returns the band for
    /// the week just ended ("1", "2-3", "4-7") when this is the first open of a new week.
    private nonisolated static func noteDay(_ d: String) -> String? {
        let key = "countsDays"
        var days = UserDefaults.standard.stringArray(forKey: key) ?? []
        if !days.contains(d) { days.append(d) }
        days = Array(days.suffix(21))
        UserDefaults.standard.set(days, forKey: key)
        var c = Calendar(identifier: .iso8601); c.timeZone = .current
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let thisWeek = c.dateInterval(of: .weekOfYear, for: Date()),
              let prev = c.dateInterval(of: .weekOfYear, for: thisWeek.start.addingTimeInterval(-1)) else { return nil }
        let n = days.filter { s in f.date(from: s).map { prev.contains($0) } ?? false }.count
        return n == 0 ? nil : n == 1 ? "1" : n <= 3 ? "2-3" : "4-7"
    }
    /// The week just ended, on how many days it was opened: a band, not a number.
    private nonisolated static func activeWeek(_ band: String) {
        #if arch(x86_64)
        let p = "mac-intel"
        #else
        let p = "mac"
        #endif
        event("active_week", ["a": assistant, "p": p, "d": band])
    }

    /// How long a job took, roughly: never the minutes themselves.
    nonisolated static func took(_ seconds: TimeInterval) -> String {
        seconds < 15 * 60 ? "lt15" : seconds < 30 * 60 ? "15-30" : seconds < 60 * 60 ? "30-60" : "gt60"
    }

    // what's been sent, by name and period, kept on this Mac only
    private nonisolated static func firstTime(_ name: String, period: String) -> Bool {
        let key = "countsSent"
        var sent = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if sent[name] == period { return false }
        sent[name] = period
        UserDefaults.standard.set(sent, forKey: key)
        return true
    }
    private nonisolated static func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
    private nonisolated static func week() -> String {
        var c = Calendar(identifier: .iso8601); c.timeZone = .current
        let w = c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        return "\(w.yearForWeekOfYear ?? 0)-W\(w.weekOfYear ?? 0)"
    }

    /// Fire and forget: a few seconds at most, never retried, never in the way.
    private nonisolated static func send(_ body: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        let cfg = URLSessionConfiguration.ephemeral          // no cookies, no cache
        cfg.httpShouldSetCookies = false
        URLSession(configuration: cfg).dataTask(with: req) { _, _, _ in }.resume()
    }
}
