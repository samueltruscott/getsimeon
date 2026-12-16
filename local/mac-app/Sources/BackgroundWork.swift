import AppKit
import Combine
import IOKit.ps
import SwiftUI
import UserNotifications

/// Everything Simeon does that takes a while (getting a course from Canvas, building or
/// updating a plan, making flashcards) runs in the background, the same way: Simeon at
/// work in a card, a bar that moves with the time it usually takes, a line saying the
/// student can get on with something else, and a warning to keep the Mac awake. The bar
/// is deliberately not the job's real progress: those steps are uneven (one can take
/// twenty minutes, the next ten seconds), and a bar that sits still reads as broken.
@MainActor
final class BackgroundWork: ObservableObject {
    enum Kind: String {
        case export, build, update, cards, summary, topics, vault

        /// What he's doing, as the card's heading.
        var title: String {
            switch self {
            case .export: return tr("Simeon is getting your course from Canvas", "Simeon hämtar din kurs från Canvas", "Simeon haalt je cursus op uit Canvas")
            case .build:  return tr("Simeon is building your plan", "Simeon bygger din plan", "Simeon maakt je plan")
            case .update: return tr("Simeon is updating your plan", "Simeon uppdaterar din plan", "Simeon werkt je plan bij")
            case .cards:  return tr("Simeon is making your flashcards", "Simeon gör dina flashcards", "Simeon maakt je flashcards")
            case .summary: return tr("Simeon is summarising your course", "Simeon sammanfattar din kurs", "Simeon vat je cursus samen")
            case .topics: return tr("Simeon is finding the topics", "Simeon letar upp ämnena", "Simeon zoekt de onderwerpen")
            case .vault:  return tr("Simeon is building your notebook", "Simeon bygger din anteckningsbok", "Simeon maakt je notitieboek")
            }
        }

        /// …and once it's done.
        var doneTitle: String {
            switch self {
            case .export: return tr("Your course is here", "Din kurs är här", "Je cursus is binnen")
            case .build:  return tr("Your plan is ready", "Din plan är klar", "Je plan is klaar")
            case .update: return tr("Your plan is up to date", "Din plan är uppdaterad", "Je plan is bijgewerkt")
            case .cards:  return tr("Your flashcards are ready", "Dina flashcards är klara", "Je flashcards zijn klaar")
            case .summary: return tr("Your summary is ready", "Din sammanfattning är klar", "Je samenvatting is klaar")
            case .topics: return tr("The topics are ready to choose from", "Ämnena är klara att välja bland", "De onderwerpen zijn klaar om uit te kiezen")
            case .vault:  return tr("Your notebook is ready", "Din anteckningsbok är klar", "Je notitieboek is klaar")
            }
        }

        /// A build or an update pauses (and carries on later) instead of stopping.
        var pauses: Bool { self == .build || self == .update }

        /// Stop, asked first.
        var stopQuestion: String {
            switch self {
            case .build: return tr("Stop building your plan?", "Sluta bygga din plan?", "Stoppen met je plan maken?")
            case .update: return tr("Stop updating your plan?", "Sluta uppdatera din plan?", "Stoppen met je plan bijwerken?")
            case .cards: return tr("Stop making your flashcards?", "Sluta göra dina flashcards?", "Stoppen met je flashcards maken?")
            case .summary: return tr("Stop making your summary?", "Sluta göra din sammanfattning?", "Stoppen met je samenvatting maken?")
            case .export: return tr("Stop getting your course?", "Sluta hämta din kurs?", "Stoppen met je cursus ophalen?")
            default: return tr("Stop what Simeon's doing?", "Stoppa det Simeon gör?", "Stoppen met waar Simeon mee bezig is?")
            }
        }
        var stopMessage: String {
            self == .build
                ? tr("What he's done so far is kept: Continue building carries on from there.",
                     "Det han har gjort hittills sparas: Fortsätt bygga fortsätter därifrån.",
                     "Wat hij al gedaan heeft blijft bewaard: Verder maken gaat daar verder.")
                : self == .update
                ? tr("What he's done so far is kept: Continue updating carries on from there.",
                     "Det han har gjort hittills sparas: Fortsätt uppdatera fortsätter därifrån.",
                     "Wat hij al gedaan heeft blijft bewaard: Verder bijwerken gaat daar verder.")
                : tr("What he's done so far won't be kept: next time he starts again.",
                     "Det han har gjort hittills sparas inte: nästa gång börjar han om.",
                     "Wat hij al gedaan heeft wordt niet bewaard: de volgende keer begint hij opnieuw.")
        }

        /// How long it takes when nothing is known yet, in seconds.
        var usual: TimeInterval {
            switch self {
            case .export: return 4 * 60
            case .build:  return 25 * 60
            case .update: return 12 * 60
            case .cards:  return 5 * 60
            case .summary: return 6 * 60
            case .topics: return 2 * 60
            case .vault:  return 30 * 60
            }
        }
    }

    @Published private(set) var kind: Kind?
    @Published private(set) var started: Date?
    @Published private(set) var estimate: TimeInterval = 60
    private var clockKey: String?
    /// The last job's outcome, until the next one starts: the card says done, or nothing.
    @Published private(set) var finished: (kind: Kind, ok: Bool)?
    /// Finished, but not plainly done: what to say instead of its done title ("Built, 2 things not checked").
    @Published private(set) var finishedTitle: String?

    private var awake: NSObjectProtocol?
    /// On battery, and under a third left: the card says to plug in. Looked at once a minute while he works.
    @Published private(set) var lowBattery = false
    private var batteryTimer: Timer?

    nonisolated static func batteryLow() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let onBattery = d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let now = d[kIOPSCurrentCapacityKey] as? Int ?? 100, max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            return onBattery && max > 0 && now * 100 / max <= 30
        }
        return false                     // a Mac with no battery
    }

    var running: Bool { kind != nil }

    /// `clock`: the times it's learned under, when not its kind's own (a build in small steps, BuildRunner.stepsClock,
    /// which takes hours), and the time it usually takes before any is learned.
    func begin(_ k: Kind, heavier: Bool = false, clock: (key: String, usual: TimeInterval)? = nil) {
        kind = k
        started = Date()
        finished = nil
        clockKey = clock?.key
        estimate = (clock.map { JobClock.estimate($0.key, usual: $0.usual) } ?? JobClock.estimate(k.rawValue, usual: k.usual)) * (heavier ? 1.6 : 1)
        // Idle sleep is held off while he works. Closing the lid still sleeps the Mac, which
        // nothing can stop: the card says so.
        if awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated],
                                                          reason: "Simeon is working")
        }
        lowBattery = Self.batteryLow()
        batteryTimer?.invalidate()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.lowBattery = Self.batteryLow() }
        }
    }

    /// Done, or stopped; `paused` when the student paused it, which isn't a failure to tell them about.
    func end(ok: Bool, paused: Bool = false, title: String? = nil) {
        guard let k = kind else { return }
        finishedTitle = title
        if ok, let s = started { JobClock.remember(clockKey ?? k.rawValue, Date().timeIntervalSince(s)) }
        clockKey = nil
        kind = nil
        started = nil
        if paused {
            finished = nil
            if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
            batteryTimer?.invalidate(); batteryTimer = nil; lowBattery = false
            return
        }
        finished = (k, ok)
        if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        batteryTimer?.invalidate(); batteryTimer = nil; lowBattery = false
        if ok { Self.tell(title ?? k.doneTitle) } else { NSApp.requestUserAttention(.informationalRequest) }
    }

    func dismiss() { finished = nil }

    // MARK: - telling the student

    /// A notification when it's done, if notifications are allowed (study reminders ask for
    /// them); either way the Dock icon bounces when the app isn't in front.
    private static func tell(_ title: String) {
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = tr("Open Simeon to see it.", "Öppna Simeon för att se den.", "Open Simeon om het te zien.")
            center.add(UNNotificationRequest(identifier: "simeon-job-" + UUID().uuidString, content: c, trigger: nil))
        }
    }
}

// MARK: - Simeon at work

/// Simeon carrying pages from the course (the pile on the left) to the plan (the pile on
/// the right), one at a time, and the plan's pile growing as the bar fills.
struct SimeonAtWork: View {
    var progress: Double
    var pixel: CGFloat = 2

    @State private var x: CGFloat = 0
    @State private var goingRight = true
    @State private var tick = 0
    private let clock = Timer.publish(every: 1 / 30.0, on: .main, in: .common).autoconnect()

    private var spriteW: CGFloat { CGFloat(SimeonSprite.boxWide) * pixel }     // the run's box
    private var spriteH: CGFloat { CGFloat(SimeonSprite.boxTall) * pixel }

    var body: some View {
        GeometryReader { g in
            let pileW: CGFloat = 26
            let lane = max(10, g.size.width - pileW * 2 - spriteW - 16)
            ZStack(alignment: .bottomLeading) {
                pile(count: max(1, Int((1 - progress) * 7)), tint: Theme.secondary.opacity(0.55))
                    .offset(x: 0)
                pile(count: max(1, Int(progress * 7) + 1), tint: Theme.accent)
                    .offset(x: g.size.width - pileW)
                // the page he's carrying, over his head on the way to the plan
                if goingRight {
                    RoundedRectangle(cornerRadius: 1.5).fill(Theme.card)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Theme.stroke2, lineWidth: 1))
                        .frame(width: 14, height: 10)
                        .offset(x: pileW + 8 + x + spriteW * 0.42, y: -spriteH * 0.62 - ((tick / 5).isMultiple(of: 2) ? 0 : 1))
                }
                SimeonSprite(pixel: pixel, frame: .run(tick / 3), facingRight: goingRight, boxed: true)
                    .offset(x: pileW + 8 + x)
            }
            .onReceive(clock) { _ in
                tick &+= 1
                x += goingRight ? 2.4 : -2.4
                if x >= lane { x = lane; goingRight = false }
                if x <= 0 { x = 0; goingRight = true }
            }
        }
        .frame(height: spriteH + 16)
        .accessibilityHidden(true)
    }

    private func pile(count: Int, tint: Color) -> some View {
        VStack(spacing: 1.5) {
            ForEach(0..<min(count, 8), id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5).fill(tint)
                    .frame(width: 22 - CGFloat(i % 2) * 3, height: 3)
            }
        }
        .frame(width: 26, alignment: .bottom)
    }
}

// MARK: - the bar at the bottom

/// While Simeon works, a bar pops up along the bottom of the window, on every screen: him
/// at it, what he's doing, the time left and the bar. Pressed, it opens to the rest (the step
/// he's on, carry on meanwhile, keep the Mac awake, Stop). Done, it says so until put away.
struct WorkBar: View {
    @ObservedObject var work: BackgroundWork
    var detail = ""
    var here = true                       // on the job's own screen: no Show
    var onCancel: () -> Void
    /// A build or an update: Pause, in place of Stop.
    var onPause: (() -> Void)? = nil
    var onShow: () -> Void
    @State private var open = false
    @State private var tick = 0
    @State private var askStop = false     // Stop is asked first: it's easy to press by mistake
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let kind = work.kind, let started = work.started {
                TimelineView(.periodic(from: .now, by: 0.5)) { tl in
                    let elapsed = tl.date.timeIntervalSince(started)
                    let f = JobClock.fraction(elapsed: elapsed, estimate: work.estimate)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 11) {
                            SimeonSprite(pixel: 1.5, frame: .run(tick), facingRight: true, boxed: true)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(kind.title).font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(JobClock.remaining(elapsed: elapsed, estimate: work.estimate))
                                        .font(Theme.font(11)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.accentSoft)
                                        // no animation of its own: it creeps a pixel or so a second, and one
                                        // made it trail behind the track when the bar opened or closed
                                        Capsule().fill(Theme.accent).frame(width: max(6, g.size.width * f))
                                    }
                                }
                                .frame(height: 5)
                            }
                            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                                Image(systemName: open ? "chevron.down" : "chevron.up").font(Theme.font(11, .semibold))
                                    .foregroundStyle(Theme.secondary).frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .help(open ? tr("Less", "Mindre", "Minder") : tr("More", "Mer", "Meer"))
                        }
                        if work.lowBattery {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "battery.25percent").font(Theme.font(11)).foregroundStyle(Theme.warn)
                                Text(tr("Your battery is low: plug in your Mac. This can take a while if the course is big, because Simeon is thorough.",
                                        "Batteriet är lågt: koppla in laddaren. Det här kan ta ett tag om kursen är stor, eftersom Simeon är noggrann.",
                                        "Je batterij is bijna leeg: sluit je Mac aan. Dit kan even duren als de cursus groot is, want Simeon is grondig."))
                                    .font(Theme.font(11)).foregroundStyle(Theme.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if open {
                            SimeonAtWork(progress: f)
                            if !detail.isEmpty {
                                Text(detail).font(Theme.font(11)).foregroundStyle(Theme.secondary).lineLimit(2)
                            }
                            Text(tr("You can carry on with whatever else you were doing: he tells you when he's done.",
                                    "Du kan fortsätta med det du höll på med: han säger till när han är klar.", "Je kunt gewoon verder met waar je mee bezig was: hij zegt het als hij klaar is."))
                                .font(Theme.font(11.5)).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "laptopcomputer").font(Theme.font(10.5)).foregroundStyle(Theme.warn)
                                Text(tr("He's keeping your Mac awake while he works. Just don't close the lid.",
                                        "Han håller din Mac vaken medan han jobbar. Stäng bara inte locket.", "Hij houdt je Mac wakker terwijl hij werkt. Klap hem alleen niet dicht."))
                                    .font(Theme.font(11)).foregroundStyle(Theme.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 10) {
                                if !here { Button(tr("Show", "Visa", "Tonen"), action: onShow).buttonStyle(SoftButtonStyle()) }
                                if let onPause, kind.pauses { PauseButton(action: onPause) } else {
                                Button(tr("Stop", "Stoppa", "Stoppen")) { askStop = true }.buttonStyle(QuietButtonStyle())
                                    .confirmationDialog(kind.stopQuestion, isPresented: $askStop) {
                                        Button(tr("Stop", "Stoppa", "Stoppen"), role: .destructive, action: onCancel)
                                        Button(tr("Keep going", "Fortsätt", "Doorgaan"), role: .cancel) {}
                                    } message: { Text(kind.stopMessage) }
                                }
                                Spacer()
                            }
                        }
                    }
                }
            } else if let done = work.finished {
                HStack(spacing: 10) {
                    Image(systemName: done.ok && work.finishedTitle == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(done.ok && work.finishedTitle == nil ? Theme.good : Theme.warn)
                    Text(done.ok ? work.finishedTitle ?? done.kind.doneTitle : tr("Simeon had to stop", "Simeon fick stanna", "Simeon moest stoppen"))
                        .font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text)
                    Spacer(minLength: 6)
                    if !here { Button(tr("Show", "Visa", "Tonen"), action: onShow).buttonStyle(SoftButtonStyle()) }
                    Button { work.dismiss() } label: { Image(systemName: "xmark").font(Theme.font(10.5, .semibold)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                        .help(tr("Put it away", "Stäng", "Wegleggen"))
                }
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .frame(maxWidth: 520)
        .modifier(WorkBarSurface())
        .onReceive(clock) { _ in tick &+= 1 }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// The bar's own surface: glass, floating over whatever screen is under it; flat, the card with its shadow.
private struct WorkBarSurface: ViewModifier {
    func body(content: Content) -> some View {
        if Look.glass { content.panel(radius: 22, floating: true) }   // it floats: glass on Solid too
        else {
            content
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.cardStroke))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}

/// Pause, for a build or an update: no question first, since nothing is lost. He stops now; the checkpoint he keeps
/// after every step stays, and Continue building (or updating) carries on from the last step he finished, later,
/// after quitting the app, or on another day (docs/features.md, "Pausing a build").
struct PauseButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) { Label(tr("Pause", "Pausa", "Pauzeren"), systemImage: "pause.fill") }
            .buttonStyle(QuietButtonStyle())
            .fixedSize()
            .help(tr("Stop for now and keep everything: carry on later from where he got to.",
                     "Stanna för nu och behåll allt: fortsätt senare där han kom till.",
                     "Stop voor nu en bewaar alles: ga later verder waar hij gebleven was."))
    }
}
