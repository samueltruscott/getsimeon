import AppKit
import SwiftUI

/// The first time Simeon opens: three steps, as short as they can be. Hello, the AI that reads the course (picked,
/// installed and signed in there), then Canvas: Log in to Canvas closes the walk-through on the build screen with the
/// Canvas sign-in open, so the first plan is the next thing. Their name and the rest come later, on the home screen.
/// Skippable from the start; Help → Getting Started with Simeon brings it back.
///
/// It only shows on a fresh install. A copy that already has plans (an update, or the
/// owner's own) is marked as onboarded without being shown it.
struct OnboardingView: View {
    @Binding var assistantRaw: String
    let checking: Bool
    let bin: String?
    let signedIn: Bool
    let recheck: () -> Void
    /// Done: build or not, and anything to focus on (optional, may be "").
    let finish: (_ build: Bool, _ focus: String) -> Void

    @State var step = ShotHook.step ?? 0   // where it opens: the first page, but for a picture of another
    @State private var wasNotReady = false   // seen not ready on the connect page: ready later moves on by itself
    @State private var readyAtStart = false  // an assistant was already installed and signed in: the connect page is skipped
    @State private var termsSeen = 0         // bumped when the card below is answered, so the page looks again
    @AppStorage("canvasHost") private var canvasHost = "sse.instructure.com"
    @AppStorage("canvasSchool") private var canvasSchool = "Stockholm School of Economics\tsse.instructure.com"   // name, tab, its host
    private let last = 2
    private let connectStep = 1
    private var who: Assistant { Assistant(rawValue: assistantRaw) ?? .claude }
    private var ready: Bool { bin != nil && signedIn }
    /// Understood, and training off (AITerms): asked on the connect page once it's ready, not at the first build.
    private var termsDone: Bool { _ = termsSeen; return AITerms.done(who) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if step < last {
                    Button(tr("Skip", "Hoppa över", "Overslaan")) { finish(false, "") }.buttonStyle(QuietButtonStyle())
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 18).padding(.top, 40)
            // centred in the space there is; scrolls only when a page needs more
            GeometryReader { g in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        page.id(step).transition(.opacity)
                    }
                    .frame(maxWidth: 500, alignment: .leading)
                    .padding(.horizontal, 28).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: g.size.height - 40)
                    .padding(.bottom, 40)
                }
            }
            footer
        }
        .background(Backdrop())
        // back from Terminal or a browser, having installed or signed in: look again
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if step == connectStep && !ready { recheck() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .simeonSignedIn)) { _ in
            if step == connectStep { recheck() }
        }
        // installed and signed in while on this page: on to Canvas, nothing to press, once training is off.
        // Signed in in the browser just now, the training switch opens there too, while they're in it.
        .onChange(of: checking) { _, now in
            guard !now, step == connectStep else { return }
            if !ready { wasNotReady = true; return }
            guard wasNotReady else { return }
            wasNotReady = false
            if termsDone { next() } else if !who.local { NSWorkspace.shared.open(Training.settingsURL(who)) }
        }
        .task { await pickFirst() }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0: hello
        case 1: connect
        default: course
        }
    }

    // MARK: - the pages

    /// Who he is, in a sentence.
    private var hello: some View {
        VStack(alignment: .leading, spacing: 14) {
            SimeonBob().padding(.bottom, 10)
            heading(tr("Hi, I'm Simeon.", "Hej, jag är Simeon.", "Hoi, ik ben Simeon."))
            body(tr("I turn your Canvas course into a plan, a day at a time, up to the exam.",
                    "Jag gör om din Canvas-kurs till en plan, en dag i taget, fram till tentan.",
                    "Ik maak van je Canvas-cursus een plan, dag voor dag, tot het tentamen."))
        }
    }

    /// The AI that reads the course: the three as choices, whether it's ready, and the one button that installs and signs in.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(tr("What AI do you have access to?", "Vilken AI har du tillgång till?", "Tot welke AI heb je toegang?"))
            body(tr("I use it to read your course, on your own account.",
                    "Jag använder den för att läsa din kurs, på ditt eget konto.",
                    "Ik gebruik hem om je cursus te lezen, op je eigen account."))
            HStack(alignment: .top, spacing: 10) {
                choice(.claude, tr("A Claude plan", "Ett Claude-abonnemang", "Een Claude-abonnement"))
                choice(.codex, tr("A ChatGPT plan", "Ett ChatGPT-abonnemang", "Een ChatGPT-abonnement"))
                choice(.ollama, tr("Neither: free, on this Mac", "Inget: gratis, på den här Macen", "Geen van beide: gratis, op deze Mac"))
            }
            .padding(.top, 4)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle().fill(checking ? Theme.secondary : ready ? Theme.good : Theme.warn).frame(width: 8, height: 8)
                    Text(checking ? tr("Checking…", "Kontrollerar…", "Controleren…")
                         : ready ? tr("\(who.name) is ready, \(who.onAccount).", "\(who.name) är redo, \(who.onAccount).", "\(who.name) is klaar, \(who.onAccount).")
                         : bin == nil ? tr("\(who.name) isn't on this Mac yet.", "\(who.name) finns inte på den här Macen än.", "\(who.name) staat nog niet op deze Mac.")
                         : tr("\(who.name) is here. Sign in once, and it's ready.", "\(who.name) finns här. Logga in en gång, så är det klart.", "\(who.name) is er. Log één keer in, dan is hij klaar."))
                        .font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button { recheck() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(QuietButtonStyle()).disabled(checking)
                        .help(tr("Recheck", "Kontrollera igen", "Opnieuw controleren"))
                }
                if !checking && bin == nil {
                    InstallGuide(who: who, size: 12.5, compact: true)
                } else if !checking, let bin, !signedIn {
                    SignInGuide(who: who, bin: bin, size: 12.5)
                } else if !checking, ready, !termsDone {
                    termsCard
                }
            }
            .padding(14)
            .background(Theme.bg.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardStroke))
        }
    }

    /// Canvas: which one, and the button that signs in there and goes straight on to the first plan.
    private var course: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(tr("Log in to Canvas.", "Logga in på Canvas.", "Log in op Canvas."))
            body(tr("Pick the course with your next exam, and I'll start on the plan as soon as it's in.",
                    "Välj kursen med din nästa tenta, så börjar jag på planen så fort den är inne.",
                    "Kies de cursus met je volgende tentamen, dan begin ik aan het plan zodra hij binnen is."))
            if readyAtStart && step == last {
                HStack(spacing: 8) {
                    Self.icon(who).resizable().frame(width: 18, height: 18)
                    Text(tr("\(who.name) is ready, \(who.onAccount).", "\(who.name) är redo, \(who.onAccount).", "\(who.name) is klaar, \(who.onAccount)."))
                        .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                    Button(tr("Change", "Ändra", "Wijzigen")) { withAnimation(.easeOut(duration: 0.15)) { step = connectStep } }
                        .buttonStyle(QuietButtonStyle())
                }
            }
            SchoolPicker(host: $canvasHost, school: $canvasSchool) { go() }
                .padding(.top, 12)
        }
    }

    /// The address as typed, down to the host: "https://canvas.school.edu/courses" is canvas.school.edu.
    static func host(_ typed: String) -> String {
        var h = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["https://", "http://"] where h.hasPrefix(p) { h.removeFirst(p.count) }
        if let slash = h.firstIndex(of: "/") { h = String(h[..<slash]) }
        return h.isEmpty ? "sse.instructure.com" : h
    }

    private func go() {
        canvasHost = Self.host(canvasHost)
        finish(true, "")  // no focus asked here: no plan has been chosen yet
    }

    // MARK: - the parts

    private var footer: some View {
        HStack(spacing: 10) {
            // how far through: a bar a step, lit up to here
            HStack(spacing: 6) {
                ForEach(0...last, id: \.self) { i in
                    Capsule().fill(i <= step ? Theme.accent : Theme.stroke2).frame(width: 22, height: 4)
                }
            }
            .accessibilityElement().accessibilityLabel(tr("Step \(step + 1) of \(last + 1)", "Steg \(step + 1) av \(last + 1)", "Stap \(step + 1) van \(last + 1)"))
            Spacer()
            if step > 0 {
                Button(tr("Back", "Tillbaka", "Terug")) { withAnimation(.easeOut(duration: 0.15)) { step -= 1 } }
                    .buttonStyle(SoftButtonStyle())
            }
            if step < last {
                if step == connectStep && !ready {
                    Button(tr("Later", "Senare", "Later")) { next() }.buttonStyle(SoftButtonStyle())
                } else {
                    Button(step == 0 ? tr("Get started", "Kom igång", "Aan de slag") : tr("Continue", "Fortsätt", "Verder")) { next() }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                Button(tr("Not now", "Inte nu", "Niet nu")) { finish(false, "") }.buttonStyle(SoftButtonStyle())
                Button(tr("Log in to Canvas", "Logga in på Canvas", "Log in op Canvas")) { go() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 18)
        .overlay(alignment: .top) { Divider().overlay(Theme.cardStroke) }
    }

    private func next() {
        guard step < last else { return }
        let skip = step == 0 && readyAtStart && ready && termsDone   // nothing to do on the connect page
        withAnimation(.easeOut(duration: 0.15)) { step += skip ? 2 : 1 }
        if step == connectStep { recheck() }
    }

    /// One of the three assistants, as a tile to pick: its app's icon (its name is the tooltip and what VoiceOver says),
    /// and whose plan it goes with.
    private func choice(_ a: Assistant, _ line: String) -> some View {
        let on = who == a
        return Button { assistantRaw = a.rawValue; recheck() } label: {
            VStack(spacing: 8) {
                Self.icon(a).resizable().interpolation(.high).frame(width: 52, height: 52)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                Text(line).font(Theme.font(12)).foregroundStyle(on ? Theme.text : Theme.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 14)
            .panel(radius: Look.glass ? 16 : 12, stroke: on ? Theme.accent : Theme.cardStroke)
            .overlay(RoundedRectangle(cornerRadius: Look.glass ? 16 : 12, style: .continuous).strokeBorder(Theme.accent.opacity(on ? 1 : 0), lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(a.name)
        .accessibilityLabel(a.name + ", " + line)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The app's own icon, as Simeon carries it (Resources/assistants, from the apps themselves).
    static func icon(_ a: Assistant) -> Image {
        let name = a == .claude ? "claude" : a == .codex ? "chatgpt" : "ollama"
        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "assistants"),
           let img = NSImage(contentsOf: url) { return Image(nsImage: img) }
        let app = a == .claude ? "Claude" : a == .codex ? "ChatGPT" : "Ollama"
        if FileManager.default.fileExists(atPath: "/Applications/\(app).app") {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications/\(app).app"))
        }
        return Image(systemName: "sparkles")
    }

    /// Signed in: what it means, and turning training off, here rather than as a pop-up at the first build. The
    /// switch is already open in the browser they signed in with (onChange above); Open the setting opens it again.
    private var termsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(who.local ? tr("One thing before I read your course", "En sak innan jag läser din kurs", "Eén ding voordat ik je cursus lees")
                           : tr("Last thing: turn off training", "Sista saken: stäng av träning", "Laatste ding: zet training uit"))
                .font(Theme.font(13.5, .semibold)).foregroundStyle(Theme.text)
            Text(AITerms.points(who)).font(Theme.font(12)).foregroundStyle(Theme.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(who.local ? tr("I understand", "Jag förstår", "Ik begrijp het")
                                 : tr("I understand, and training is off", "Jag förstår, och träning är avstängd", "Ik begrijp het, en training staat uit")) {
                    AITerms.understood(who)
                    termsSeen += 1
                    next()
                }
                .buttonStyle(PrimaryButtonStyle())
                if !who.local {
                    Button(tr("Open the setting", "Öppna inställningen", "Open de instelling")) { NSWorkspace.shared.open(Training.settingsURL(who)) }
                        .buttonStyle(SoftButtonStyle())
                }
                Button(tr("Read the terms…", "Läs villkoren…", "Lees de voorwaarden…")) { NSWorkspace.shared.open(AITerms.termsURL) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
    }

    /// At the start: an assistant already installed and signed in is picked, and the connect page skipped (if training
    /// is off too). Otherwise the one whose chat app is on this Mac (the Claude or ChatGPT app) is picked to start with.
    private func pickFirst() async {
        let current = who
        let custom = { (a: Assistant) in UserDefaults.standard.string(forKey: a == .claude ? "claudePath" : "codexPath") ?? "" }
        let found: Assistant? = await Task.detached(priority: .userInitiated) {
            for a in [current] + [Assistant.claude, .codex, .ollama].filter({ $0 != current }) {
                if let b = a.find(custom: custom(a), fresh: true), a.signedIn(b) == true { return a }
            }
            return nil
        }.value
        if let found {
            assistantRaw = found.rawValue
            readyAtStart = true
        } else if !Assistant.claude.chatApp && Assistant.codex.chatApp {
            assistantRaw = Assistant.codex.rawValue
        }
        recheck()
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(Theme.font(28, .medium)).foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func body(_ s: String) -> some View {
        Text(s).font(Theme.font(15)).foregroundStyle(Theme.secondary).lineSpacing(2.5)
            .fixedSize(horizontal: false, vertical: true)
    }

}

/// Which school's Canvas: Stockholm School of Economics to start with (Simeon starts there), shown by name. Change
/// searches Canvas's own public list of schools (canvas.instructure.com/api/v1/accounts/search, what Canvas's phone
/// app uses for Find my school: only the name typed goes, no sign-in), and a school picked fills in its address.
/// Its address can still be typed instead.
struct SchoolPicker: View {
    @Binding var host: String
    @Binding var school: String
    var submit: () -> Void = {}
    @State private var changing = false
    @State private var query = ""
    @State private var found: [School] = []
    @State private var searching = false
    @State private var failed = false
    @State private var typing = false
    @State private var asked = 0

    struct School: Identifiable, Decodable, Equatable { let id: Int; let name: String; let domain: String? }

    /// The school's name, when it was picked for the host there is now (a typed address has none).
    private var name: String {
        let p = school.components(separatedBy: "\t")
        return p.count == 2 && p[1] == host ? p[0] : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr("Your school", "Din skola", "Je school")).font(Theme.font(12.5, .medium)).foregroundStyle(Theme.secondary)
            if !changing {
                HStack(spacing: 10) {
                    Image(systemName: "building.columns").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name.isEmpty ? host : name).font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
                        if !name.isEmpty { Text(host).font(Theme.font(11.5)).foregroundStyle(Theme.secondary) }
                    }
                    Spacer(minLength: 0)
                    Button(tr("Change", "Ändra", "Wijzigen")) { changing = true; query = ""; found = [] }.buttonStyle(SoftButtonStyle())
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .panel(radius: 12, stroke: Theme.cardStroke)
            } else if typing {
                TextField(tr("canvas.yourschool.edu", "canvas.dinskola.se", "canvas.jouwschool.nl"), text: $host)
                    .simeonField()
                    .onSubmit { host = OnboardingView.host(host); school = ""; changing = false; typing = false }
                HStack {
                    Button(tr("Done", "Klar", "Klaar")) { host = OnboardingView.host(host); school = ""; changing = false; typing = false }
                        .buttonStyle(SoftButtonStyle())
                    Button(tr("Search instead", "Sök i stället", "Toch zoeken")) { typing = false }.buttonStyle(QuietButtonStyle())
                }
            } else {
                TextField(tr("Your school's name, e.g. Lund", "Skolans namn, t.ex. Lund", "Naam van je school, bijv. Utrecht"), text: $query)
                    .simeonField()
                    .onChange(of: query) { _, q in search(q) }
                if searching { ProgressView().controlSize(.small) }
                ForEach(found.filter { ($0.domain ?? "").isEmpty == false }) { s in
                    Button {
                        host = OnboardingView.host(s.domain ?? ""); school = s.name + "\t" + host; changing = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
                                Text(s.domain ?? "").font(Theme.font(11)).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
                if failed {
                    Text(tr("Canvas's school list didn't answer. Type your school's Canvas address instead.",
                            "Canvas skollista svarade inte. Skriv din skolas Canvas-adress i stället.",
                            "De schoollijst van Canvas gaf geen antwoord. Typ in plaats daarvan het Canvas-adres van je school."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
                HStack {
                    Button(tr("Type its Canvas address", "Skriv dess Canvas-adress", "Typ het Canvas-adres")) { typing = true }.buttonStyle(QuietButtonStyle())
                    Button(tr("Cancel", "Avbryt", "Annuleren")) { changing = false }.buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private func search(_ q: String) {
        asked += 1
        let mine = asked
        let name = q.trimmingCharacters(in: .whitespaces)
        guard name.count >= 2 else { found = []; searching = false; return }
        var c = URLComponents(string: "https://canvas.instructure.com/api/v1/accounts/search")!
        c.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "per_page", value: "8")]
        searching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {           // a pause in typing, not every letter
            guard mine == asked, let url = c.url else { return }
            URLSession.shared.dataTask(with: url) { data, _, err in
                let list = data.flatMap { try? JSONDecoder().decode([School].self, from: $0) }
                DispatchQueue.main.async {
                    guard mine == asked else { return }
                    searching = false
                    failed = list == nil && err != nil
                    found = list ?? []
                }
            }.resume()
        }
    }
}
