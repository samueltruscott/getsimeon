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
/// there is nothing for a windowless app to be doing.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// (With miniSimeon on the side of the screen, the window doesn't close: it's tucked away, EdgeTab.swift.)
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Simeon opened again while his window is tucked away: it comes back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, EdgeTab.showMain() { return false }
        return true
    }

    /// miniSimeon on the side of the screen, and Simeon in the menu bar, if the student has them on.
    func applicationDidFinishLaunching(_ notification: Notification) { EdgeTab.shared.start(); StatusMenu.shared.start() }

    /// Before launch finishes, so a study reminder that was pressed to open the app is
    /// heard, and opens Simeon's page.
    func applicationWillFinishLaunching(_ notification: Notification) { EdgeTabPrefs.register(); Reminders.shared.start(); ShotHook.start() }

    /// The anonymous counts' "opened today" (Counts.swift), if the student said yes: sent at most
    /// once a day, however often he comes to the front.
    func applicationDidBecomeActive(_ notification: Notification) { Counts.opened() }
}
