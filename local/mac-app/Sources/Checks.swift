import SwiftUI

/// Check everything (Settings → Connection): one check after another, each saying plainly what it found and,
/// when something's wrong, what to do with a button that does it. For a student who doesn't want to know what
/// a PATH is: it should get them past the technical part. checks.rs in the Windows app does the same.
struct Check: Identifiable {
    enum Fix: String { case install, signIn, reinstallSimeon, help }
    let id = UUID()
    let title: String
    let ok: Bool?            // nil: not checked, because an earlier one needs fixing first
    var found = ""
    var fix: String? = nil
    var action: Fix? = nil

    /// For the study page's Fix button (AskServer's /fix), with the button's own words.
    func json(_ who: Assistant) -> [String: Any] {
        var j: [String: Any] = ["title": title, "ok": ok as Any, "found": found]
        if let fix { j["fix"] = fix }
        if let action { j["action"] = action.rawValue; j["label"] = Checks.label(action, who) }
        return j
    }
}

enum Checks {
    static func run(_ who: Assistant, customPath: String, python: String, simeonRoot: String) -> [Check] {
        var out: [Check] = []
        let name = who.name

        // 1. the assistant is on this Mac
        let bin = who.find(custom: customPath, fresh: true)
        let t1 = tr("\(name) is installed", "\(name) är installerat", "\(name) is geïnstalleerd")
        if let bin {
            out.append(Check(title: t1, ok: true, found: bin))
        } else {
            let app = who == .codex ? "ChatGPT" : "Claude"
            let fix = who.local
                ? tr("Press Set up Ollama: it installs Ollama and a model that fits this Mac.", "Tryck på Installera Ollama: det installerar Ollama och en modell som passar den här Macen.", "Kies Ollama instellen: het installeert Ollama en een model dat bij deze Mac past.")
                : who.chatApp
                ? tr("You have the \(app) app, which is for chatting. Simeon needs \(name), a separate program on the same \(who.account) account. Press Install and sign in.",
                     "Du har \(app)-appen, som är till för att chatta. Simeon behöver \(name), ett separat program på samma \(who.account)-konto. Tryck på Installera och logga in.",
                     "Je hebt de \(app)-app, die is om te chatten. Simeon heeft \(name) nodig, een apart programma op hetzelfde \(who.account)-account. Kies Installeren en inloggen.")
                : tr("Press Install and sign in: it takes about a minute.", "Tryck på Installera och logga in: det tar ungefär en minut.", "Kies Installeren en inloggen: het duurt ongeveer een minuut.")
            out.append(Check(title: t1, ok: false, found: tr("Not found on this Mac.", "Hittades inte på den här Macen.", "Niet gevonden op deze Mac."), fix: fix, action: .install))
        }

        // 2. it starts
        let t2 = tr("\(name) starts", "\(name) startar", "\(name) start")
        let version = bin.flatMap { Assistant.version($0) }
        if bin == nil {
            out.append(Check(title: t2, ok: nil))
        } else if let version {
            out.append(Check(title: t2, ok: true, found: tr("Version \(version)", "Version \(version)", "Versie \(version)")))
        } else {
            out.append(Check(title: t2, ok: false, found: tr("It's there, but didn't answer when asked its version.", "Det finns, men svarade inte när det fick frågan om sin version.", "Het staat er, maar antwoordde niet toen om de versie werd gevraagd."),
                             fix: tr("Install it again with Install and sign in: that puts a fresh copy in.", "Installera det igen med Installera och logga in: då kommer en ny kopia på plats.", "Installeer het opnieuw met Installeren en inloggen: dan komt er een verse kopie."), action: .install))
        }

        // 2b. it still knows every switch a build gives it: Simeon updates it daily, and one renamed would make every
        // build fail, or quietly do less (review X3-5). Its own help, read: no model is asked.
        if let bin, version != nil, let help = Assistant.capture(bin, who.helpArguments) {
            let args = who.buildArguments(prompt: "x", sourceDir: "/x", model: "m", effort: who.offersEffort ? "high" : "",
                                          simeonRoot: simeonRoot)
            let missing = Assistant.missingFlags(args, help: help.out + "\n" + help.err)
            let t = tr("\(name) knows what a build asks of it", "\(name) känner till det ett bygge ber om", "\(name) kent wat een plan maken ervan vraagt")
            if missing.isEmpty {
                out.append(Check(title: t, ok: true, found: tr("Yes.", "Ja.", "Ja.")))
            } else {
                out.append(Check(title: t, ok: false,
                                 found: tr("This version doesn't know: ", "Den här versionen känner inte till: ", "Deze versie kent niet: ") + missing.joined(separator: ", "),
                                 fix: tr("An update of \(name) changed what it takes. Press Help and send Sam what it says here: Simeon needs an update for it.",
                                         "En uppdatering av \(name) ändrade vad det tar emot. Tryck på Hjälp och skicka Sam det som står här: Simeon behöver en uppdatering för det.",
                                         "Een update van \(name) heeft veranderd wat het aanneemt. Kies Help en stuur Sam wat hier staat: Simeon heeft er een update voor nodig."),
                                 action: .help))
            }
        }

        // 3. signed in (Ollama: running, with a model)
        let signed = bin.flatMap { who.signedIn($0) }
        let t3 = who.local ? tr("Ollama is running, with a model", "Ollama körs, med en modell", "Ollama draait, met een model")
                           : tr("Signed in to \(who.account)", "Inloggad på \(who.account)", "Ingelogd bij \(who.account)")
        if bin == nil {
            out.append(Check(title: t3, ok: nil))
        } else if signed == false {
            out.append(Check(title: t3, ok: false, found: tr("Not yet.", "Inte än.", "Nog niet."),
                             fix: who.local ? tr("Open the Ollama app, or press Set up Ollama to get a model that fits.", "Öppna Ollama-appen, eller tryck på Installera Ollama för att hämta en modell som passar.", "Open de Ollama-app, of kies Ollama instellen voor een model dat past.")
                                            : tr("Press Sign in: your browser opens, and you sign in with the account you pay for.", "Tryck på Logga in: webbläsaren öppnas och du loggar in med kontot du betalar för.", "Kies Inloggen: je browser opent en je logt in met het account waarvoor je betaalt."),
                             action: who.local ? .install : .signIn))
        } else {
            out.append(Check(title: t3, ok: true, found: tr("Yes.", "Ja.", "Ja.")))
        }

        // 4. the internet reaches the company (Ollama needs none)
        if !who.local {
            let host = who == .claude ? "api.anthropic.com" : "chatgpt.com"
            let reached = reaches("https://\(host)")
            out.append(Check(title: tr("This Mac reaches the internet", "Macen når internet", "Deze Mac bereikt het internet"), ok: reached,
                             found: reached ? host : tr("Couldn't reach \(host).", "Kunde inte nå \(host).", "Kon \(host) niet bereiken."),
                             fix: reached ? nil : tr("Check your Wi-Fi. On a school network that blocks it, try your phone's hotspot.", "Kolla ditt wifi. På ett skolnätverk som blockerar det, prova mobilens surfzon.", "Controleer je wifi. Op een schoolnetwerk dat het blokkeert, probeer de hotspot van je telefoon.")))
        }

        // 5. a real question, answered: the whole chain works, and usage hasn't run out
        let t5 = tr("\(name) answers a question", "\(name) svarar på en fråga", "\(name) beantwoordt een vraag")
        if let bin, signed != false {
            switch AskServer.run(bin: bin, who: who, prompt: "This is a connection test. Reply with just: OK", limit: 120) {
            case .success:
                out.append(Check(title: t5, ok: true, found: tr("It answered: everything works.", "Det svarade: allt fungerar.", "Het antwoordde: alles werkt.")))
            case .failure(let e):
                var c = Check(title: t5, ok: false, found: String(e.prefix(300)))
                if BuildCheckpoint.usageRanOut(e) {
                    c.fix = tr("Your \(who.account) usage has run out for now. It comes back by itself: try again later.", "Din \(who.account)-användning är slut för tillfället. Den kommer tillbaka av sig själv: försök igen senare.", "Je \(who.account)-gebruik is voorlopig op. Het komt vanzelf terug: probeer het later opnieuw.")
                } else if Assistant.signedOut(e) {
                    c.fix = tr("Press Sign in, then Check everything again.", "Tryck på Logga in, och sedan Kontrollera allt igen.", "Kies Inloggen, en dan opnieuw Alles controleren."); c.action = .signIn
                } else if let f = BuildRunner.fixFor(e, who) {
                    c.fix = f
                } else {
                    c.fix = tr("Try again in a minute. If it still fails, press Help and send Sam what it says here.", "Försök igen om en minut. Om det fortfarande misslyckas, tryck på Hjälp och skicka Sam det som står här.", "Probeer het over een minuut opnieuw. Mislukt het nog steeds, kies Help en stuur Sam wat hier staat."); c.action = .help
                }
                out.append(c)
            }
        } else {
            out.append(Check(title: t5, ok: nil))
        }

        // 6. Simeon's own Python, which reads the course's files
        let works = Assistant.capture(python, ["-c", "import sys; print(sys.version_info[0])"])?.out.trimmingCharacters(in: .whitespacesAndNewlines) == "3"
        out.append(Check(title: tr("Simeon's Python works", "Simeons Python fungerar", "De Python van Simeon werkt"), ok: works,
                         found: works ? python : tr("It isn't set up, or didn't start.", "Den är inte installerad, eller startade inte.", "Hij is niet ingesteld, of startte niet."),
                         fix: works ? nil : tr("Install Simeon again from getsimeon.com (the same download): it sets Python up, and your plans stay.", "Installera Simeon igen från getsimeon.com (samma nedladdning): det installerar Python, och dina planer finns kvar.", "Installeer Simeon opnieuw via getsimeon.com (dezelfde download): het stelt Python in, en je plannen blijven."),
                         action: works ? nil : .reinstallSimeon))

        // 7. room on the disk
        if let free = (try? URL(fileURLWithPath: simeonRoot).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage {
            let gb = Double(free) / 1e9, roomy = gb >= 2
            out.append(Check(title: tr("Room on the disk", "Utrymme på disken", "Ruimte op de schijf"), ok: roomy,
                             found: tr("\(Int(gb)) GB free", "\(Int(gb)) GB ledigt", "\(Int(gb)) GB vrij"),
                             fix: roomy ? nil : tr("A build needs a few GB. Empty the Bin and delete big downloads you don't need.", "Ett bygge behöver några GB. Töm papperskorgen och radera stora nedladdningar du inte behöver.", "Een plan maken heeft een paar GB nodig. Leeg de prullenmand en verwijder grote downloads die je niet nodig hebt.")))
        }
        return out
    }

    /// A fix's button: what it says, and what it does (the card under Settings and the page's Fix both use these).
    static func label(_ a: Check.Fix, _ who: Assistant) -> String {
        switch a {
        case .install: return who.local ? tr("Set up Ollama", "Installera Ollama", "Ollama instellen") : tr("Install and sign in", "Installera och logga in", "Installeren en inloggen")
        case .signIn: return tr("Sign in", "Logga in", "Inloggen")
        case .reinstallSimeon: return tr("Open getsimeon.com", "Öppna getsimeon.com", "Open getsimeon.com")
        case .help: return tr("Help", "Hjälp", "Help")
        }
    }

    @MainActor static func act(_ a: Check.Fix, _ who: Assistant, customPath: String) {
        switch a {
        case .install: if who.local { who.openOllamaSetup() } else { who.openInstall() }
        case .signIn: if let b = who.find(custom: customPath) { who.openSignIn(b) } else { who.openInstall() }
        case .reinstallSimeon: NSWorkspace.shared.open(URL(string: "https://getsimeon.com")!)
        case .help: NSWorkspace.shared.open(URL(string: "https://getsimeon.com/help")!)
        }
    }

    /// Any answer at all from the address means the way there works.
    static func reaches(_ url: String) -> Bool {
        guard let u = URL(string: url) else { return false }
        var req = URLRequest(url: u, timeoutInterval: 10)
        req.httpMethod = "HEAD"
        let done = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.dataTask(with: req) { _, resp, _ in ok = resp != nil; done.signal() }.resume()
        _ = done.wait(timeout: .now() + 12)
        return ok
    }
}
