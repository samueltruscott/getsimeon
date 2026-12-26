import AppKit
import SwiftUI

/// The first time Simeon opens: one screen, two steps. 1, the AI that reads the course (picked, installed, signed in, its
/// training off). 2, Canvas: log in, choose the course, Build my plan, and it's building. Everything else (their name, their
/// hours, the exam season) waits on the home screen for when they come back. A step that's done folds to one line, so the
/// next one is what's left. Skippable; Help → Getting Started with Simeon brings it back.
///
/// It only shows on a fresh install. A copy that already has plans (an update, or the
/// owner's own) is marked as onboarded without being shown it.
struct OnboardingView: View {
    @Binding var assistantRaw: String
    let checking: Bool
    let bin: String?
    let signedIn: Bool
    /// Canvas, asked for from here: signing in opens over this screen, and the courses are listed on it (CanvasJob.inline).
    @ObservedObject var canvas: CanvasJob
    let recheck: () -> Void
    /// Done: true with a course chosen, to get and build.
    let finish: (_ build: Bool) -> Void

    @State private var wasNotReady = false   // seen not ready here: signed in just now, so the training switch opens too
    @State private var changing = false      // Change pressed on a step that was done: the three choices again
    @State private var termsSeen = 0         // bumped when the card below is answered, so the screen looks again
    @AppStorage("canvasHost") private var canvasHost = "sse.instructure.com"
    @AppStorage("canvasSchool") private var canvasSchool = "Stockholm School of Economics\tsse.instructure.com"   // name, tab, its host
    private var who: Assistant { Assistant(rawValue: assistantRaw) ?? .claude }
    private var ready: Bool { !checking && bin != nil && signedIn }
    /// Understood, and training off (AITerms): asked here once it's ready, not at the first build.
    private var termsDone: Bool { _ = termsSeen; return AITerms.done(who) }
    private var connected: Bool { ready && termsDone && !changing }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(tr("Skip", "Hoppa över", "Overslaan")) { finish(false) }.buttonStyle(QuietButtonStyle())
            }
            .frame(height: 28)
            .padding(.horizontal, 18).padding(.top, 34)
            // centred in the space there is; scrolls only when it needs more
            GeometryReader { g in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        hello
                        step(1, done: connected, open: true,
                             title: connected ? tr("\(who.name) is connected", "\(who.name) är anslutet", "\(who.name) is verbonden")
                                              : tr("Connect your AI", "Anslut din AI", "Verbind je AI"),
                             line: connected ? (who.local ? tr("Your course stays on this Mac.", "Din kurs stannar på den här Macen.", "Je cursus blijft op deze Mac.")
                                                          : tr("Training is off.", "Träning är avstängd.", "Training staat uit."))
                                             : tr("I use it to read your course, on your own account.",
                                                  "Jag använder den för att läsa din kurs, på ditt eget konto.",
                                                  "Ik gebruik hem om je cursus te lezen, op je eigen account.")) { connect }
                        step(2, done: false, open: connected,
                             title: tr("Log in to Canvas and choose your course", "Logga in på Canvas och välj din kurs", "Log in op Canvas en kies je cursus"),
                             line: tr("Then I start building your plan. You can leave me to it.", "Sedan börjar jag bygga din plan. Du kan göra annat under tiden.",
                                      "Daarna begin ik aan je plan. Je kunt intussen iets anders doen.")) { course }
                    }
                    .frame(maxWidth: 520, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: g.size.height)
                }
            }
        }
        .background(Backdrop())
        .animation(.easeOut(duration: 0.2), value: connected)
        // back from Terminal or a browser, having installed or signed in: look again
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !ready { recheck() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .simeonSignedIn)) { _ in recheck() }
        // Signed in in the browser just now: the training switch opens there too, while they're in it.
        .onChange(of: checking) { _, now in
            guard !now else { return }
            if !ready { wasNotReady = true; return }
            guard wasNotReady else { return }
            wasNotReady = false
            if !termsDone && !who.local { NSWorkspace.shared.open(Training.settingsURL(who)) }
        }
        .task { await pickFirst() }
    }

    // MARK: - the screen

    /// Who he is, in a sentence.
    private var hello: some View {
        HStack(spacing: 16) {
            SimeonBob(pixel: 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Hi, I'm Simeon.", "Hej, jag är Simeon.", "Hoi, ik ben Simeon.")).font(Theme.font(24, .medium)).foregroundStyle(Theme.text)
                Text(tr("Two steps, and I'll turn your course into a plan up to the exam.",
                        "Två steg, så gör jag om din kurs till en plan fram till tentan.",
                        "Twee stappen, en ik maak van je cursus een plan tot het tentamen."))
                    .font(Theme.font(14)).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 6)
    }

    /// One of the two: its number (a tick once done), its title and line, and what there is to do under them while it's open.
    private func step<C: View>(_ n: Int, done: Bool, open: Bool, title: String, line: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle().fill(done ? Theme.good : open ? Theme.accent : Theme.stroke2)
                    if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
                    else { Text("\(n)").font(Theme.font(13, .semibold)).foregroundStyle(open ? Color.white : Theme.secondary) }
                }
                .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.font(16, .medium)).foregroundStyle(Theme.text)
                    Text(line).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if done { Button(tr("Change", "Ändra", "Wijzigen")) { changing = true }.buttonStyle(QuietButtonStyle()) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tr("Step \(n) of 2", "Steg \(n) av 2", "Stap \(n) van 2"))
            if open && !done { content() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: Look.glass ? 18 : 14, stroke: Theme.cardStroke)
        .opacity(open ? 1 : 0.6)
    }

    /// The AI that reads the course: the three as choices, whether it's ready, the one button that installs and signs in,
    /// and once it is, turning training off.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !ready || changing {
                HStack(alignment: .top, spacing: 10) {
                    choice(.claude, tr("A Claude plan", "Ett Claude-abonnemang", "Een Claude-abonnement"))
                    choice(.codex, tr("A ChatGPT plan", "Ett ChatGPT-abonnemang", "Een ChatGPT-abonnement"))
                    choice(.ollama, tr("Neither: free, on this Mac", "Inget: gratis, på den här Macen", "Geen van beide: gratis, op deze Mac"))
                }
            }
            HStack(spacing: 8) {
                Circle().fill(checking ? Theme.secondary : ready ? Theme.good : Theme.warn).frame(width: 8, height: 8)
                Text(checking ? tr("Checking…", "Kontrollerar…", "Controleren…")
                     : ready ? tr("\(who.name) is ready, \(who.onAccount).", "\(who.name) är redo, \(who.onAccount).", "\(who.name) is klaar, \(who.onAccount).")
                     : bin == nil ? tr("\(who.name) isn't on this Mac yet.", "\(who.name) finns inte på den här Macen än.", "\(who.name) staat nog niet op deze Mac.")
                     : tr("\(who.name) is here. Sign in once, and it's ready.", "\(who.name) finns här. Logga in en gång, så är det klart.", "\(who.name) is er. Log één keer in, dan is hij klaar."))
                    .font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if ready && !changing {
                    Button(tr("Change", "Ändra", "Wijzigen")) { changing = true }.buttonStyle(QuietButtonStyle())
                } else {
                    Button { recheck() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(QuietButtonStyle()).disabled(checking)
                        .help(tr("Recheck", "Kontrollera igen", "Opnieuw controleren"))
                }
            }
            if !checking && bin == nil {
                InstallGuide(who: who, size: 12.5, compact: true)
            } else if !checking, let bin, !signedIn {
                SignInGuide(who: who, bin: bin, size: 12.5)
            } else if ready, !termsDone, !changing {
                termsCard
            }
        }
    }

    /// Canvas: which school's, then the courses there, and the one button that gets the course and builds.
    @ViewBuilder private var course: some View {
        switch canvas.inline ? canvas.exporter?.phase : nil {
        case .ready?:
            if let ex = canvas.exporter { CoursePick(ex: ex, build: { finish(true) }, other: { canvas.drop() }) }
        case .starting?, .signIn?, .exporting?, .done?:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(tr("Opening Canvas…", "Öppnar Canvas…", "Canvas openen…")).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            }
        case .failed(let why)?:
            schoolAndLogin(why)
        case nil:
            schoolAndLogin(nil)
        }
    }

    private func schoolAndLogin(_ why: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SchoolPicker(host: $canvasHost, school: $canvasSchool)
            if let why {
                Text(why).font(Theme.font(12)).foregroundStyle(Theme.bad).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Button(tr("Log in to Canvas", "Logga in på Canvas", "Log in op Canvas")) {
                canvasHost = Self.host(canvasHost)
                canvas.open(host: canvasHost, course: nil, for: .build, inline: true)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    /// The address as typed, down to the host: "https://canvas.school.edu/courses" is canvas.school.edu.
    static func host(_ typed: String) -> String {
        var h = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["https://", "http://"] where h.hasPrefix(p) { h.removeFirst(p.count) }
        if let slash = h.firstIndex(of: "/") { h = String(h[..<slash]) }
        return h.isEmpty ? "sse.instructure.com" : h
    }

    // MARK: - the parts

    /// One of the three assistants, as a tile to pick: its app's icon (its name is the tooltip and what VoiceOver says),
    /// and whose plan it goes with.
    private func choice(_ a: Assistant, _ line: String) -> some View {
        let on = who == a
        return Button { assistantRaw = a.rawValue; changing = false; recheck() } label: {
            VStack(spacing: 8) {
                Self.icon(a).resizable().interpolation(.high).frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                Text(line).font(Theme.font(12)).foregroundStyle(on ? Theme.text : Theme.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 12)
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
            Text(who.local ? tr("Your course stays on this Mac: nothing is sent to an AI company.",
                                "Din kurs stannar på den här Macen: inget skickas till ett AI-företag.",
                                "Je cursus blijft op deze Mac: er wordt niets naar een AI-bedrijf gestuurd.")
                           : tr("Your course goes to \(who.company), under your account. So that it isn't used to train their models, turn this off: \(Training.switchName(who)).",
                                "Din kurs går till \(who.company), under ditt konto. För att den inte ska användas för att träna deras modeller, stäng av det här: \(Training.switchName(who)).",
                                "Je cursus gaat naar \(who.company), onder je account. Zet dit uit, zodat hij niet wordt gebruikt om hun modellen te trainen: \(Training.switchName(who))."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Text(tr("The course isn't yours to share, AI can be wrong, and your school's rules on AI are yours to follow.",
                    "Kursen är inte din att dela, AI kan ha fel, och din skolas regler om AI är dina att följa.",
                    "De cursus is niet van jou om te delen, AI kan zich vergissen, en de regels van je school over AI zijn aan jou om te volgen."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AITerms.points(who)).font(Theme.font(12)).foregroundStyle(Theme.secondary).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(tr("Read the terms…", "Läs villkoren…", "Lees de voorwaarden…")) { NSWorkspace.shared.open(AITerms.termsURL) }
                        .buttonStyle(QuietButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            } label: {
                Text(tr("All of it", "Allt i sin helhet", "Alles")).font(Theme.font(12)).foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 8) {
                Button(who.local ? tr("I understand", "Jag förstår", "Ik begrijp het")
                                 : tr("I understand, and training is off", "Jag förstår, och träning är avstängd", "Ik begrijp het, en training staat uit")) {
                    AITerms.understood(who)
                    termsSeen += 1
                }
                .buttonStyle(PrimaryButtonStyle())
                if !who.local {
                    Button(tr("Open the setting", "Öppna inställningen", "Open de instelling")) { NSWorkspace.shared.open(Training.settingsURL(who)) }
                        .buttonStyle(SoftButtonStyle())
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
    }

    /// At the start: an assistant already installed and signed in is picked, so step 1 is done already (if training is off
    /// too). Otherwise the one whose chat app is on this Mac (the Claude or ChatGPT app) is picked to start with.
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
        } else if !Assistant.claude.chatApp && Assistant.codex.chatApp {
            assistantRaw = Assistant.codex.rawValue
        }
        recheck()
    }
}

/// The courses, listed on the walk-through once signed in (nearest exam first, mapper.js), and Build my plan.
private struct CoursePick: View {
    @ObservedObject var ex: CanvasExporter
    let build: () -> Void
    let other: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(tr("Which course?", "Vilken kurs?", "Welke cursus?"), selection: $ex.pick) {
                ForEach(ex.courses) { c in Text(c.label).tag(c.id) }
            }
            .labelsHidden()
            if let first = ex.courses.first, first.id == ex.pick, let d = CanvasCourse.day(first.exam) {
                Text(tr("Picked: the course with the nearest exam on Canvas, \(CanvasCourse.short(d)). The plan runs up to it.",
                        "Vald: kursen med närmast tenta på Canvas, \(CanvasCourse.short(d)). Planen går fram till den.",
                        "Gekozen: de cursus met het eerstvolgende tentamen op Canvas, \(CanvasCourse.short(d)). Het plan loopt tot dan."))
                    .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(tr("Build my plan", "Bygg min plan", "Maak mijn plan"), action: build)
                    .buttonStyle(PrimaryButtonStyle()).disabled(ex.pick.isEmpty).keyboardShortcut(.defaultAction)
                Button(tr("Another school", "En annan skola", "Een andere school"), action: other).buttonStyle(QuietButtonStyle())
            }
        }
    }
}

/// Which school's Canvas: Stockholm School of Economics to start with (Simeon starts there), shown by name. Change
/// searches Canvas's own public list of schools (canvas.instructure.com/api/v1/accounts/search, what Canvas's phone
/// app uses for Find my school: only the name typed goes, no sign-in), and a school picked fills in its address.
/// Its address can still be typed instead.
struct SchoolPicker: View {
    @Binding var host: String
    @Binding var school: String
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
