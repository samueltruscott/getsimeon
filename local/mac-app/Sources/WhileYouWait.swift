import SwiftUI
import WebKit

/// While a plan is built or updated, the steps fold into one card, Simeon running along its bar,
/// and Simeon runs (game/run.html, the browser game from getsimeon.com/game/run.html) waits under
/// it, to play while you wait. When the plan is ready the card turns to a tick; a run that's on
/// isn't cut short, a line over the game says so instead (docs/features.md, "While you wait").

/// The folded card: building (Simeon on the bar, the time left), or ready (a tick and Open). Its
/// chevron opens Stop here and the steps under it (the screen draws those).
struct WaitCard: View {
    @ObservedObject var work: BackgroundWork
    let kind: BackgroundWork.Kind
    var running: Bool
    /// What was chosen, in a line: the course and the exam, or the plan.
    var summary: String
    var detail = ""
    var canOpen = true
    var openTitle: String
    var onOpen: () -> Void
    var onStop: () -> Void
    /// A build or an update pauses instead of stopping: everything is kept, and Continue carries on later.
    var onPause: (() -> Void)? = nil
    /// Once it's ready: Build another (or Update another, Make more), beside Open.
    var another = ""
    var onAnother: () -> Void = {}
    /// Once it's ready: the report, under the tick.
    var report: AnyView? = nil
    /// Finished, but not plainly ready (Simeon's check found things): said instead of the done title, with a warning.
    var doneTitle: String? = nil
    @State private var tick = 0
    @State private var askStop = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                if running {
                    SimeonSprite(pixel: 2, frame: .run(tick), facingRight: true, boxed: true)
                } else {
                    Image(systemName: doneTitle == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(doneTitle == nil ? Theme.good : Theme.warn)
                        .transition(.scale.combined(with: .opacity))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(running ? kind.title : doneTitle ?? kind.doneTitle)
                        .font(Theme.font(running ? 15 : 17, .medium)).foregroundStyle(Theme.text)
                    if !summary.isEmpty {
                        Text(summary).font(Theme.font(12)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if running, let onPause {
                    PauseButton(action: onPause)
                } else if running {
                    Button(tr("Stop", "Stoppa", "Stoppen")) { askStop = true }.buttonStyle(QuietButtonStyle())
                        .confirmationDialog(kind.stopQuestion, isPresented: $askStop) {
                            Button(tr("Stop", "Stoppa", "Stoppen"), role: .destructive, action: onStop)
                            Button(tr("Keep going", "Fortsätt", "Doorgaan"), role: .cancel) {}
                        } message: { Text(kind.stopMessage) }
                } else {
                    if !another.isEmpty { Button(another, action: onAnother).buttonStyle(QuietButtonStyle()).fixedSize() }
                    Button(openTitle, action: onOpen)
                        .buttonStyle(PrimaryButtonStyle())
                        .fixedSize()
                        .disabled(!canOpen)
                }
            }
            if running, let started = work.started, work.kind == kind {
                TimelineView(.periodic(from: .now, by: 0.5)) { tl in
                    let elapsed = tl.date.timeIntervalSince(started)
                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.accentSoft)
                                Capsule().fill(Theme.accent)
                                    .frame(width: max(6, g.size.width * JobClock.fraction(elapsed: elapsed, estimate: work.estimate)))
                            }
                        }
                        .frame(height: 6)
                        HStack {
                            Text(detail).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(JobClock.remaining(elapsed: elapsed, estimate: work.estimate)).lineLimit(1)
                        }
                        .font(Theme.font(11)).foregroundStyle(Theme.secondary)
                    }
                }
            }
            if running {
                if work.lowBattery {
                    Label(tr("Your battery is low: plug in your Mac.", "Batteriet är lågt: koppla in laddaren.", "Je batterij is bijna leeg: sluit je Mac aan."),
                          systemImage: "battery.25percent")
                        .font(Theme.font(11)).foregroundStyle(Theme.warn)
                } else {
                    Text(tr("He's keeping your Mac awake: just don't close the lid.", "Han håller din Mac vaken: stäng bara inte locket.", "Hij houdt je Mac wakker: klap hem alleen niet dicht."))
                        .font(Theme.font(11)).foregroundStyle(Theme.secondary)
                }
            }
            if !running, let report {
                Divider().overlay(Theme.cardStroke)
                report
            }
        }
        .padding(16)
        .panel()
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7), value: running)
        .onReceive(clock) { _ in if running { tick &+= 1 } }
    }
}

/// Simeon runs, under the card. Nothing starts until it's clicked, so it never takes the keys on its
/// own; it pauses when you look away. `playing` says whether a run is on, from the page.
struct PlayWhileYouWait: View {
    /// The plan is ready: said over the game while a run is on, so it isn't cut short.
    var ready: Bool
    var readyTitle: String
    @Binding var playing: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RunGameView(theme: scheme == .dark ? "dark" : "light", playing: $playing)
                .aspectRatio(RunGameView.aspect, contentMode: .fit)
                .clipped()
            .overlay(alignment: .top) {
                if ready && playing {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                        Text(tr("\(readyTitle): finish your run", "\(readyTitle): spring klart först", "\(readyTitle): maak je run eerst af"))
                            .font(Theme.font(12, .medium)).foregroundStyle(Theme.text)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.inset, in: Capsule())
                    .overlay(Capsule().stroke(Theme.cardStroke))
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: ready && playing)
        }
        .padding(14)
        .panel()
    }
}

/// The game's page, from the app's Resources (build.sh copies game/run.html in): nothing loaded from
/// the web, so it plays offline too.
struct RunGameView: NSViewRepresentable {
    var theme: String
    @Binding var playing: Bool

    /// In the app the page always draws 640 × 230, scaled to the width it's given.
    static let aspect: CGFloat = 640 / 230

    static var page: URL? { Bundle.main.url(forResource: "run-game", withExtension: "html") }

    /// The card's own colour, so the game sits on it (flat; on glass there's no colour to match: see `url`).
    private var card: String {
        theme == "light" ? "FFFFFF" : Theme.midnight ? "0D0D0D" : "30302E"
    }
    private func url(_ page: URL) -> URL {
        var c = URLComponents(url: page, resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "app", value: "1"), URLQueryItem(name: "theme", value: theme),
                        URLQueryItem(name: "bg", value: card), URLQueryItem(name: "lang", value: Lang.code)]
        // on glass the page draws nothing behind the game, so the card's glass shows through it
        if Look.glass { c.queryItems?.append(URLQueryItem(name: "glass", value: "1")) }
        return c.url!
    }

    func makeCoordinator() -> Coordinator { Coordinator(playing: $playing) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "simeon")
        let web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        load(web, context: context)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) { load(web, context: context) }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "simeon")
        coordinator.playing.wrappedValue = false
    }

    /// Loaded once, and again only when the colours change (a run is lost then, as it would be anyway).
    private func load(_ web: WKWebView, context: Context) {
        guard let page = Self.page else { return }
        let u = url(page)
        guard context.coordinator.loaded != u else { return }
        context.coordinator.loaded = u
        web.loadFileURL(u, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var playing: Binding<Bool>
        var loaded: URL?
        init(playing: Binding<Bool>) { self.playing = playing }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let d = m.body as? [String: Any], let p = d["playing"] as? Bool else { return }
            DispatchQueue.main.async { self.playing.wrappedValue = p }
        }
    }
}
