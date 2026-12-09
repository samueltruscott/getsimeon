import AppKit
import Foundation
import UserNotifications

/// Study reminders, sent for Simeon's page. The page works out every reminder, when and
/// what it says, and hands the finished list to AskServer's /reminders whenever it
/// changes; this turns them into macOS notifications. macOS delivers those itself, so
/// they arrive with the app shut. It keeps 64 waiting for an app at most, and the page
/// sends 60 at most.
///
/// Not tied to the main actor: the notification centre answers on its own queues, and
/// everything the window shows is set back on the main queue.
final class Reminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()

    @Published private(set) var waiting = 0
    @Published private(set) var next: Date?
    /// nil until macOS has been asked; false when notifications are off for Simeon.
    @Published private(set) var allowed: Bool?

    static let prefix = "simeon-remind-"
    private static let pageKey = "reminderPage"
    /// What `schedule` answers when macOS won't show Simeon's notifications. The page says it in the student's
    /// language (AskServer sends `why: "notifications"` with it).
    static var off: String { tr("Notifications are off for Simeon. Turn them on in System Settings, under Notifications.", "Notiser är avstängda för Simeon. Slå på dem i Systeminställningar, under Notiser.", "Meldingen staan uit voor Simeon. Zet ze aan in Systeeminstellingen, onder Meldingen.") }
    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    struct Item { let id: String; let at: Date; let title: String; let body: String; let plan: String }

    /// At launch, so pressing a reminder is heard here, even one that launched the app.
    func start() {
        center.delegate = self
        refresh()
    }

    static func items(_ json: [String: Any]) -> [Item] {
        let raw = json["list"] as? [[String: Any]] ?? []
        return raw.prefix(64).compactMap { r in
            guard let id = r["id"] as? String, let at = (r["at"] as? NSNumber)?.doubleValue,
                  let title = r["title"] as? String else { return nil }
            return Item(id: String(id.prefix(80)), at: Date(timeIntervalSince1970: at / 1000),
                        title: String(title.prefix(120)),
                        body: String((r["body"] as? String ?? "").prefix(400)),
                        plan: String((r["plan"] as? String ?? "").prefix(40)))
        }
    }

    /// Only Simeon's own pages: a local copy (no website has reminders to send).
    static func isSimeon(_ page: String) -> Bool {
        page.hasPrefix("file:///")
    }

    /// Everything waiting becomes this list. With `test`, the list is shown now and what
    /// was waiting stays. `done` gets nil, or why it couldn't.
    func schedule(_ json: [String: Any], test: Bool, done: @escaping (String?) -> Void) {
        let list = Self.items(json)
        let sound = json["sound"] as? Bool ?? true
        if let page = json["page"] as? String, Self.isSimeon(page) {
            UserDefaults.standard.set(page, forKey: Self.pageKey)
        }
        if list.isEmpty && !test {              // nothing to send: clear, and ask nothing
            clear { done(nil) }
            return
        }
        // macOS asks the student once; after that this just says what they chose
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async { self.allowed = ok }
            guard ok else {
                done(Self.off)
                return
            }
            self.center.getPendingNotificationRequests { waiting in
                // a reminder with the same id is replaced by adding it again; the rest go
                if !test {
                    let keep = Set(list.map { Self.prefix + $0.id })
                    let gone = waiting.map(\.identifier).filter { $0.hasPrefix(Self.prefix) && !keep.contains($0) }
                    self.center.removePendingNotificationRequests(withIdentifiers: gone)
                }
                let group = DispatchGroup()
                let failed = Failure()
                for item in list {
                    let content = UNMutableNotificationContent()
                    content.title = item.title
                    content.body = item.body
                    if sound { content.sound = .default }
                    content.userInfo = ["plan": item.plan]
                    var trigger: UNNotificationTrigger?
                    if !test {
                        guard item.at > Date() else { continue }
                        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                                                   from: item.at)
                        trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
                    }
                    let id = Self.prefix + (test ? "test-" : "") + item.id
                    group.enter()
                    self.center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { err in
                        if let err { failed.set(err.localizedDescription) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    self.refresh()
                    done(failed.why)
                }
            }
        }
    }

    /// The first thing to go wrong, from callbacks on any queue.
    private final class Failure: @unchecked Sendable {
        private let lock = NSLock()
        private var first: String?
        var why: String? { lock.lock(); defer { lock.unlock() }; return first }
        func set(_ s: String) { lock.lock(); if first == nil { first = s }; lock.unlock() }
    }

    /// macOS's own question, asked only once the student has said yes to Simeon's.
    func ask(_ done: @escaping @MainActor (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            Task { @MainActor in
                self.allowed = ok
                done(ok)
            }
        }
    }

    /// Every reminder waiting goes: the page sent none, or the app's switch went off.
    func clear(then: (() -> Void)? = nil) {
        center.getPendingNotificationRequests { waiting in
            let mine = waiting.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
            self.center.removePendingNotificationRequests(withIdentifiers: mine)
            DispatchQueue.main.async {
                self.waiting = 0
                self.next = nil
                then?()
            }
        }
    }

    func refresh() {
        center.getNotificationSettings { s in
            let ok: Bool? = s.authorizationStatus == .notDetermined ? nil
                : (s.authorizationStatus == .authorized || s.authorizationStatus == .provisional)
            DispatchQueue.main.async { self.allowed = ok }
        }
        center.getPendingNotificationRequests { waiting in
            let mine = waiting.filter { $0.identifier.hasPrefix(Self.prefix) }
            let dates = mine.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }
            DispatchQueue.main.async {
                self.waiting = mine.count
                self.next = dates.min()
            }
        }
    }

    /// System Settings, at Notifications, for when they were turned off.
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Simeon's page, the copy that set the reminders up: in Chrome when it's there. A reminder for one plan
    /// opens that plan's Today; one for several, the page as it was left.
    static func openPage(plan: String = "") {
        guard let s = UserDefaults.standard.string(forKey: pageKey), isSimeon(s), let url = URL(string: s) else { return }
        PageKey.open(pageURL(url, plan: plan))
    }

    /// The page at a plan's Today ("#/<plan>/dash"). Only a plan's id as Simeon writes them: anything else, the page alone.
    static func pageURL(_ page: URL, plan: String) -> URL {
        let safe = !plan.isEmpty && plan.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" || $0 == "_"
        }
        guard safe, var parts = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return page }
        parts.fragment = "/" + plan + "/dash"
        return parts.url ?? page
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// With the app in front, macOS would keep a reminder to itself: show it anyway.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// Pressing one opens Simeon.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier.hasPrefix(Self.prefix) {
            let plan = response.notification.request.content.userInfo["plan"] as? String ?? ""
            DispatchQueue.main.async { Self.openPage(plan: plan) }
        }
        completionHandler()
    }
}
