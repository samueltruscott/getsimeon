import AppKit
import Foundation
import WebKit
import EventKit

/// The home screen's summary (today.json), worked out by the study page itself when no tab of it has.
///
/// Only the page knows a day (`todaySummary` in build_app.py), and it sends its summary with each backup; so with no tab
/// open, a plan just built (here, in Windows' app or by Claude in a terminal), an update, or a new day never reached the
/// home screen. Now the app opens the page out of sight: in a WKWebView whose storage is thrown away after, the app's copy
/// of the progress (Backups) put in it before the page starts, and every request it would make failing at once
/// (`SUMMARY_ONLY` on the page). It hands back the summary once it has drawn, the app keeps it, and the view goes.
@MainActor
final class PageSummary: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = PageSummary()

    private var view: WKWebView?
    private var giveUp: DispatchWorkItem?
    private var tried = ""            // the page and day last worked out, so one that fails isn't tried again every minute
    private var again = false         // asked for again while one was running

    /// Why the summary is behind, or nil: there's none yet though there are plans, it came from a page older than the one
    /// on disk (a plan built or updated since: `built`, the page's PAGE_BUILT, in seconds), or it was worked out on another
    /// day. A pure function of what's on disk, for the tests.
    nonisolated static func behind(pageAt: Date?, summary: TodaySummary?, summaryAt: Date?, today: String, hasPlans: Bool) -> String? {
        guard let pageAt else { return nil }                          // no page, nothing to ask
        guard let s = summary else { return hasPlans ? "none" : nil }
        let built = s.built.map { Double($0) } ?? (summaryAt?.timeIntervalSince1970 ?? 0)
        if pageAt.timeIntervalSince1970 > built + 30 { return "page" }
        if s.date != today { return "day" }
        return nil
    }

    /// Looks, and works it out again if it's behind. Cheap when it isn't (two file dates), so it's asked often: on coming
    /// back to the app, every minute, after every job, and when a tab older than the page sends its summary.
    /// `force` works it out again even for a page and day already tried.
    func refresh(simeonRoot: String, backupsOn: Bool, force: Bool = false) {
        guard !simeonRoot.isEmpty else { return }
        let page = PageKey.studyPage(simeonRoot: simeonRoot)
        let pageAt = (try? FileManager.default.attributesOfItem(atPath: page.path))?[.modificationDate] as? Date
        let summaryAt = (try? FileManager.default.attributesOfItem(atPath: TodayStore.file.path))?[.modificationDate] as? Date
        let summary = TodayStore.load(), today = TodayStore.iso(Date())
        // with backups off the app has no progress of its own to show the page, only an old copy: then it only ever
        // fills in a home screen that has nothing yet
        if !backupsOn && summary != nil { return }
        guard force || Self.behind(pageAt: pageAt, summary: summary, summaryAt: summaryAt, today: today,
                                   hasPlans: ContentView.hasPlans(simeonRoot)) != nil else { return }
        let key = "\(pageAt?.timeIntervalSince1970 ?? 0)|\(today)"
        if view != nil { again = true; return }
        guard force || key != tried else { return }
        tried = key
        start(page: page)
    }

    private func start(page: URL) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()                    // nothing it stores outlives it
        let ucc = WKUserContentController()
        // the app's copy of the progress, there before the page reads its save; with none, the page starts empty
        var js = "window.__simeonSummaryOnly = true;\n"
        if let b = Backups.load(key: "simeon_v1"), (try? JSONSerialization.jsonObject(with: b.state)) is [String: Any],
           let state = String(data: b.state, encoding: .utf8) {
            js += "window.__simeonSummaryState = true;\ntry{ localStorage.setItem(\"simeon_v1\", JSON.stringify(\(state))); }catch(e){}\n"
        }
        // your time as the home screen's sliders last left it (TimeShare), for the page to take if it's newer than its own,
        // as a tab would from GET /time: so hours moved here reach the summary and the Simeon calendar with no tab open
        if let t = try? JSONSerialization.data(withJSONObject: TimeShare.current), let ts = String(data: t, encoding: .utf8) {
            js += "window.__simeonTimeShare = \(ts);\n"
        }
        // …and the exam season as it was last set up here (SeasonShare), taken if newer, as a tab would from GET /season
        if let t = try? JSONSerialization.data(withJSONObject: SeasonShare.current), let ss = String(data: t, encoding: .utf8) {
            js += "window.__simeonSeasonShare = \(ss);\n"
        }
        // …and the reminders' settings as Settings last left them (RemindShare), taken if newer, as a tab would from GET /remind
        if let t = try? JSONSerialization.data(withJSONObject: RemindShare.current), let rs = String(data: t, encoding: .utf8) {
            js += "window.__simeonRemindShare = \(rs);\n"
        }
        js += "window.__simeonCalendarOn = \(CalendarSync.on);\n"     // kept up to date, whichever browser turned it on
        ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(self, name: "simeonSummary")
        config.userContentController = ucc
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: config)
        v.navigationDelegate = self
        view = v
        v.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        let g = DispatchWorkItem { [weak self] in self?.finish() }   // a page that never answers
        giveUp = g
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: g)
    }

    nonisolated func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        let text = message.body as? String ?? ""
        Task { @MainActor in
            if let data = text.data(using: .utf8), !text.isEmpty,
               var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let cal = json.removeValue(forKey: "calendarSync") as? [String: Any]
                // study reminders worked out out of sight: scheduled as a tab's POST /reminders would be (never into today.json)
                if let rem = json.removeValue(forKey: "reminders") as? [String: Any] { Reminders.shared.schedule(rem, test: false) { _ in } }
                TodayStore.save(json)                                  // checked there that it reads as a summary
                if let cal { Self.calendar(cal) }
            }
            self.finish()
        }
    }

    /// Kept up to date in Calendar, with no tab open: the page's list, into the Simeon calendar, as a tab would send it to
    /// /calendar. Only once the student has let Simeon in (never asked from out of sight); nothing that's already right is
    /// touched (CalendarSync.plan), so doing it each time the page is worked out costs nothing.
    static func calendar(_ list: [String: Any]) {
        guard CalendarSync.on, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        CalendarSync.shared.sync(list) { _, _ in }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finish() }
    }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finish() }
    }

    private func finish() {
        giveUp?.cancel(); giveUp = nil
        guard let v = view else { return }
        v.stopLoading()
        v.configuration.userContentController.removeScriptMessageHandler(forName: "simeonSummary")
        v.navigationDelegate = nil
        view = nil
        if again {
            again = false
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.wanted, object: nil) }
        }
    }

    /// Asked for again: the home screen, which knows the Simeon folder, does it (TodayStore.behind).
    static let wanted = TodayStore.behind
}
