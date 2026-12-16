import AppKit
import EventKit
import Foundation

/// The exam season in the Mac's Calendar, kept the same as the plan. Simeon's page works out every
/// study block and exam (it's the only place the schedule is worked out) and hands the whole list to
/// AskServer's /calendar whenever it changes. This makes one calendar, called Simeon, say exactly
/// that: new events added, changed ones moved, ones no longer in the list removed. Calendar then
/// carries it to the student's phone the way it carries everything else (iCloud, or the account their
/// own calendars are in).
///
/// It only ever touches that one calendar, one it made itself (it keeps the calendar's identifier), and in it
/// only today and later: what's past is left as it was. Everything in that calendar is Simeon's, so an event
/// the student put there themselves goes with the next update. A calendar of the student's that merely has
/// the same name (one they made for the downloaded file, a sibling's, a shared one) is never touched.
/// macOS asks the student once whether Simeon may use their calendar.
final class CalendarSync {
    static let shared = CalendarSync()

    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "simeon.calendar")
    static let name = "Simeon"
    private static let calendarKey = "simeonCalendarID"
    private static let eventsKey = "simeonCalendarEvents"      // the page's id → Calendar's own
    private static let onKey = "simeonCalendarOn"
    /// Whether the Simeon calendar is being kept up to date: the one answer every browser and the page out of sight go by
    /// (/health's calendarOn), since each browser keeps its own settings. On with each sync, off with Stop updating it or
    /// Remove. A copy from before this had no flag: then it's on if there's a calendar it made.
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: onKey) == nil ? UserDefaults.standard.string(forKey: calendarKey) != nil
                                                                  : UserDefaults.standard.bool(forKey: onKey) }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }
    /// The page sends a season: a few hundred at most.
    static let most = 600

    struct Item: Equatable {
        let id: String
        let title: String
        let notes: String
        let url: URL?
        let start: Date
        let end: Date
        let allDay: Bool
        let busy: Bool
        /// Minutes before, 0 for none.
        let alarm: Int
    }

    /// The page's list, checked: an event needs an id, a title and a time that makes sense. A link
    /// is only ever back to Simeon's own page.
    static func items(_ json: [String: Any], calendar: Calendar = .current) -> [Item] {
        let raw = json["events"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        return raw.prefix(most).compactMap { r in
            guard let id = r["id"] as? String, !id.isEmpty, id.count <= 120, !seen.contains(id),
                  let title = r["title"] as? String, !title.isEmpty else { return nil }
            let allDay = r["allDay"] as? Bool ?? false
            var start: Date, end: Date
            if allDay {
                guard let day = Self.day(r["date"] as? String ?? "", calendar: calendar) else { return nil }
                start = day; end = day
            } else {
                guard let a = (r["start"] as? NSNumber)?.doubleValue, let b = (r["end"] as? NSNumber)?.doubleValue,
                      b > a, b - a <= 24 * 3600 * 1000 else { return nil }
                start = Date(timeIntervalSince1970: a / 1000); end = Date(timeIntervalSince1970: b / 1000)
            }
            let link = r["url"] as? String ?? ""
            let url = link.hasPrefix("file:///") || link.hasPrefix("https://") ? URL(string: link) : nil
            seen.insert(id)
            return Item(id: id, title: String(title.prefix(200)), notes: String((r["notes"] as? String ?? "").prefix(2000)),
                        url: url, start: start, end: end, allDay: allDay, busy: r["busy"] as? Bool ?? !allDay,
                        alarm: max(0, min(7 * 24 * 60, (r["alarm"] as? NSNumber)?.intValue ?? 0)))
        }
    }

    /// "2026-12-01" as the start of that day here.
    static func day(_ iso: String, calendar: Calendar = .current) -> Date? {
        let bits = iso.split(separator: "-").compactMap { Int($0) }
        guard bits.count == 3, iso.count == 10 else { return nil }
        return calendar.date(from: DateComponents(year: bits[0], month: bits[1], day: bits[2]))
    }

    /// What is in the calendar now, as far as this needs to know it.
    struct Have: Equatable {
        /// Calendar's own id for it.
        let key: String
        let item: Item
    }

    struct Plan: Equatable {
        var add: [Item] = []
        /// Calendar's id, and what it should say now.
        var change: [Have] = []
        /// Calendar's ids.
        var remove: [String] = []
        var same = 0
    }

    /// What to do so the calendar says `want`: `have` is everything in it from today on, `known` the
    /// page's id for each one this put there (Calendar's id → the page's). Anything in the calendar
    /// that isn't wanted goes, whether or not it's known; nothing already right is touched; and an
    /// event that ended before `from` is never added.
    static func plan(want: [Item], have: [Have], known: [String: String], from: Date) -> Plan {
        var out = Plan()
        var byID: [String: Have] = [:]
        for h in have { if let id = known[h.key], byID[id] == nil { byID[id] = h } }
        var claimed = Set<String>()
        for w in want {
            if w.end < from { continue }
            if let h = byID[w.id] {
                claimed.insert(h.key)
                if same(h.item, w) { out.same += 1 } else { out.change.append(Have(key: h.key, item: w)) }
            } else {
                out.add.append(w)
            }
        }
        out.remove = have.map(\.key).filter { !claimed.contains($0) }
        return out
    }

    /// The same event, as Calendar keeps one: an all-day event is its day, whatever hour it ends.
    static func same(_ a: Item, _ b: Item) -> Bool {
        guard a.title == b.title, a.notes == b.notes, a.url == b.url, a.allDay == b.allDay, a.busy == b.busy,
              a.alarm == b.alarm, abs(a.start.timeIntervalSince(b.start)) < 1 else { return false }
        return a.allDay || abs(a.end.timeIntervalSince(b.end)) < 1
    }

    static func say(_ why: String) -> String {
        switch why {
        case "denied": return tr("Simeon isn't allowed in your calendar. Turn it on in System Settings, under Privacy & Security, Calendars.", "Simeon får inte använda din kalender. Slå på det i Systeminställningar, under Integritet och säkerhet, Kalendrar.", "Simeon mag niet in je agenda. Zet het aan in Systeeminstellingen, onder Privacy en beveiliging, Agenda's.")
        case "nocalendar": return tr("Couldn't make a calendar called Simeon in Calendar.", "Kunde inte skapa en kalender som heter Simeon i Kalender.", "Kon geen agenda met de naam Simeon maken in Agenda.")
        default: return tr("Calendar didn't take the changes: ", "Kalender tog inte emot ändringarna: ", "Agenda nam de wijzigingen niet aan: ") + why
        }
    }

    // MARK: - Calendar itself

    /// Settings → Your time's Keep it up to date in Calendar: macOS asked, here in the app, before it's turned on.
    func askAccess(_ done: @escaping (Bool) -> Void) { access(done) }

    private func access(_ done: @escaping (Bool) -> Void) {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: done(true)
        case .notDetermined: store.requestFullAccessToEvents { ok, _ in done(ok) }
        default: done(false)
        }
    }

    /// Make the Simeon calendar say `json`'s list. `done` gets what was done, or why it couldn't be.
    func sync(_ json: [String: Any], done: @escaping ([String: Any]?, String?) -> Void) {
        let want = Self.items(json)
        access { ok in
            guard ok else { done(nil, "denied"); return }
            self.queue.async {
                self.store.refreshSourcesIfNecessary()
                guard let cal = self.calendar(create: true) else { done(nil, "nocalendar"); return }
                let from = Calendar.current.startOfDay(for: Date())
                let to = Calendar.current.date(byAdding: .year, value: 3, to: from) ?? from
                let events = self.store.events(matching: self.store.predicateForEvents(withStart: from, end: to, calendars: [cal]))
                var byKey: [String: EKEvent] = [:]
                for e in events { if let k = e.eventIdentifier { byKey[k] = e } }
                let mine = UserDefaults.standard.dictionary(forKey: Self.eventsKey) as? [String: String] ?? [:]   // page id → key
                var known: [String: String] = [:]
                for (id, key) in mine { known[key] = id }
                let have = byKey.map { Have(key: $0.key, item: Self.item($0.value, id: known[$0.key] ?? "")) }
                let plan = Self.plan(want: want, have: have, known: known, from: from)
                var kept: [(String, EKEvent)] = []
                do {
                    for key in plan.remove { if let e = byKey[key] { try self.store.remove(e, span: .thisEvent, commit: false) } }
                    for h in plan.change {
                        guard let e = byKey[h.key] else { continue }
                        Self.fill(e, h.item)
                        try self.store.save(e, span: .thisEvent, commit: false)
                    }
                    for w in plan.add {
                        let e = EKEvent(eventStore: self.store)
                        e.calendar = cal
                        Self.fill(e, w)
                        try self.store.save(e, span: .thisEvent, commit: false)
                        kept.append((w.id, e))
                    }
                    try self.store.commit()
                } catch {
                    self.store.reset()
                    done(nil, error.localizedDescription)
                    return
                }
                // which of Calendar's events is which of the page's, for next time
                var next: [String: String] = [:]
                let removed = Set(plan.remove)
                for (id, key) in mine where byKey[key] != nil && !removed.contains(key) { next[id] = key }
                for (id, e) in kept { if let k = e.eventIdentifier { next[id] = k } }
                UserDefaults.standard.set(next, forKey: Self.eventsKey)
                Self.on = true
                done(["ok": true, "added": plan.add.count, "changed": plan.change.count, "removed": plan.remove.count,
                      "same": plan.same, "calendar": cal.title, "account": cal.source?.title ?? ""], nil)
            }
        }
    }

    /// The Simeon calendar goes from Calendar, with everything in it. Only the one this made.
    func remove(done: @escaping (String?) -> Void) {
        Self.on = false
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            UserDefaults.standard.removeObject(forKey: Self.calendarKey)
            UserDefaults.standard.removeObject(forKey: Self.eventsKey)
            done(nil)
            return
        }
        queue.async {
            if let cal = self.calendar(create: false) {
                do { try self.store.removeCalendar(cal, commit: true) } catch { done(error.localizedDescription); return }
            }
            UserDefaults.standard.removeObject(forKey: Self.calendarKey)
            UserDefaults.standard.removeObject(forKey: Self.eventsKey)
            done(nil)
        }
    }

    /// Which calendar to keep: the one this made before, by the identifier it kept, if it's still there and
    /// can be written to; else none (nil: make a new one). Never one found by its name: a calendar of the
    /// student's called Simeon is theirs, and everything in a calendar this keeps is replaced.
    static func pick(saved: String?, calendars: [(id: String, title: String, writable: Bool)]) -> String? {
        guard let saved, let c = calendars.first(where: { $0.id == saved }), c.writable else { return nil }
        return c.id
    }

    /// The calendar this keeps: the one it made before; else a new one, where the student's own new
    /// events go (so it reaches their phone), then iCloud, then on this Mac only.
    private func calendar(create: Bool) -> EKCalendar? {
        let all = store.calendars(for: .event)
        if let id = Self.pick(saved: UserDefaults.standard.string(forKey: Self.calendarKey),
                              calendars: all.map { ($0.calendarIdentifier, $0.title, $0.allowsContentModifications) }),
           let cal = store.calendar(withIdentifier: id) { return cal }
        guard create else { return nil }
        var sources: [EKSource] = []
        if let s = store.defaultCalendarForNewEvents?.source { sources.append(s) }
        sources += store.sources.filter { $0.sourceType == .calDAV && $0.title == "iCloud" }
        sources += store.sources.filter { $0.sourceType == .local }
        for source in sources {
            let cal = EKCalendar(for: .event, eventStore: store)
            cal.title = Self.name
            cal.source = source
            cal.cgColor = CGColor(red: 0.788, green: 0.392, blue: 0.259, alpha: 1)      // Simeon's orange
            if (try? store.saveCalendar(cal, commit: true)) != nil {
                UserDefaults.standard.set(cal.calendarIdentifier, forKey: Self.calendarKey)
                UserDefaults.standard.removeObject(forKey: Self.eventsKey)
                return cal
            }
        }
        return nil
    }

    private static func item(_ e: EKEvent, id: String) -> Item {
        let offset = e.alarms?.first?.relativeOffset ?? 0
        return Item(id: id, title: e.title ?? "", notes: e.notes ?? "", url: e.url, start: e.startDate, end: e.endDate,
                    allDay: e.isAllDay, busy: e.availability == .free ? false : e.availability == .notSupported ? !e.isAllDay : true, alarm: e.hasAlarms ? Int((-offset / 60).rounded()) : 0)
    }

    private static func fill(_ e: EKEvent, _ w: Item) {
        e.title = w.title
        e.notes = w.notes.isEmpty ? nil : w.notes
        e.url = w.url
        e.isAllDay = w.allDay
        e.startDate = w.start
        e.endDate = w.end
        e.availability = w.busy ? .busy : .free
        e.alarms = w.alarm > 0 ? [EKAlarm(relativeOffset: TimeInterval(-w.alarm * 60))] : nil
    }
}
