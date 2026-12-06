import AppKit

/// For the homepage's screenshots, and nothing else: with SIMEON_SHOTS set to a folder, a file
/// named `take` put in it writes the window's number to `<that folder>/<what the file says>.wid` (mac_shots.sh
/// photographs it from the screen, glass and all) and makes the window draw itself, at twice its size whatever the
/// screen's own scale, into `<what the file says>.png`, which has no glass. Without SIMEON_SHOTS it never starts.
enum ShotHook {
    /// For the homepage's screenshots only: SIMEON_SHOT_HOUR sets the hour Simeon greets by
    /// ("Good morning" at 9), so a screenshot taken at night doesn't say "Up late?".
    static var hour: Int? {
        let env = ProcessInfo.processInfo.environment
        guard env["SIMEON_SHOTS"] != nil, let h = env["SIMEON_SHOT_HOUR"].flatMap(Int.init), (0..<24).contains(h) else { return nil }
        return h
    }

    /// For screenshots only: SIMEON_SHOT_SCREEN opens the window on build (or building, one under way), update or cards, and
    /// SIMEON_SHOT_STEP the walk-through on that page.
    static var screen: String? { active ? ProcessInfo.processInfo.environment["SIMEON_SHOT_SCREEN"] : nil }
    static var step: Int? { active ? ProcessInfo.processInfo.environment["SIMEON_SHOT_STEP"].flatMap(Int.init) : nil }

    /// Taking screenshots: hover effects stay off, wherever the pointer happens to be.
    static var active: Bool { ProcessInfo.processInfo.environment["SIMEON_SHOTS"] != nil }

    static func start() {
        guard let dir = ProcessInfo.processInfo.environment["SIMEON_SHOTS"], !dir.isEmpty else { return }
        // the theme asked for (dark or light), here rather than by `defaults write`, which a copy just quit can overwrite
        if let t = ProcessInfo.processInfo.environment["SIMEON_SHOT_THEME"] { UserDefaults.standard.set(t, forKey: "appearance") }
        // in front, so its window buttons are in colour, as a window being used
        for t in [1.0, 3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                NSApp.activate(ignoringOtherApps: true)
                // at the window's own size (620 × 720), not one macOS restored from an earlier run: the shots stay one shape
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                    w.setContentSize(NSSize(width: 620, height: 720))
                    w.makeKeyAndOrderFront(nil)
                }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            Task { @MainActor in take(in: dir) }
        }
    }

    @MainActor private static func take(in dir: String) {
        let ask = URL(fileURLWithPath: dir).appendingPathComponent("take")
        guard let raw = try? String(contentsOf: ask, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: ask)
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"),
              let main = NSApp.windows.filter({ $0.isVisible }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }),
              case let win = main.attachedSheet ?? main,        // a sheet open on it: the sheet
              let view = win.contentView?.superview ?? win.contentView else { return }
        // the window's number, for mac_shots.sh to photograph it from the screen (`screencapture -l`): glass is drawn by
        // the window server, so a window drawing itself (below) leaves it out
        try? String(win.windowNumber).write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".wid"), atomically: true, encoding: .utf8)
        let b = view.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = b.size
        // the layers redrawn at twice the scale, then composited as the window server would
        guard let root = view.layer, let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        // every layer that draws itself, drawn again at twice the scale; and a capsule's corners
        // no rounder than half its height (the screen clamps them, a drawing doesn't), put back after
        var was: [(CALayer, CGFloat, CGFloat, CALayerCornerCurve)] = []
        func prepare(_ l: CALayer) {
            let cap = min(l.bounds.width, l.bounds.height) / 2
            let picture = l.contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID } ?? false
            let draws = l.delegate != nil && !picture
            if draws || l.cornerRadius >= cap * 0.98 {
                was.append((l, l.contentsScale, l.cornerRadius, l.cornerCurve))
                if l.cornerRadius >= cap * 0.98 { l.cornerRadius = cap; l.cornerCurve = .circular }
                if draws { l.contentsScale = 2; l.setNeedsDisplay() }
            }
            l.sublayers?.forEach(prepare)
        }
        prepare(root)
        CATransaction.flush()
        let cg = ctx.cgContext
        cg.setShouldSmoothFonts(false)
        root.render(in: cg)
        for (l, k, r, c) in was { l.cornerRadius = r; l.cornerCurve = c; if l.contentsScale != k { l.contentsScale = k; l.setNeedsDisplay() } }
        try? rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
