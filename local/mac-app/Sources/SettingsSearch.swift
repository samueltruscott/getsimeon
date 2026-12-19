import Foundation

/// Settings' sections, in the sidebar's order (the sheet itself is ContentView's `settingsSheet`). The ids are what the
/// app's own links name (`.settings("connection")`, SIMEON_SHOT_SCREEN's settings-<id>), so they stay as they are.
enum SettingsTab: String, CaseIterable {
    case time, general, appearance, home, desktop, studying, devices, connection, canvas, reminders, privacy, advanced

    var icon: String {
        switch self {
        case .time: return "clock"
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .home: return "house"
        case .desktop: return "macwindow"
        case .studying: return "timer"
        case .devices: return "ipad.and.iphone"
        case .connection: return "sparkles"
        case .canvas: return "globe"
        case .reminders: return "bell"
        case .privacy: return "hand.raised"
        case .advanced: return "slider.horizontal.3"
        }
    }

    var label: String {
        switch self {
        case .time: return tr("Your time", "Din tid", "Je tijd")
        case .general: return tr("General", "Allmänt", "Algemeen")
        case .appearance: return tr("How Simeon looks", "Hur Simeon ser ut", "Hoe Simeon eruitziet")
        case .home: return tr("Simeon home screen", "Simeons startskärm", "Startscherm van Simeon")
        case .desktop: return tr("miniSimeon & menu bar", "miniSimeon & menyraden", "miniSimeon & menubalk")
        case .studying: return tr("Studying", "Plugga", "Studeren")
        case .devices: return tr("iPad & phone", "iPad & mobil", "iPad & telefoon")
        case .connection: return tr("AI connection", "AI-anslutning", "AI-verbinding")
        case .canvas: return "Canvas"
        case .reminders: return tr("Reminders & backups", "Påminnelser & backup", "Herinneringen & back-ups")
        case .privacy: return tr("Privacy", "Integritet", "Privacy")
        case .advanced: return tr("Advanced", "Avancerat", "Geavanceerd")
        }
    }

    /// The line under the section's title: what it's for, in a sentence.
    var header: String {
        switch self {
        case .time: return tr("Your hours, the days you can't study, what each plan covers, and your calendar.", "Dina timmar, dagarna du inte kan plugga, vad varje plan täcker, och din kalender.", "Je uren, de dagen dat je niet kunt studeren, wat elk plan behandelt, en je agenda.")
        case .general: return tr("Language, and how Simeon starts and stays up to date.", "Språk, och hur Simeon startar och håller sig uppdaterad.", "Taal, en hoe Simeon opstart en up-to-date blijft.")
        case .appearance: return tr("Here and on your study page.", "Här och på din studiesida.", "Hier en op je studiepagina.")
        case .home: return tr("What you see when you open Simeon: pick what's on it.", "Det du ser när du öppnar Simeon: välj vad som finns där.", "Wat je ziet als je Simeon opent: kies wat erop staat.")
        case .desktop: return tr("Where Simeon waits when his window is closed.", "Där Simeon väntar när hans fönster är stängt.", "Waar Simeon wacht als zijn venster dicht is.")
        case .studying: return tr("The focus timer, and Simeon on your study page.", "Fokustimern, och Simeon på din studiesida.", "De focustimer, en Simeon op je studiepagina.")
        case .devices: return tr("Your plans on your iPad and phone, and a way back if your laptop breaks.", "Dina planer på din iPad och mobil, och en väg tillbaka om datorn går sönder.", "Je plannen op je iPad en telefoon, en een weg terug als je laptop kapotgaat.")
        case .connection: return tr("The AI that builds your plans and answers Ask Simeon: your own subscription.", "AI:n som bygger dina planer och svarar i Fråga Simeon: ditt eget abonnemang.", "De AI die je plannen maakt en Vraag het Simeon beantwoordt: je eigen abonnement.")
        case .canvas: return tr("Where your courses come from.", "Var dina kurser kommer ifrån.", "Waar je cursussen vandaan komen.")
        case .reminders: return tr("So you don't miss a day, or lose your progress.", "Så att du inte missar en dag, eller tappar dina framsteg.", "Zodat je geen dag mist, of je voortgang kwijtraakt.")
        case .privacy: return tr("What Simeon sends: never your name, your course or your plans.", "Vad Simeon skickar: aldrig ditt namn, din kurs eller dina planer.", "Wat Simeon verstuurt: nooit je naam, je cursus of je plannen.")
        case .advanced: return tr("Only for running Simeon from a copy of your own.", "Bara för att köra Simeon från en egen kopia.", "Alleen om Simeon vanuit een eigen kopie te draaien.")
        }
    }

    /// Advanced is only for running Simeon from a copy of your own: there in a copy without RELEASE (the repo's),
    /// and in any other once a section is ⌥-clicked.
    static func shown(advanced: Bool) -> [SettingsTab] { advanced ? allCases : allCases.filter { $0 != .advanced } }
}

/// One thing Settings' search can find (the line and its list over the sidebar, SettingsSidebar). `id` is the row's
/// `.settingSpot(id)` and what Recents keep, so it stays as it is whatever the language. A find with `study` set is on the
/// study page, under that section (`#/settings/<study>`); the others open their section here.
struct SettingFind: Equatable, Identifiable {
    let id: String
    var tab: SettingsTab? = nil
    var study: String? = nil
    let label: String
    let words: String

    var icon: String { tab?.icon ?? "safari" }
    var isSection: Bool { tab?.rawValue == id }
    /// The line under its name: where it is. A section is its own place.
    var place: String {
        if let tab { return isSection ? "" : tab.label }
        return tr("On your study page", "På din studiesida", "Op je studiepagina")
    }
}

/// The Mac's Settings are SwiftUI views with nothing to read, so what can be found is written out here: every row of every
/// section, and what's on the study page rather than here. A new row goes in `all` (the study page and the Windows app read
/// their own pages instead).
enum SettingsSearch {
    static let suggested = ["appearance.theme", "language", "assistant", "mini", "time.hours"]

    static func all(advanced: Bool = false) -> [SettingFind] {
        var out = SettingsTab.shown(advanced: advanced).map { SettingFind(id: $0.rawValue, tab: $0, label: $0.label, words: $0.header) }
        out += rows
        if advanced { out += advancedRows }
        return out + studyRows
    }

    /// Finish (Glass, Grey glass, Solid or Matte) is there only on a Mac with glass, macOS 26 and later (Glass.swift): after Appearance.
    private static var rows: [SettingFind] {
        var out = fixedRows
        if #available(macOS 26.0, *), let i = out.firstIndex(where: { $0.id == "appearance.theme" }) {
            out.insert(.init(id: "finish", tab: .appearance, label: tr("Finish", "Yta", "Afwerking"),
                             words: tr("glass grey gray solid matte liquid flat look old classic", "glas grått grå fast matt flytande platt utseende gamla klassisk",
                                       "glas grijs effen mat vloeibaar vlak uiterlijk oude klassiek")), at: i + 1)
        }
        // Snow is there only at Christmas (Snow.swift): after Finish, or Appearance
        if Season.christmas(), let i = out.lastIndex(where: { $0.id == "finish" || $0.id == "appearance.theme" }) {
            out.insert(.init(id: "snow", tab: .appearance, label: tr("Snow", "Snö", "Sneeuw"),
                             words: tr("christmas winter snowflakes falling december festive animation", "jul vinter snöflingor faller december festlig animation",
                                       "kerst winter sneeuwvlokken vallen december feestelijk animatie")), at: i + 1)
        }
        return out
    }

    private static var fixedRows: [SettingFind] { [
        .init(id: "time.hours", tab: .time, label: tr("Your hours", "Dina timmar", "Je uren"),
              words: tr("your time goal a day schedule", "din tid mål om dagen schema", "je tijd doel per dag schema")),
        .init(id: "time.days", tab: .time, label: tr("Days you study", "Dagar du pluggar", "Dagen dat je studeert"),
              words: tr("weekdays weekend off", "veckodagar helg ledig", "weekdagen weekend vrij")),
        .init(id: "time.away", tab: .time, label: tr("Days you can't study", "Dagar du inte kan plugga", "Dagen dat je niet kunt studeren"),
              words: tr("holiday vacation away off", "semester lov ledig borta", "vakantie vrij weg")),
        .init(id: "time.cover", tab: .time, label: tr("What to cover", "Vad som ska ingå", "Wat erin moet"),
              words: tr("essentials full plan everything aim not before start", "det viktigaste hela planen allt mål inte före start", "essentie volledig plan alles doel niet voor start")),
        .init(id: "time.calendar", tab: .time, label: tr("In your calendar", "I din kalender", "In je agenda"),
              words: tr("apple calendar keep up to date", "apple kalender håll uppdaterad", "apple agenda bijhouden")),
        .init(id: "language", tab: .general, label: tr("Language", "Språk", "Taal"),
              words: tr("swedish dutch english svenska nederlands translate", "svenska engelska nederländska english översätt", "zweeds nederlands engels english vertalen")),
        .init(id: "login", tab: .general, label: tr("Open Simeon when you log in", "Öppna Simeon när du loggar in", "Simeon openen als je inlogt"),
              words: tr("startup start automatically", "start automatiskt", "opstarten automatisch")),
        .init(id: "updates", tab: .general, label: tr("Updates", "Uppdateringar", "Updates"),
              words: tr("version new latest check", "version ny senaste kontrollera", "versie nieuw nieuwste controleren")),
        .init(id: "appearance.theme", tab: .appearance, label: tr("Appearance", "Utseende", "Weergave"),
              words: tr("theme dark mode light night midnight auto", "tema mörkt läge ljust natt midnatt auto", "thema donkere modus licht nacht middernacht auto")),
        .init(id: "accent", tab: .appearance, label: tr("Accent", "Accentfärg", "Accentkleur"),
              words: tr("colour color orange blue green purple pink graphite", "färg orange blå grön lila rosa grafit", "kleur oranje blauw groen paars roze grafiet")),
        .init(id: "font", tab: .appearance, label: tr("Font", "Typsnitt", "Lettertype"),
              words: tr("typeface plain easy to read serif verdana", "enkelt lättläst antikva verdana", "eenvoudig makkelijk leesbaar schreef verdana")),
        .init(id: "size", tab: .appearance, label: tr("Text size", "Textstorlek", "Tekstgrootte"),
              words: tr("bigger smaller zoom", "större mindre zooma", "groter kleiner zoomen")),
        .init(id: "voice", tab: .appearance, label: tr("Simeon's voice", "Simeons ton", "De toon van Simeon"),
              words: tr("kind cheeky tone", "snäll kaxig", "vriendelijk brutaal")),
        .init(id: "descriptions", tab: .appearance, label: tr("Descriptions", "Beskrivningar", "Beschrijvingen"),
              words: tr("short full tips", "korta fullständiga tips", "kort volledig tips")),
        .init(id: "hometoday", tab: .home, label: tr("Today's plans", "Dagens planer", "De plannen van vandaag"),
              words: tr("home screen strip continue today plans show hide", "startskärm remsa fortsätt idag planer visa dölj", "startscherm strook verder vandaag plannen tonen verbergen")),
        .init(id: "homeseason", tab: .home, label: tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode"),
              words: tr("home screen exams season card show hide", "startskärm tentor period kort visa dölj", "startscherm tentamens periode kaart tonen verbergen")),
        .init(id: "homestreak", tab: .home, label: tr("Your streak, on your picture", "Din svit, på din bild", "Je reeks, op je foto"),
              words: tr("home screen flame days in a row badge show hide", "startskärm låga dagar i rad märke visa dölj", "startscherm vlam dagen op rij badge tonen verbergen")),
        .init(id: "homebuttons", tab: .home, label: tr("New plan, My plans and Do more", "Ny plan, Mina planer och Gör mer", "Nieuw plan, Mijn plannen en Meer doen"),
              words: tr("home screen buttons row show hide", "startskärm knappar rad visa dölj", "startscherm knoppen rij tonen verbergen")),
        .init(id: "homechat", tab: .home, label: tr("Chat with Simeon on the home screen", "Chatta med Simeon på startskärmen", "Chatten met Simeon op het startscherm"),
              words: tr("ask line", "fråga rad", "vraag regel")),
        .init(id: "mini", tab: .desktop, label: tr("miniSimeon, on the side of your screen", "miniSimeon, vid kanten av skärmen", "miniSimeon, aan de rand van je scherm"),
              words: tr("tab edge widget", "flik kant", "tabje rand")),
        .init(id: "minilook", tab: .desktop, label: tr("miniSimeon's colour, size and side", "miniSimeons färg, storlek och sida", "De kleur, grootte en kant van miniSimeon"),
              words: tr("left right transparent opacity", "vänster höger genomskinlig", "links rechts doorzichtig")),
        .init(id: "miniopens", tab: .desktop, label: tr("When it opens", "När den öppnas", "Als het opengaat"),
              words: tr("minisimeon card hello streak goal plans", "minisimeon kort hälsning svit mål planer", "minisimeon kaart begroeting reeks doel plannen")),
        .init(id: "menubar", tab: .desktop, label: tr("Simeon in the menu bar", "Simeon i menyraden", "Simeon in de menubalk"),
              words: tr("status icon top", "statusikon", "statusicoon")),
        .init(id: "focus", tab: .studying, label: tr("Focus timer", "Fokustimer", "Focustimer"),
              words: tr("pomodoro break minutes", "pomodoro paus minuter", "pomodoro pauze minuten")),
        .init(id: "pagesimeon", tab: .studying, label: tr("Simeon along the bottom", "Simeon längs nederkanten", "Simeon langs de onderkant"),
              words: tr("squirrel study page hide comes out", "ekorre studiesidan gömmer kommer fram", "eekhoorn studiepagina verstopt tevoorschijn")),
        .init(id: "moti", tab: .studying, label: tr("Motivational messages", "Peppande meddelanden", "Motiverende berichten"),
              words: tr("quote countdown exam", "citat nedräkning tenta", "citaat aftelling tentamen")),
        .init(id: "tips", tab: .studying, label: tr("Tips", "Tips", "Tips"),
              words: tr("how to use hide help lines", "så använder du dölj hjälp", "zo gebruik je verbergen hulp")),
        .init(id: "phone", tab: .devices, label: tr("On your iPad & phone", "På din iPad och i mobilen", "Op je iPad en telefoon"),
              words: tr("sync mobile link qr code", "synka mobil länk qr kod", "synchroniseren mobiel koppeling qr code")),
        .init(id: "recovery", tab: .devices, label: tr("If your laptop breaks", "Om datorn går sönder", "Als je laptop kapotgaat"),
              words: tr("recovery code restore new computer second mac", "återställningskod ny dator andra mac", "herstelcode nieuwe computer tweede mac")),
        .init(id: "assistant", tab: .connection, label: tr("Your assistant", "Din assistent", "Je assistent"),
              words: tr("claude code chatgpt codex ollama subscription ai sign in", "claude code chatgpt codex ollama abonnemang ai logga in", "claude code chatgpt codex ollama abonnement ai inloggen")),
        .init(id: "training", tab: .connection, label: tr("Training", "Träning", "Training"),
              words: tr("turn off privacy data model", "stäng av integritet data modell", "uitzetten privacy gegevens model")),
        .init(id: "checks", tab: .connection, label: tr("Check everything", "Kontrollera allt", "Alles controleren"),
              words: tr("problem not working fix test", "problem fungerar inte fixa test", "probleem werkt niet oplossen test")),
        .init(id: "ask", tab: .connection, label: tr("Answer questions from Simeon in the browser", "Svara på frågor från Simeon i webbläsaren", "Vragen van Simeon in de browser beantwoorden"),
              words: tr("ask simeon study page", "fråga simeon studiesidan", "vraag het simeon studiepagina")),
        .init(id: "inclaude", tab: .connection, label: tr("Use Simeon inside Claude and Codex", "Använd Simeon i Claude och Codex", "Simeon gebruiken in Claude en Codex"),
              words: tr("mcp connector skill", "mcp koppling skill", "mcp koppeling skill")),
        .init(id: "nocanvas", tab: .canvas, label: tr("No Canvas? Use a folder", "Ingen Canvas? Använd en mapp", "Geen Canvas? Gebruik een map"),
              words: tr("files own materials blackboard moodle brightspace folder", "filer eget material mapp", "bestanden eigen materiaal map")),
        .init(id: "canvashost", tab: .canvas, label: tr("Your school's Canvas", "Din skolas Canvas", "De Canvas van je onderwijsinstelling"),
              words: tr("address university instructure", "adress universitet instructure", "adres universiteit instructure")),
        .init(id: "reminders.study", tab: .reminders, label: tr("Study reminders", "Studiepåminnelser", "Studieherinneringen"),
              words: tr("notifications alerts", "notiser aviseringar", "meldingen notificaties")),
        .init(id: "backups", tab: .reminders, label: tr("Backups", "Säkerhetskopior", "Back-ups"),
              words: tr("backup restore save", "backup återställ spara", "backup herstellen opslaan")),
        .init(id: "counts", tab: .privacy, label: tr("Send Sam anonymous counts, to make Simeon better", "Skicka anonyma summor till Sam, för att göra Simeon bättre", "Anonieme totalen naar Sam sturen, om Simeon te verbeteren"),
              words: tr("analytics statistics data", "statistik data", "statistieken gegevens")),
    ] }

    private static var advancedRows: [SettingFind] { [
        .init(id: "root", tab: .advanced, label: tr("Simeon folder", "Simeon-mapp", "Simeon-map"), words: ""),
        .init(id: "python", tab: .advanced, label: "Python", words: ""),
        .init(id: "workdir", tab: .advanced, label: tr("Working dir", "Arbetsmapp", "Werkmap"), words: tr("folder", "mapp", "map")),
    ] }

    /// On the study page, not in this sheet: choosing one opens it there.
    private static var studyRows: [SettingFind] { [
        .init(id: "study.plans", study: "plan", label: tr("Your plans", "Dina planer", "Je plannen"),
              words: tr("rename hide start again delete dates", "byt namn dölj börja om radera datum", "hernoemen verbergen opnieuw beginnen verwijderen data")),
    ] }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// What matches, best first: every word in its name, or starting a word in what's said about it. A name starting with
    /// what's typed comes first, then a word in it, then anywhere in it, then the words alone.
    static func find(_ query: String, in items: [SettingFind]) -> [SettingFind] {
        let f = fold(query), parts = f.split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return [] }
        func startsWord(_ t: String, _ w: String) -> Bool { t.hasPrefix(w) || t.contains(" " + w) || t.contains("-" + w) }
        let ranked: [(item: SettingFind, rank: Int, at: Int)] = items.enumerated().compactMap { i, it in
            let l = fold(it.label), rest = fold(it.words + " " + (it.tab?.label ?? ""))
            guard parts.allSatisfy({ l.contains($0) || startsWord(rest, $0) }) else { return nil }
            let rank = l.hasPrefix(f) ? 0 : startsWord(l, f) ? 1 : l.contains(f) ? 2 : parts.allSatisfy({ l.contains($0) }) ? 3 : 4
            return (it, rank, i)
        }
        return ranked.sorted { ($0.rank, $0.at) < ($1.rank, $1.at) }.map(\.item)
    }

    /// Recents, kept as ids a line each: this one first, four at most.
    static func remember(_ id: String, in recent: String) -> String {
        ([id] + recent.split(separator: "\n").map(String.init).filter { $0 != id }).prefix(4).joined(separator: "\n")
    }
}
