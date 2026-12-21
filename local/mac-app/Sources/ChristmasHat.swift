import AppKit

/// Christmas: from 1 to 31 December (src/simeon_hat.json), Simeon wears a Santa hat. His sprite picks the hatted frames
/// by itself (SimeonSprite.today); this puts the hat on his Dock icon while the app runs (the light or dark tile, as the
/// Mac's own appearance, the way the real icon follows it) and on the menu bar's Simeon, and takes both off again when
/// the day changes past the 31st. Finder and Launchpad keep the usual icon: only a running app's Dock tile can change.
@MainActor
enum ChristmasHat {
    private static var watching: [NSObjectProtocol] = []

    static func start() {
        refresh()
        guard watching.isEmpty else { return }
        watching.append(NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { refresh() }
        })
        watching.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { refresh() }
        })
    }

    static func refresh() {
        if SimeonSprite.hatOn() {
            // before macOS 26 the app's icon is the dark tile whatever the appearance (AppIcon.icns)
            var dark = true
            if #available(macOS 26, *) { dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }
            if let url = Bundle.main.url(forResource: dark ? "AppIcon-hat-dark" : "AppIcon-hat-light", withExtension: "png"),
               let img = NSImage(contentsOf: url) {
                NSApp.applicationIconImage = img
            }
        } else {
            NSApp.applicationIconImage = nil          // back to the app's own icon
        }
        StatusMenu.shared.refreshIcon()
    }
}
