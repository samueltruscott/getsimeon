import Foundation
import CoreGraphics

/// Simeon on the side of your screen (EdgeTab.swift): the parts that don't draw anything, so a test can
/// check them. Where the tab and its card go on a screen, which plans it lists, what its tab says, and
/// every setting it has (Settings → Appearance), each a key in UserDefaults.
enum EdgeTabPrefs {
    static let on = "edgeOn"                 // the tab is there at all; off until the student turns it on
    static let side = "edgeSide"             // "right" or "left"
    static let place = "edgePlace"           // how far up the edge its middle is, 0 (bottom) to 1 (top)
    static let screen = "edgeScreen"         // the screen it was left on (its display number)
    static let colour = "edgeColour"         // EdgeTabLogic.colours
    static let size = "edgeSize"             // "s", "m" or "l"
    static let shows = "edgeShows"           // what's on the tab: EdgeTabLogic.tabShows
    static let dot = "edgeDot"               // a dot under Simeon while today isn't done (off: the ring says it)
    static let opacity = "edgeOpacity"       // the tab, shut and left alone: 0.35 to 1
    static let hover = "edgeHover"           // opens when the pointer rests on it, not only on a click
    static let motion = "edgeMotion"         // "bouncy" or "smooth" (Reduce Motion: a fade, whatever this is)
    static let hello = "edgeHello"           // the card: hello and streak
    static let goal = "edgeGoal"             // …your goal's ring
    static let plans = "edgePlans"           // …a row per plan
    static let onlyLeft = "edgeOnlyLeft"     // …only the plans with something left today
    static let countdown = "edgeCountdown"   // …the days to each exam
    static let bars = "edgeBars"             // …a bar for each day's progress
    static let buttons = "edgeButtons"       // …Open Simeon and Ask Simeon
    static let fullScreen = "edgeFullScreen" // over full-screen apps too
    static let nudge = "edgeNudge"           // peeks out once in the afternoon when nothing's been studied
    static let nudged = "edgeNudged"         // the day it last did
    static let menuBar = "menuBarOn"         // Simeon in the menu bar (StatusMenu.swift); on until it's turned off

    /// What each is when the student hasn't chosen.
    static let defaults: [String: Any] = [
        on: false, side: "right", place: 0.62, colour: "black", size: "m", shows: "ring", dot: false, opacity: 1.0,
        hover: false, motion: "bouncy", hello: true, goal: true, plans: true, onlyLeft: false, countdown: true,
        bars: true, buttons: true, fullScreen: false, nudge: false, menuBar: true]

    static func register() { UserDefaults.standard.register(defaults: defaults) }

    /// Every setting of the tab back to how it came (whether it's on stays as it is).
    static func reset() {
        for k in defaults.keys where k != on { UserDefaults.standard.removeObject(forKey: k) }
        UserDefaults.standard.removeObject(forKey: screen)
    }
}

enum EdgeTabLogic {
    /// The tab's colours: pitch black, pure white, off white and Dark's grey first; behind More, Auto (the app's own,
    /// light or dark) and the accents' fills.
    static let mainColours = ["black", "white", "offwhite", "grey"]
    static let moreColours = ["auto", "orange", "blue", "green", "purple", "pink", "graphite"]
    static let colours = mainColours + moreColours
    /// What the shut tab shows.
    static let tabShows = ["simeon", "ring", "left", "exam"]

    // MARK: - sizes

    struct Size: Equatable {
        let tab: CGSize       // the shut tab
        let card: CGSize      // the open card
        let pixel: CGFloat    // Simeon's pixel on the tab
    }

    static func size(_ key: String) -> Size {
        switch key {
        case "s": return Size(tab: CGSize(width: 38, height: 48), card: CGSize(width: 300, height: 400), pixel: 1)
        case "l": return Size(tab: CGSize(width: 54, height: 68), card: CGSize(width: 380, height: 500), pixel: 1.5)
        default: return Size(tab: CGSize(width: 46, height: 58), card: CGSize(width: 340, height: 450), pixel: 1.25)
        }
    }

    /// The open card's height for what it shows: the header (always: Simeon's in it), then the goal, the plans and the
    /// buttons if they're shown. Never taller than the size's card; a long list scrolls.
    static func cardHeight(rows: Int, goal: Bool, plans: Bool, buttons: Bool) -> CGFloat {
        var h: CGFloat = 28 + 54
        if goal { h += 64 }
        if plans { h += CGFloat(max(1, rows)) * 60 + 4 }
        if buttons { h += 40 }
        return max(h, 150)
    }

    // MARK: - where it goes

    /// Room left around the shape for its shadow, on every side but the screen's edge: the open card's shadow
    /// (radius 12, 4 down) reaches about 28 points, and a window any tighter cuts it off in a faint box.
    static let margin: CGFloat = 30

    /// The tab and the card on a screen, in the screen's coordinates (origin bottom left, as AppKit has them).
    struct Geometry: Equatable {
        let visible: CGRect   // the screen's visibleFrame: clear of the menu bar and the Dock
        let right: Bool
        let place: CGFloat    // 0…1, the tab's middle up the edge
        let size: Size

        var tab: CGRect {
            let h = size.tab.height, w = size.tab.width
            let mid = visible.minY + max(0, min(1, place)) * visible.height
            // as far from the screen's top and bottom as the card keeps, so the card always covers it
            let y = max(visible.minY + EdgeTabLogic.margin, min(visible.maxY - h - EdgeTabLogic.margin, mid - h / 2))
            return CGRect(x: right ? visible.maxX - w : visible.minX, y: y, width: w, height: h)
        }

        /// Beside the tab, its middle level with the tab's, and kept on the screen.
        var card: CGRect {
            let w = min(size.card.width, visible.width - 2 * EdgeTabLogic.margin)
            let h = min(size.card.height, visible.height - 2 * EdgeTabLogic.margin)
            let t = tab
            let y = max(visible.minY + EdgeTabLogic.margin, min(visible.maxY - h - EdgeTabLogic.margin, t.midY - h / 2))
            return CGRect(x: right ? visible.maxX - w : visible.minX, y: y, width: w, height: h)
        }

        /// The window that holds `shape`: the shape with room for its shadow, except at the edge.
        func window(around shape: CGRect) -> CGRect {
            let m = EdgeTabLogic.margin
            return CGRect(x: right ? shape.minX - m : shape.minX, y: shape.minY - m, width: shape.width + m, height: shape.height + 2 * m)
        }

        /// `r` inside `window`, as SwiftUI places it: from the window's top left.
        static func local(_ r: CGRect, in window: CGRect) -> CGRect {
            CGRect(x: r.minX - window.minX, y: window.maxY - r.maxY, width: r.width, height: r.height)
        }
    }

    /// Let go after a drag with the tab's middle at `point`: the nearer edge, and how far up it.
    static func snap(_ point: CGPoint, in visible: CGRect) -> (right: Bool, place: CGFloat) {
        let place = visible.height > 0 ? (point.y - visible.minY) / visible.height : 0.5
        return (point.x >= visible.midX, max(0, min(1, place)))
    }

    // MARK: - what it shows

    /// The card's rows: every plan, in the student's order, with the names they gave them; with `onlyLeft`,
    /// only those with something still to do today (a finished plan never has, nor one your time gives no time today).
    static func plans(_ s: TodaySummary, onlyLeft: Bool, on date: String) -> [TodaySummary.Plan] {
        let order = s.order ?? []
        let sorted = s.plans.enumerated().sorted { a, b in
            let i = order.firstIndex(of: a.element.id) ?? Int.max, j = order.firstIndex(of: b.element.id) ?? Int.max
            return i != j ? i < j : a.offset < b.offset
        }.map(\.element)
        let named = sorted.map { p in
            guard let n = s.names?[p.id], !n.isEmpty else { return p }
            return TodaySummary.Plan(id: p.id, name: n, title: p.title, colour: p.colour, icon: p.icon, unit: p.unit, days: p.days,
                                     exam: p.exam, today: p.today, next: p.next, studied: p.studied, finished: p.finished, sched: p.sched)
        }
        return onlyLeft ? named.filter { s.waits($0, on: date) } : named
    }

    /// Plans done today, of those with work today: finished plans, and plans your time gives nothing today
    /// (a day off), are in neither, as on the page (tdWaits) and the home screen.
    static func doneCount(_ s: TodaySummary, on date: String) -> (done: Int, of: Int) {
        let today = s.plans.filter { !$0.finished && (s.doneToday($0, on: date) || s.waits($0, on: date)) }
        return (today.filter { s.doneToday($0, on: date) }.count, today.count)
    }

    /// The dot: some plan still has work today.
    static func dot(_ s: TodaySummary?, on date: String) -> Bool {
        guard let s else { return false }
        let c = doneCount(s, on: date)
        return c.done < c.of
    }

    /// Questions still to mark today, every plan together.
    static func left(_ s: TodaySummary, on date: String) -> Int {
        s.plans.filter { !$0.finished }.reduce(0) { n, p in
            let d = s.day(p, on: date)
            return n + max(0, d.total - (date == s.date ? d.done : 0))
        }
    }

    /// Today's part done, 0…1: questions marked of those set, every plan together.
    static func progress(_ s: TodaySummary, on date: String) -> Double {
        let live = s.plans.filter { !$0.finished }
        guard !live.isEmpty else { return 1 }
        let total = live.reduce(0) { $0 + s.day($1, on: date).total }
        guard total > 0 else { return Double(doneCount(s, on: date).done) / Double(live.count) }
        return Double(total - left(s, on: date)) / Double(total)
    }

    /// Days to the nearest exam still ahead, nil without one.
    static func examIn(_ s: TodaySummary, on date: String) -> Int? {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let t = f.date(from: date) else { return nil }
        return s.plans.filter { !$0.finished }.compactMap { f.date(from: $0.exam) }
            .compactMap { Calendar(identifier: .gregorian).dateComponents([.day], from: t, to: $0).day }
            .filter { $0 >= 0 }.min()
    }

    /// Time to peek out: the setting's on, it's afternoon, nothing's been studied today, it hasn't today, and
    /// today isn't a day off.
    static func nudgeDue(_ s: TodaySummary?, on date: String, hour: Int, nudged: String?) -> Bool {
        guard let s, hour >= 16, hour < 22, nudged != date, (s.dates[date] ?? 0) == 0 else { return false }
        if date == s.date, s.goal?.goal == 0 { return false }
        return dot(s, on: date)
    }
}
