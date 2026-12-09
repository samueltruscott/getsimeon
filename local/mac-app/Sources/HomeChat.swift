import Foundation

/// "What do you want to do today?" on the home screen: the student says it in their own
/// words, and Simeon answers with a line and the buttons that do it. Plain requests ("build
/// a plan", "flashcards for macro") are understood at once, here, with no assistant; the
/// rest goes to Claude Code or Codex, which knows what the app can do and which plans there
/// are, and answers with links, the way Ask Simeon does on the page.
enum HomeChat {
    /// Where an answer can take them: anywhere in the Mac app, and any page of any plan in the
    /// browser. `plan` is a plan's id, when it's about one.
    enum Go: Equatable {
        case build, update(String?), cards(String?), open(String?), ask(String?), share, settings, help
        /// A page of a plan in the browser: `page` as the study page names it, `arg` a day's
        /// number or a topic's tag, for the pages that take one.
        case page(String?, String, String?)
        case canvas, versions(String?), updates, backups

        /// The study page's pages, as Simeon's chat may name them, and what each is called.
        static let pages: [(String, String, String, String)] = [
            ("dash", "Today", "I dag", "Vandaag"), ("plan", "The plan", "Planen", "Het plan"), ("day", "Day", "Dag", "Dag"),
            ("practice", "Practice", "Öva", "Oefenen"), ("worked", "Worked examples", "Lösta exempel", "Uitgewerkte voorbeelden"),
            ("ref", "Formula sheet", "Formelblad", "Formuleblad"), ("cards", "Flashcards", "Flashcards", "Flashcards"),
            ("notes", "Your notes", "Dina anteckningar", "Je aantekeningen"), ("board", "Ask Simeon", "Fråga Simeon", "Vraag het Simeon"),
            ("chat", "Chat with Simeon", "Chatta med Simeon", "Chat met Simeon"), ("canvas", "The Desk", "Läsbordet", "Het Bureau"),
            ("map", "Course map", "Kurskarta", "Cursuskaart"), ("prog", "Progress", "Framsteg", "Voortgang"),
            ("settings", "Its settings", "Dess inställningar", "De instellingen"),
        ]

        /// The button's words.
        func label(plans: [PlanInfo]) -> String {
            func plan(_ id: String?) -> PlanInfo? { id.flatMap { i in plans.first { $0.id == i } } }
            func name(_ id: String?) -> String? { plan(id)?.name }
            switch self {
            case .build: return tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")
            case .update(let p): return name(p).map { tr("Update \($0)", "Uppdatera \($0)", "\($0) bijwerken") } ?? tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken")
            case .cards(let p): return name(p).map { tr("Make flashcards for \($0)", "Gör flashcards för \($0)", "Flashcards maken voor \($0)") } ?? tr("Make flashcards", "Gör flashcards", "Flashcards maken")
            case .open(let p): return name(p).map { tr("Open \($0)", "Öppna \($0)", "Open \($0)") } ?? tr("Open Simeon", "Öppna Simeon", "Open Simeon")
            case .ask(let p): return name(p).map { tr("Ask about \($0)", "Fråga om \($0)", "Vraag over \($0)") } ?? tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon")
            case .share: return tr("Tell a friend about Simeon", "Berätta om Simeon för en kompis", "Vertel een vriend over Simeon")
            case .settings: return tr("Settings", "Inställningar", "Instellingen")
            case .help: return tr("Getting started", "Kom igång", "Aan de slag")
            case .canvas: return tr("Get a course from Canvas", "Hämta en kurs från Canvas", "Haal een cursus uit Canvas")
            case .versions(let p): return name(p).map { tr("Versions of \($0)", "Versioner av \($0)", "Versies van \($0)") } ?? tr("A plan's versions", "En plans versioner", "De versies van een plan")
            case .updates: return tr("Update Simeon", "Uppdatera Simeon", "Simeon bijwerken")
            case .backups: return tr("Your backups", "Dina säkerhetskopior", "Je back-ups")
            case .page(let p, let page, let arg):
                let words = Self.pages.first { $0.0 == page }.map { tr($0.1, $0.2, $0.3) } ?? page
                var what = words
                if page == "day", let a = arg, let n = Int(a) {
                    let title = plan(p).flatMap { n >= 1 && n <= $0.days.count ? $0.days[n - 1] : nil } ?? ""
                    what = tr("Day \(n)", "Dag \(n)", "Dag \(n)") + (title.isEmpty ? "" : " · " + (title.count > 26 ? String(title.prefix(24)) + "…" : title))
                } else if page == "practice", arg == "todo" {
                    what = tr("Questions not done yet", "Frågor som inte är gjorda", "Vragen die nog niet gedaan zijn")
                } else if page == "practice", arg == "weak" {
                    what = tr("Questions below 70%", "Frågor under 70 %", "Vragen onder 70%")
                } else if page == "practice", let a = arg, let pl = plan(p), let i = pl.tags.firstIndex(of: a), i < pl.topics.count {
                    what = tr("Practise \(pl.topics[i])", "Öva \(pl.topics[i])", "Oefen \(pl.topics[i])")
                }
                return name(p).map { "\($0): \(what)" } ?? what
            }
        }

        /// Whether a link names something there is: a plan that's here, a page it has, a day it
        /// has, a topic it has. One that doesn't is dropped rather than shown going nowhere.
        func real(in plans: [PlanInfo]) -> Bool {
            guard case .page(let p, let page, let arg) = self else { return true }
            guard Self.pages.contains(where: { $0.0 == page }) else { return false }
            guard let id = p, let pl = plans.first(where: { $0.id == id }) else { return p == nil && page == "dash" }
            switch page {
            case "worked", "notes": return pl.pages.contains(page)
            case "day": return arg.flatMap(Int.init).map { $0 >= 1 && $0 <= pl.days.count } ?? false
            case "practice": return arg.map { pl.tags.contains($0) || $0 == "todo" || $0 == "weak" } ?? true
            default: return true
            }
        }
    }

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let question: String
        var answer: String = ""
        var links: [Go] = []
        var waiting = false
        var failed = false
        var unconnected = false
    }

    // MARK: - understood here

    /// A request plain enough to answer without the assistant, or nil.
    static func quick(_ text: String, plans: [PlanInfo]) -> (String, [Go])? {
        let t = " " + text.lowercased() + " "
        let plan = mentioned(t, plans: plans) ?? (plans.count == 1 ? plans.first?.id : nil)
        let info = plans.first { $0.id == plan }
        // Whole words only ("import" isn't "important", "share" isn't "shares", "version" isn't "conversion");
        // a phrase is its words in a row, and a last word ending in * is any word starting so ("remind*").
        // A long sentence is a real question for the assistant, and a lone word that can mean something
        // in a course too ("progress", "formula") counts only when it's all, or nearly all, that was said.
        let words = Self.words(text)
        guard words.count <= 12 else { return nil }
        let short = words.count <= 3
        func has(_ phrases: [String]) -> Bool { phrases.contains { Self.said($0, in: words) } }
        func alone(_ phrases: [String]) -> Bool { short && has(phrases) }
        func page(_ p: String, _ arg: String? = nil) -> Go { .page(plan, p, arg) }
        // the app itself, before anything a plan could mean
        if has(["update simeon", "new version", "update the app", "uppdatera simeon", "ny version", "uppdatera appen"]) {
            return (tr("Here's what's new in Simeon, and the button to update.", "Här är det som är nytt i Simeon, och knappen för att uppdatera.", "Dit is er nieuw in Simeon, en de knop om bij te werken."), [.updates])
        }
        if has(["backup*", "back up", "säkerhetskopi*", "back-up*"]) {
            return (tr("While the app is open, it keeps a copy of your progress on this Mac.", "Medan appen är öppen sparar den en kopia av dina framsteg på den här Macen.", "Zolang de app open is, bewaart hij een kopie van je voortgang op deze Mac."), [.backups, .settings])
        }
        if has(["versions", "older version", "old version", "earlier version", "previous version", "go back to", "restore an", "restore my", "restore the",
                "versioner", "äldre version", "tidigare version", "återställ*", "gå tillbaka", "oudere versie", "vorige versie", "versies"]) || alone(["version", "restore"]) {
            return (tr("Every version of a plan is kept: go back to any of them.", "Varje version av en plan sparas: gå tillbaka till vilken som helst.", "Elke versie van een plan wordt bewaard: ga terug naar welke je maar wilt."), [.versions(plan)])
        }
        // a page of a plan
        if let info, let n = (t.range(of: #"(day|dag) (\d{1,2})\b"#, options: .regularExpression)
            .map { String(t[$0]).split(separator: " ").last.map(String.init) } ?? nil), let d = Int(n), d >= 1, d <= info.days.count {
            return (tr("\(info.name), day \(d): \(info.days[d - 1]).", "\(info.name), dag \(d): \(info.days[d - 1]).", "\(info.name), dag \(d): \(info.days[d - 1])."), [page("day", n)])
        }
        if plan != nil && (has(["formula sheet", "formulas", "formelblad*", "formler", "formuleblad"]) || alone(["formula", "formel"])) {
            return (tr("The formula sheet, with the points most often lost.", "Formelbladet, med poängen som oftast går förlorade.", "Het formuleblad, met de punten die het vaakst verloren gaan."), [page("ref")])
        }
        if plan != nil && (has(["my progress", "how am i doing", "how i'm doing", "weakest", "weak topics", "weak spots", "my weak",
                                "mina framsteg", "hur går det", "svagast*", "mina svaga", "mijn voortgang", "hoe sta ik ervoor"]) || alone(["progress", "framsteg", "voortgang"])) {
            return (tr("How you're doing, topic by topic.", "Hur det går, ämne för ämne.", "Hoe je ervoor staat, per onderwerp."), [page("prog"), page("chat")])
        }
        if plan != nil && has(["remind*", "påminn*", "my phone", "on my phone", "ipad", "mobilen", "min mobil", "recovery code", "recovery", "new laptop",
                               "återställningskod*", "herinner*", "telefoon", "herstelcode"]) {
            return (tr("Reminders, your iPad and phone and the recovery code are in the plan's settings.", "Påminnelser, din iPad och mobil och återställningskoden finns i planens inställningar.", "Herinneringen, je iPad en telefoon en de herstelcode staan in de instellingen van het plan."), [page("settings")])
        }
        if plan != nil && has(["the desk", "desk", "my pdf*", "pdf", "pdfs", "läsbord*", "bureau"]) {
            return (tr("The Desk: your own PDFs, to ask about.", "Läsbordet: dina egna PDF:er, att fråga om.", "Het Bureau: je eigen pdf's, om vragen over te stellen."), [page("canvas")])
        }
        if plan != nil && has(["course map", "map of the course", "karta*", "kurskarta*", "cursuskaart"]) {
            return (tr("How the course fits together.", "Hur kursen hänger ihop.", "Hoe de cursus in elkaar zit."), [page("map")])
        }
        if plan != nil && has(["exam moved", "exam has moved", "fallen behind", "i'm behind", "im behind", "behind schedule", "just started", "change the plan", "change my plan",
                               "tentan flyttades", "tentan har flyttats", "ligger efter", "kommit efter", "precis börjat", "ändra planen",
                               "tentamen verplaatst", "loop achter", "plan aanpassen"]) {
            return (tr("Tell me in the chat, and I'll suggest changes to the plan.", "Berätta i chatten, så föreslår jag ändringar i planen.", "Vertel het me in de chat, dan stel ik aanpassingen aan het plan voor."), [page("chat")])
        }
        if has(["flashcard*", "flash card*", "anki", "flashkort", "kortlek*", "deck", "flitskaart*"]) {
            if let info, info.deck > 0, !has(["make", "new", "gör", "nya"]) {
                return (tr("\(info.deck) cards, ready to study.", "\(info.deck) kort, redo att plugga.", "\(info.deck) kaarten, klaar om te leren."), [page("cards"), .cards(plan)])
            }
            return (tr("Flashcards come from a plan: choose its topics and Simeon writes the deck.",
                       "Flashcards görs från en plan: välj ämnena så skriver Simeon kortleken.", "Flashcards komen uit een plan: kies de onderwerpen en Simeon schrijft de stapel."), [.cards(plan)])
        }
        if has(["update the plan", "update my plan", "update it", "new lecture*", "ny föreläsning", "nya föreläsningar", "uppdatera planen", "uppdatera",
                "plan is missing", "missing from the plan", "saknas i planen", "plan bijwerken", "nieuwe college*"]) || (has(["update"]) && plan != nil && words.count <= 6) {
            return (tr("Get the latest from Canvas and Simeon adds what's new to the plan, keeping your progress.",
                       "Hämta det senaste från Canvas så lägger Simeon till det nya i planen och behåller dina framsteg.", "Haal het nieuwste uit Canvas en Simeon voegt toe wat er nieuw is aan het plan, met behoud van je voortgang."), [.update(plan)])
        }
        if has(["share my plan", "share a plan", "share the plan", "share plans", "share it", "share simeon", "shared plan", "a friend", "my friend",
                "import a plan", "import my", "import plan*", "dela planen", "dela min plan", "dela en plan", "delad plan", "en kompis", "min kompis",
                "plan delen", "mijn plan delen", "een vriend", "importera*"]) || alone(["share", "dela", "delen"]) {
            return (tr("Each plan is built from your own course, so plans aren't shared. Tell a friend about Simeon instead, and they'll build theirs from their course.",
                       "Varje plan byggs av din egen kurs, så planer delas inte. Berätta om Simeon för en kompis i stället, så bygger de sin av sin kurs.",
                       "Elk plan wordt gemaakt van je eigen cursus, dus plannen worden niet gedeeld. Vertel een vriend over Simeon, dan maken ze het hunne van hun cursus."), [.share])
        }
        if has(["new course", "new plan", "build a plan", "build my plan", "build a new", "build one", "ny kurs", "ny plan", "bygg en plan", "bygga en plan",
                "nieuwe cursus", "nieuw plan", "canvas"]) {
            return (tr("Pick the course on Canvas and Simeon builds the plan, in the background.",
                       "Välj kursen på Canvas så bygger Simeon planen, i bakgrunden.", "Kies de cursus op Canvas en Simeon maakt het plan, op de achtergrond."), [.build, .canvas])
        }
        if has(["setting*", "inställning*", "dark mode", "mörkt läge", "change the language", "change language", "byt språk", "sign in", "logga in",
                "instelling*", "donkere modus", "inloggen"]) || alone(["language", "språk", "taal"]) {
            return (tr("It's all in Settings.", "Allt finns i Inställningar.", "Het staat allemaal in Instellingen."), [.settings])
        }
        // a topic, by name: practise it
        if let info, let i = info.topics.firstIndex(where: { $0.count >= 4 && t.contains($0.lowercased()) }), i < info.tags.count {
            return (tr("Every \(info.topics[i]) question, in one place.", "Varje fråga om \(info.topics[i]), på ett ställe.", "Elke vraag over \(info.topics[i]), op één plek."),
                    [page("practice", info.tags[i]), page("chat")])
        }
        // "open my plan", "open simeon", "öppna finance", not "open economy"
        let opens = ["open", "öppna"].contains(words.first ?? "")
            && (words.count == 1 || ["my", "the", "simeon", "today", "today's", "min", "mitt", "planen", "dagens", "mijn"].contains(words[1])
                || Self.mentioned(t, plans: plans) != nil)
        if (opens || has(["study", "revise", "plugga", "today", "i dag", "idag", "practice", "practise", "öva", "leren", "vandaag"])) && !plans.isEmpty {
            if let plan {
                return (tr("Today's day is waiting in your plan.", "Dagens dag väntar i din plan.", "De dag van vandaag wacht in je plan."), [.open(plan), .page(plan, "chat", nil)])
            }
            return (tr("Which plan? Open Simeon and pick it.", "Vilken plan? Öppna Simeon och välj den.", "Welk plan? Open Simeon en kies het."), [.open(nil)])
        }
        return nil
    }

    /// A sentence's words, lower case: letters, digits and apostrophes ("what's", "i'm").
    static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    /// Whether `phrase` (words in a row; a last word ending in * matches any word it starts) is in `words`.
    static func said(_ phrase: String, in words: [String]) -> Bool {
        let p = phrase.split(separator: " ").map(String.init)
        guard !p.isEmpty, words.count >= p.count else { return false }
        for i in 0...(words.count - p.count) {
            let hit = p.indices.allSatisfy { j in
                let w = words[i + j], q = p[j]
                return q.hasSuffix("*") ? w.hasPrefix(String(q.dropLast())) : w == q
            }
            if hit { return true }
        }
        return false
    }

    /// The plan a sentence names: by its name, its course code, or a word of its title.
    static func mentioned(_ text: String, plans: [PlanInfo]) -> String? {
        let t = text.lowercased()
        for p in plans {
            let names = [p.name, p.code, p.id].map { $0.lowercased() }.filter { $0.count >= 3 }
            if names.contains(where: { t.contains($0) }) { return p.id }
        }
        for p in plans {
            let words = (p.title + " " + p.name).lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 5 }
            if words.contains(where: { t.contains($0) }) { return p.id }
        }
        return nil
    }

    // MARK: - asked

    /// What the window knows and miniSimeon's card asks with: the plans, and the assistant when it's ready
    /// (set by ContentView). A button pressed in the card goes back through `go`, for the window to do.
    @MainActor static var plans: [PlanInfo] = []
    @MainActor static var bin: String?
    @MainActor static var who: Assistant = .claude
    static let go = Notification.Name("SimeonHomeChatGo")

    // MARK: - asked of the assistant

    static func prompt(_ question: String, plans: [PlanInfo], earlier: [Turn]) -> String {
        var s = "You are Simeon, a small pixel-art squirrel who is a university student's study partner, "
              + "on the home screen of the Simeon Mac app. They have told you what they want to do, or asked "
              + "where something is. Answer in one to three short sentences, warm but dry, no preamble, and give "
              + "them the buttons that take them there, as tags written inline exactly so. You can send them "
              + "anywhere in Simeon:\n\n"
              + "In the Mac app:\n"
              + "[[go:build]] build a new study plan from a Canvas course\n"
              + "[[go:canvas]] get a course from Canvas now\n"
              + "[[go:update:ID]] bring a plan up to date with its Canvas course (new lectures, a moved exam, missing files)\n"
              + "[[go:versions:ID]] a plan's earlier versions, to go back to one\n"
              + "[[go:cards:ID]] make flashcards for a plan\n"
              + "[[go:share]] tell a friend about Simeon (plans themselves are never shared: each is built from the student's own course)\n"
              + "[[go:settings]] settings: appearance, language, connecting Claude Code or ChatGPT Codex\n"
              + "[[go:updates]] a newer version of Simeon\n"
              + "[[go:backups]] the backups of their progress on this Mac\n"
              + "[[go:help]] the walk through how Simeon works\n\n"
              + "A plan, in the browser, at the page they need: [[go:page:ID:PAGE]], or with what the page takes, "
              + "[[go:page:ID:day:N]] for day N, [[go:page:ID:practice:TAG]] for one topic's questions "
              + "([[go:page:ID:practice:todo]] the ones not done yet, [[go:page:ID:practice:weak]] the ones marked under 70%). The pages: "
              + "dash (today and progress), plan (every day), day:N, practice (every question, or :TAG), worked "
              + "(worked examples, if listed), ref (formula sheet), cards (flashcards), notes (their own notes, if "
              + "listed), board (the Ask Simeon board), chat (chat with Simeon about the course, and to change the "
              + "plan: the exam moved, behind, just started, a topic first), canvas (the Desk: their own PDFs, to "
              + "ask about), map (how the course connects), prog (progress by topic), settings (study reminders, "
              + "Simeon on their iPad or phone, a recovery code if their laptop breaks, changes made to the plan, backup).\n\n"
              + "Use only ids, days and tags listed below. Use at most three tags, the most useful first.\n\n"
        if plans.isEmpty {
            s += "They have no plans yet.\n"
        } else {
            s += "Their plans:\n"
            for p in plans {
                s += "\n\(p.id): \(p.name), \(p.code) \(p.title)" + (p.exam.isEmpty ? "" : ", exam \(p.exam)") + "\n"
                if !p.days.isEmpty {
                    s += "  days: " + p.days.prefix(40).enumerated().map { "\($0.offset + 1) \($0.element.prefix(50))" }.joined(separator: "; ") + "\n"
                }
                if !p.tags.isEmpty {
                    s += "  topics (TAG = name): " + zip(p.tags, p.topics).prefix(40).map { "\($0.0) = \($0.1)" }.joined(separator: "; ") + "\n"
                }
                s += "  pages it has besides every plan's: " + (p.pages.isEmpty ? "none" : p.pages.joined(separator: ", "))
                    + (p.deck > 0 ? " (\(p.deck) flashcards)" : "") + "\n"
            }
        }
        let turns = earlier.filter { !$0.answer.isEmpty && !$0.failed }.suffix(3)
        if !turns.isEmpty {
            s += "\nEarlier just now:\n"
            for t in turns { s += "They said: \(t.question.prefix(400))\nYou said: \(t.answer.prefix(600))\n" }
        }
        s += "\nThey say:\n\n\"\(question.prefix(800))\"\n\n"
        s += "If it has nothing to do with studying or Simeon, reply with exactly OFF-TOPIC. Answer in the "
           + "language they wrote in. Do not use any tools and do not ask to; answer from what is above."
        return s
    }

    /// The answer's words, and its buttons: tags taken out, the ones that make sense kept.
    static func read(_ answer: String, plans: [PlanInfo]) -> (String, [Go]) {
        var links: [Go] = []
        let re = try! NSRegularExpression(pattern: #"\[\[go:([a-z]+)((?::[A-Za-z0-9_.\-]{1,60}){0,3})\]\]"#)
        let ns = answer as NSString
        for m in re.matches(in: answer, range: NSRange(location: 0, length: ns.length)) {
            let kind = ns.substring(with: m.range(at: 1))
            let args = ns.substring(with: m.range(at: 2)).split(separator: ":").map(String.init)
            var id: String? = args.first
            if let i = id, !plans.contains(where: { $0.id == i }) { id = nil }
            var go: Go?
            if kind == "page" {
                if args.count >= 2 { go = .page(id, args[1], args.count > 2 ? args[2] : nil) }
            } else {
                go = ["build": .build, "update": .update(id), "cards": .cards(id), "open": .open(id), "ask": .ask(id),
                      "share": .share, "settings": .settings, "help": .help, "canvas": .canvas,
                      "versions": .versions(id), "updates": .updates, "backups": .backups][kind]
            }
            if let go, go.real(in: plans), !links.contains(go) { links.append(go) }
        }
        let text = re.stringByReplacingMatches(in: answer, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            .replacingOccurrences(of: #"\[\[[^\]]{0,80}\]\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([.,!?])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, Array(links.prefix(3)))
    }
}
