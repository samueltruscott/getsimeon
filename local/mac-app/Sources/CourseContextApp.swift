import SwiftUI

@main
struct CourseContextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Lang.key) private var language = "auto"     // the menus, redrawn in the new language

    var body: some Scene {
        // A Window, not a WindowGroup. Simeon is one window, and a WindowGroup will make
        // as many as it is asked for: launched by the simeon://build link on Simeon's
        // page, it opened one window for the launch and a second for the link, stacked
        // 29px apart so they looked like one — and closing it left the other behind.
        // A Window scene is unique; links are delivered to it, and it is opened if shut.
        Window("Simeon", id: "main") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 620, height: 720)
        .commands { SimeonCommands() }
    }
}

/// Closing the window quits. It used to leave the app running with nothing in it — and
/// opening the app again only re-activated that empty app, so it looked as if it would
/// not open at all until it was quit from the menu bar. Everything the app does — a
/// build, Ask Simeon's listener — lives in the window's state and goes when it goes, so
/// there is nothing for a windowless app to be doing. While a job runs, the window is only
/// put out of sight (EdgeWindowCloser), since it "runs in the background", and quitting asks first.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// (With miniSimeon on the side of the screen, the window doesn't close: it's tucked away, EdgeTab.swift.)
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !BuildRunner.anyRunning }

    /// Quitting while a job runs (⌘Q, the menu bar's Quit, miniSimeon's): asked first, and if so the job is paused,
    /// its checkpoint kept, before Simeon goes, so Continue carries on from the last step it finished. Before, it quit
    /// at once and left the assistant running on its own, unwatched (review X1-6, F-3).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard BuildRunner.anyRunning else { return .terminateNow }
        EdgeTab.showMain()
        let a = NSAlert()
        a.messageText = tr("Simeon is still working", "Simeon jobbar fortfarande", "Simeon is nog bezig")
        a.informativeText = tr("Quit now and it's paused: everything so far is kept, and it carries on from the last step it finished when you continue it.",
                               "Avsluta nu så pausas den: allt hittills sparas, och den fortsätter från det senaste steget den blev klar med när du fortsätter.",
                               "Stop je nu, dan wordt het gepauzeerd: alles tot nu toe blijft bewaard, en het gaat verder vanaf de laatste stap die klaar was als je verdergaat.")
        a.addButton(withTitle: tr("Pause and quit", "Pausa och avsluta", "Pauzeren en stoppen"))
        a.addButton(withTitle: tr("Keep working", "Fortsätt jobba", "Doorwerken"))
        guard a.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        BuildRunner.pauseAll()
        // its end is heard (the checkpoint saved as paused) before Simeon goes; at most a few seconds
        let until = Date().addingTimeInterval(6)
        func wait() {
            if !BuildRunner.anyRunning || Date() > until { sender.reply(toApplicationShouldTerminate: true) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: wait) }
        }
        DispatchQueue.main.async(execute: wait)
        return .terminateLater
    }

    /// Simeon opened again while his window is tucked away: it comes back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, EdgeTab.showMain() { return false }
        return true
    }

    /// miniSimeon on the side of the screen, and Simeon in the menu bar, if the student has them on.
    func applicationDidFinishLaunching(_ notification: Notification) {
        EdgeTab.shared.start(); StatusMenu.shared.start()
        ChristmasHat.start()          // his Santa hat on the Dock icon and in the menu bar, 1 to 31 December
        // a job the last Simeon left running when it went (a crash): stopped, before Continue can start it again beside itself
        DispatchQueue.global(qos: .utility).async { LeftOverJobs.stopAll() }
    }

    /// Before launch finishes, so a study reminder that was pressed to open the app is
    /// heard, and opens Simeon's page.
    func applicationWillFinishLaunching(_ notification: Notification) { EdgeTabPrefs.register(); Reminders.shared.start(); ShotHook.start() }

    /// The anonymous counts' "opened today" (Counts.swift), if the student said yes: sent at most
    /// once a day, however often he comes to the front.
    func applicationDidBecomeActive(_ notification: Notification) { Counts.opened() }
}
