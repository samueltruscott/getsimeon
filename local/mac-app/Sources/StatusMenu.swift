import AppKit

/// Simeon in the menu bar: his sprite, in the menu bar's own white (or black), and a menu of today and the
/// ways in. On unless it's turned off, in Settings → Home & miniSimeon. Like miniSimeon, while it's there,
/// closing Simeon's window keeps him running (EdgeWindowCloser).
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    static let shared = StatusMenu()
    static var on: Bool { UserDefaults.standard.bool(forKey: EdgeTabPrefs.menuBar) }

    private var item: NSStatusItem?
    private var watch: NSObjectProtocol?

    func start() {
        watch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { StatusMenu.shared.settingsChanged() }
        }
        settingsChanged()
    }

    private func settingsChanged() {
        if Self.on, item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            i.button?.image = Self.icon
            i.button?.toolTip = "Simeon"
            i.button?.setAccessibilityLabel("Simeon")
            let m = NSMenu()
            m.delegate = self
            i.menu = m
            item = i
        } else if !Self.on, let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
    }

    /// The icon for today: in December, in his Christmas hat (ChristmasHat.swift calls this when the day changes).
    func refreshIcon() { item?.button?.image = Self.icon }
    static var icon: NSImage { SimeonSprite.hatOn() ? hatIcon : plainIcon }
    private static let plainIcon = drawIcon(SimeonSprite.grids[.idleA] ?? [])
    private static let hatIcon = drawIcon(SimeonSprite.hatGrids[.idleA] ?? [])

    /// Simeon's still frame, facing right as everywhere in the app, as a template: the menu bar colours it.
    /// His fur is solid, his belly half there, his eye and nose cut out, so he still reads at 16 points;
    /// the hat's red solid, its white trim half there, like his belly.
    private static func drawIcon(_ rows: [String]) -> NSImage {
        let w = rows.first?.count ?? 0, h = rows.count, scale = 2
        let alpha: [Character: CGFloat] = ["B": 1, "D": 1, "L": 0.45, "M": 0.45, "H": 1, "h": 1, "F": 0.45, "f": 0.45]
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                guard let a = alpha[ch] else { continue }
                NSColor(white: 0, alpha: a).setFill()
                NSRect(x: (w - 1 - x) * scale, y: (h - 1 - y) * scale, width: scale, height: scale).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: w, height: h))
        img.addRepresentation(rep)
        img.isTemplate = true
        return img
    }

    // MARK: - the menu, made each time it opens, so today is today

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let today = TodayStore.load()
        let date = TodayStore.iso(Date())
        if let s = today {
            let n = EdgeTabLogic.doneCount(s, on: date)
            let line = s.plans.isEmpty ? tr("No plans yet.", "Inga planer än.", "Nog geen plannen.")
                : n.of == 0 ? tr("That's everything for today", "Det var allt för i dag", "Dat was alles voor vandaag")
                : tr("\(n.done) of \(n.of) done today", "\(n.done) av \(n.of) klara i dag", "\(n.done) van \(n.of) klaar vandaag")
            menu.addItem(heading(line))
            for p in EdgeTabLogic.plans(s, onlyLeft: false, on: date) {
                let day = s.day(p, on: date).day
                let title = p.finished ? p.name : tr("\(p.name) · day \(day)", "\(p.name) · dag \(day)", "\(p.name) · dag \(day)")
                add(menu, title, s.doneToday(p, on: date) ? "checkmark.circle" : "circle") {
                    SimeonPage.open(hash: "#/\(p.id)/day/\(day)")
                }
            }
            menu.addItem(.separator())
        }
        add(menu, tr("Open Simeon", "Öppna Simeon", "Open Simeon"), "book") { SimeonPage.open() }
        add(menu, tr("Ask Simeon…", "Fråga Simeon…", "Vraag het Simeon…"), "bubble.left") { Self.ask() }
        add(menu, tr("Simeon's window", "Simeons fönster", "Het venster van Simeon"), "macwindow") { EdgeTab.showMain() }
        menu.addItem(.separator())
        add(menu, tr("Build a study plan…", "Bygg en studieplan…", "Maak een studieplan…"), "plus.circle") { Self.inWindow(.build) }
        add(menu, tr("Update a plan…", "Uppdatera en plan…", "Een plan bijwerken…"), "arrow.triangle.2.circlepath") { Self.inWindow(.update) }
        add(menu, tr("Make flashcards…", "Gör flashcards…", "Flashcards maken…"), "rectangle.on.rectangle") { Self.inWindow(.cards) }
        menu.addItem(.separator())
        if EdgeTab.on {
            add(menu, tr("Hide miniSimeon", "Göm miniSimeon", "Verberg miniSimeon"), "sidebar.right") {
                UserDefaults.standard.set(false, forKey: EdgeTabPrefs.on)
            }
        } else {
            add(menu, tr("Show miniSimeon", "Visa miniSimeon", "Toon miniSimeon"), "sidebar.right") {
                UserDefaults.standard.set(true, forKey: EdgeTabPrefs.on)
            }
        }
        add(menu, tr("Settings…", "Inställningar…", "Instellingen…"), "gearshape") { MenuAction.settings.post() }
        add(menu, tr("Report a bug…", "Rapportera ett fel…", "Een bug melden…"), "ladybug") { Links.open(Links.bug()) }
        menu.addItem(.separator())
        add(menu, tr("Quit Simeon", "Avsluta Simeon", "Stop Simeon"), "power") { NSApp.terminate(nil) }
    }

    /// Ask Simeon: in miniSimeon's card when it's on (the chat bar, ready to type), else on the home screen.
    /// Once the menu has gone, so the card isn't opened while the menu still has the keyboard.
    private static func ask() {
        guard EdgeTab.on else { EdgeTab.showMain(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            EdgeTab.shared.open()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { EdgeTab.shared.startAsking() }
        }
    }

    /// One of the window's own screens: the window in front, then the screen.
    private static func inWindow(_ a: MenuAction) {
        NSApp.activate(ignoringOtherApps: true)
        EdgeTab.showMain()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { a.post() }
    }

    private func heading(_ t: String) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func add(_ menu: NSMenu, _ title: String, _ symbol: String, _ run: @escaping @MainActor () -> Void) {
        let i = NSMenuItem(title: title, action: #selector(Act.go(_:)), keyEquivalent: "")
        let act = Act(run)
        i.target = act
        i.representedObject = act       // the item keeps its action alive
        i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(i)
    }

    private final class Act: NSObject {
        let run: @MainActor () -> Void
        init(_ run: @escaping @MainActor () -> Void) { self.run = run }
        @objc func go(_ sender: Any?) { MainActor.assumeIsolated { run() } }
    }
}
