import AppKit
import Combine
import SwiftUI

/// Simeon's study page, from anywhere in the app: in Chrome when it's there (the extension that exports a course
/// from Canvas is a Chrome extension). `hash`: a place in it, "#/<plan>/dash".
enum SimeonPage {
    static func open(root: String = About.simeonRoot, hash: String? = nil) {
        var page = PageKey.studyPage(simeonRoot: root)
        if let hash, let u = URL(string: page.absoluteString + hash) { page = u }
        PageKey.open(page)
    }
}

/// miniSimeon, on the side of your screen: a small tab on the edge of the screen, over every app and Space, with Simeon
/// in it. A click springs it open into a card of today (the hello, your goal, a row per plan, one click into any of
/// them); a click outside, Escape or the tab's › puts it away. It is dragged anywhere and snaps to the nearer edge.
/// Off until the student turns it on (Settings → Appearance), where everything about it is chosen (EdgeTabPrefs).
///
/// The open is smooth because the window never animates: it grows at once, clear, to the card's size, and only the
/// shape inside it springs from the tab to the card; shut again, the window goes back to the tab's size, so it never
/// covers clicks meant for the app behind it.
///
/// While it's on, closing Simeon's window only tucks it away (EdgeWindowCloser), with no Dock icon, so the window's
/// state — the listener the study page sends its progress to — carries on and the tab stays up to date.
@MainActor
final class EdgeTab {
    static let shared = EdgeTab()
    static var on: Bool { UserDefaults.standard.bool(forKey: EdgeTabPrefs.on) }

    let model = EdgeTabModel()
    private var panel: EdgePanel?
    private var monitors: [Any] = []
    private var subs = Set<AnyCancellable>()
    private var signature = ""
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?
    private var hoverWork: DispatchWorkItem?
    private var peekTimer: Timer?
    private var openedByHover = false
    private var d: UserDefaults { .standard }

    func start() {
        EdgeTabPrefs.register()
        let nc = NotificationCenter.default
        nc.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.settingsChanged() }.store(in: &subs)
        nc.publisher(for: TodayStore.changed).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }.store(in: &subs)
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.settingsChanged(force: true) }.store(in: &subs)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }.store(in: &subs)
        // a new day, and the afternoon's peek
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.reload(); self?.checkNudge() }.store(in: &subs)
        // an occasional blink, as on the home screen
        Timer.publish(every: 4.5, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.blink() }.store(in: &subs)
        settingsChanged(force: true)
        // for screenshots only (ShotHook): SIMEON_SHOT_SCREEN=edge opens the card a moment after launch
        if ShotHook.screen == "edge" { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.open() } }
    }

    // MARK: - settings

    private var placing: String {
        [EdgeTabPrefs.on, EdgeTabPrefs.side, EdgeTabPrefs.place, EdgeTabPrefs.screen, EdgeTabPrefs.size, EdgeTabPrefs.fullScreen]
            .map { "\(d.object(forKey: $0) ?? "")" }.joined(separator: "|")
    }

    /// Settings → Appearance's Light, Dark or Auto, as the window has it.
    private static var appearance: NSAppearance? {
        switch UserDefaults.standard.string(forKey: "appearance") {
        case "light": return NSAppearance(named: .aqua)
        case "dark", "midnight": return NSAppearance(named: .darkAqua)
        default: return nil
        }
    }

    private func settingsChanged(force: Bool = false) {
        panel?.appearance = Self.appearance
        let s = placing
        guard force || s != signature else { return }
        signature = s
        if Self.on { show() } else { hide() }
    }

    private func show() {
        let p = panel ?? makePanel()
        panel = p
        p.collectionBehavior = d.bool(forKey: EdgeTabPrefs.fullScreen)
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if model.open { closeNow() }
        reload()
        placeShut()
        p.orderFrontRegardless()
    }

    /// Closed, not only hidden: a window left about would keep the app from quitting when its own window closes.
    private func hide() {
        removeMonitors()
        closeNow()
        panel?.close()
        panel = nil
    }

    private func makePanel() -> EdgePanel {
        let p = EdgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false                 // drawn in SwiftUI, so it follows the shape
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.appearance = Self.appearance
        p.onCancel = { [weak self] in
            guard let self else { return }
            if self.model.asking { self.stopAsking() } else { self.close() }
        }
        let host = EdgeHost(rootView: EdgeTabView(model: model, tab: self))
        host.sizingOptions = []             // the window's size is ours, not SwiftUI's
        p.contentView = host
        return p
    }

    // MARK: - where it goes

    static func number(_ s: NSScreen) -> Int {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }

    private var screen: NSScreen? {
        let id = d.integer(forKey: EdgeTabPrefs.screen)
        return NSScreen.screens.first { Self.number($0) == id } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func geometry(cardHeight: CGFloat? = nil) -> EdgeTabLogic.Geometry? {
        guard let screen else { return nil }
        var size = EdgeTabLogic.size(d.string(forKey: EdgeTabPrefs.size) ?? "m")
        if let h = cardHeight {
            size = .init(tab: size.tab, card: CGSize(width: size.card.width, height: min(size.card.height, h)), pixel: size.pixel)
        }
        return .init(visible: screen.visibleFrame, right: d.string(forKey: EdgeTabPrefs.side) != "left",
                     place: CGFloat(d.double(forKey: EdgeTabPrefs.place)), size: size)
    }

    /// The card's height for what it shows today.
    private var cardHeight: CGFloat {
        if model.asking { return .greatestFiniteMagnitude }     // a chat has all the size's height
        let rows = model.today.map { EdgeTabLogic.plans($0, onlyLeft: d.bool(forKey: EdgeTabPrefs.onlyLeft), on: model.date).count } ?? 0
        return EdgeTabLogic.cardHeight(rows: rows, goal: d.bool(forKey: EdgeTabPrefs.goal) && model.today?.goal != nil,
                                       plans: d.bool(forKey: EdgeTabPrefs.plans), buttons: d.bool(forKey: EdgeTabPrefs.buttons))
    }

    private func setRects(_ g: EdgeTabLogic.Geometry, window: CGRect) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            model.right = g.right
            model.size = g.size
            model.tabRect = EdgeTabLogic.Geometry.local(g.tab, in: window)
            model.cardRect = EdgeTabLogic.Geometry.local(g.card, in: window)
        }
    }

    /// The window, `frame`, with the shapes in it already where they'll be: no frame shows them anywhere else.
    private func setFrame(_ frame: CGRect, _ g: EdgeTabLogic.Geometry) {
        guard let p = panel else { return }
        p.disableScreenUpdatesUntilFlush()
        setRects(g, window: frame)
        p.setFrame(frame, display: true)
        p.contentView?.layoutSubtreeIfNeeded()
    }

    private func placeShut() {
        guard let g = geometry() else { return }
        setFrame(g.window(around: g.tab), g)
    }

    // MARK: - open and shut

    static func spring(_ motion: String?) -> Animation {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .easeInOut(duration: 0.18) }
        return motion == "smooth" ? .spring(response: 0.4, dampingFraction: 1) : .spring(response: 0.46, dampingFraction: 0.78)
    }

    func open(byHover: Bool = false) {
        guard panel != nil, !model.open, !model.dragging else { return }
        openedByHover = byHover
        hoverWork?.cancel()
        reload()
        guard let g = geometry(cardHeight: cardHeight) else { return }
        setFrame(g.window(around: g.card.union(g.tab)), g)
        installMonitors()
        panel?.makeKey()                    // for Escape; a non-activating panel leaves the app you're in in front
        let a = Self.spring(d.string(forKey: EdgeTabPrefs.motion))
        DispatchQueue.main.async { withAnimation(a) { self.model.open = true } }
    }

    func close() {
        guard model.open else { return }
        removeMonitors()
        hoverWork?.cancel()
        let a: Animation = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.15)
            : .spring(response: 0.32, dampingFraction: 0.95)
        withAnimation(a) { model.open = false } completion: { [weak self] in self?.shrinkIfShut() }
    }

    private func closeNow() {
        removeMonitors()
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { model.open = false }
    }

    /// Back to the tab's size once the card has folded away, and the keyboard back to the app you were in.
    private func shrinkIfShut() {
        guard !model.open, !model.dragging, let p = panel else { return }
        model.asking = false
        model.turns = []
        placeShut()
        if p.isKeyWindow { p.orderOut(nil); p.orderFrontRegardless() }
    }

    private func installMonitors() {
        removeMonitors()
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            MainActor.assumeIsolated { if let self, e.window !== self.panel { self.close() } }
            return e
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: - the pointer

    func hover(_ inside: Bool) {
        model.hovering = inside
        hoverWork?.cancel()
        guard d.bool(forKey: EdgeTabPrefs.hover), !model.dragging else { return }
        if inside && !model.open {
            let w = DispatchWorkItem { [weak self] in if self?.model.hovering == true { self?.open(byHover: true) } }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
    }

    /// The pointer leaving a card the pointer opened: it goes, unless the pointer comes back.
    func cardHover(_ inside: Bool) {
        guard openedByHover, model.open, !model.asking else { return }
        hoverWork?.cancel()
        if !inside {
            let w = DispatchWorkItem { [weak self] in self?.close() }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
        }
    }

    /// A press on the tab: a click opens it; moved more than a few points, it's a drag, and the tab follows.
    func dragChanged() {
        guard let p = panel, !model.open else { return }
        let m = NSEvent.mouseLocation
        guard let s = dragStart else { dragStart = (m, p.frame.origin); return }
        let dx = m.x - s.mouse.x, dy = m.y - s.mouse.y
        if !model.dragging {
            guard hypot(dx, dy) >= 4 else { return }
            hoverWork?.cancel()
            withAnimation(.easeOut(duration: 0.15)) { model.dragging = true }
        }
        p.setFrameOrigin(CGPoint(x: s.origin.x + dx, y: s.origin.y + dy))
    }

    func dragEnded() {
        defer { dragStart = nil }
        guard model.dragging, let p = panel else {
            if !model.open { open() }
            return
        }
        let mid = CGPoint(x: p.frame.minX + model.tabRect.midX, y: p.frame.maxY - model.tabRect.midY)
        let scr = NSScreen.screens.first { $0.frame.contains(mid) } ?? screen
        guard let scr else { return }
        let snap = EdgeTabLogic.snap(mid, in: scr.visibleFrame)
        d.set(snap.right ? "right" : "left", forKey: EdgeTabPrefs.side)
        d.set(Double(snap.place), forKey: EdgeTabPrefs.place)
        d.set(Self.number(scr), forKey: EdgeTabPrefs.screen)
        signature = placing                 // placed here, not by settingsChanged
        guard let g = geometry() else { return }
        let frame = g.window(around: g.tab)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            p.animator().setFrame(frame, display: true)
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            model.dragging = false
            model.right = g.right
            model.tabRect = EdgeTabLogic.Geometry.local(g.tab, in: frame)
        }
    }

    func moveSide() {
        d.set(d.string(forKey: EdgeTabPrefs.side) == "left" ? "right" : "left", forKey: EdgeTabPrefs.side)
    }

    // MARK: - what it shows

    func reload() {
        let date = TodayStore.iso(Date())
        let today = TodayStore.load()
        if today != model.today { model.today = today }
        if date != model.date { model.date = date }
    }

    private func blink() {
        guard panel != nil, !model.peek else { return }
        model.blink = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.model.blink = false }
    }

    /// Once in the afternoon, with nothing studied yet: the tab slides out a little and Simeon runs on the spot.
    private func checkNudge() {
        guard panel != nil, d.bool(forKey: EdgeTabPrefs.nudge), !model.open, !model.peek else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        guard EdgeTabLogic.nudgeDue(model.today, on: model.date, hour: hour, nudged: d.string(forKey: EdgeTabPrefs.nudged)) else { return }
        d.set(model.date, forKey: EdgeTabPrefs.nudged)
        peek()
    }

    func peek() {
        let a = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? Animation.easeInOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.6)
        withAnimation(a) { model.peek = true }
        var n = 0
        peekTimer?.invalidate()
        peekTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                n += 1
                self.model.runFrame = n
                if n >= 40 {
                    t.invalidate()
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { self.model.peek = false }
                }
            }
        }
    }

    // MARK: - what it opens

    func openPlan(_ p: TodaySummary.Plan) {
        let day = model.today?.day(p, on: model.date).day ?? 1
        SimeonPage.open(hash: "#/\(p.id)/day/\(day)")
        close()
    }

    func openPage(_ hash: String? = nil) {
        SimeonPage.open(hash: hash)
        close()
    }

    // MARK: - Ask Simeon, in the card

    /// The buttons become a chat bar, and the card grows to the size's full height for the answers.
    func startAsking() {
        hoverWork?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { model.asking = true }
        refit()
    }

    /// Back to the buttons; the chat so far goes.
    func stopAsking() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { model.asking = false; model.turns = [] }
        refit()
    }

    /// Asked with what Simeon's window knows (HomeChat.ask): answered at once when it's plain, otherwise by
    /// Claude Code or Codex, the turn filled in when it comes.
    func ask(_ q: String) {
        let t = HomeChat.ask(q, plans: HomeChat.plans, earlier: model.turns, bin: HomeChat.bin, who: HomeChat.who) { [weak self] done in
            guard let self, let i = self.model.turns.firstIndex(where: { $0.id == done.id }) else { return }
            self.model.turns[i] = done
        }
        withAnimation(.easeOut(duration: 0.2)) { model.turns.append(t) }
    }

    /// An answer's button: done by Simeon's window, and the card put away.
    func go(_ g: HomeChat.Go) {
        NotificationCenter.default.post(name: HomeChat.go, object: g)
        close()
    }

    /// The open card to its height for what it shows now, moving from where it was.
    private func refit() {
        guard model.open, let p = panel, let g = geometry(cardHeight: cardHeight) else { return }
        let was = p.frame
        let r = model.cardRect
        let old = CGRect(x: was.minX + r.minX, y: was.maxY - r.maxY, width: r.width, height: r.height)
        let frame = g.window(around: g.card.union(g.tab)).union(was)
        p.disableScreenUpdatesUntilFlush()
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            model.tabRect = EdgeTabLogic.Geometry.local(g.tab, in: frame)
            model.cardRect = EdgeTabLogic.Geometry.local(old, in: frame)
        }
        p.setFrame(frame, display: true)
        p.contentView?.layoutSubtreeIfNeeded()
        withAnimation(Self.spring(d.string(forKey: EdgeTabPrefs.motion))) {
            model.cardRect = EdgeTabLogic.Geometry.local(g.card, in: frame)
        }
    }

    func openSettings() {
        close()
        Self.showMain()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MenuAction.miniSimeon.post() }
    }

    func hideTab() {
        close()
        Self.showMain()                     // so the app isn't left running with nothing to show
        d.set(false, forKey: EdgeTabPrefs.on)
    }

    // MARK: - Simeon's window

    private(set) static weak var mainWindow: NSWindow?
    private static var closers: [ObjectIdentifier: EdgeWindowCloser] = [:]
    private static var keyWatch: [ObjectIdentifier: NSObjectProtocol] = [:]

    /// Simeon's window, as it comes up: its close button and ⌘W go through EdgeWindowCloser, and shown again
    /// it brings back the Dock icon that tucking it away took.
    static func adopt(_ w: NSWindow) {
        guard !(w is EdgePanel), w.canBecomeMain else { return }
        mainWindow = w
        let id = ObjectIdentifier(w)
        if !(w.delegate is EdgeWindowCloser) {
            let c = EdgeWindowCloser(w.delegate)
            closers[id] = c
            w.delegate = c
        }
        if keyWatch[id] == nil {
            keyWatch[id] = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { _ in
                if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
            }
        }
    }

    /// Closed with the tab on: out of sight, and out of the Dock, still running.
    static func tuckAway(_ w: NSWindow) {
        w.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        NSApp.deactivate()
    }

    /// Simeon's window in front, wherever it was: tucked away, minimised or behind. False when there's none.
    @discardableResult
    static func showMain() -> Bool {
        guard let w = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !($0 is EdgePanel) }) else { return false }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}

/// The tab's first press counts, though its window isn't the active one: without this, macOS spends that press on activating the window.
final class EdgeHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The tab's window: it floats, never takes the app's focus, and hears Escape.
final class EdgePanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Stands in front of the window's own delegate (SwiftUI's), passing everything on, so that while the tab is on,
/// closing Simeon's window tucks it away instead.
final class EdgeWindowCloser: NSObject, NSWindowDelegate {
    weak var original: NSWindowDelegate?
    init(_ original: NSWindowDelegate?) { self.original = original }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if MainActor.assumeIsolated({ EdgeTab.on || StatusMenu.on }) {
            MainActor.assumeIsolated { EdgeTab.tuckAway(sender) }
            return false
        }
        // a job running: the screen says it runs in the background, so closing the window only puts it out of sight
        // (the Dock icon brings it back), rather than quitting and stopping the job (review X1-6)
        if BuildRunner.anyRunning { sender.orderOut(nil); return false }
        return original?.windowShouldClose?(sender) ?? true
    }

    override func responds(to s: Selector!) -> Bool { super.responds(to: s) || (original?.responds(to: s) ?? false) }
    override func forwardingTarget(for s: Selector!) -> Any? { original?.responds(to: s) == true ? original : nil }
}

/// Put behind ContentView: hands its window to EdgeTab.adopt.
struct EdgeTabWindowHook: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Hook() }
    func updateNSView(_ v: NSView, context: Context) { (v as? Hook)?.attach() }

    final class Hook: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach() }
        func attach() { if let w = window { MainActor.assumeIsolated { EdgeTab.adopt(w) } } }
    }
}

@MainActor
final class EdgeTabModel: ObservableObject {
    @Published var today: TodaySummary? = TodayStore.load()
    @Published var date = TodayStore.iso(Date())
    @Published var open = false
    @Published var hovering = false
    @Published var dragging = false
    @Published var blink = false
    @Published var peek = false
    @Published var runFrame = 0
    @Published var right = true
    @Published var size = EdgeTabLogic.size("m")
    @Published var tabRect = CGRect.zero     // in the window, from its top left
    @Published var cardRect = CGRect.zero
    @Published var asking = false            // the buttons turned into a chat bar (EdgeCard.chatBar)
    @Published var turns: [HomeChat.Turn] = []
}

// MARK: - how it looks

/// The tab's colours, for each of EdgeTabLogic.colours. `ring` is today's ring and the dot; `edge` a hairline round the
/// shape, for the light ones and Auto, so they don't melt into a light screen.
struct EdgeColours {
    let bg: Color, text: Color, secondary: Color, track: Color, hover: Color, ring: Color, edge: Bool

    private static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(nsColor: NSColor(srgbRed: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                               blue: Double(v & 0xFF) / 255, alpha: a))
    }

    static func of(_ key: String) -> EdgeColours {
        switch key {
        case "black":      // pitch black
            return .init(bg: hex(0x000000), text: hex(0xF5F2EA), secondary: hex(0x9A968E), track: hex(0xFFFFFF, 0.16),
                         hover: hex(0xFFFFFF, 0.08), ring: Theme.accent, edge: false)
        case "white":      // pure white
            return .init(bg: hex(0xFFFFFF), text: hex(0x1F1E1D), secondary: hex(0x6B675F), track: hex(0x000000, 0.09),
                         hover: hex(0x000000, 0.05), ring: Theme.accent, edge: true)
        case "offwhite":   // Light's own background
            return .init(bg: hex(0xFAF9F5), text: hex(0x1F1E1D), secondary: hex(0x6B675F), track: hex(0x000000, 0.09),
                         hover: hex(0x000000, 0.05), ring: Theme.accent, edge: true)
        case "grey":       // Dark's panel
            return .init(bg: hex(0x30302E), text: hex(0xFAF9F5), secondary: hex(0xB0ADA4), track: hex(0xFFFFFF, 0.14),
                         hover: hex(0xFFFFFF, 0.07), ring: Theme.accent, edge: false)
        default:
            if let t = Theme.accents[key] {
                return .init(bg: hex(t.fillLight), text: .white, secondary: hex(0xFFFFFF, 0.8), track: hex(0xFFFFFF, 0.25),
                             hover: hex(0xFFFFFF, 0.12), ring: .white, edge: false)
            }
            return .init(bg: Theme.card, text: Theme.text, secondary: Theme.secondary, track: Theme.cardStroke,
                         hover: Theme.accentSoft, ring: Theme.accent, edge: true)
        }
    }

    /// A swatch for Settings.
    static func swatch(_ key: String) -> Color { key == "auto" ? Theme.card : of(key).bg }
}

/// The tab's shape: rounded on the side away from the screen's edge, square against it; dragged, rounded all round.
struct EdgeShape: Shape {
    var radius: CGFloat
    var right: Bool
    var loose: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, loose ? 1 : 0) }
        set { radius = newValue.first; loose = newValue.second > 0.5 }
    }

    func path(in r: CGRect) -> Path {
        let inner = radius, outer = loose ? radius : 0
        return UnevenRoundedRectangle(topLeadingRadius: right ? inner : outer, bottomLeadingRadius: right ? inner : outer,
                                      bottomTrailingRadius: right ? outer : inner, topTrailingRadius: right ? outer : inner,
                                      style: .continuous).path(in: r)
    }
}

/// What the shut tab shows besides Simeon: his ring, the questions left, or the days to the exam; and the dot.
struct EdgeTabFace: View {
    let summary: TodaySummary?
    let date: String
    let shows: String
    let dot: Bool
    let colours: EdgeColours
    let size: CGSize
    let right: Bool

    var body: some View {
        ZStack {
            switch shows {
            case "ring":
                let p = summary.map { EdgeTabLogic.progress($0, on: date) } ?? 0
                let d = min(size.width, size.height) - 10
                Circle().stroke(colours.track, lineWidth: 3).frame(width: d, height: d)
                Circle().trim(from: 0, to: p).stroke(colours.ring, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: d, height: d)
            case "left":
                let n = summary.map { EdgeTabLogic.left($0, on: date) } ?? 0
                if n == 0 && summary != nil {
                    Image(systemName: "checkmark").font(.system(size: size.height * 0.3, weight: .semibold)).foregroundStyle(colours.text)
                } else {
                    number(summary == nil ? "–" : "\(n)", tr("to do", "kvar", "te doen"))
                }
            case "exam":
                if let n = summary.flatMap({ EdgeTabLogic.examIn($0, on: date) }) {
                    number("\(n)", n == 1 ? tr("day", "dag", "dag") : tr("days", "dagar", "dagen"))
                } else {
                    number("–", "")
                }
            default:
                EmptyView()
            }
            if dot && EdgeTabLogic.dot(summary, on: date) {
                // just under Simeon's feet, inside his ring when it's there: part of the tab, not hanging off it
                let ring = min(size.width, size.height) - 10
                Circle().fill(colours.ring).frame(width: 5, height: 5)
                    .position(x: size.width / 2, y: size.height / 2 + (shows == "ring" ? ring / 2 - 7 : size.height * 0.3))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func number(_ n: String, _ caption: String) -> some View {
        VStack(spacing: 0) {
            Text(n).font(Theme.font(size.height * 0.32, .medium)).foregroundStyle(colours.text).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1)
            if !caption.isEmpty {
                Text(caption).font(Theme.font(max(8.5, size.height * 0.15))).foregroundStyle(colours.secondary).lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 4)
    }

    /// Whether Simeon is on the tab, shut.
    static func simeonShows(_ shows: String) -> Bool { shows == "simeon" || shows == "ring" }
}

struct EdgeTabView: View {
    @ObservedObject var model: EdgeTabModel
    let tab: EdgeTab

    @AppStorage(EdgeTabPrefs.colour) private var colour = "black"
    @AppStorage(EdgeTabPrefs.shows) private var shows = "ring"
    @AppStorage(EdgeTabPrefs.dot) private var dot = false
    @AppStorage(EdgeTabPrefs.opacity) private var opacity = 1.0
    @AppStorage("appearance") private var appearance = "auto"   // redrawn when it changes
    @AppStorage("accent") private var accent = "orange"
    @State private var pressed = false

    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var c: EdgeColours { .of(colour) }
    private var open: Bool { model.open }
    private var tabRadius: CGFloat { model.tabRect.height / 2 }

    /// The shape, wherever it is now: the tab (out a little on hover, more for a peek), or the card.
    private var shape: CGRect {
        if open && !still { return model.cardRect }
        var r = model.tabRect
        let push: CGFloat = model.peek ? 10 : (model.hovering && !model.dragging ? 4 : 0)
        r.size.width += push
        if model.right { r.origin.x -= push }
        return r
    }

    private var spritePixel: CGFloat { model.size.pixel }
    private var spriteSize: CGSize {
        CGSize(width: CGFloat(SimeonSprite.pixelsWide) * spritePixel, height: CGFloat(SimeonSprite.pixelsTall) * spritePixel)
    }
    private var cardSpriteScale: CGFloat { 1.5 }
    private var spriteSpot: CGPoint {
        if open {
            return CGPoint(x: model.cardRect.minX + 18 + spriteSize.width * cardSpriteScale / 2,
                           y: model.cardRect.minY + 20 + spriteSize.height * cardSpriteScale / 2)
        }
        return CGPoint(x: shape.midX, y: shape.midY + (shows == "ring" ? 1 : 0))
    }
    private var spriteScale: CGFloat { open ? cardSpriteScale : (shows == "ring" ? 0.78 : 1) }
    private var spriteFrame: SimeonFrame {
        if model.peek { return .run(model.runFrame) }
        return model.blink ? .idleB : .idleA
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if still {
                surface(model.tabRect, radius: tabRadius).opacity(open ? 0 : 1)
                surface(model.cardRect, radius: 18).opacity(open ? 1 : 0)
            } else {
                surface(shape, radius: open ? 18 : tabRadius)
            }
            EdgeCard(model: model, tab: tab, colours: c, spriteRoom: spriteSize.width * cardSpriteScale)
                .frame(width: model.cardRect.width, height: model.cardRect.height)
                .position(x: model.cardRect.midX, y: model.cardRect.midY)
                .opacity(open ? 1 : 0)
                .mask { EdgeShape(radius: 18, right: model.right, loose: false)
                    .frame(width: (still ? model.cardRect : shape).width, height: (still ? model.cardRect : shape).height)
                    .position(x: (still ? model.cardRect : shape).midX, y: (still ? model.cardRect : shape).midY) }
                .allowsHitTesting(open)
                .onHover { tab.cardHover($0) }
            EdgeTabFace(summary: model.today, date: model.date, shows: shows, dot: dot, colours: c, size: shape.size, right: model.right)
                .position(x: shape.midX, y: shape.midY)
                .opacity(open ? 0 : 1)
                .allowsHitTesting(false)
            SimeonSprite(pixel: spritePixel, frame: spriteFrame, facingRight: open || !model.right)
                .scaleEffect(spriteScale)
                .position(spriteSpot)
                .opacity(open || EdgeTabFace.simeonShows(shows) ? 1 : 0)
                .transaction { if still { $0.animation = nil } }
                .allowsHitTesting(false)
            if !open {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: shape.width, height: shape.height)
                    .position(x: shape.midX, y: shape.midY)
                    .onHover { tab.hover($0) }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !pressed { withAnimation(.easeOut(duration: 0.1)) { pressed = true } }; tab.dragChanged() }
                        .onEnded { _ in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { pressed = false }; tab.dragEnded() })
                    .help(tooltip)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Simeon"))
                    .accessibilityValue(Text(tooltip))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tab.open() }
            }
        }
        .scaleEffect(pressed && !open && !model.dragging ? 0.94 : 1, anchor: model.right ? .trailing : .leading)
        .opacity(open || model.hovering || model.dragging || model.peek ? 1 : max(0.35, min(1, opacity)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func surface(_ r: CGRect, radius: CGFloat) -> some View {
        EdgeShape(radius: radius, right: model.right, loose: model.dragging)
            .fill(c.bg)
            .overlay(EdgeShape(radius: radius, right: model.right, loose: model.dragging).stroke(c.track, lineWidth: c.edge ? 0.5 : 0))
            .shadow(color: .black.opacity(open ? 0.22 : 0.16), radius: open ? 12 : 5, x: 0, y: open ? 4 : 2)
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
    }

    private var tooltip: String {
        guard let s = model.today else { return tr("Open Simeon once, and today shows here", "Öppna Simeon en gång, så syns dagen här", "Open Simeon één keer, dan staat vandaag hier") }
        let n = EdgeTabLogic.doneCount(s, on: model.date)
        if n.of == 0 { return tr("That's everything for today", "Det var allt för i dag", "Dat was alles voor vandaag") }
        return tr("\(n.done) of \(n.of) done today", "\(n.done) av \(n.of) klara i dag", "\(n.done) van \(n.of) klaar vandaag")
    }
}

/// The open card: the hello, your goal, a row per plan, and the buttons. Each part rises in a moment after the last.
struct EdgeCard: View {
    @ObservedObject var model: EdgeTabModel
    let tab: EdgeTab
    let colours: EdgeColours
    let spriteRoom: CGFloat

    @AppStorage(EdgeTabPrefs.hello) private var hello = true
    @AppStorage(EdgeTabPrefs.goal) private var goal = true
    @AppStorage(EdgeTabPrefs.plans) private var plans = true
    @AppStorage(EdgeTabPrefs.onlyLeft) private var onlyLeft = false
    @AppStorage(EdgeTabPrefs.countdown) private var countdown = true
    @AppStorage(EdgeTabPrefs.bars) private var bars = true
    @AppStorage(EdgeTabPrefs.buttons) private var buttons = true
    @AppStorage(EdgeTabPrefs.side) private var side = "right"
    @Namespace private var morph
    @FocusState private var typing: Bool
    @State private var question = ""

    private var s: TodaySummary? { model.today }
    private var rows: [TodaySummary.Plan] { s.map { EdgeTabLogic.plans($0, onlyLeft: onlyLeft, on: model.date) } ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.rise(model.open, 0)
            if goal, let g = s?.goal, model.turns.isEmpty { goalRow(g).rise(model.open, 1) }
            if !model.turns.isEmpty {
                conversation
            } else if plans {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        if s == nil {
                            note(tr("Open your study plans once, and today's work shows here.",
                                    "Öppna dina studieplaner en gång, så syns dagens arbete här.",
                                    "Open je studieplannen één keer, dan staat het werk van vandaag hier."))
                        } else if rows.isEmpty {
                            note(onlyLeft ? tr("Nothing left for today.", "Inget kvar för i dag.", "Niets meer voor vandaag.")
                                 : tr("No plans yet.", "Inga planer än.", "Nog geen plannen."))
                        }
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, p in
                            EdgeRow(plan: p, summary: s!, date: model.date, colours: colours, countdown: countdown, bars: bars) { tab.openPlan(p) }
                                .rise(model.open, 2 + i)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Spacer(minLength: 0)
            }
            if model.asking { chatBar } else if buttons { buttonRow.rise(model.open, 2 + rows.count) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Color.clear.frame(width: spriteRoom, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(hello ? Profile.hello(name: Profile.name, hour: Calendar.current.component(.hour, from: Date())) : "Simeon")
                    .font(Theme.font(15, .medium)).foregroundStyle(colours.text).lineLimit(1).minimumScaleFactor(0.8)
                if hello, let line = subline {
                    Text(line).font(Theme.font(11.5)).foregroundStyle(colours.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
            Button { tab.close() } label: {
                Image(systemName: side == "left" ? "chevron.left" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(colours.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Put it away", "Lägg undan", "Wegleggen"))
        }
        .padding(.leading, 6)
        .frame(height: 50)
        .padding(.bottom, 4)
    }

    private var subline: String? {
        guard let s else { return nil }
        var parts: [String] = []
        let streak = Profile.streak(s.dates, today: model.date, rule: s.rule).days
        if streak > 1 { parts.append(tr("\(streak) days in a row", "\(streak) dagar i rad", "\(streak) dagen op rij")) }
        let n = EdgeTabLogic.doneCount(s, on: model.date)
        if n.of > 0 { parts.append(tr("\(n.done) of \(n.of) done today", "\(n.done) av \(n.of) klara i dag", "\(n.done) van \(n.of) klaar vandaag")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func goalRow(_ g: TodaySummary.Goal) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(colours.track, lineWidth: 5)
                let total = Double(max(g.goal, g.done, 1))
                ForEach(Array(g.parts.enumerated()), id: \.offset) { i, part in
                    let from = Double(g.parts.prefix(i).reduce(0) { $0 + $1.m }) / total
                    Circle().trim(from: min(1, from), to: min(1, from + Double(part.m) / total))
                        .stroke(Color(hex: part.colour) ?? Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.goal == 0 ? tr("A day off", "En ledig dag", "Een vrije dag") : tr("\(Self.hm(g.done)) of \(Self.hm(g.goal))", "\(Self.hm(g.done)) av \(Self.hm(g.goal))", "\(Self.hm(g.done)) van \(Self.hm(g.goal))"))
                    .font(Theme.font(13)).foregroundStyle(colours.text)
                Text(tr("Your time today", "Din tid i dag", "Je tijd vandaag")).font(Theme.font(11.5)).foregroundStyle(colours.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 58)
        .padding(.bottom, 6)
    }

    static func hm(_ m: Int) -> String {
        m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)") : "\(m) min"
    }

    private func note(_ t: String) -> some View {
        Text(t).font(Theme.font(12)).foregroundStyle(colours.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            EdgePill(title: tr("Open Simeon", "Öppna Simeon", "Open Simeon"), colours: colours) { tab.openPage() }
            EdgePill(title: tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon"), colours: colours, morph: (morph, "ask")) {
                tab.startAsking()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { typing = true }
            }
            ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(colours.track, lineWidth: 1)
            Menu {
                Button(tr("Simeon's window", "Simeons fönster", "Het venster van Simeon")) { tab.close(); EdgeTab.showMain() }
                Button(tr("Settings for miniSimeon…", "Inställningar för miniSimeon…", "Instellingen voor miniSimeon…")) { tab.openSettings() }
                Button(side == "left" ? tr("Move to the right", "Flytta till höger", "Naar rechts") : tr("Move to the left", "Flytta till vänster", "Naar links")) { tab.close(); tab.moveSide() }
                Button(tr("Hide miniSimeon", "Göm miniSimeon", "Verberg miniSimeon")) { tab.hideTab() }
                Divider()
                Button(tr("Quit Simeon", "Avsluta Simeon", "Stop Simeon")) { NSApp.terminate(nil) }
            } label: {
                Image(nsImage: moreDots)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()            // a borderless menu keeps its label at the leading edge of any frame: centred by the ZStack
            }
            .frame(width: 34, height: 32)
            .contentShape(Rectangle())
            .help(tr("More", "Mer", "Meer"))
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
    }

    /// ⋯ as a picture in the card's colour, nearly the button's size (the menu adds 6 points): AppKit draws a menu's label, and on macOS 27 a symbol there comes out blank.
    private var moreDots: NSImage {
        let dot = NSColor(colours.text)
        return NSImage(size: NSSize(width: 28, height: 26), flipped: false) { rect in
            dot.setFill()
            for x in [-5.0, 0, 5] {
                NSBezierPath(ovalIn: NSRect(x: rect.midX + x - 1.25, y: rect.midY - 1.25, width: 2.5, height: 2.5)).fill()
            }
            return true
        }
    }
}

extension EdgeCard {
    /// Ask Simeon, in the card: what was asked and Simeon's answers, newest at the bottom.
    var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.turns) { t in
                        HStack {
                            Spacer(minLength: 40)
                            Text(t.question).font(Theme.font(12.5)).foregroundStyle(colours.text)
                                .padding(.vertical, 6).padding(.horizontal, 10)
                                .background(colours.hover, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 7) {
                            if t.waiting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text(tr("Simeon is thinking…", "Simeon tänker…", "Simeon denkt na…")).font(Theme.font(12)).foregroundStyle(colours.secondary)
                                }
                            } else {
                                Text(t.answer).font(Theme.font(12.5)).foregroundStyle(t.failed ? Theme.warn : colours.text)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                ForEach(Array(t.links.enumerated()), id: \.offset) { _, g in
                                    EdgePill(title: g.label(plans: HomeChat.plans), colours: colours) { tab.go(g) }
                                }
                            }
                        }
                        .padding(.horizontal, 4)
                        .id(t.id)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .onChange(of: model.turns) { _, turns in
                if let last = turns.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
    }

    /// The buttons, turned into a line to type in: Return asks, × goes back to the buttons.
    var chatBar: some View {
        let empty = question.trimmingCharacters(in: .whitespaces).count < 2
        let busy = model.turns.contains(where: \.waiting)
        return HStack(spacing: 6) {
            TextField("", text: $question, prompt: Text(tr("What do you want to do today?", "Vad vill du göra i dag?", "Wat wil je vandaag doen?"))
                .foregroundStyle(colours.secondary))
                .textFieldStyle(.plain)
                .font(Theme.font(12.5))
                .foregroundStyle(colours.text)
                .focused($typing)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 18))
                    .foregroundStyle(empty || busy ? colours.track : colours.ring)
            }
            .buttonStyle(.plain)
            .disabled(empty || busy)
            .help(tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon"))
            Button { question = ""; tab.stopAsking() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(colours.secondary)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Back to the buttons", "Tillbaka till knapparna", "Terug naar de knoppen"))
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(height: 32)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(colours.track, lineWidth: 1)
                .matchedGeometryEffect(id: "ask", in: morph)
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
        .onAppear { typing = true }
    }

    private func send() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, !model.turns.contains(where: \.waiting) else { return }
        question = ""
        tab.ask(q)
    }
}

private struct Rise: ViewModifier {
    let on: Bool
    let i: Int
    func body(content: Content) -> some View {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || still ? 0 : 8)
            .blur(radius: on || still ? 0 : 3)
            .animation(on ? .spring(response: 0.38, dampingFraction: 0.9).delay(still ? 0 : 0.1 + Double(min(i, 8)) * 0.035)
                       : .easeOut(duration: 0.1), value: on)
    }
}

private extension View {
    func rise(_ on: Bool, _ i: Int) -> some View { modifier(Rise(on: on, i: i)) }
}

struct EdgeRow: View {
    let plan: TodaySummary.Plan
    let summary: TodaySummary
    let date: String
    let colours: EdgeColours
    let countdown: Bool
    let bars: Bool
    let open: () -> Void
    @State private var hovering = false

    private var day: TodaySummary.Day { summary.day(plan, on: date) }
    private var done: Bool { summary.doneToday(plan, on: date) }
    private var marked: Int { date == summary.date ? day.done : 0 }
    private var colour: Color { Color(hex: plan.colour) ?? Theme.accent }
    private var progress: Double { done ? 1 : day.total > 0 ? Double(marked) / Double(day.total) : 0 }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: done ? "checkmark" : TodayStrip.symbol(plan.icon))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(colour, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(plan.name).font(Theme.font(13, .medium)).foregroundStyle(colours.text).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(right).font(Theme.font(11.5)).foregroundStyle(colours.secondary).monospacedDigit()
                    }
                    Text(line).font(Theme.font(11.5)).foregroundStyle(colours.secondary).lineLimit(1)
                    if bars {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(colours.track)
                                Capsule().fill(colour).frame(width: geo.size.width * progress)
                            }
                        }
                        .frame(height: 3)
                        .padding(.top, 2)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(hovering ? colours.hover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tr("Open today's work", "Öppna dagens arbete", "Open het werk van vandaag"))
    }

    private var right: String {
        if plan.finished { return tr("All done", "Allt klart", "Alles klaar") }
        if done { return tr("Done", "Klar", "Klaar") }
        return day.total > 0 ? "\(marked)/\(day.total)" : ""
    }

    private var line: String {
        if plan.finished { return tr("Every day done", "Alla dagar klara", "Alle dagen klaar") }
        let cd = countdown ? TodayStrip.countdown(plan.exam).map { " · " + $0 } ?? "" : ""
        return TodayStrip.unit(plan.unit) + " \(day.day)" + cd
    }
}

struct EdgePill: View {
    let title: String
    let colours: EdgeColours
    var morph: (Namespace.ID, String)? = nil        // its outline grows into what shares the id (Ask Simeon's chat bar)
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.font(12, .medium)).foregroundStyle(colours.text).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(hovering ? colours.hover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background {
                    let edge = RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(colours.track, lineWidth: 1)
                    if let (ns, id) = morph { edge.matchedGeometryEffect(id: id, in: ns) } else { edge }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Settings → Home & miniSimeon

/// Everything about miniSimeon, in Settings → Home & miniSimeon: whether it's there, its colour, size and side, what's on it,
/// what the card shows, how it opens, and when it's there. (Opening Simeon at login is under General: LoginItemSetting.)
struct EdgeTabSettings: View {
    @AppStorage(EdgeTabPrefs.on) private var on = false
    @AppStorage(EdgeTabPrefs.colour) private var colour = "black"
    @AppStorage(EdgeTabPrefs.size) private var size = "m"
    @AppStorage(EdgeTabPrefs.side) private var side = "right"
    @AppStorage(EdgeTabPrefs.shows) private var shows = "ring"
    @AppStorage(EdgeTabPrefs.dot) private var dot = false
    @AppStorage(EdgeTabPrefs.opacity) private var opacity = 1.0
    @AppStorage(EdgeTabPrefs.hover) private var hover = false
    @AppStorage(EdgeTabPrefs.motion) private var motion = "bouncy"
    @AppStorage(EdgeTabPrefs.hello) private var hello = true
    @AppStorage(EdgeTabPrefs.goal) private var goal = true
    @AppStorage(EdgeTabPrefs.plans) private var plans = true
    @AppStorage(EdgeTabPrefs.onlyLeft) private var onlyLeft = false
    @AppStorage(EdgeTabPrefs.countdown) private var countdown = true
    @AppStorage(EdgeTabPrefs.bars) private var bars = true
    @AppStorage(EdgeTabPrefs.buttons) private var buttons = true
    @AppStorage(EdgeTabPrefs.fullScreen) private var fullScreen = false
    @AppStorage(EdgeTabPrefs.nudge) private var nudge = false
    @AppStorage(EdgeTabPrefs.menuBar) private var menuBar = true
    @State private var moreColours = EdgeTabLogic.moreColours.contains(UserDefaults.standard.string(forKey: EdgeTabPrefs.colour) ?? "")   // open when one of them is chosen

    private let today = TodayStore.load()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
                SettingsCard {
                    SettingLine(tr("miniSimeon", "miniSimeon", "miniSimeon"),
                                info: tr("A small tab on the edge of your screen, over every app. Click it for today: your goal and each plan, one click from its day. Drag it anywhere along either edge. With it on, closing Simeon's window keeps him running, as miniSimeon.",
                                         "En liten flik vid kanten av skärmen, över alla appar. Klicka på den för dagen: ditt mål och varje plan, ett klick från sin dag. Dra den var som helst längs någon av kanterna. När den är på fortsätter Simeon att köra, som miniSimeon, när du stänger hans fönster.",
                                         "Een klein tabje aan de rand van je scherm, boven elke app. Klik erop voor vandaag: je doel en elk plan, één klik van zijn dag. Sleep het waar je wilt langs een van de randen. Staat het aan, dan blijft Simeon draaien, als miniSimeon, als je zijn venster sluit.")) {
                        SettingSwitch(on: $on)
                    }
                    .settingSpot("mini")
                    SettingLine(tr("Simeon in the menu bar", "Simeon i menyraden", "Simeon in de menubalk"),
                                info: tr("His sprite at the top of your screen: today's plans, Ask Simeon and the rest, a click away. With it on, closing Simeon's window keeps him running there.",
                                         "Hans figur högst upp på skärmen: dagens planer, Fråga Simeon och resten, ett klick bort. När den är på fortsätter Simeon att köra där när du stänger hans fönster.",
                                         "Zijn figuurtje bovenaan je scherm: de plannen van vandaag, Vraag het Simeon en de rest, één klik weg. Staat het aan, dan blijft Simeon daar draaien als je zijn venster sluit.")) {
                        SettingSwitch(on: $menuBar)
                    }
                    .settingSpot("menubar")
                }
            if on {
                HStack { Spacer(); preview; Spacer() }.transition(.opacity)
                choices.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: on)
    }

    /// The tab as it will look, shut.
    private var preview: some View {
        let sz = EdgeTabLogic.size(size)
        let c = EdgeColours.of(colour)
        let right = side != "left"
        return ZStack(alignment: right ? .trailing : .leading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.bg)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
            ZStack {
                EdgeShape(radius: sz.tab.height / 2, right: right, loose: false).fill(c.bg)
                    .overlay(EdgeShape(radius: sz.tab.height / 2, right: right, loose: false).stroke(c.track, lineWidth: c.edge ? 0.5 : 0))
                    .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                EdgeTabFace(summary: today, date: TodayStore.iso(Date()), shows: shows, dot: dot, colours: c, size: sz.tab, right: right)
                if EdgeTabFace.simeonShows(shows) {
                    SimeonSprite(pixel: sz.pixel, frame: .idleA, facingRight: !right).scaleEffect(shows == "ring" ? 0.78 : 1)
                }
            }
            .frame(width: sz.tab.width, height: sz.tab.height)
            .opacity(on ? 1 : 0.4)
        }
        .frame(width: 120, height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private func caption(_ t: String) -> some View {
        Text(t).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
    }

    private func swatch(_ k: String, _ names: [String: String]) -> some View {
        Button { colour = k } label: {
            Circle().fill(EdgeColours.swatch(k))
                .overlay(Circle().stroke(Theme.cardStroke, lineWidth: EdgeColours.of(k).edge || k == "black" ? 1 : 0))
                .overlay(k == "auto" ? Image(systemName: "circle.lefthalf.filled").font(.system(size: 11)).foregroundStyle(Theme.secondary) : nil)
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(colour == k ? Theme.text : .clear, lineWidth: 2).padding(-3))
        }
        .buttonStyle(.plain).help(names[k] ?? k)
    }

    private func check(_ t: String, _ b: Binding<Bool>, info: String? = nil) -> some View {
        SettingLine(t, info: info) { SettingSwitch(on: b) }
    }

    private var choices: some View {
        let names: [String: String] = [
            "auto": tr("Auto: Simeon's own, light or dark", "Auto: Simeons egen, ljus eller mörk", "Auto: die van Simeon, licht of donker"),
            "black": tr("Pitch black", "Kolsvart", "Pikzwart"), "white": tr("White", "Vit", "Wit"),
            "offwhite": tr("Off white", "Benvit", "Gebroken wit"), "grey": tr("Dark grey", "Mörkgrå", "Donkergrijs"),
            "orange": tr("Simeon orange", "Simeon-orange", "Simeon-oranje"), "blue": tr("Blue", "Blå", "Blauw"),
            "green": tr("Green", "Grön", "Groen"), "purple": tr("Purple", "Lila", "Paars"),
            "pink": tr("Pink", "Rosa", "Roze"), "graphite": tr("Graphite", "Grafit", "Grafiet")]
        return VStack(alignment: .leading, spacing: 14) {
            SettingsCard(title: tr("How it looks", "Hur den ser ut", "Hoe het eruitziet")) {
                VStack(alignment: .leading, spacing: 8) {
                    SettingLine(tr("Colour", "Färg", "Kleur"))
                    HStack(spacing: 9) {
                        ForEach(EdgeTabLogic.mainColours, id: \.self) { k in swatch(k, names) }
                        if moreColours {
                            ForEach(EdgeTabLogic.moreColours, id: \.self) { k in
                                swatch(k, names).transition(.move(edge: .leading).combined(with: .opacity).combined(with: .scale(scale: 0.6)))
                            }
                        }
                        Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { moreColours.toggle() } } label: {
                            HStack(spacing: 4) {
                                if !moreColours { Text(tr("More", "Fler", "Meer")).font(Theme.font(11.5, .medium)) }
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                                    .rotationEffect(.degrees(moreColours ? 180 : 0))
                            }
                            .foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 9).frame(height: 24)
                            .background(Capsule().stroke(Theme.cardStroke, lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(moreColours ? tr("Fewer colours", "Färre färger", "Minder kleuren") : tr("More colours", "Fler färger", "Meer kleuren"))
                    }
                    .padding(.leading, 3)
                }
                .settingSpot("minilook")
                SettingLine(tr("Size", "Storlek", "Grootte")) {
                    Picker("", selection: $size) {
                        Text(tr("Small", "Liten", "Klein")).tag("s"); Text(tr("Medium", "Mellan", "Middel")).tag("m"); Text(tr("Large", "Stor", "Groot")).tag("l")
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SettingLine(tr("Side", "Sida", "Kant")) {
                    Picker("", selection: $side) {
                        Text(tr("Left", "Vänster", "Links")).tag("left"); Text(tr("Right", "Höger", "Rechts")).tag("right")
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SettingLine(tr("On it", "På den", "Erop")) {
                    Picker("", selection: $shows) {
                        Text("Simeon").tag("simeon")
                        Text(tr("Today's ring", "Dagens ring", "De ring van vandaag")).tag("ring")
                        Text(tr("Questions left", "Frågor kvar", "Vragen te gaan")).tag("left")
                        Text(tr("Days to the exam", "Dagar till tentan", "Dagen tot het tentamen")).tag("exam")
                    }.pickerStyle(.menu).labelsHidden().fixedSize()
                }
                check(tr("A dot while today isn't done", "En prick tills dagen är klar", "Een stip zolang vandaag niet klaar is"), $dot)
                SettingLine(tr("When you're not using it", "När du inte använder den", "Als je het niet gebruikt"),
                            info: tr("How much it shows when the pointer isn't on it. It's always clear once you point at it.",
                                     "Hur mycket den syns när pekaren inte är på den. Den syns alltid tydligt när du pekar på den.",
                                     "Hoe goed het te zien is als de aanwijzer er niet op staat. Wijs je ernaar, dan is het altijd goed te zien.")) {
                    HStack(spacing: 8) {
                        Slider(value: $opacity, in: 0.35...1).frame(width: 110)
                        Text("\(Int((opacity * 100).rounded())) %").font(Theme.font(11.5)).foregroundStyle(Theme.secondary).monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            SettingsCard(title: tr("When it opens", "När den öppnas", "Als het opengaat")) {
                check(tr("The hello and your streak", "Hälsningen och din svit", "De begroeting en je reeks"), $hello).settingSpot("miniopens")
                check(tr("Your time today", "Din tid i dag", "Je tijd vandaag"), $goal)
                check(tr("Your plans", "Dina planer", "Je plannen"), $plans)
                if plans {
                    check(tr("Only the ones with work left today", "Bara de som har arbete kvar i dag", "Alleen die met werk voor vandaag"), $onlyLeft).padding(.leading, 16)
                    check(tr("Days to each exam", "Dagar till varje tenta", "Dagen tot elk tentamen"), $countdown).padding(.leading, 16)
                    check(tr("A bar for each day's progress", "En stapel för varje dags framsteg", "Een balk voor de voortgang van elke dag"), $bars).padding(.leading, 16)
                }
                check(tr("Open Simeon and Ask Simeon", "Öppna Simeon och Fråga Simeon", "Open Simeon en Vraag het Simeon"), $buttons)
                SettingLine(tr("How it opens", "Hur den öppnas", "Hoe het opengaat"),
                            info: tr("With Reduce Motion on in your Mac's Accessibility settings, it fades instead.",
                                     "Med Minska rörelse på i Macens Hjälpmedel tonar den in i stället.",
                                     "Met Beperk beweging aan in de toegankelijkheidsinstellingen van je Mac vervaagt het in plaats daarvan.")) {
                    Picker("", selection: $motion) {
                        Text(tr("Bouncy", "Studsig", "Verend")).tag("bouncy"); Text(tr("Smooth", "Mjuk", "Soepel")).tag("smooth")
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                check(tr("Open when the pointer rests on it", "Öppna när pekaren vilar på den", "Openen als de aanwijzer erop rust"), $hover)
            }
            SettingsCard(title: tr("When it's there", "När den finns där", "Wanneer het er is")) {
                check(tr("Over full-screen apps too", "Även över appar i helskärm", "Ook boven apps op volledig scherm"), $fullScreen)
                check(tr("Peek out in the afternoon if you haven't studied", "Titta fram på eftermiddagen om du inte har pluggat", "'s Middags even tevoorschijn komen als je nog niet hebt gestudeerd"), $nudge)
            }
            HStack(spacing: 8) {
                Button(tr("Show me", "Visa mig", "Laat zien")) { EdgeTab.shared.peek() }.buttonStyle(SoftButtonStyle())
                Button(tr("Put it all back as it came", "Återställ allt som det var", "Alles terug zoals het was")) { EdgeTabPrefs.reset() }.buttonStyle(SoftButtonStyle())
            }
        }
    }
}
