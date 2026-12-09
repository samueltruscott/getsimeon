// In your calendar, the Mac app's half: the list the page sends, checked, and the plan that makes the Simeon
// calendar say exactly that list. Calendar itself is never opened: this is the arithmetic only.
import Foundation

var passes = 0, fails = 0
func ok(_ label: String, _ c: Bool, _ detail: String = "") {
    if c { passes += 1 } else { fails += 1 }
    print("  \(c ? "PASS" : "FAIL")  \(label)\(detail.isEmpty ? "" : "  → " + detail)")
}
print("In your calendar (the Mac app):")

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))! }
func ms(_ d: Date) -> Double { d.timeIntervalSince1970 * 1000 }
func block(_ id: String, _ title: String, _ s: Date, _ e: Date, alarm: Int = 0) -> [String: Any] {
    ["id": id, "title": title, "notes": "Focus", "url": "file:///Users/me/Simeon/Simeon.html#/x/day/1", "start": ms(s), "end": ms(e), "allDay": false, "busy": true, "alarm": alarm]
}
let today = at(2026, 11, 12)
let list: [[String: Any]] = [
    block("simeon-a-time-2026-11-12", "Macro · Day 1", at(2026, 11, 12, 18), at(2026, 11, 12, 19, 20)),
    block("simeon-b-time-2026-11-12", "Finance · Day 1", at(2026, 11, 12, 19, 20), at(2026, 11, 12, 20)),
    block("simeon-a-time-2026-11-13", "Macro · Day 2", at(2026, 11, 13, 18), at(2026, 11, 13, 19), alarm: 15),
    ["id": "simeon-a-exam", "title": "Exam: Macro", "date": "2026-12-01", "allDay": true, "busy": false, "alarm": 0, "url": ""],
]
let want = CalendarSync.items(["events": list], calendar: cal)
ok("the page's list is read: blocks at their times, an exam as its day", want.count == 4 && want[0].start == at(2026, 11, 12, 18) && want[0].end == at(2026, 11, 12, 19, 20)
   && want[3].allDay && want[3].start == at(2026, 12, 1) && !want[3].busy && want[2].alarm == 15)
ok("a link is only ever back to Simeon's own page", want[0].url?.scheme == "file"
   && CalendarSync.items(["events": [block("x", "X", at(2026, 11, 12, 18), at(2026, 11, 12, 19)).merging(["url": "http://evil.example/"]) { _, b in b }]], calendar: cal)[0].url == nil)
let bad: [[String: Any]] = [
    ["id": "", "title": "No id", "start": ms(today), "end": ms(today) + 1000],
    ["id": "t", "title": "", "start": ms(today), "end": ms(today) + 1000],
    block("backwards", "Ends first", at(2026, 11, 12, 19), at(2026, 11, 12, 18)),
    block("week", "A week long", at(2026, 11, 12), at(2026, 11, 19)),
    ["id": "noday", "title": "No date", "allDay": true, "date": "tomorrow"],
    block("simeon-a-time-2026-11-12", "Twice", at(2026, 11, 12, 18), at(2026, 11, 12, 19)),
    block("simeon-a-time-2026-11-12", "Twice", at(2026, 11, 12, 18), at(2026, 11, 12, 19)),
]
ok("one with no id, no title, a time that makes no sense, or the same id twice is left out", CalendarSync.items(["events": bad], calendar: cal).map(\.id) == ["simeon-a-time-2026-11-12"])
ok("never more than a season's worth", CalendarSync.items(["events": (0..<2000).map { block("e\($0)", "E", at(2026, 11, 12, 18), at(2026, 11, 12, 19)) }], calendar: cal).count == CalendarSync.most)

// an empty calendar: everything is added
var p = CalendarSync.plan(want: want, have: [], known: [:], from: today)
ok("an empty calendar: every event added, nothing else", p.add == want && p.change.isEmpty && p.remove.isEmpty)

// the calendar as that left it: Calendar's own ids k0…k3
var have = want.enumerated().map { CalendarSync.Have(key: "k\($0.offset)", item: $0.element) }
var known = Dictionary(uniqueKeysWithValues: want.enumerated().map { ("k\($0.offset)", $0.element.id) })
p = CalendarSync.plan(want: want, have: have, known: known, from: today)
ok("the same list again: nothing is touched", p.add.isEmpty && p.change.isEmpty && p.remove.isEmpty && p.same == 4)

// Calendar gives an all-day event back ending at the day's last second: still the same event
have[3] = CalendarSync.Have(key: "k3", item: CalendarSync.Item(id: "", title: "Exam: Macro", notes: "", url: nil, start: at(2026, 12, 1), end: at(2026, 12, 1, 23, 59), allDay: true, busy: false, alarm: 0))
ok("an all-day event is its day, whatever hour Calendar says it ends", CalendarSync.plan(want: want, have: have, known: known, from: today).change.isEmpty)

// the plan changes: one block longer, one date gone, one new, the exam moved
var next = want
next[0] = CalendarSync.items(["events": [block("simeon-a-time-2026-11-12", "Macro · Day 1", at(2026, 11, 12, 18), at(2026, 11, 12, 19, 45))]], calendar: cal)[0]
next.remove(at: 2)
next.append(CalendarSync.items(["events": [block("simeon-a-time-2026-11-14", "Macro · Day 2", at(2026, 11, 14, 18), at(2026, 11, 14, 19))]], calendar: cal)[0])
next[2] = CalendarSync.items(["events": [["id": "simeon-a-exam", "title": "Exam: Macro", "date": "2026-11-28", "allDay": true, "busy": false, "alarm": 0]]], calendar: cal)[0]
p = CalendarSync.plan(want: next, have: have, known: known, from: today)
ok("the plan changes: the changed block and the moved exam are changed where they are", Set(p.change.map(\.key)) == ["k0", "k3"] && p.change.first { $0.key == "k0" }?.item.end == at(2026, 11, 12, 19, 45))
ok("…the block no longer in the plan is removed, so nothing stale is left", p.remove == ["k2"])
ok("…the new one is added, and the one that didn't change is left alone", p.add.map(\.id) == ["simeon-a-time-2026-11-14"] && p.same == 1)

// something in the calendar Simeon made that it didn't put there (an event the student added to it)
let stray = CalendarSync.Have(key: "old", item: CalendarSync.Item(id: "", title: "Macro · Day 1", notes: "", url: nil, start: at(2026, 11, 12, 18), end: at(2026, 11, 12, 19, 22), allDay: false, busy: true, alarm: 0))
p = CalendarSync.plan(want: want, have: have + [stray], known: known, from: today)
ok("anything else in the calendar Simeon made goes: nothing there twice", p.remove == ["old"] && p.add.isEmpty)
// what this knows about was lost: the calendar is rebuilt, nothing doubled
p = CalendarSync.plan(want: want, have: have, known: [:], from: today)
ok("its notes lost: everything there is replaced, nothing doubled", p.add.count == 4 && Set(p.remove) == ["k0", "k1", "k2", "k3"])
// yesterday's block is never added
let past = CalendarSync.items(["events": [block("simeon-a-time-2026-11-11", "Yesterday", at(2026, 11, 11, 18), at(2026, 11, 11, 19))]], calendar: cal)
ok("a block already past is never added", CalendarSync.plan(want: past + want, have: [], known: [:], from: today).add == want)
// nothing wanted: the season is over
p = CalendarSync.plan(want: [], have: have, known: known, from: today)
ok("an empty list clears what's ahead", p.remove.count == 4 && p.add.isEmpty)

// which calendar: only the one Simeon made, by the identifier it kept (H-1)
let theirs = (id: "theirs", title: "Simeon", writable: true), made = (id: "made", title: "Simeon", writable: true)
ok("a calendar of the student's that's only called Simeon is never taken: a new one is made",
   CalendarSync.pick(saved: nil, calendars: [theirs]) == nil)
ok("…the one Simeon made is kept, by its identifier, even beside another called Simeon",
   CalendarSync.pick(saved: "made", calendars: [theirs, made]) == "made")
ok("…and if that one is gone or can't be written to, a new one is made, still not theirs",
   CalendarSync.pick(saved: "made", calendars: [theirs]) == nil
   && CalendarSync.pick(saved: "made", calendars: [theirs, (id: "made", title: "Simeon", writable: false)]) == nil)

forgetOwnDefaults()
print("\n\(passes) checks passed, \(fails) failed.")
exit(fails == 0 ? 0 : 1)

// UserDefaults.standard, which the app's code uses, is this binary's own settings domain: forgotten, so no
// ~/Library/Preferences/<name>.plist is left behind (run.plist and harness.plist were, before the binaries had these names)
func forgetOwnDefaults() {
    let me = ProcessInfo.processInfo.processName
    UserDefaults.standard.removePersistentDomain(forName: me)
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(me).plist")
}
