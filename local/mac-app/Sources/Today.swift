import AppKit
import Foundation

/// Where every plan is today, for the home screen's strip and Simeon's hello. The page
/// works it out (it's what knows a day: `todaySummary` in build_app.py) and sends it with each
/// backup (POST /backup's `today`); this keeps the latest beside the backups. Nothing leaves the Mac.
struct TodaySummary: Decodable, Equatable {
    struct Day: Decodable, Equatable {
        let day: Int
        let title: String
        let total: Int
        let done: Int
        let mins: Int
    }
    struct Plan: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let title: String
        let colour: String
        let icon: String
        let unit: String
        let days: Int
        let exam: String
        let today: Day
        let next: Day
        let studied: Int
        let finished: Bool
        var sched: Double? = nil   // today's minutes by your schedule; nil without one, or from an older page
    }
    /// Your goal today (the page's goalSummaryOut): minutes studied, all plans together, against your time's for
    /// today (0: a day off), the days in a row at it, the ring's parts, and each plan's minutes so far and still to go.
    struct Goal: Decodable, Equatable {
        struct Part: Decodable, Equatable { let id: String; let colour: String; let m: Int }
        struct PlanPart: Decodable, Equatable, Identifiable { let id: String; let name: String; let colour: String; let done: Int; let next: Int }
        let done: Int
        let goal: Int
        let streak: Int
        let parts: [Part]
        let plans: [PlanPart]
    }
    let date: String              // the page's date when it worked this out, YYYY-MM-DD
    let plans: [Plan]
    let dates: [String: Int]      // every date studied on, from every plan: questions marked and cards reviewed
    /// What the streak needs besides the dates (the page's streakRule): your days off (weekdays, 0 Sunday), which never
    /// break it, and the days the old rule let off, kept as freezes given.
    struct Rule: Decodable, Equatable { var off: [Int] = []; var away: [String]? = nil; var grant: [String] = [] }
    var rule: Rule? = nil                // nil from an older page
    var heat: [String: String]? = nil    // the last twelve weeks, by date: "1"-"4" how much, "f" a freeze (heatOut)
    var layout: [String]? = nil   // the plans by nearest exam, and "goal" if the ring is on; nil from an older page
    var names: [String: String]? = nil   // the names the student gave plans on the page (planRename), by id; nil from an older page
    var order: [String]? = nil           // every plan's id in the student's order (S.order); the app's lists of plans follow it
    /// This exam season, for the home screen (the page's seasonSummaryOut). nil from an older page, or with no exams.
    struct SeasonRow: Decodable, Equatable, Identifiable { let id: String; let name: String; let colour: String; let date: String; let plan: Bool; let state: String; let mins: Int
        var own: Int? = nil     // its own minutes a day (0: it shares your time); nil from an older page
        var start: String? = nil }   // its start ("not before"), "" for none; nil from an older page
    var season: [SeasonRow]? = nil
    var seasonAt: Double? = nil          // when the season last changed on the page (ms), against SeasonShare's; nil from an older page
    /// The exams behind you (the page's seasonPastOut): finished by hand or their date passed, how far each got.
    struct PastRow: Decodable, Equatable, Identifiable { let id: String; let name: String; let date: String; let finished: Bool; let done: Int; let total: Int }
    var seasonPast: [PastRow]? = nil
    /// Your time a day (the page's timeOf): hours, whether it's Simeon's guess (1.5 h a plan), and when it last changed. nil from an older page.
    struct Time: Decodable, Equatable { let hours: Double; let assumed: Bool; var each: Double? = nil; var at: Double? = nil
        // the rest of Your time (the page's timeShareOut): hours at weekends, the weekdays off (0 Sunday), the dates away from
        // today on, each plan's start ("not before") and what it covers. nil from an older page.
        var weekend: Double? = nil; var off: [Int]? = nil; var away: [String]? = nil; var starts: [String: String]? = nil; var aims: [String: String]? = nil }
    var time: Time? = nil
    var goal: Goal? = nil                // your goal today, for the ring round the picture ("goal" in layout); nil without one, or from an older page
    var built: Int? = nil                // when the page that worked this out was made (PAGE_BUILT, seconds); nil from an older page

    /// The plan's day on `date`: today's, as the page fixed it, or, read on a later date, the
    /// next one still to do.
    func day(_ p: Plan, on date: String = TodayStore.iso(Date())) -> Day { date == self.date ? p.today : p.next }

    /// Today's work for a plan is done (a day with nothing to mark counts once something was studied).
    func doneToday(_ p: Plan, on date: String = TodayStore.iso(Date())) -> Bool {
        if p.finished { return true }
        let d = day(p, on: date)
        guard date == self.date else { return false }
        return d.total == 0 ? p.studied > 0 : d.done >= d.total
    }

    /// Still waiting today, as on the page (tdWaits): not done, and with your time set, given some of today.
    func waits(_ p: Plan, on date: String = TodayStore.iso(Date())) -> Bool {
        if doneToday(p, on: date) { return false }
        guard date == self.date, let s = p.sched else { return true }
        return s >= 5
    }
}

enum TodayStore {
    static let changed = Notification.Name("SimeonTodayChanged")
    /// The summary is behind and should be worked out again (a tab older than the page sent one): PageSummary.swift.
    static let behind = Notification.Name("SimeonSummaryWanted")

    nonisolated static var file: URL { Backups.dir.deletingLastPathComponent().appendingPathComponent("today.json") }

    nonisolated static func iso(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    /// Kept only if it reads as a summary; then the home screen is told.
    nonisolated static func save(_ json: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              (try? JSONDecoder().decode(TodaySummary.self, from: data)) != nil else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }

    nonisolated static func load() -> TodaySummary? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(TodaySummary.self, from: data)
    }
}

/// The student, as Simeon greets them: a name and a photo, both only on this Mac (the name in
/// the app's settings, the photo beside the backups), never sent anywhere.
enum Profile {
    static let nameKey = "profileName"
    static let changed = Notification.Name("SimeonProfileChanged")

    static var name: String {
        (UserDefaults.standard.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    nonisolated static var photoFile: URL { Backups.dir.deletingLastPathComponent().appendingPathComponent("profile.png") }

    static func photo() -> NSImage? {
        FileManager.default.fileExists(atPath: photoFile.path) ? NSImage(contentsOf: photoFile) : nil
    }

    /// A picture the student chose, kept as a square 320 px PNG (the middle of it).
    @discardableResult
    static func setPhoto(from url: URL) -> Bool {
        guard let img = NSImage(contentsOf: url),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let side = min(cg.width, cg.height)
        guard side > 0, let crop = cg.cropping(to: CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2,
                                                          width: side, height: side)) else { return false }
        let out = 320
        guard let ctx = CGContext(data: nil, width: out, height: out, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: out, height: out))
        guard let small = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:]) else { return false }
        try? FileManager.default.createDirectory(at: photoFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? png.write(to: photoFile, options: .atomic)) != nil else { return false }
        NotificationCenter.default.post(name: changed, object: nil)
        return true
    }

    static func removePhoto() {
        try? FileManager.default.removeItem(at: photoFile)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    // MARK: - the streak

    /// The streak, as the page counts it (`streakOf`; Windows' `MiniLogic.streakOf`): days in a row studied, in any plan.
    /// Today not yet studied leaves it going; a day off in your time never breaks it; a missed day uses a freeze, one
    /// earned for every 7 days studied and two held at most, none used while there's no streak; the days the old rule let
    /// off count as freezes given.
    struct Streak: Equatable { var days = 0; var today = false; var held = 0; var frozen: [String] = [] }

    static func streak(_ dates: [String: Int], today: String, rule: TodaySummary.Rule? = nil) -> Streak {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func on(_ d: String) -> Bool { (dates[d] ?? 0) > 0 }
        var out = Streak(today: on(today))
        guard let first = dates.keys.filter(on).sorted().first, var d = f.date(from: first), let end = f.date(from: today) else { return out }
        let off = Set(rule?.off ?? []), away = Set(rule?.away ?? []), grant = Set(rule?.grant ?? [])
        var n = 0, since = 0, held = 0
        func earn() { since += 1; if since >= 7 { since = 0; held = min(2, held + 1) } }
        var i = 0
        while d < end && i < 4000 {
            let iso = f.string(from: d)
            if on(iso) { n += 1; earn() }
            else if n > 0 && !off.contains(cal.component(.weekday, from: d) - 1) && !away.contains(iso) {
                if grant.contains(iso) { out.frozen.append(iso) }
                else if held > 0 { held -= 1; out.frozen.append(iso) }
                else { n = 0; since = 0 }
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next; i += 1
        }
        if on(today) { n += 1; earn() }
        out.days = n; out.held = held
        return out
    }

    // MARK: - what Simeon says

    /// "Good morning, Sam!", by the hour.
    static func hello(name: String, hour: Int) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if hour < 5 || hour >= 23 {
            return n.isEmpty ? tr("Up late?", "Uppe sent?", "Laat op?") : tr("Up late, \(n)?", "Uppe sent, \(n)?", "Laat op, \(n)?")
        }
        let g = hour < 12 ? tr("Good morning", "God morgon", "Goedemorgen")
            : hour < 18 ? tr("Good afternoon", "God eftermiddag", "Goedemiddag")
            : tr("Good evening", "God kväll", "Goedenavond")
        return n.isEmpty ? g + "!" : g + ", " + n + "!"
    }

    /// Two to ten as words, in the app's language; more as digits.
    static func number(_ n: Int) -> String {
        let en = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        let sv = ["", "en", "två", "tre", "fyra", "fem", "sex", "sju", "åtta", "nio", "tio"]
        let nl = ["", "één", "twee", "drie", "vier", "vijf", "zes", "zeven", "acht", "negen", "tien"]
        guard n > 0 && n <= 10 else { return String(n) }
        return tr(en[n], sv[n], nl[n])
    }

    /// The line under the hello: how many plans are waiting today. `waiting` are the names of the
    /// plans with today still to do, of `total` plans (those with an exam coming up).
    /// With nothing on the season the orange button is Set up this exam season, so the line doesn't send them to Build.
    static func waitingLine(waiting: [String], total: Int, seasonEmpty: Bool = false) -> String? {
        guard total > 0 else {
            return seasonEmpty ? tr("No exams on your list yet.", "Inga tentor på din lista än.", "Nog geen tentamens op je lijst.")
                : tr("Nothing to study today. Build a plan for your next exam.", "Inget att plugga i dag. Bygg en plan för din nästa tenta.", "Vandaag niets te studeren. Maak een plan voor je volgende tentamen.")
        }
        let w = waiting.count
        if Prefs.cheeky {                       // Simeon cheeky (Settings): as the page says it (waitingText)
            if w == 0 { return tr("That's everything for today. Go and have a snack. I'm having an acorn.", "Det var allt för i dag. Ta ett mellanmål. Jag tar ett ekollon.", "Dat was alles voor vandaag. Pak een snack. Ik neem een eikel.") }
            if total == 1 { return tr("Your plan's waiting. It's been very patient.", "Din plan väntar. Den har varit väldigt tålmodig.", "Je plan wacht. Het is heel geduldig geweest.") }
            if w == 1 {
                let n = waiting[0]
                return tr("\(n) is still waiting; the rest are done. \(n) has noticed.", "\(n) väntar fortfarande; resten är klara. \(n) har märkt det.",
                          "\(n) wacht nog; de rest is klaar. \(n) heeft het gemerkt.")
            }
            let num = number(w), cap = num.prefix(1).uppercased() + num.dropFirst()
            return w == total ? tr("Your \(num) plans are waiting. They've started talking about you.", "Dina \(num) planer väntar. De har börjat prata om dig.", "Je \(num) plannen wachten. Ze zijn over je begonnen te praten.")
                : tr("\(cap) of your plans are still waiting. I'm not counting. (I am.)", "\(cap) av dina planer väntar fortfarande. Jag räknar inte. (Jo, det gör jag.)", "\(cap) van je plannen wachten nog. Ik tel niet. (Wel dus.)")
        }
        if w == 0 { return tr("That's everything for today. Nice work.", "Det var allt för i dag. Snyggt jobbat.", "Dat was alles voor vandaag. Goed gedaan.") }
        if total == 1 { return tr("Your plan is waiting for you.", "Din plan väntar på dig.", "Je plan wacht op je.") }
        if w == 1 {
            let n = waiting[0]
            return tr("\(n) is still waiting for you; the rest are done for today.",
                      "\(n) väntar fortfarande på dig; resten är klara för i dag.",
                      "\(n) wacht nog op je; de rest is klaar voor vandaag.")
        }
        let num = number(w)
        if w == total {
            return tr("Your \(num) plans are waiting for you.", "Dina \(num) planer väntar på dig.", "Je \(num) plannen wachten op je.")
        }
        let cap = num.prefix(1).uppercased() + num.dropFirst()
        return tr("\(cap) of your plans are still waiting for you.", "\(cap) av dina planer väntar fortfarande på dig.",
                  "\(cap) van je plannen wachten nog op je.")
    }
}

/// How Simeon looks and sounds, shared with the study page: the theme (Appearance), the accent,
/// the font, the text's size, its line spacing (the page's), his voice, how long descriptions are (`words`) and the finish
/// (`look`: glass or matte; the page has glass everywhere, this app on macOS 26 and later), with when they last
/// changed (ms). Whichever side changed last wins (GET/POST /prefs, `apSync` on the page).
/// Your time a day, shared with the page (GET/POST /time; the page's timeShareOut and timeShareTake) so the home screen's
/// sliders and the page's are the same: the newer side's wins. hours: nil while it's Simeon's guess; own: each plan's
/// minutes a day, 0 when it shares your time (Auto), -1 paused.
enum TimeShare {
    static let changed = Notification.Name("SimeonTimeShareChanged")
    nonisolated static var current: [String: Any] { UserDefaults.standard.dictionary(forKey: "studyTime") ?? ["at": 0.0, "own": [String: Int]()] }
    nonisolated static var at: Double { (current["at"] as? NSNumber)?.doubleValue ?? 0 }
    nonisolated static var hours: Double? { (current["hours"] as? NSNumber)?.doubleValue }
    nonisolated static var own: [String: Int] { (current["own"] as? [String: Int]) ?? [:] }

    /// The most a day can hold, in hours: the page's Your time and the hours slider stop here.
    nonisolated static let dayMax = 14.0

    /// The least the hours slider can be: what the plans with a time of their own need, rounded up to a
    /// quarter, but never past a day's most (four plans at 4 h would otherwise ask for 16 h of 14, and a
    /// slider from 16 to 14 can't be drawn).
    nonisolated static func floor(ownMinutes: [Double]) -> Double {
        min(dayMax, max(0.25, (ownMinutes.filter { $0 > 0 }.reduce(0, +) / 15).rounded(.up) / 4))
    }

    /// The most a plan's own time can be, given the others': what's left of a day, in quarter hours, up to 4 h.
    nonisolated static func room(for id: String, own: [String: Int]) -> Int {
        let others = own.filter { $0.key != id && $0.value > 0 }.reduce(0) { $0 + $1.value }
        return max(0, min(240, (Int(dayMax * 60) - others) / 15 * 15))
    }

    /// The page's (or the home screen's), if newer than what's kept: each part checked. Returns whether it was taken.
    @discardableResult
    nonisolated static func take(_ json: [String: Any]) -> Bool {
        guard let when = (json["at"] as? NSNumber)?.doubleValue, when > at else { return false }
        var out: [String: Any] = ["at": when]
        if let h = (json["hours"] as? NSNumber)?.doubleValue, h >= 0.25, h <= 14 { out["hours"] = (h * 4).rounded() / 4 }
        var own: [String: Int] = [:]
        for (k, v) in (json["own"] as? [String: Any]) ?? [:] where k.count <= 200 {
            if let n = (v as? NSNumber)?.intValue, n == -1 || (n >= 0 && n <= 240) { own[k] = n < 0 ? -1 : (n / 15) * 15 }
        }
        out["own"] = own
        // the rest of Your time: each part only when it's there, so a slider moved here never clears what the page sent
        if json.keys.contains("weekend") {
            // -1: the same as the week (UserDefaults can't keep a null; the page reads -1 as none)
            if let w = (json["weekend"] as? NSNumber)?.doubleValue, w >= 0.25, w <= 14 { out["weekend"] = (w * 4).rounded() / 4 } else { out["weekend"] = -1.0 }
        }
        if let off = json["off"] as? [Any] { out["off"] = Array(Set(off.compactMap { ($0 as? NSNumber)?.intValue }.filter { (0...6).contains($0) })).sorted() }
        if let away = json["away"] as? [Any] { out["away"] = Array(Set(away.compactMap { $0 as? String }.filter(SeasonShare.isDay))).sorted().prefix(400).map { $0 } }
        if let st = json["starts"] as? [String: Any] {
            var o: [String: String] = [:]
            for (k, v) in st.prefix(200) where k.count <= 200 { if let d = v as? String, d.isEmpty || SeasonShare.isDay(d) { o[k] = d } }
            out["starts"] = o
        }
        if let a = json["aims"] as? [String: Any] {
            var o: [String: String] = [:]
            for (k, v) in a.prefix(200) where k.count <= 200 { if let x = v as? String, ["pass", "good", "top"].contains(x) { o[k] = x } }
            out["aims"] = o
        }
        UserDefaults.standard.set(out, forKey: "studyTime")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }

    /// Moved on the home screen: now the newest, for the page to take when it's next open.
    nonisolated static func set(hours: Double?, own: [String: Int]) {
        var j: [String: Any] = ["at": max(Date().timeIntervalSince1970 * 1000, at + 1), "own": own]
        if let hours { j["hours"] = hours }
        for k in ["weekend", "off", "away", "starts", "aims"] { if let v = current[k] { j[k] = v } }   // the rest stays as it is
        if take(j) {
            DispatchQueue.main.async {
                settle?.cancel()                                       // a slider dragged: only once it's let go
                let w = DispatchWorkItem { NotificationCenter.default.post(name: movedHere, object: nil) }
                settle = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
            }
        }
    }
    @MainActor private static var settle: DispatchWorkItem?

    /// Your time as it is now: what was changed here, or the page's summary if that's newer. For Settings → Your time.
    struct Now: Equatable { var hours: Double?; var weekend: Double?; var off: [Int]; var away: [String]; var starts: [String: String]; var aims: [String: String]; var own: [String: Int] }
    nonisolated static func now(_ t: TodaySummary.Time?, rows: [TodaySummary.SeasonRow]) -> Now {
        let c = current, mine = at > (t?.at ?? 0) || t == nil
        var own: [String: Int] = [:]; for r in rows where r.plan { own[r.id] = r.own ?? 0 }
        if mine { for (k, v) in self.own { own[k] = v } }
        func pick<T>(_ k: String, _ page: T?) -> T? { mine ? (c[k] as? T ?? page) : (page ?? c[k] as? T) }
        return Now(hours: mine ? hours : (t?.assumed == true ? nil : t?.hours),
                   weekend: mine ? ((c["weekend"] as? NSNumber).map { $0.doubleValue >= 0.25 ? $0.doubleValue : nil } ?? t?.weekend) : t?.weekend,
                   off: pick("off", t?.off) ?? [], away: pick("away", t?.away) ?? [],
                   starts: pick("starts", t?.starts) ?? [:], aims: pick("aims", t?.aims) ?? [:], own: own)
    }
    /// Changed in Settings → Your time: the whole of it, now the newest, for the page to take.
    nonisolated static func set(_ n: Now) {
        var j: [String: Any] = ["at": max(Date().timeIntervalSince1970 * 1000, at + 1), "own": n.own,
                                "weekend": n.weekend ?? -1.0, "off": n.off, "away": n.away, "starts": n.starts, "aims": n.aims]
        if let h = n.hours { j["hours"] = h }
        if take(j) { DispatchQueue.main.async { NotificationCenter.default.post(name: movedHere, object: nil) } }
    }
    /// Moved on the home screen itself (not a tab's /time): the page out of sight works the day and the calendar out again
    static let movedHere = Notification.Name("SimeonTimeMovedHere")
}

/// This exam season, kept by the app too (GET/POST /season; the page's seasonShareOut and seasonShareTake), so it can be set up
/// here: the exams written down and the plans finished by hand, as the page's S.season, with when it last changed (ms). The newer
/// side's wins. What the app sends can also carry what was done here to plans: `dates` (a plan's exam moved), `names` (renamed),
/// `hide` (hidden, or shown again), `gone` (deleted: its folder is in the Bin, and the page forgets its progress) and `build` (Build
/// pressed for an exam written down: which, when, and the plans there were then, so the new plan takes its place).
enum SeasonShare {
    static let changed = Notification.Name("SimeonSeasonShareChanged")
    struct Exam: Equatable { var id: String; var name: String; var date: String; var at: String = "" }

    nonisolated static var current: [String: Any] { UserDefaults.standard.dictionary(forKey: "examSeason") ?? ["at": 0.0, "exams": [Any](), "done": [String: String]()] }
    nonisolated static var at: Double { (current["at"] as? NSNumber)?.doubleValue ?? 0 }
    nonisolated static var exams: [Exam] { cleanExams(current["exams"]) }
    nonisolated static var dates: [String: String] { (current["dates"] as? [String: String]) ?? [:] }

    nonisolated static var names: [String: String] { (current["names"] as? [String: String]) ?? [:] }
    nonisolated static var hide: [String: Bool] { (current["hide"] as? [String: Bool]) ?? [:] }
    nonisolated static var gone: [String] { (current["gone"] as? [String]) ?? [] }

    nonisolated static func isDay(_ s: String) -> Bool { s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }

    nonisolated static func cleanExams(_ v: Any?) -> [Exam] {
        ((v as? [[String: Any]]) ?? []).prefix(40).compactMap { e in
            let id = String((e["id"] as? String ?? "").prefix(40))
            let name = String((e["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            let date = e["date"] as? String ?? "", at = e["at"] as? String ?? ""
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return Exam(id: id, name: name, date: isDay(date) ? date : "", at: isDay(at) ? at : "")
        }
    }

    /// The page's (or this app's own), if newer than what's kept: each part checked. Returns whether it was taken.
    @discardableResult
    nonisolated static func take(_ json: [String: Any]) -> Bool {
        guard let when = (json["at"] as? NSNumber)?.doubleValue, when > at else { return false }
        var out: [String: Any] = ["at": when]
        out["exams"] = cleanExams(json["exams"]).map { e -> [String: String] in
            var d = ["id": e.id, "name": e.name, "date": e.date]; if !e.at.isEmpty { d["at"] = e.at }; return d }
        var done: [String: String] = [:]
        for (k, v) in ((json["done"] as? [String: Any]) ?? [:]).prefix(200) { done[String(k.prefix(80))] = String("\(v)".prefix(40)) }
        out["done"] = done
        var dates: [String: String] = [:]
        for (k, v) in ((json["dates"] as? [String: Any]) ?? [:]).prefix(60) where k.count <= 80 {
            if let d = v as? String, isDay(d) { dates[k] = d }
        }
        if !dates.isEmpty { out["dates"] = dates }
        var names: [String: String] = [:], hide: [String: Bool] = [:]
        for (k, v) in ((json["names"] as? [String: Any]) ?? [:]).prefix(60) where k.count <= 80 {
            let n = String((v as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            if !n.isEmpty { names[k] = n }
        }
        for (k, v) in ((json["hide"] as? [String: Any]) ?? [:]).prefix(60) where k.count <= 80 { if let h = v as? Bool { hide[k] = h } }
        let gone = ((json["gone"] as? [Any]) ?? []).prefix(60).compactMap { $0 as? String }.filter { !$0.isEmpty && $0.count <= 80 }
        if !names.isEmpty { out["names"] = names }
        if !hide.isEmpty { out["hide"] = hide }
        if !gone.isEmpty { out["gone"] = gone }
        if let g = json["bring"] as? [String: Any], let id = g["id"] as? String, !id.isEmpty, id.count <= 80 {
            let d = g["date"] as? String ?? ""
            out["bring"] = ["id": id, "date": isDay(d) ? d : "", "clean": g["clean"] as? Bool ?? true] as [String: Any]
        }
        if let b = json["build"] as? [String: Any], let id = b["id"] as? String, !id.isEmpty, let bat = b["at"] as? String {
            out["build"] = ["id": String(id.prefix(40)), "at": String(bat.prefix(40)),
                            "had": ((b["had"] as? [String]) ?? []).prefix(300).map { String($0.prefix(80)) }] as [String: Any]
        }
        UserDefaults.standard.set(out, forKey: "examSeason")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }

    /// The season in the app's copy of the progress (Backups), the page's own list as last backed up: `at` in ms, or nil.
    nonisolated static func backedUp() -> (at: Double, exams: [Exam], done: [String: String])? {
        guard let b = Backups.load(key: "simeon_v1"), let st = try? JSONSerialization.jsonObject(with: b.state) as? [String: Any],
              let s = st["season"] as? [String: Any] else { return nil }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let atS = s["at"] as? String ?? ""
        let when = (iso.date(from: atS) ?? ISO8601DateFormatter().date(from: atS))?.timeIntervalSince1970 ?? 0
        return (when * 1000, cleanExams(s["exams"]), (s["done"] as? [String: String]) ?? [:])
    }

    /// The freshest list there is to change: this app's, or the page's as last backed up if that's newer.
    nonisolated static func base() -> (at: Double, exams: [Exam], done: [String: String]) {
        let mine = (at, exams, (current["done"] as? [String: String]) ?? [:])
        if let b = backedUp(), b.at > mine.0 { return b }
        return mine
    }

    /// Changed here: now the newest, for the page to take when it's next open (or the page out of sight, at once).
    /// `pageAt` is the summary's seasonAt, so a change here always comes after what the page last did.
    nonisolated static func set(exams: [Exam], dates moved: [String: String] = [:], build: [String: Any]? = nil, bring: [String: Any]? = nil,
                                done finished: [String: String] = [:], names renamed: [String: String] = [:], hide hidden: [String: Bool] = [:],
                                gone deleted: [String] = [], pageAt: Double = 0) {
        let b = base()
        // what was done here that the page hasn't taken yet (its summary is older) stays; once taken it goes, so an old date
        // never comes back over one changed on the page since
        let pending = at > pageAt && b.at <= at
        var allDates = pending ? dates : [:]
        for (k, v) in moved { allDates[k] = v }
        var j: [String: Any] = ["at": max(Date().timeIntervalSince1970 * 1000, b.at + 1, at + 1, pageAt + 1),
                                "exams": exams.map { e -> [String: String] in
                                    var d = ["id": e.id, "name": e.name, "date": e.date]; if !e.at.isEmpty { d["at"] = e.at }; return d },
                                "done": b.done.merging(finished) { _, n in n }, "dates": allDates]
        j["names"] = (pending ? names : [:]).merging(renamed) { _, n in n }
        j["hide"] = (pending ? hide : [:]).merging(hidden) { _, n in n }
        j["gone"] = (pending ? gone : []).filter { !deleted.contains($0) } + deleted
        if let build { j["build"] = build } else if pending, let old = current["build"] { j["build"] = old }
        if let bring { j["bring"] = bring } else if pending, let old = current["bring"] { j["bring"] = old }
        if take(j) { DispatchQueue.main.async { NotificationCenter.default.post(name: TimeShare.movedHere, object: nil) } }
    }

    /// A plan as the app lists it from its folder: what a plan the page hasn't said anything about yet is known by.
    struct Plan: Equatable, Identifiable { let id: String; let name: String; let exam: String }

    /// Added to the season here, with the page still to say so: put on the list (shown, `hide` false), or its exam moved.
    private nonisolated static func added(_ p: Plan) -> Bool { hide[p.id] != true && (hide[p.id] == false || dates[p.id] != nil) && !gone.contains(p.id) }

    /// The plans that can be added to the season (Add a plan you have): not on it, not behind you (Bring back is for those),
    /// not deleted. One just built is here until the study page has been open; a hidden one until it's added.
    nonisolated static func addable(_ summary: TodaySummary?, plans: [Plan], today: String = TodayStore.iso(Date())) -> [Plan] {
        let on = Set(rows(summary, plans: plans, today: today).map(\.id)), behind = Set((summary?.seasonPast ?? []).map(\.id)), g = gone
        return plans.filter { !on.contains($0.id) && !behind.contains($0.id) && !g.contains($0.id) }
    }

    /// The rows to show: the page's summary, or, when something was set up here since (newer than its seasonAt), the plans
    /// from the summary with any dates moved here and the exams written down as kept here, the nearest first, as seasonRows.
    /// A plan added here that the summary hasn't got yet is a row too, from `plans`.
    nonisolated static func rows(_ summary: TodaySummary?, plans known: [Plan] = [], today: String = TodayStore.iso(Date())) -> [TodaySummary.SeasonRow] {
        let page = summary?.season ?? []
        guard at > (summary?.seasonAt ?? 0) else { return page }
        let d = dates, n = names, h = hide, g = gone
        let plans = page.filter { $0.plan && h[$0.id] != true && !g.contains($0.id) }.map { r in
            TodaySummary.SeasonRow(id: r.id, name: n[r.id] ?? r.name, colour: r.colour, date: d[r.id] ?? r.date, plan: true, state: r.state, mins: r.mins, own: r.own, start: r.start)
        }
        let own = exams.filter { $0.date.isEmpty || $0.date >= today }.map {
            TodaySummary.SeasonRow(id: $0.id, name: $0.name, colour: "", date: $0.date, plan: false, state: "", mins: 0)
        }
        let there = Set(page.map(\.id)), behind = Set((summary?.seasonPast ?? []).map(\.id))
        let new = known.filter { !there.contains($0.id) && !behind.contains($0.id) && added($0) }.map { p in
            let e = d[p.id] ?? p.exam
            return TodaySummary.SeasonRow(id: p.id, name: n[p.id] ?? p.name, colour: "", date: e >= today ? e : "", plan: true, state: "", mins: 0)
        }
        return (plans + new + own).sorted { a, b in
            let x = a.date.isEmpty ? "9999" : a.date, y = b.date.isEmpty ? "9999" : b.date
            return x != y ? x < y : a.name.localizedCompare(b.name) == .orderedAscending
        }
    }

    /// Past exams, without any plan deleted here that the page hasn't heard of yet.
    nonisolated static func past(_ summary: TodaySummary?) -> [TodaySummary.PastRow] {
        let page = summary?.seasonPast ?? []
        guard at > (summary?.seasonAt ?? 0) else { return page }
        let g = gone
        return page.filter { !g.contains($0.id) }
    }

    /// A name written down that's a plan already there (the page's seasonMatch): the same letters and digits, or one inside the other.
    nonisolated static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    nonisolated static func match(_ name: String, _ plans: [TodaySummary.SeasonRow]) -> TodaySummary.SeasonRow? {
        let n = norm(name); guard n.count >= 3 else { return nil }
        return plans.first { r in let m = norm(r.name)
            return m.count >= 3 && (m == n || (min(m.count, n.count) >= 4 && (m.contains(n) || n.contains(m)))) }
    }
    nonisolated static func newID() -> String {
        "x" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(Int.random(in: 1296..<46656), radix: 36)
    }
}

/// Study reminders' own settings, kept by the app too (GET/POST /remind; the page's remindShareOut and remindShareTake), so
/// they can be set in the app's Settings: on, where they're sent from, the times and days, the pause and what they say, with
/// when they last changed (ms, the page's S.setAt.remind). The newer side's wins. Each plan's own times stay on the page.
enum RemindShare {
    static let changed = Notification.Name("SimeonRemindShareChanged")
    nonisolated static var current: [String: Any] { UserDefaults.standard.dictionary(forKey: "remindShare") ?? ["at": 0.0, "remind": [String: Any]()] }
    nonisolated static var at: Double { (current["at"] as? NSNumber)?.doubleValue ?? 0 }
    nonisolated static var remind: [String: Any] { current["remind"] as? [String: Any] ?? [:] }

    /// What's kept of one: each setting checked, anything else left out.
    nonisolated static func clean(_ r: [String: Any]) -> [String: Any] {
        var o: [String: Any] = [:]
        if let v = r["on"] as? Bool { o["on"] = v }
        if let v = r["via"] as? String, ["app", "browser", "both"].contains(v) { o["via"] = v }
        for k in ["skipDone", "stopAfterExam", "together", "sound"] { if let v = r[k] as? Bool { o[k] = v } }
        if let v = r["pause"] as? String, v.isEmpty || SeasonShare.isDay(v) { o["pause"] = v }
        if let say = r["say"] as? [String: Any] { var s: [String: Bool] = [:]; for k in ["step", "left", "exam"] { if let v = say[k] as? Bool { s[k] = v } }; o["say"] = s }
        if let t = r["times"] as? [Any] {
            let ok = t.compactMap { $0 as? String }.filter { $0.range(of: #"^\d{2}:\d{2}$"#, options: .regularExpression) != nil }
            if !ok.isEmpty { o["times"] = Array(Set(ok)).sorted().prefix(8).map { $0 } }
        }
        if let d = r["days"] as? [Any] { o["days"] = Array(Set(d.compactMap { ($0 as? NSNumber)?.intValue }.filter { (0...6).contains($0) })).sorted() }
        if let v = r["repeat"] as? String, ["days", "every"].contains(v) { o["repeat"] = v }
        if let v = (r["every"] as? NSNumber)?.intValue { o["every"] = min(30, max(1, v)) }
        if let v = r["from"] as? String, SeasonShare.isDay(v) { o["from"] = v }
        return o
    }

    @discardableResult
    nonisolated static func take(_ json: [String: Any]) -> Bool {
        guard let when = (json["at"] as? NSNumber)?.doubleValue, when > at, let r = json["remind"] as? [String: Any] else { return false }
        UserDefaults.standard.set(["at": when, "remind": clean(r)], forKey: "remindShare")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }
    /// Changed in Settings: now the newest. The page out of sight works the reminders out again at once (TimeShare.movedHere).
    nonisolated static func set(_ r: [String: Any]) {
        if take(["at": max(Date().timeIntervalSince1970 * 1000, at + 1), "remind": r]) {
            DispatchQueue.main.async { NotificationCenter.default.post(name: TimeShare.movedHere, object: nil) }
        }
    }
}

/// Put back… in Settings → Backups: a day's copy asked for here, which the study page puts back the next time it's open
/// (GET /backup/ask; merged there, anything newer kept, as its own Restore…), then says done (POST /backup/asked).
enum RestoreAsk {
    static let changed = Notification.Name("SimeonRestoreAskChanged")
    nonisolated static var current: [String: Any]? { UserDefaults.standard.dictionary(forKey: "restoreAsk") }
    nonisolated static func ask(day: String) {
        guard SeasonShare.isDay(day) else { return }
        UserDefaults.standard.set(["day": day, "at": Date().timeIntervalSince1970 * 1000], forKey: "restoreAsk")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }
    /// The page did it (or the day had no copy): the ask goes, if it's still the one it did.
    nonisolated static func done(_ json: [String: Any]) -> Bool {
        guard let c = current, let a = (json["at"] as? NSNumber)?.doubleValue, a == (c["at"] as? NSNumber)?.doubleValue else { return false }
        UserDefaults.standard.removeObject(forKey: "restoreAsk")
        UserDefaults.standard.set(["day": c["day"] ?? "", "ok": json["ok"] as? Bool ?? false, "when": Date().timeIntervalSince1970 * 1000], forKey: "restoreDone")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }
    nonisolated static func cancel() {
        UserDefaults.standard.removeObject(forKey: "restoreAsk")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }
}

enum Prefs {
    static let changed = Notification.Name("SimeonPrefsChanged")
    nonisolated static let keys: [(page: String, app: String)] = [("theme", "appearance"), ("accent", "accent"), ("font", "font"),
                                                                 ("size", "textSize"), ("space", "lineSpacing"), ("voice", "voice"),
                                                                 ("words", "descriptions"), ("look", Look.key),
                                                                 // Studying: the page's focus timer, Simeon along its bottom, its messages and tips
                                                                 ("tips", "tips"), ("pom", "focusMin"), ("brk", "breakMin"), ("squirrel", "pageSimeon"),
                                                                 ("sqWait", "pageSimeonWait"), ("moti", "motivation")]
    nonisolated static let allowed: [String: [String]] = [
        "theme": ["auto", "light", "dark", "midnight"], "accent": ["orange", "blue", "green", "purple", "pink", "graphite"],
        "font": ["simeon", "system", "easy", "serif"], "size": ["s", "m", "l", "xl"], "space": ["normal", "relaxed"], "voice": ["kind", "cheeky"],
        "words": ["short", "full"], "look": ["glass", "grey", "solid", "matte"],
        "tips": ["on", "off"], "pom": (5...90).map(String.init), "brk": (1...30).map(String.init), "squirrel": ["on", "off"],
        "sqWait": ["10", "20", "60", "120", "300", "900"], "moti": ["on", "off"]]

    nonisolated static var at: Double { UserDefaults.standard.double(forKey: "prefsAt") }

    /// As the page sends and reads them.
    nonisolated static func current() -> [String: Any] {
        var out: [String: Any] = ["at": at]
        let d = UserDefaults.standard
        for k in keys { if let v = d.string(forKey: k.app) { out[k.page] = v } }
        return out
    }

    /// The page's, if they're newer than these: kept, and the window told. Returns whether they were.
    @discardableResult
    nonisolated static func take(_ json: [String: Any]) -> Bool {
        guard let when = (json["at"] as? NSNumber)?.doubleValue, when > at else { return false }
        let d = UserDefaults.standard
        for k in keys {
            if let v = json[k.page] as? String, allowed[k.page]?.contains(v) == true { d.set(v, forKey: k.app) }
        }
        d.set(when, forKey: "prefsAt")
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }

    /// Changed here, in the app's Settings: now the newest, for the page to take.
    nonisolated static func touch() { UserDefaults.standard.set(Date().timeIntervalSince1970 * 1000, forKey: "prefsAt") }

    nonisolated static var cheeky: Bool { UserDefaults.standard.string(forKey: "voice") == "cheeky" }
}
