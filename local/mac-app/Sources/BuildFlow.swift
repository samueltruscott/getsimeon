import Foundation

/// A screen in steps, one card at a time: one open, the ones before it
/// folded to a line with what was chosen, the ones after it waiting. Building a plan, updating
/// one and making flashcards all go this way; each has its own steps, ending on an overview.
/// This is the order and the rules; ContentView draws them.
struct Flow<Step: Hashable>: Equatable {
    var open: Step
    var reached: Step

    init(open: Step, reached: Step) { self.open = open; self.reached = reached }
    init(start: Step) { self.init(open: start, reached: start) }

    /// Continue (or Skip) from the open step: back to the furthest one reached, if the student
    /// had gone back to change something, else on to the next.
    mutating func next(in s: [Step]) {
        guard let i = s.firstIndex(of: open) else { open = s[0]; return }
        let far = s.firstIndex(of: reached) ?? i
        let to = far > i ? s[far] : s[min(i + 1, s.count - 1)]
        open = to
        if (s.firstIndex(of: to) ?? 0) > far { reached = to }
    }

    /// Change on a folded step opens it again; nothing after it is forgotten.
    mutating func change(to step: Step, in s: [Step]) {
        guard let i = s.firstIndex(of: step), let far = s.firstIndex(of: reached), i <= far else { return }
        open = step
    }

    /// The steps changed (Easy and Advanced): keep the place, or the last one there is.
    mutating func fit(in s: [Step]) {
        guard let last = s.last else { return }
        if !s.contains(open) { open = last }
        if !s.contains(reached) { reached = last }
    }

    /// The steps changed and some are new (Quick to Step by step, or on to Advanced): a new step before the furthest
    /// one reached was never seen, so it opens and the ones after it wait, instead of all showing done.
    mutating func fit(from old: [Step], to s: [Step]) {
        fit(in: s)
        guard let far = s.firstIndex(of: reached),
              let unseen = s.prefix(far).first(where: { !old.contains($0) }) else { return }
        open = unseen; reached = unseen
    }

    func state(of step: Step, in s: [Step]) -> FlowState {
        guard let i = s.firstIndex(of: step), let far = s.firstIndex(of: reached) else { return .waiting }
        if step == open { return .open }
        return i <= far ? .done : .waiting
    }
}

enum FlowState { case open, done, waiting }

// MARK: - building a plan

enum BuildStep: String, CaseIterable {
    case course, exam, focus, aim, files, pictures, model, overview

    /// The steps in order. Quick is the course, then the overview, where the focus box sits by Build my plan;
    /// Step by step adds the exam and own files; Advanced adds your aim, pictures and the model before the overview
    /// (how much to cover is set by Simeon unless asked: the page shows it, and Make it fit offers less).
    static func steps(quick: Bool = false, advanced: Bool) -> [BuildStep] {
        advanced ? [.course, .exam, .focus, .aim, .files, .pictures, .model, .overview]
            : quick ? [.course, .overview]
            : [.course, .exam, .focus, .files, .overview]
    }

    /// Can be skipped: everything but the course (the exam, too: the build reads it from the course).
    var optional: Bool { self != .course && self != .overview }
}

typealias BuildFlow = Flow<BuildStep>

extension Flow where Step == BuildStep {
    init() { self.init(start: .course) }
    mutating func next(quick: Bool = false, advanced: Bool) { next(in: BuildStep.steps(quick: quick, advanced: advanced)) }
    mutating func change(to step: BuildStep, quick: Bool = false, advanced: Bool) { change(to: step, in: BuildStep.steps(quick: quick, advanced: advanced)) }
    mutating func fit(quick: Bool = false, advanced: Bool) { fit(in: BuildStep.steps(quick: quick, advanced: advanced)) }
    mutating func fit(from old: (quick: Bool, advanced: Bool), quick: Bool = false, advanced: Bool) {
        fit(from: BuildStep.steps(quick: old.quick, advanced: old.advanced), to: BuildStep.steps(quick: quick, advanced: advanced))
    }
    func state(of step: BuildStep, quick: Bool = false, advanced: Bool) -> FlowState { state(of: step, in: BuildStep.steps(quick: quick, advanced: advanced)) }
}

// MARK: - updating a plan, and making flashcards

/// Change a plan (Update a plan's second half; the one press is Update itself): which plan, what to cover, anything to
/// know, the latest from Canvas if wanted, then the overview. Advanced adds the model, as a build's does.
enum UpdateStep: String, CaseIterable {
    case plan, aim, know, latest, model, overview
    static func steps(advanced: Bool) -> [UpdateStep] { advanced ? allCases : [.plan, .aim, .know, .latest, .overview] }
    /// The latest from Canvas can be skipped too: an update with only the student's files, words or aim.
    var optional: Bool { self == .latest || self == .know || self == .aim }
}

/// Which plan, what from, which topics, anything else, then the overview.
enum CardsStep: String, CaseIterable {
    case plan, from, topics, extra, overview
    static let all: [CardsStep] = allCases
    var optional: Bool { self == .extra }
}

/// A summary of the whole course: which plan, what from, anything to focus on (optional), then the overview.
enum SummaryStep: String, CaseIterable {
    case plan, from, focus, overview
    static let all: [SummaryStep] = allCases
    var optional: Bool { self == .focus }
}

// MARK: - your goal, for a build or an update

/// Your time, as the page keeps it (S.time): hours a day, at weekends (nil for the same), and days off (0 is Sunday).
struct StudyTime: Codable, Equatable {
    var hours: Double
    var weekend: Double?
    var off: [Int]

    /// A date's minutes for study, as the page's goalDayMins: none on a day off, the weekend's on a Saturday or Sunday.
    func minutes(on d: Date, calendar: Calendar = .current) -> Int {
        let w = calendar.component(.weekday, from: d) - 1
        if off.contains(w) { return 0 }
        return Int((60 * ((w == 0 || w == 6) ? (weekend ?? hours) : hours)).rounded())
    }
}

/// The student's goal, handed to a build or an update (docs/features.md, "Your goal"): what they're aiming for, in their
/// words too, and this course's time in total before its exam. All optional: with no aim chosen and no time
/// set, a build is exactly as it was.
struct BuildGoal: Codable, Equatable {
    var aim: String = ""          // pass, good or top; "" when they didn't choose
    var say: String = ""
    var time: StudyTime?
    var total: Int?               // this course's minutes before its exam; nil with no time, or no exam date
    var days: Int?                // the study days they fall on
    var estimate: Bool = false    // worked out here (a new plan), not by the page

    static let aims = ["pass", "good", "top"]
    var isEmpty: Bool { aim.isEmpty && say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && time == nil }

    static func aimName(_ a: String) -> String {
        switch a {
        case "pass": return tr("The essentials", "Det viktigaste", "Het belangrijkste")
        case "good": return tr("The full plan", "Hela planen", "Het hele plan")
        case "top": return tr("Everything", "Allt", "Alles")
        default: return ""
        }
    }
}

/// What the page last told the app (today.json's budget, sent with each backup): your time, each plan's aim, what's left
/// of it and its time before its exam, and what exams with no plan yet hold. The time is worked out on the page (goalRoom),
/// where the plans are; for a plan not built yet, it's estimated here.
enum Goals {
    nonisolated static func budget(from today: Data? = try? Data(contentsOf: TodayStore.file)) -> [String: Any]? {
        guard let d = today, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return j["budget"] as? [String: Any]
    }

    static func time(_ b: [String: Any]?) -> StudyTime? {
        guard let t = b?["time"] as? [String: Any], let h = (t["hours"] as? NSNumber)?.doubleValue, h > 0 else { return nil }
        return StudyTime(hours: h, weekend: (t["weekend"] as? NSNumber)?.doubleValue,
                         off: ((t["off"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue })
    }

    static func plan(_ b: [String: Any]?, _ id: String) -> [String: Any]? {
        ((b?["plans"] as? [[String: Any]]) ?? []).first { ($0["id"] as? String) == id }
    }

    /// The aim saved for a plan on the page, and their words: for an update's card. nil when they never set one.
    static func saved(_ b: [String: Any]?, plan id: String) -> (aim: String, say: String)? {
        guard let p = plan(b, id), (p["set"] as? Bool) == true, let a = p["aim"] as? String, BuildGoal.aims.contains(a) else { return nil }
        return (a, (p["say"] as? String) ?? "")
    }

    /// A new plan's time, estimated: your time from today to its exam, less what the exams before it still need (each only
    /// up to its own exam), and the study days it falls on. Nearest exam first, as the page runs it.
    static func estimate(_ t: StudyTime, exam: Date, others: [(exam: Date, need: Int)], today: Date = Date(), calendar: Calendar = .current) -> (total: Int, days: Int) {
        let start = calendar.startOfDay(for: today), end = calendar.startOfDay(for: exam)
        func studyMins(until e: Date) -> (mins: Int, days: Int) {
            var (m, n, d) = (0, 0, start)
            while d < e && n < 800 {
                let x = t.minutes(on: d, calendar: calendar); if x > 0 { m += x; n += 1 }
                d = calendar.date(byAdding: .day, value: 1, to: d) ?? e
            }
            return (m, n)
        }
        let all = studyMins(until: end)
        guard all.days > 0 else { return (0, 0) }
        let taken = others.filter { calendar.startOfDay(for: $0.exam) < end }
            .reduce(0) { $0 + min($1.need, studyMins(until: calendar.startOfDay(for: $1.exam)).mins) }
        return (max(0, all.mins - taken), all.days)
    }

    /// The goal for a build or an update: the aim and words chosen, your time, and the course's time in total.
    /// An existing plan's come from the page; a new one's (or one whose exam is being set) are estimated.
    static func make(aim: String, say: String, plan id: String?, exam: Date?, budget b: [String: Any]?, today: Date = Date()) -> BuildGoal {
        var g = BuildGoal(aim: BuildGoal.aims.contains(aim) ? aim : "", say: say.trimmingCharacters(in: .whitespacesAndNewlines), time: time(b))
        guard let t = g.time else { return g }
        if let id = id, exam == nil, let p = plan(b, id), let m = (p["total"] as? NSNumber)?.intValue, let n = (p["days"] as? NSNumber)?.intValue {
            g.total = m; g.days = n; return g
        }
        guard let ex = exam else { return g }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let others: [(exam: Date, need: Int)] = ((b?["plans"] as? [[String: Any]]) ?? []).compactMap { p in
            guard (p["id"] as? String) != id, let e = (p["exam"] as? String).flatMap({ f.date(from: $0) }),
                  let n = (p["need"] as? NSNumber)?.intValue else { return nil }
            return (e, n)
        }
        let held: [(exam: Date, need: Int)] = ((b?["held"] as? [[String: Any]]) ?? []).compactMap { p in
            guard let e = (p["exam"] as? String).flatMap({ f.date(from: $0) }), let n = (p["need"] as? NSNumber)?.intValue else { return nil }
            return (e, n)
        }
        let room = estimate(t, exam: ex, others: others + held, today: today)
        g.total = room.total; g.days = room.days; g.estimate = true
        return g
    }

    /// Kept beside the plan once it's built or updated (goal.json), for the page to save into the plan's progress.
    static func write(_ g: BuildGoal, in folder: URL, at: Date = Date()) {
        guard !g.aim.isEmpty else { return }
        let f = ISO8601DateFormatter()
        let j: [String: Any] = ["aim": g.aim, "say": String(g.say.prefix(300)), "at": f.string(from: at)]
        if let d = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: folder.appendingPathComponent("goal.json"), options: .atomic)
        }
    }
}
