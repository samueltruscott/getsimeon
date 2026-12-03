import SwiftUI
import EventKit

/// Settings → Your time, here in the app (the study page's Settings → Your time): your hours, the weekend's, the days you
/// study, the days you can't, what each plan covers and when it starts, and Calendar. A change goes to the page through
/// TimeShare (GET/POST /time), as the home screen's sliders do; the page takes it when it's next open, and the page out of
/// sight at once, so the home screen and the Simeon calendar follow. A plan's start goes in on the page through Changes to
/// this plan, so it can be undone there.
struct YourTimeSettings: View {
    let summary: TodaySummary?
    @State private var now: TimeShare.Now? = nil
    @State private var awayFrom = Date()
    @State private var awayTo = Date()

    private var plans: [TodaySummary.SeasonRow] { SeasonShare.rows(summary).filter(\.plan) }
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    private func load() { now = TimeShare.now(summary?.time, rows: plans) }
    private func change(_ f: (inout TimeShare.Now) -> Void) {
        guard var n = now else { return }
        f(&n); now = n; TimeShare.set(n)
    }
    private func hours(_ h: Double) -> String { tr("\(SeasonCard.quarters(h)) h a day", "\(SeasonCard.quarters(h)) h om dagen", "\(SeasonCard.quarters(h)) u per dag") }

    /// The days to come, runs of days as one (the page's timeAwayRuns).
    static func runs(_ dates: [String]) -> [(from: String, to: String)] {
        var out: [(from: String, to: String)] = []
        for d in dates.sorted() {
            if let last = out.last, let l = day.date(from: last.to), let n = Calendar.current.date(byAdding: .day, value: 1, to: l), day.string(from: n) == d {
                out[out.count - 1].to = d
            } else { out.append((d, d)) }
        }
        return out
    }
    private func say(_ d: String) -> String {
        guard let x = Self.day.date(from: d) else { return d }
        let f = DateFormatter(); f.locale = Lang.locale; f.setLocalizedDateFormatFromTemplate("EEE d MMM"); return f.string(from: x)
    }
    private func addAway() {
        let a = min(awayFrom, awayTo), b = max(awayFrom, awayTo)
        var d = Calendar.current.startOfDay(for: a), out = Set(now?.away ?? []), n = 0
        while d <= b && n < 120 { out.insert(Self.day.string(from: d)); d = Calendar.current.date(byAdding: .day, value: 1, to: d) ?? b.addingTimeInterval(86400); n += 1 }
        change { $0.away = out.sorted() }
    }

    /// Monday first, as the page: a chip for each weekday, lit on the days you study.
    private var weekdays: some View {
        let f = DateFormatter(); f.locale = Lang.locale
        let names = f.shortWeekdaySymbols ?? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return HStack(spacing: 3) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let lit = !(now?.off ?? []).contains(d)
                Button {
                    change { n in
                        if lit { if n.off.count < 6 { n.off.append(d) } } else { n.off.removeAll { $0 == d } }
                        n.off.sort()
                        if n.off.contains(0) && n.off.contains(6) { n.weekend = nil }
                    }
                } label: {
                    Text(names[d].prefix(2)).font(Theme.font(11.5, lit ? .medium : .regular))
                        .frame(width: 25, height: 22)
                        .foregroundStyle(lit ? Color.white : Theme.secondary)
                        .background(lit ? Theme.accent : Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(names[d])
                .accessibilityValue(lit ? tr("You study", "Du pluggar", "Je studeert") : tr("Day off", "Ledig dag", "Vrije dag"))
            }
        }
    }

    private func dateBinding(_ id: String) -> Binding<Date> {
        Binding(get: { Self.day.date(from: now?.starts[id] ?? "") ?? today },
                set: { d in change { $0.starts[id] = Self.day.string(from: d) } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let n = now {
                SettingsCard(title: tr("Your hours", "Dina timmar", "Je uren")) {
                    SettingLine(tr("Time a day", "Tid om dagen", "Tijd per dag"),
                                info: tr("How long you study a day, shared by your plans. Each plan's share, and its own time if you give it one, are on the home screen: press the big number on This exam season.",
                                         "Hur länge du pluggar om dagen, delat mellan dina planer. Varje plans del, och dess egen tid om du ger den en, finns på startskärmen: tryck på den stora siffran under Den här tentaperioden.",
                                         "Hoe lang je per dag studeert, gedeeld door je plannen. Het deel van elk plan, en de eigen tijd als je die geeft, staan op het startscherm: druk op het grote getal bij Deze tentamenperiode."),
                                status: n.hours == nil ? tr("Simeon's guess, for now: 1½ h for each plan.", "Simeons gissning, tills vidare: 1½ h för varje plan.", "Simeons schatting, voorlopig: 1½ u voor elk plan.") : nil) {
                        if let h = n.hours {
                            Stepper(value: Binding(get: { h }, set: { v in change { $0.hours = (v * 4).rounded() / 4 } }), in: 0.25...14, step: 0.25) {
                                Text(hours(h)).font(Theme.font(12.5)).monospacedDigit()
                            }
                        } else {
                            Button(tr("Set your own", "Ställ in din egen", "Stel je eigen in")) {
                                change { $0.hours = max(1.5, (summary?.time?.hours ?? 3)) }
                            }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    .settingSpot("time.hours")
                    SettingLine(tr("Days you study", "Dagar du pluggar", "Dagen dat je studeert"),
                                info: tr("A day that isn't lit gets no study, and doesn't break your streak.", "En dag som inte är tänd får inget plugg, och bryter inte din svit.", "Een dag die niet oplicht krijgt geen studie, en breekt je reeks niet.")) { weekdays }
                        .settingSpot("time.days")
                    if n.hours != nil && !(n.off.contains(0) && n.off.contains(6)) {
                        SettingLine(tr("At weekends", "På helger", "In het weekend")) {
                            HStack(spacing: 8) {
                                if let w = n.weekend {
                                    Stepper(value: Binding(get: { w }, set: { v in change { $0.weekend = (v * 4).rounded() / 4 } }), in: 0.25...14, step: 0.25) {
                                        Text(hours(w)).font(Theme.font(12.5)).monospacedDigit()
                                    }
                                }
                                Picker("", selection: Binding(get: { n.weekend != nil }, set: { v in change { $0.weekend = v ? ($0.hours ?? 2) : nil } })) {
                                    Text(tr("The same", "Samma", "Hetzelfde")).tag(false)
                                    Text(tr("Different", "Annan", "Anders")).tag(true)
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 150)
                            }
                        }
                        .settingSpot("time.weekend")
                    }
                }
                SettingsCard(title: tr("Days you can't study", "Dagar du inte kan plugga", "Dagen dat je niet kunt studeren")) {
                    let runs = Self.runs(n.away.filter { $0 >= Self.day.string(from: today) })
                    if runs.isEmpty {
                        SettingLine(tr("None coming up", "Inga på gång", "Geen binnenkort"))
                    }
                    ForEach(runs, id: \.from) { r in
                        SettingLine(r.from == r.to ? say(r.from) : "\(say(r.from)) – \(say(r.to))") {
                            Button { change { $0.away.removeAll { $0 >= r.from && $0 <= r.to } } } label: {
                                Image(systemName: "xmark").font(Theme.font(11))
                            }
                            .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                            .help(tr("Take these days off the list", "Ta bort de här dagarna från listan", "Deze dagen van de lijst halen"))
                        }
                    }
                    SettingLine(tr("Add", "Lägg till", "Toevoegen"),
                                info: tr("A trip, a wedding, a week of other exams: no study on those days, and your streak is safe.", "En resa, ett bröllop, en vecka med andra tentor: inget plugg de dagarna, och din svit är säker.", "Een reis, een bruiloft, een week met andere tentamens: geen studie op die dagen, en je reeks is veilig.")) {
                        HStack(spacing: 6) {
                            DatePicker("", selection: $awayFrom, in: today..., displayedComponents: .date).labelsHidden().datePickerStyle(.field)
                            Text("–").foregroundStyle(Theme.secondary)
                            DatePicker("", selection: $awayTo, in: today..., displayedComponents: .date).labelsHidden().datePickerStyle(.field)
                            Button(tr("Add", "Lägg till", "Toevoegen"), action: addAway).buttonStyle(QuietButtonStyle())
                        }
                    }
                    .settingSpot("time.away")
                }
                if !plans.isEmpty {
                    SettingsCard(title: tr("What to cover", "Vad som ska ingå", "Wat erin moet")) {
                        ForEach(plans) { r in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(r.name).font(Theme.font(12.5)).foregroundStyle(Theme.text).lineLimit(2)
                                Picker("", selection: Binding(get: { n.aims[r.id] ?? "good" }, set: { a in change { $0.aims[r.id] = a } })) {
                                    ForEach(BuildGoal.aims, id: \.self) { Text(BuildGoal.aimName($0)).tag($0) }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
                                HStack(spacing: 8) {
                                    Toggle(tr("Not before", "Inte före", "Niet voor"), isOn: Binding(get: { !(n.starts[r.id] ?? "").isEmpty },
                                                                                                     set: { v in change { $0.starts[r.id] = v ? Self.day.string(from: Calendar.current.date(byAdding: .day, value: 7, to: today) ?? today) : "" } }))
                                        .toggleStyle(.checkbox).font(Theme.font(12))
                                    if !(n.starts[r.id] ?? "").isEmpty {
                                        DatePicker("", selection: dateBinding(r.id), displayedComponents: .date).labelsHidden().datePickerStyle(.field)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                    .settingSpot("time.cover")
                }
                SettingsCard(title: tr("In your calendar", "I din kalender", "In je agenda")) {
                    CalendarSetting().settingSpot("time.calendar")
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: summary) { _, _ in load() }
        .onReceive(NotificationCenter.default.publisher(for: TimeShare.changed)) { _ in load() }
    }
}

/// Keep it up to date in Calendar, switched here (the study page's In your calendar): macOS is asked here, in the app, the
/// app keeps whether it's on (CalendarSync.on, which every page follows), and the page out of sight hands it the list.
struct CalendarSetting: View {
    @State private var on = CalendarSync.on
    @State private var denied = EKEventStore.authorizationStatus(for: .event) == .denied
    @State private var busy = false

    private func set(_ v: Bool) {
        if !v { CalendarSync.on = false; on = false; return }
        busy = true
        CalendarSync.shared.askAccess { ok in
            DispatchQueue.main.async {
                busy = false; denied = !ok
                if ok { CalendarSync.on = true; on = true; NotificationCenter.default.post(name: TimeShare.movedHere, object: nil) }
                else { on = false }
            }
        }
    }

    var body: some View {
        SettingLine(tr("Keep it up to date in Calendar", "Håll den uppdaterad i Kalender", "Bijhouden in Agenda"),
                    info: tr("A calendar called Simeon in Apple's Calendar, always the same as your plans: your study blocks and exams. It reaches your phone the way your other calendars do. Simeon only ever touches that one calendar.",
                             "En kalender som heter Simeon i Apples Kalender, alltid samma som dina planer: dina studiepass och tentor. Den når din mobil som dina andra kalendrar. Simeon rör bara den kalendern.",
                             "Een agenda die Simeon heet in Apples Agenda, altijd gelijk aan je plannen: je studieblokken en tentamens. Hij komt op je telefoon zoals je andere agenda's. Simeon komt alleen aan die ene agenda."),
                    status: denied ? tr("Your Mac said no. Allow Simeon under System Settings → Privacy & Security → Calendars.", "Din Mac sa nej. Tillåt Simeon under Systeminställningar → Integritet och säkerhet → Kalendrar.", "Je Mac zei nee. Sta Simeon toe onder Systeeminstellingen → Privacy en beveiliging → Agenda's.")
                          : on ? tr("On: the Simeon calendar follows your plans.", "På: Simeon-kalendern följer dina planer.", "Aan: de Simeon-agenda volgt je plannen.") : nil,
                    tone: denied ? Theme.warn : Theme.good) {
            HStack(spacing: 8) {
                if on {
                    Button(tr("Remove it from Calendar", "Ta bort den från Kalender", "Uit Agenda halen")) {
                        busy = true
                        CalendarSync.shared.remove { _ in DispatchQueue.main.async { busy = false; on = CalendarSync.on } }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                SettingSwitch(on: Binding(get: { on }, set: set(_:))).disabled(busy)
            }
        }
    }
}

/// Study reminders, set here (the study page's Settings → Your time → Study reminders): on, where from, the times, the
/// pause, what they say and when they stop. The page works out what each says; the page out of sight does it at once, so
/// they're scheduled with no tab open. Each plan's own times, and every few days, stay on the page.
struct RemindersSettings: View {
    var openPage: () -> Void = {}
    @State private var r: [String: Any] = [:]
    @State private var heard = RemindShare.at > 0
    @State private var tick = 0

    private static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()

    /// The page's defaults (remG), under what's kept.
    private func load() {
        var d: [String: Any] = ["on": false, "via": "app", "skipDone": true, "stopAfterExam": true, "pause": "", "together": true, "sound": true,
                                "say": ["step": true, "left": true, "exam": true], "times": ["18:00"]]
        for (k, v) in RemindShare.remind { d[k] = v }
        r = d; heard = RemindShare.at > 0
    }
    private func set(_ k: String, _ v: Any) { r[k] = v; RemindShare.set(r); tick += 1 }
    private func flag(_ k: String) -> Binding<Bool> { Binding(get: { r[k] as? Bool ?? false }, set: { set(k, $0) }) }
    private func says(_ k: String) -> Binding<Bool> {
        Binding(get: { (r["say"] as? [String: Bool])?[k] ?? true }, set: { v in var s = r["say"] as? [String: Bool] ?? [:]; s[k] = v; set("say", s) })
    }
    private var times: [String] { (r["times"] as? [String]) ?? ["18:00"] }

    var body: some View {
        let on = r["on"] as? Bool ?? false
        Group {
          if !heard {
            // until a page has said how they're set, there's nothing here to change without undoing a choice made there
            SettingLine(tr("Set them here", "Ställ in dem här", "Stel ze hier in"),
                        status: tr("Open your study page once, and your reminders show here to change.", "Öppna din studiesida en gång, så visas dina påminnelser här och kan ändras.", "Open je studiepagina één keer, dan staan je herinneringen hier om te wijzigen.")) {
                Button(tr("Open study page", "Öppna studiesidan", "Studiepagina openen"), action: openPage).buttonStyle(QuietButtonStyle())
            }
          } else {
            SettingLine(tr("Remind me to study", "Påminn mig om att plugga", "Herinner me aan studeren"),
                        info: tr("A notification at the times you choose, saying where each plan has got to. From the app, they arrive even with Simeon shut, on the days your schedule gives a plan.",
                                 "En notis vid de tider du väljer, som säger var varje plan är. Från appen kommer de även när Simeon är stängd, de dagar ditt schema ger en plan.",
                                 "Een melding op de tijden die je kiest, met waar elk plan staat. Vanuit de app komen ze ook als Simeon dicht is, op de dagen die je schema aan een plan geeft.")) {
                SettingSwitch(on: flag("on"))
            }
            .settingSpot("reminders.on")
            if on {
                SettingLine(tr("Send them from", "Skicka dem från", "Versturen vanuit")) {
                    Picker("", selection: Binding(get: { r["via"] as? String ?? "app" }, set: { set("via", $0) })) {
                        Text(tr("Simeon app", "Simeon-appen", "Simeon-app")).tag("app")
                        Text(tr("Your browser", "Din webbläsare", "Je browser")).tag("browser")
                        Text(tr("Both", "Båda", "Allebei")).tag("both")
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
                SettingLine(tr("At", "Klockan", "Om")) {
                    HStack(spacing: 6) {
                        ForEach(Array(times.enumerated()), id: \.offset) { i, t in
                            DatePicker("", selection: Binding(get: { Self.hm.date(from: t) ?? Date() },
                                                              set: { d in var a = times; a[i] = Self.hm.string(from: d); set("times", Array(Set(a)).sorted()) }),
                                       displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field)
                            if times.count > 1 {
                                Button { var a = times; a.remove(at: i); set("times", a) } label: { Image(systemName: "xmark").font(Theme.font(10)) }
                                    .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                            }
                        }
                        if times.count < 8 {
                            Button(tr("+ Add a time", "+ Lägg till en tid", "+ Tijd toevoegen")) { set("times", Array(Set(times + ["12:00"])).sorted()) }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                }
                SettingLine(tr("Pause until", "Pausa till", "Pauzeren tot")) {
                    let p = r["pause"] as? String ?? ""
                    HStack(spacing: 6) {
                        if let d = Self.day.date(from: p) {
                            DatePicker("", selection: Binding(get: { d }, set: { set("pause", Self.day.string(from: $0)) }), in: Date()..., displayedComponents: .date)
                                .labelsHidden().datePickerStyle(.field)
                            Button(tr("Resume now", "Fortsätt nu", "Nu hervatten")) { set("pause", "") }.buttonStyle(QuietButtonStyle())
                        } else {
                            Button(tr("Pause…", "Pausa…", "Pauzeren…")) {
                                set("pause", Self.day.string(from: Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()))
                            }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }
                SettingLine(tr("What they say", "Vad de säger", "Wat erin staat")) {
                    HStack(spacing: 10) {
                        Toggle(tr("The next day", "Nästa dag", "De volgende dag"), isOn: says("step")).toggleStyle(.checkbox)
                        Toggle(tr("Questions to go", "Frågor kvar", "Vragen te gaan"), isOn: says("left")).toggleStyle(.checkbox)
                        Toggle(tr("Days to the exam", "Dagar till tentan", "Dagen tot het tentamen"), isOn: says("exam")).toggleStyle(.checkbox)
                    }
                    .font(Theme.font(12))
                }
                SettingLine(tr("Not once I've studied that day", "Inte när jag redan har pluggat den dagen", "Niet als ik die dag al heb gestudeerd")) { SettingSwitch(on: flag("skipDone")) }
                SettingLine(tr("One reminder when plans share a time", "En påminnelse när planer har samma tid", "Eén herinnering als plannen dezelfde tijd hebben")) { SettingSwitch(on: flag("together")) }
                SettingLine(tr("Stop after each plan's exam", "Sluta efter varje plans tenta", "Stoppen na het tentamen van elk plan")) { SettingSwitch(on: flag("stopAfterExam")) }
                SettingLine(tr("With a sound", "Med ljud", "Met geluid")) { SettingSwitch(on: flag("sound")) }
            }
          }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: RemindShare.changed)) { _ in load() }
    }
}

/// Put back… (Settings → Reminders & backups): the days there's a copy of, and one put back by the study page the next time
/// it's open, merged as its own Restore… does: anything newer is kept.
struct PutBackSetting: View {
    let openPage: () -> Void
    @State private var days: [String] = []
    @State private var asked: String? = nil
    @State private var confirm: String? = nil

    private func load() {
        days = Backups.days(key: "simeon_v1")
        asked = RestoreAsk.current?["day"] as? String
    }
    private func say(_ d: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let x = f.date(from: d) else { return d }
        let g = DateFormatter(); g.locale = Lang.locale; g.setLocalizedDateFormatFromTemplate("EEEE d MMMM"); return g.string(from: x)
    }

    var body: some View {
        SettingLine(tr("Put a day back", "Lägg tillbaka en dag", "Een dag terugzetten"),
                    info: tr("Your progress as it was at the end of a day, put back into your study page. Anything newer there is kept, so nothing is lost.",
                             "Dina framsteg som de var i slutet av en dag, tillbaka på din studiesida. Allt nyare där finns kvar, så inget går förlorat.",
                             "Je voortgang zoals die aan het eind van een dag was, terug op je studiepagina. Alles wat daar nieuwer is, blijft, dus er gaat niets verloren."),
                    status: asked.map { tr("Your study page puts back \(say($0)) the next time it's open.", "Din studiesida lägger tillbaka \(say($0)) nästa gång den är öppen.", "Je studiepagina zet \(say($0)) terug zodra hij weer open is.") },
                    tone: Theme.accent) {
            HStack(spacing: 6) {
                if asked != nil {
                    Button(tr("Cancel", "Avbryt", "Annuleren")) { RestoreAsk.cancel() }.buttonStyle(QuietButtonStyle())
                }
                Menu(tr("Put back…", "Lägg tillbaka…", "Terugzetten…")) {
                    if days.isEmpty { Text(tr("No days kept yet", "Inga dagar sparade än", "Nog geen dagen bewaard")) }
                    ForEach(days, id: \.self) { d in Button(say(d)) { confirm = d } }
                }
                .menuStyle(.borderlessButton).fixedSize().disabled(days.isEmpty)
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: RestoreAsk.changed)) { _ in load() }
        .alert(tr("Put back \(confirm.map(say) ?? "")?", "Lägga tillbaka \(confirm.map(say) ?? "")?", "\(confirm.map(say) ?? "") terugzetten?"),
               isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(tr("Put back", "Lägg tillbaka", "Terugzetten")) { if let d = confirm { RestoreAsk.ask(day: d); openPage() }; confirm = nil }
            Button(tr("Cancel", "Avbryt", "Annuleren"), role: .cancel) { confirm = nil }
        } message: {
            Text(tr("Your study page opens and puts it back. Anything newer there is kept.", "Din studiesida öppnas och lägger tillbaka den. Allt nyare där finns kvar.", "Je studiepagina opent en zet hem terug. Alles wat daar nieuwer is, blijft."))
        }
    }
}
