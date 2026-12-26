import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Today, on the home screen

/// The one thing to do next, across the home screen, as on the study page (todayStrip): the plan with the nearest exam not
/// done today (the summary's layout), what's left of its day, and Continue: the one
/// orange thing on the screen. Done for today once none's left. Pressing it anywhere opens that day.
struct TodayStrip: View {
    let summary: TodaySummary
    let open: (TodaySummary.Plan) -> Void
    var inCard = false   // inside TodayCard, which draws the card

    @State private var hovering = false

    private var shown: [TodaySummary.Plan] {
        (summary.layout ?? summary.plans.map(\.id)).compactMap { id in summary.plans.first { $0.id == id } }
    }

    var body: some View {
        let waiting = shown.filter { summary.waits($0) }
        if let plan = waiting.first ?? shown.first {
            let day = summary.day(plan), colour = Color(hex: plan.colour) ?? Theme.accent
            Button { open(plan) } label: {
                HStack(spacing: 14) {
                    Image(systemName: Self.symbol(plan.icon))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(colour, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(([plan.name, plan.finished ? nil : Self.unit(plan.unit) + " \(day.day)", Self.countdown(plan.exam)] as [String?]).compactMap { $0 }.joined(separator: " · "))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).lineLimit(1)
                        if !plan.finished {
                            Text(day.title).font(Theme.font(16, .medium)).foregroundStyle(Theme.text)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(status(plan, day, more: waiting.count - 1, left: !waiting.isEmpty))
                            .font(Theme.font(12)).foregroundStyle(waiting.isEmpty ? Theme.good : Theme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !waiting.isEmpty {
                        Text(tr("Continue →", "Fortsätt →", "Verder →"))
                            .font(Theme.font(13, .medium))
                            .foregroundStyle(Theme.onFill)
                            .padding(.vertical, 8).padding(.horizontal, 16)
                            .pill(hovering ? Theme.accent : Theme.fill)
                            .fixedSize()
                    }
                }
                .padding(inCard ? 0 : Look.glass ? 18 : 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(StripCard(inCard: inCard, hovering: hovering, tint: colour))
            }
            .buttonStyle(PressStyle())
            .onHover { hovering = $0 && !ShotHook.active }
            .animation(.easeOut(duration: 0.14), value: hovering)
            .help(tr("Open this in your plan", "Öppna det här i din plan", "Open dit in je plan"))
        }
    }

    private func status(_ plan: TodaySummary.Plan, _ day: TodaySummary.Day, more: Int, left: Bool) -> String {
        if !left { return tr("Done for today", "Klart för i dag", "Klaar voor vandaag") }
        var line: String
        if plan.finished { line = tr("Time for the mock and your weak spots", "Dags för provtentan och dina svaga punkter", "Tijd voor de proeftoets en je zwakke punten") }
        else if day.total == 0 { line = tr("Reading and notes", "Läsning och anteckningar", "Lezen en aantekeningen") }
        else {
            line = tr("\(day.done) of \(day.total) questions", "\(day.done) av \(day.total) frågor", "\(day.done) van \(day.total) vragen")
            if day.mins > 0 { line += " · \(day.mins) min" }
        }
        if more > 0 {
            line += " · " + tr("\(more) more \(more == 1 ? "plan" : "plans") today", "\(more) \(more == 1 ? "plan" : "planer") till i dag", "nog \(more) \(more == 1 ? "plan" : "plannen") vandaag")
        }
        return line
    }

    /// The page's unit, in the app's language.
    static func unit(_ u: String) -> String {
        switch u {
        case "Block": return tr("Block", "Block", "Blok")
        case "Week": return tr("Week", "Vecka", "Week")
        case "Session": return tr("Session", "Pass", "Sessie")
        default: return tr("Day", "Dag", "Dag")
        }
    }

    /// "12 days to go", or nil once the exam is past (or the plan has no date).
    static func countdown(_ exam: String, now: Date = Date()) -> String? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: exam) else { return nil }
        let cal = Calendar.current
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? -1
        switch n {
        case ..<0: return nil
        case 0: return tr("Exam today", "Tentan i dag", "Tentamen vandaag")
        case 1: return tr("Exam tomorrow", "Tentan i morgon", "Tentamen morgen")
        default: return tr("\(n) days to go", "\(n) dagar kvar", "nog \(n) dagen")
        }
    }

    /// The page's icons (LOOK_ICONS in build_app.py), as the nearest SF Symbol.
    static func symbol(_ icon: String) -> String {
        [ "book": "book.closed.fill", "cap": "graduationcap.fill", "coins": "dollarsign", "chart": "chart.bar.fill",
          "trend": "chart.line.uptrend.xyaxis", "calc": "plus.forwardslash.minus", "flask": "flask.fill",
          "atom": "atom", "code": "chevron.left.forwardslash.chevron.right", "globe": "globe.europe.africa.fill",
          "scales": "scalemass.fill", "briefcase": "briefcase.fill", "building": "building.columns.fill",
          "people": "person.2.fill", "heart": "heart.fill", "leaf": "leaf.fill", "bulb": "lightbulb.fill",
          "pencil": "pencil", "music": "music.note", "palette": "paintpalette.fill", "star": "star.fill"
        ][icon] ?? "book.closed.fill"
    }
}

/// A widget's card: rounded like the iPhone's, lifting a little under the pointer.
struct WidgetCard: ViewModifier {
    let hovering: Bool
    var tint: Color = Theme.accent

    func body(content: Content) -> some View {
        if Look.glass {
            let shape = RoundedRectangle(cornerRadius: Theme.radius.widget, style: .continuous)
            content
                .panel(shape)
                .overlay(shape.strokeBorder(tint.opacity(hovering ? 0.55 : 0), lineWidth: 1))
                .offset(y: hovering ? -2 : 0)
                .contentShape(shape)
        } else {
        content
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(hovering ? tint.opacity(0.7) : Theme.cardStroke))
            .shadow(color: .black.opacity(hovering ? 0.12 : 0.05), radius: hovering ? 10 : 5, y: hovering ? 4 : 2)
            .offset(y: hovering ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// Today's hours, as a ring round the student's picture, as on the study page (youRing): the time studied, all plans
/// together, against your goal's hours, in each plan's colour. None on a day off. Read on a later date than the page's,
/// today starts at 0.
struct HoursRing: View {
    let goal: TodaySummary.Goal
    var fresh = true
    var size: CGFloat = 38

    static func time(_ m: Int) -> String {
        let m = (m + 2) / 5 * 5, h = m / 60, r = m % 60, u = Lang.isDutch ? "u" : "h"
        return h > 0 ? (r > 0 ? "\(h) \(u) \(r) min" : "\(h) \(u)") : "\(r) min"
    }

    /// "Today: 1 h 15 of 2 h", for the picture's tooltip; nil on a day off.
    static func line(_ goal: TodaySummary.Goal, fresh: Bool) -> String? {
        guard goal.goal > 0 else { return nil }
        let done = time(fresh ? goal.done : 0), of = time(goal.goal)
        return tr("Today: \(done) of \(of)", "I dag: \(done) av \(of)", "Vandaag: \(done) van \(of)")
    }

    var body: some View {
        if goal.goal > 0 {
            ZStack {
                Circle().stroke(Theme.cardStroke, lineWidth: 2.5)
                if fresh {
                    ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                        Circle().trim(from: a.from, to: a.to)
                            .stroke(Color(hex: a.colour) ?? Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                }
            }
            .frame(width: size, height: size)
            .allowsHitTesting(false)
        }
    }

    /// The ring's parts, one after another, each the share of today's goal its plan studied.
    private var arcs: [(from: CGFloat, to: CGFloat, colour: String)] {
        var at: CGFloat = 0
        return goal.parts.compactMap { p in
            let len = min(1 - at, CGFloat(p.m) / CGFloat(max(1, goal.goal)))
            guard len > 0 else { return nil }
            defer { at += len }
            return (at, at + len, p.colour)
        }
    }
}

/// One of the home screen's quiet actions: an icon and a word, in the accent under the pointer.
struct HomeAction: View {
    let icon: String
    let title: String
    var enabled = true
    let go: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: go) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11.5, weight: .medium))
                Text(title).font(Theme.font(12.5, .medium)).lineLimit(1)
            }
            .foregroundStyle(hovering && enabled ? Theme.accent : Theme.secondary)
            .padding(.vertical, 7).padding(.horizontal, 11)
            .fixedSize()
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hovering = $0 && !ShotHook.active }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - the student

/// Their photo, or their initial, or a figure: round.
struct ProfileAvatar: View {
    let photo: NSImage?
    let name: String
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let photo {
                Image(nsImage: photo).resizable().scaledToFill()
            } else if let first = name.first {
                Text(String(first).uppercased()).font(Theme.font(size * 0.45, .medium)).foregroundStyle(Theme.onFill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.fill)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.45)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.card)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.cardStroke))
    }
}

/// The streak on the student's picture, as the study page has it: the flame and the days, orange once they've studied
/// today, grey until then; nothing until there's a streak.
struct StreakBadge: View {
    let streak: Profile.Streak

    var body: some View {
        if streak.days > 0 {
            HStack(spacing: 2) {
                Image(systemName: "flame.fill").font(.system(size: 8, weight: .bold))
                Text("\(streak.days)").font(Theme.font(10, .bold)).monospacedDigit()
            }
            .foregroundStyle(streak.today ? Color.white : Theme.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Capsule().fill(streak.today ? Theme.accent : Theme.card))
            .overlay(Capsule().stroke(Theme.bg, lineWidth: 1.5))
            .offset(x: 9, y: 6)
        }
    }
}

/// You: Your progress and streak (on the study page), then a name for Simeon to greet, and a photo. The name and photo
/// are on this Mac, and with a phone link sealed to the phone (profileOut on the page).
struct ProfileEditor: View {
    var streak = Profile.Streak()
    var openYou: () -> Void = {}
    @AppStorage(Profile.nameKey) private var name = ""
    @State private var photo: NSImage? = Profile.photo()
    @State private var dropping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: openYou) {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").foregroundStyle(streak.today ? Theme.accent : Theme.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Your progress and streak", "Dina framsteg och din svit", "Je voortgang en reeks"))
                            .font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                        Text(streak.days > 0 ? tr("\(streak.days)-day streak", "\(streak.days) dagar i rad", "\(streak.days) dagen op rij")
                                             : tr("No streak yet", "Ingen svit än", "Nog geen reeks"))
                            .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                }
                .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Look.glass ? Theme.lift : Theme.card))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Your streak, your days and your goal, in Simeon", "Din svit, dina dagar och ditt mål, i Simeon", "Je reeks, je dagen en je doel, in Simeon"))
            Text(tr("You", "Du", "Jij")).font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
            HStack(spacing: 14) {
                Button(action: choose) {
                    ProfileAvatar(photo: photo, name: name, size: 64)
                        .overlay(Circle().stroke(dropping ? Theme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .help(tr("Choose a photo", "Välj ett foto", "Kies een foto"))
                .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
                    guard let item = items.first else { return false }
                    _ = item.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async { if Profile.setPhoto(from: url) { photo = Profile.photo() } }
                    }
                    return true
                }
                VStack(alignment: .leading, spacing: 6) {
                    Button(photo == nil ? tr("Choose a photo…", "Välj ett foto…", "Kies een foto…") : tr("Change photo…", "Byt foto…", "Andere foto…"), action: choose)
                        .buttonStyle(SoftButtonStyle())
                    if photo != nil {
                        Button(tr("Remove photo", "Ta bort fotot", "Foto verwijderen")) { Profile.removePhoto(); photo = nil }
                            .buttonStyle(.plain).font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Your name", "Ditt namn", "Je naam")).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
                TextField(tr("What Simeon calls you", "Vad Simeon ska kalla dig", "Hoe Simeon je noemt"), text: $name)
                    .simeonField()
                    .onChange(of: name) { _, v in if v.count > 30 { name = String(v.prefix(30)) } }
            }
            Text(tr("On this Mac, for Simeon's hello. With your iPad or phone set up, your name and a small copy of the photo go to it too, encrypted.",
                    "På den här Macen, för Simeons hälsning. Med din iPad eller mobil inställd följer ditt namn och en liten kopia av fotot med dit, krypterade.",
                    "Op deze Mac, voor de begroeting van Simeon. Met je iPad of telefoon ingesteld gaan je naam en een kleine kopie van de foto daar ook heen, versleuteld."))
                .font(Theme.font(11)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 300)
    }

    private func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = false
        p.message = tr("A photo for Simeon to greet you with", "Ett foto som Simeon hälsar dig med", "Een foto waarmee Simeon je begroet")
        if p.runModal() == .OK, let u = p.url, Profile.setPhoto(from: u) { photo = Profile.photo() }
    }
}

extension Color {
    /// "#3e63dd" → the colour; nil if it isn't one.
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// The home screen with no exams on the season yet: the way into it, on the page.
struct SeasonSetupCard: View {
    let first: Bool     // the one orange thing, when nothing else on the screen is
    let enabled: Bool
    var plan = false    // there's a plan to add to it
    let open: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.accent.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Set up this exam season", "Lägg upp den här tentaperioden", "Stel deze tentamenperiode in"))
                    .font(Theme.font(14.5, .medium)).foregroundStyle(Theme.text)
                Text(plan ? tr("Add the plan you have, and write down your other exams.",
                               "Lägg till planen du har, och skriv upp dina andra tentor.",
                               "Voeg het plan toe dat je hebt, en schrijf je andere tentamens op.")
                          : tr("Write down your exams. You can build their plans whenever you're ready.",
                               "Skriv upp dina tentor. Du kan bygga planerna när du är redo.",
                               "Schrijf je tentamens op. Je kunt de plannen maken wanneer je er klaar voor bent."))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if first {
                Button(tr("Set up", "Lägg upp", "Instellen"), action: open).buttonStyle(PrimaryButtonStyle()).disabled(!enabled)
            } else {
                Button(tr("Set up", "Lägg upp", "Instellen"), action: open).buttonStyle(SoftButtonStyle()).disabled(!enabled)
            }
        }
        .padding(Look.glass ? 18 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(WidgetCard(hovering: false, tint: Theme.stroke2))
    }
}

private struct StripCard: ViewModifier {
    let inCard: Bool
    let hovering: Bool
    let tint: Color

    func body(content: Content) -> some View {
        if inCard { content.contentShape(Rectangle()) }
        else { content.modifier(WidgetCard(hovering: hovering, tint: tint)) }
    }
}

/// Today, its own card above This exam season: a heading and today's strip (the page's todayCard).
struct TodayCard: View {
    let summary: TodaySummary
    let open: (TodaySummary.Plan) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Today", "I dag", "Vandaag")).font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
            TodayStrip(summary: summary, open: open, inCard: true)
        }
        .padding(Look.glass ? 18 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(WidgetCard(hovering: false, tint: Theme.stroke2))
    }
}

struct SeasonCard: View {
    let rows: [TodaySummary.SeasonRow]
    var time: TodaySummary.Time? = nil
    let open: (TodaySummary.SeasonRow) -> Void
    let build: (TodaySummary.SeasonRow) -> Void
    let edit: () -> Void

    private func line(_ r: TodaySummary.SeasonRow) -> (String, Color) {
        if !r.plan { return (tr("No plan yet", "Ingen plan än", "Nog geen plan"), Theme.secondary) }
        let today = r.mins >= 5 ? tr("about \(HoursRing.time(r.mins)) today", "cirka \(HoursRing.time(r.mins)) i dag", "ongeveer \(HoursRing.time(r.mins)) vandaag") : nil
        let say: (String, Color)? = switch r.state {
        case "fits": (tr("It fits", "Det går ihop", "Het past"), Theme.good)
        case "tight": (tr("It's tight", "Det är tajt", "Het is krap"), Theme.secondary)
        case "short", "nodays": (tr("Doesn't fit", "Går inte ihop", "Past niet"), Theme.bad)
        case "done": (tr("All done", "Allt klart", "Helemaal klaar"), Theme.good)
        default: nil
        }
        return ([say?.0, today].compactMap { $0 }.joined(separator: " · "), say?.1 ?? Theme.secondary)
    }

    @State private var showTime = false
    @State private var hours: Double? = nil

    /// The newer of the page's summary and what was moved on the sliders (as TimeSliders.load).
    private func loadHours() {
        guard let time else { hours = nil; return }
        hours = TimeShare.at > (time.at ?? 0) ? (TimeShare.hours ?? time.hours) : time.hours
    }
    /// 4.25 → "4¼", as the page's fmtHours, without its "h".
    static func quarters(_ h: Double) -> String {
        let q = Int((h * 4).rounded()), w = q / 4, f = ["", "¼", "½", "¾"][q % 4]
        return w == 0 && !f.isEmpty ? f : "\(w)\(f)"
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows) { r in
                Button { r.plan ? open(r) : build(r) } label: {
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: r.colour) ?? Theme.secondary).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(Theme.font(13.5)).foregroundStyle(Theme.text).lineLimit(1)
                            let l = line(r)
                            if !l.0.isEmpty { Text(l.0).font(Theme.font(11.5)).foregroundStyle(l.1).lineLimit(1) }
                        }
                        Spacer(minLength: 8)
                        Text(TodayStrip.countdown(r.date) ?? (r.date.isEmpty ? tr("No date yet", "Inget datum än", "Nog geen datum") : ""))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).lineLimit(1)
                        if !r.plan { Text(tr("Build", "Bygg", "Maak")).font(Theme.font(12, .medium)).foregroundStyle(Theme.accent) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Time a day as one big figure beside the plans (the page's seasonHoursHTML); pressing it shows the sliders under them.
    private func bigHours(_ time: TodaySummary.Time, _ h: Double) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { showTime.toggle() } } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Self.quarters(h)).font(Theme.font(46, .light)).foregroundStyle(Theme.text).monospacedDigit()
                        .lineLimit(1).fixedSize()
                    Text(tr("h a day", "h om dagen", "u per dag")).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                        .lineLimit(1).fixedSize()
                }
                // until it's set, the link says so ("Set yours") instead of a line saying it's Simeon's guess
                let guess = TimeShare.at > (time.at ?? 0) ? TimeShare.hours == nil : time.assumed
                if !guess {
                    Text(tr("Shared by your plans", "Delas av dina planer", "Gedeeld door je plannen"))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
                Text(showTime ? tr("Done", "Klar", "Klaar") : guess ? tr("Set yours", "Ställ in din", "Stel de jouwe in") : tr("Change", "Ändra", "Wijzigen"))
                    .font(Theme.font(11.5, .medium)).foregroundStyle(Theme.accent).padding(.top, 4)
            }
            .frame(minWidth: 118, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr("Change your time a day", "Ändra din tid om dagen", "Je tijd per dag wijzigen"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode")).font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Button(tr("Edit", "Redigera", "Wijzigen"), action: edit).buttonStyle(SoftButtonStyle())
            }
            if let time, let hours, rows.contains(where: { $0.plan }) {
                HStack(alignment: .center, spacing: 16) {
                    bigHours(time, hours)
                    Rectangle().fill(Look.glass ? Theme.lift : Theme.stroke2).frame(width: 1)
                    list
                }
                .fixedSize(horizontal: false, vertical: true)
                if showTime {
                    Rectangle().fill(Look.glass ? Theme.lift : Theme.stroke2).frame(height: 1).padding(.vertical, 2)
                    TimeSliders(rows: rows.filter { $0.plan }, time: time)
                }
            } else {
                list
            }
        }
        .padding(Look.glass ? 18 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(WidgetCard(hovering: false, tint: Theme.stroke2))
        .onAppear(perform: loadHours)
        .onChange(of: time) { _, _ in loadHours() }
        .onReceive(NotificationCenter.default.publisher(for: TimeShare.changed)) { _ in loadHours() }
    }
}

/// Your time a day, as on the page's home screen (timeSliderHTML): Time a day, shared by your plans, and Per course, where a
/// plan can have its own time (Auto gives it back, 0 pauses it). A change goes to the page through TimeShare (GET/POST /time)
/// and shows here at once; the page takes it when it's next open, and its summary then says the same.
struct TimeSliders: View {
    let rows: [TodaySummary.SeasonRow]
    let time: TodaySummary.Time
    @State private var hours: Double = 1.5
    @State private var own: [String: Double] = [:]
    @State private var moved = false          // Time a day itself was moved, so it's no longer Simeon's guess
    @State private var open = false

    /// The newer of the page's summary and what was moved here.
    private func load() {
        let mine = TimeShare.at > (time.at ?? 0)
        hours = mine ? (TimeShare.hours ?? time.hours) : time.hours
        own = Dictionary(uniqueKeysWithValues: rows.map { r in
            let o = mine ? (TimeShare.own[r.id] ?? r.own ?? 0) : (r.own ?? 0)
            return (r.id, Double(o > 0 ? o : o < 0 ? 0 : Int((Double(r.mins) / 15).rounded()) * 15))
        })
        moved = mine ? TimeShare.hours != nil : !time.assumed
    }
    private func isOwn(_ r: TodaySummary.SeasonRow) -> Bool {
        let mine = TimeShare.at > (time.at ?? 0)
        return ((mine ? TimeShare.own[r.id] : nil) ?? r.own ?? 0) > 0
    }
    private var floor: Double { TimeShare.floor(ownMinutes: rows.filter(isOwn).map { own[$0.id] ?? 0 }) }
    private func send(_ changed: String? = nil, auto: Bool = false) {
        var map: [String: Int] = [:]
        for r in rows { map[r.id] = r.id == changed ? (auto ? 0 : Int(own[r.id] ?? 0) == 0 ? -1 : Int(own[r.id] ?? 0)) : (isOwn(r) ? Int(own[r.id] ?? 0) : 0) }
        // the plans' own times never add up to more than a day: the one just moved stops at what's left
        if let changed, let mine = map[changed], mine > 0 {
            let most = TimeShare.room(for: changed, own: map)
            if mine > most { map[changed] = most > 0 ? most : -1; own[changed] = Double(max(most, 0)) }
        }
        let owns = min(TimeShare.dayMax, Double(map.values.filter { $0 > 0 }.reduce(0, +)) / 60)
        if owns > hours, moved || !time.assumed { hours = (owns * 4).rounded(.up) / 4 }
        TimeShare.set(hours: moved || !time.assumed ? hours : nil, own: map)
    }
    private func say(_ m: Double) -> String { m <= 0 ? tr("Paused", "Pausad", "Gepauzeerd") : HoursRing.time(Int(m)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Time a day", "Tid om dagen", "Tijd per dag")).font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    Text(moved || !time.assumed ? tr("Shared by your plans", "Delas av dina planer", "Gedeeld door je plannen")
                         : tr("Simeon's guess: 1½ h for each plan", "Simeons gissning: 1½ h för varje plan", "Simeons schatting: 1½ u voor elk plan"))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 8)
                Text(HoursRing.time(Int(hours * 60))).font(Theme.font(13.5)).foregroundStyle(Theme.text).monospacedDigit()
            }
            Slider(value: $hours, in: floor...TimeShare.dayMax, step: 0.25) { editing in if !editing { moved = true; send() } }
                .tint(Theme.accent)
                .accessibilityLabel(tr("Time a day", "Tid om dagen", "Tijd per dag"))
            DisclosureGroup(isExpanded: $open) {
                VStack(spacing: 6) {
                    ForEach(rows) { r in
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: r.colour) ?? Theme.secondary).frame(width: 8, height: 8)
                            Text(r.name).font(Theme.font(12.5)).foregroundStyle(Theme.text).lineLimit(1).frame(width: 120, alignment: .leading)
                            Slider(value: Binding(get: { own[r.id] ?? 0 }, set: { own[r.id] = $0 }), in: 0...240, step: 15) { editing in if !editing { send(r.id) } }
                                .tint(Theme.accent).opacity(isOwn(r) ? 1 : 0.55)
                                .accessibilityLabel(tr("Time a day for \(r.name)", "Tid om dagen för \(r.name)", "Tijd per dag voor \(r.name)"))
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(isOwn(r) ? say(own[r.id] ?? 0) : (own[r.id] ?? 0) >= 5 ? tr("about \(say(own[r.id] ?? 0))", "cirka \(say(own[r.id] ?? 0))", "ongeveer \(say(own[r.id] ?? 0))") : tr("not today", "inte i dag", "vandaag niet"))
                                    .font(Theme.font(12)).foregroundStyle(Theme.text).monospacedDigit().lineLimit(1)
                                if isOwn(r) {
                                    Button(tr("Auto", "Auto", "Auto")) { send(r.id, auto: true) }.buttonStyle(.plain).font(Theme.font(11)).foregroundStyle(Theme.accent)
                                } else {
                                    Text(tr("Auto", "Auto", "Auto")).font(Theme.font(11)).foregroundStyle(Theme.secondary)
                                }
                            }
                            .frame(width: 84, alignment: .trailing)
                        }
                    }
                }
                .padding(.top, 6)
            } label: {
                Text(tr("Per course", "Per kurs", "Per cursus")).font(Theme.font(12)).foregroundStyle(Theme.secondary)
            }
        }
        .onAppear(perform: load)
        .onChange(of: time) { _, _ in load() }
        .onChange(of: rows) { _, _ in load() }
        .onReceive(NotificationCenter.default.publisher(for: TimeShare.changed)) { _ in load() }
    }
}

/// The step to do next is tinted with the accent.
struct StartStep<Act: View>: View {
    let done: Bool
    var next = false
    let title: String
    var line: String? = nil
    @ViewBuilder var action: () -> Act

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().strokeBorder(done ? Theme.good : next ? Theme.accent : Theme.stroke2, lineWidth: 1.5)
                if done {
                    Circle().fill(Theme.good)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.bg)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(14.5, .medium)).foregroundStyle(done ? Theme.secondary : Theme.text)
                    .strikethrough(done, color: Theme.stroke2)
                if let line, !done { Text(line).font(Theme.font(12.5)).foregroundStyle(Theme.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if !done { action() }
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .background(next ? Theme.accentSoft.opacity(0.5) : Color.clear)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? tr("Done", "Klart", "Klaar") : "")
    }
}

/// Do more: one button on the home screen for everything that isn't today's study, opening a grid of them,
/// each with a line on what it does.
struct DoMore: View {
    struct Item: Identifiable {
        let icon: String
        let title: String
        let line: String
        let go: () -> Void
        var id: String { title }
    }
    let items: [Item]
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Text(tr("Do more", "Gör mer", "Meer doen"))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .homeButtonLabel()
        }
        .buttonStyle(SoftButtonStyle())
        .popover(isPresented: $open, arrowEdge: .bottom) {
            LazyVGrid(columns: [GridItem(.fixed(250), spacing: 4), GridItem(.fixed(250))], alignment: .leading, spacing: 2) {
                ForEach(items) { i in
                    DoMoreRow(item: i) {
                        open = false
                        DispatchQueue.main.async { i.go() }    // once the popover's gone, so a sheet can open
                    }
                }
            }
            .padding(10)
        }
        .animation(.easeOut(duration: 0.15), value: open)
    }
}

private struct DoMoreRow: View {
    let item: DoMore.Item
    let go: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: go) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: item.icon).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hovering ? Theme.accent : Theme.secondary)
                    .frame(width: 30, height: 30)
                    .background(Look.glass ? Theme.lift : Theme.bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    Text(item.line).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(hovering ? (Look.glass ? Theme.lift : Theme.bg.opacity(0.6)) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 && !ShotHook.active }
    }
}

extension View {
    /// The home screen's buttons, all one height: a Soft button's label padded to a Primary's size.
    func homeButtonLabel() -> some View {
        font(Theme.font(14, .medium)).padding(.vertical, 3).padding(.horizontal, 6)
    }
}

/// This exam season, set up here (the page's Edit and Add an exam): every exam to come, each date to change, an exam written
/// down to remove or build, and Add an exam. A change goes to the page through SeasonShare (GET/POST /season) and shows on the
/// home screen at once; a plan's new date is put in on the page through its Changes to this plan, so it can be undone there.
/// Past exams holds the plans behind you, each with Bring back (a new date, and a clean start or not); a plan with no date
/// to pass has Finish. Both go to the page through SeasonShare too (`bring`, `done`).
/// Every name can be changed (the pencil, or pressing it: `names` for a plan). × takes an exam written down off at once; on a plan it
/// asks: Hide (its marks kept, with Undo, `hide`) or Delete (its folder to the Bin, as the page's Delete, then `gone`).
struct SeasonSheet: View {
    let rows: [TodaySummary.SeasonRow]
    var addable: [SeasonShare.Plan] = []     // plans that aren't on it yet: one just built, or hidden
    var past: [TodaySummary.PastRow] = []
    let pageAt: Double
    let build: (TodaySummary.SeasonRow) -> Void
    let delete: (String, @escaping (String?) -> Void) -> Void     // a plan's folder to the Bin; nil, or why not
    let more: (() -> Void)?
    let close: () -> Void

    @State private var name = ""
    @State private var hasDate = false
    @State private var date = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var said = ""
    @FocusState private var nameFocus: Bool
    @State private var bringing: String? = nil
    @State private var bringDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var bringClean = true
    @State private var showPast = false
    @State private var naming: String? = nil          // the row whose name is being written
    @State private var newName = ""
    @FocusState private var namingFocus: Bool
    @State private var asking: String? = nil          // the plan × was pressed on
    @State private var deleting: String? = nil
    @State private var hid: (id: String, name: String)? = nil     // just hidden, for Undo

    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    private func move(_ r: TodaySummary.SeasonRow, to d: Date) {
        let v = Self.day.string(from: d)
        guard v != r.date, v >= Self.day.string(from: today) else { return }
        let base = SeasonShare.base().exams
        if r.plan { SeasonShare.set(exams: base, dates: [r.id: v], pageAt: pageAt) }
        else { SeasonShare.set(exams: base.map { $0.id == r.id ? SeasonShare.Exam(id: $0.id, name: $0.name, date: v, at: $0.at) : $0 }, pageAt: pageAt) }
    }
    private func startNaming(_ r: TodaySummary.SeasonRow) {
        saveName()
        newName = r.name; naming = r.id; asking = nil
        DispatchQueue.main.async { namingFocus = true }
    }
    /// The name written, kept (Enter, pressing elsewhere, or Done); an empty one changes nothing.
    private func saveName() {
        guard let id = naming else { return }
        naming = nil
        let n = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard let r = rows.first(where: { $0.id == id }), !n.isEmpty, n != r.name else { return }
        let base = SeasonShare.base().exams
        if r.plan { SeasonShare.set(exams: base, names: [id: n], pageAt: pageAt) }
        else { SeasonShare.set(exams: base.map { $0.id == id ? SeasonShare.Exam(id: id, name: n, date: $0.date, at: $0.at) : $0 }, pageAt: pageAt) }
    }
    private func hide(_ id: String, _ name: String) {
        SeasonShare.set(exams: SeasonShare.base().exams, hide: [id: true], pageAt: pageAt)
        asking = nil; said = ""; hid = (id, name)
    }
    private func unhide(_ id: String) {
        SeasonShare.set(exams: SeasonShare.base().exams, hide: [id: false], pageAt: pageAt)
        hid = nil
    }
    private func deletePlan(_ id: String, _ name: String) {
        deleting = id; said = ""; hid = nil
        delete(id) { why in
            deleting = nil; asking = nil
            if why == nil { SeasonShare.set(exams: SeasonShare.base().exams, gone: [id], pageAt: pageAt) }
            said = why ?? tr("\(name) is deleted", "\(name) är raderad", "\(name) is verwijderd")
        }
    }
    /// × on a plan: what each choice does, under its row. A past exam is only deleted: it's out of the way already.
    private func askRemove(_ id: String, _ name: String, past: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(past ? tr("Delete \(name)? The plan goes, and so does all your progress on it. This can't be undone.",
                           "Radera \(name)? Planen försvinner, och alla dina framsteg i den också. Det går inte att ångra.",
                           "\(name) verwijderen? Het plan verdwijnt, en al je voortgang erin ook. Dit kan niet ongedaan worden gemaakt.")
                      : tr("Hide takes it off your home screen and keeps the plan and your marks. Delete removes the plan and all your progress on it, and can't be undone.",
                           "Dölj tar bort den från startskärmen och behåller planen och dina poäng. Radera tar bort planen och alla dina framsteg i den, och går inte att ångra.",
                           "Verbergen haalt het van je beginscherm en bewaart het plan en je punten. Verwijderen wist het plan en al je voortgang erin, en kan niet ongedaan worden gemaakt."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if !past { Button(tr("Hide", "Dölj", "Verbergen")) { hide(id, name) }.buttonStyle(SoftButtonStyle()) }
                Button { deletePlan(id, name) } label: {
                    Text(deleting == id ? tr("Deleting…", "Raderar…", "Verwijderen…") : tr("Delete the plan", "Radera planen", "Het plan verwijderen")).foregroundStyle(Theme.bad)
                }.buttonStyle(SoftButtonStyle())
                Button(tr("Cancel", "Avbryt", "Annuleren")) { asking = nil }.buttonStyle(SoftButtonStyle())
            }
            .disabled(deleting != nil)
        }
    }
    private func cross(_ help: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: "xmark").font(Theme.font(11)).frame(width: 18, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.secondary).help(help)
            .accessibilityLabel(tr("Remove \(name)", "Ta bort \(name)", "\(name) verwijderen"))
            .disabled(deleting != nil)
    }
    private func remove(_ r: TodaySummary.SeasonRow) {
        SeasonShare.set(exams: SeasonShare.base().exams.filter { $0.id != r.id }, pageAt: pageAt)
    }
    private func add() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { said = tr("Write the exam's name first", "Skriv tentans namn först", "Schrijf eerst de naam van het tentamen"); return }
        let v = hasDate ? Self.day.string(from: date) : ""
        if let p = SeasonShare.match(n, rows.filter(\.plan)) {
            if !v.isEmpty && v != p.date { move(p, to: date) }
            said = tr("That's \(p.name), already on the list", "Det är \(p.name), som redan finns på listan", "Dat is \(p.name), al op de lijst")
        } else if let r = SeasonShare.match(n, addable.map { TodaySummary.SeasonRow(id: $0.id, name: $0.name, colour: "", date: $0.exam, plan: true, state: "", mins: 0) }),
                  let p = addable.first(where: { $0.id == r.id }) {
            addPlan(p, on: !v.isEmpty ? v : p.exam >= Self.day.string(from: today) ? p.exam : "")      // a plan there is, by its name
        } else {
            SeasonShare.set(exams: SeasonShare.base().exams + [SeasonShare.Exam(id: SeasonShare.newID(), name: String(n.prefix(80)), date: v, at: Self.day.string(from: Date()))], pageAt: pageAt)
            said = ""
        }
        name = ""; hasDate = false; nameFocus = true
    }

    /// A plan there is, put on the season: shown (`hide` false), with its exam's date if there's one.
    private func addPlan(_ p: SeasonShare.Plan, on v: String) {
        SeasonShare.set(exams: SeasonShare.base().exams, dates: v.isEmpty ? [:] : [p.id: v], hide: [p.id: false], pageAt: pageAt)
        hid = nil
        said = tr("\(p.name) is on your exam season", "\(p.name) finns nu i din tentaperiod", "\(p.name) staat nu in je tentamenperiode")
    }
    private func addRow(_ p: SeasonShare.Plan) -> some View {
        let d = p.exam >= Self.day.string(from: today) ? Self.day.date(from: p.exam) : nil
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(Theme.font(13.5)).foregroundStyle(Theme.text).lineLimit(1)
                Text(d == nil ? tr("No date yet", "Inget datum än", "Nog geen datum") : TodayStrip.countdown(p.exam) ?? p.exam)
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(tr("Add", "Lägg till", "Toevoegen")) { addPlan(p, on: d == nil ? "" : p.exam) }.buttonStyle(SoftButtonStyle())
                .accessibilityLabel(tr("Add \(p.name)", "Lägg till \(p.name)", "\(p.name) toevoegen"))
        }
        .padding(.vertical, 4)
    }

    private func finish(_ r: TodaySummary.SeasonRow) {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        SeasonShare.set(exams: SeasonShare.base().exams, done: [r.id: iso.string(from: Date())], pageAt: pageAt)
        said = tr("\(r.name) is finished. It's under Past exams.", "\(r.name) är avslutad. Den finns under Tidigare tentor.", "\(r.name) is afgerond. Hij staat onder Eerdere tentamens.")
    }
    private func bring(_ p: TodaySummary.PastRow) {
        SeasonShare.set(exams: SeasonShare.base().exams, bring: ["id": p.id, "date": Self.day.string(from: bringDate), "clean": bringClean], pageAt: pageAt)
        bringing = nil
        said = tr("\(p.name) comes back the next time your study page opens.", "\(p.name) kommer tillbaka nästa gång din studiesida öppnas.", "\(p.name) komt terug zodra je studiepagina weer opent.")
    }
    private func pastRow(_ p: TodaySummary.PastRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1)
                    let when = Self.day.date(from: p.date).map { d -> String in let f = DateFormatter(); f.locale = Lang.locale; f.setLocalizedDateFormatFromTemplate("d MMM yyyy"); return f.string(from: d) }
                        ?? tr("Finished", "Avslutad", "Afgerond")
                    Text("\(when) · " + tr("\(p.done) of \(p.total) questions", "\(p.done) av \(p.total) frågor", "\(p.done) van \(p.total) vragen"))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if bringing != p.id {
                    Button(tr("Bring back", "Ta tillbaka", "Terughalen")) { bringing = p.id; bringClean = true; asking = nil }.buttonStyle(SoftButtonStyle())
                    cross(tr("Delete it", "Radera den", "Verwijderen"), p.name) { asking = asking == p.id ? nil : p.id }
                }
            }
            if asking == p.id { askRemove(p.id, p.name, past: true) }
            if bringing == p.id {
                HStack(spacing: 10) {
                    Text(tr("New exam date", "Nytt tentadatum", "Nieuwe tentamendatum")).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                    DatePicker("", selection: $bringDate, in: today..., displayedComponents: .date).labelsHidden().datePickerStyle(.field).frame(maxWidth: 130)
                    Spacer(minLength: 0)
                }
                Toggle(tr("Start clean. Your old marks are kept to look back at.", "Börja från början. Dina gamla poäng sparas så att du kan titta tillbaka.", "Opnieuw beginnen. Je oude punten blijven bewaard om terug te kijken."), isOn: $bringClean)
                    .toggleStyle(.checkbox).font(Theme.font(12))
                HStack(spacing: 8) {
                    Button(tr("Bring back", "Ta tillbaka", "Terughalen")) { bring(p) }.buttonStyle(PrimaryButtonStyle())
                    Button(tr("Cancel", "Avbryt", "Annuleren")) { bringing = nil }.buttonStyle(SoftButtonStyle())
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func row(_ r: TodaySummary.SeasonRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            rowLine(r)
            if asking == r.id { askRemove(r.id, r.name, past: false).padding(.leading, 19) }
        }
        .padding(.vertical, 4)
    }
    private func rowLine(_ r: TodaySummary.SeasonRow) -> some View {
        HStack(spacing: 10) {
            Circle().fill(Color(hex: r.colour) ?? Theme.secondary.opacity(0.5)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                if naming == r.id {
                    TextField(tr("Name", "Namn", "Naam"), text: $newName).simeonField().focused($namingFocus)
                        .onSubmit(saveName).onExitCommand { naming = nil }
                        .onChange(of: namingFocus) { _, on in if !on { saveName() } }
                } else {
                    Button { startNaming(r) } label: {
                        HStack(spacing: 6) {
                            Text(r.name).font(Theme.font(13.5)).foregroundStyle(Theme.text).lineLimit(1)
                            Image(systemName: "pencil").font(Theme.font(11)).foregroundStyle(Theme.secondary)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(tr("Rename it", "Byt namn på den", "Naam wijzigen"))
                    .accessibilityLabel(tr("Rename \(r.name)", "Byt namn på \(r.name)", "Naam van \(r.name) wijzigen"))
                }
                Text(r.plan ? (TodayStrip.countdown(r.date) ?? tr("No date yet", "Inget datum än", "Nog geen datum"))
                            : tr("No plan yet", "Ingen plan än", "Nog geen plan"))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let d = Self.day.date(from: r.date) {
                DatePicker("", selection: Binding(get: { d }, set: { move(r, to: $0) }), in: today..., displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.field).frame(maxWidth: 130, alignment: .trailing)
            } else {
                Button(tr("Add a date", "Lägg till datum", "Datum toevoegen")) {
                    move(r, to: Calendar.current.date(byAdding: .day, value: 30, to: today) ?? today)
                }
                .buttonStyle(.plain).font(Theme.font(12, .medium)).foregroundStyle(Theme.accent)
            }
            if r.plan && r.date.isEmpty {
                Button(tr("Finish", "Avsluta", "Afronden")) { finish(r) }.buttonStyle(SoftButtonStyle())
                    .help(tr("It's over: it leaves Today and takes none of your time", "Den är över: den lämnar I dag och tar ingen av din tid", "Het is voorbij: het verdwijnt uit Vandaag en kost je geen tijd"))
            }
            if !r.plan {
                Button(tr("Build", "Bygg", "Maak")) { build(r) }.buttonStyle(SoftButtonStyle())
            }
            cross(r.plan ? tr("Hide or delete it", "Dölj eller radera den", "Verbergen of verwijderen") : tr("Take it off the list", "Ta bort den från listan", "Van de lijst halen"), r.name) {
                if r.plan { saveName(); asking = asking == r.id ? nil : r.id } else { remove(r) }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode")).font(Theme.font(17, .semibold)).foregroundStyle(Theme.text)
                    Text(tr("Write down your exams. You can build their plans whenever you're ready.",
                            "Skriv upp dina tentor. Du kan bygga planerna när du är redo.",
                            "Schrijf je tentamens op. Je kunt de plannen maken wanneer je er klaar voor bent."))
                        .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 12)
                Button(tr("Done", "Klar", "Klaar")) { saveName(); close() }.buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(naming == nil ? .defaultAction : nil)      // Enter in a name keeps the name
                    .disabled(deleting != nil)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if rows.isEmpty && addable.isEmpty {
                        Text(tr("Nothing on it yet.", "Inget på den än.", "Er staat nog niets op."))
                            .font(Theme.font(12.5)).foregroundStyle(Theme.secondary).padding(.vertical, 6)
                    }
                    ForEach(rows) { row($0) }
                    if !addable.isEmpty {
                        Text(tr("Add a plan you have", "Lägg till en plan du har", "Een plan toevoegen dat je hebt"))
                            .font(Theme.font(12.5, .medium)).foregroundStyle(Theme.secondary).padding(.top, rows.isEmpty ? 0 : 10)
                        ForEach(addable) { addRow($0) }
                    }
                    if !past.isEmpty {
                        DisclosureGroup(isExpanded: $showPast) {
                            VStack(alignment: .leading, spacing: 4) { ForEach(past) { pastRow($0) } }.padding(.top, 6)
                        } label: {
                            Text(tr("Past exams (\(past.count))", "Tidigare tentor (\(past.count))", "Eerdere tentamens (\(past.count))"))
                                .font(Theme.font(12.5, .medium)).foregroundStyle(Theme.secondary)
                        }
                        .padding(.top, 10)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .panel()
                .padding(.horizontal, 20).padding(.vertical, 2)
            }
            .frame(minHeight: 120, maxHeight: 360)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Add an exam", "Lägg till en tenta", "Een tentamen toevoegen")).font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
                HStack(spacing: 10) {
                    TextField(tr("The exam, as you'd call it", "Tentan, som du kallar den", "Het tentamen, zoals jij het noemt"), text: $name)
                        .simeonField().focused($nameFocus).onSubmit(add)
                    Toggle(tr("Date", "Datum", "Datum"), isOn: $hasDate).toggleStyle(.checkbox).font(Theme.font(12.5))
                    if hasDate {
                        DatePicker("", selection: $date, in: today..., displayedComponents: .date).labelsHidden().datePickerStyle(.field).frame(maxWidth: 130)
                    }
                    Button(tr("Add", "Lägg till", "Toevoegen"), action: add).buttonStyle(SoftButtonStyle())
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let h = hid {
                    HStack(spacing: 8) {
                        Text(tr("\(h.name) is hidden. Your marks are kept.", "\(h.name) är dold. Dina poäng finns kvar.", "\(h.name) is verborgen. Je punten blijven bewaard."))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).lineLimit(1)
                        Button(tr("Undo", "Ångra", "Ongedaan maken")) { unhide(h.id) }
                            .buttonStyle(.plain).font(Theme.font(12, .medium)).foregroundStyle(Theme.accent)
                    }
                } else if !said.isEmpty { Text(said).font(Theme.font(12)).foregroundStyle(Theme.secondary) }
                if let more {
                    Button(tr("Open the season on your study page", "Öppna tentaperioden på din studiesida", "De tentamenperiode openen op je studiepagina"), action: more)
                        .buttonStyle(.plain).font(Theme.font(11.5)).foregroundStyle(Theme.accent).padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .panel()
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
        }
        .frame(width: 600)
        .background(Backdrop())
        .onAppear { if rows.isEmpty && addable.isEmpty { nameFocus = true } }
    }
}
