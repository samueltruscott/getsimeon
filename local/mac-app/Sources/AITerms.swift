import AppKit

/// Before a job that reads a course (building, updating, flashcards, a summary): what it means, said plainly, in one
/// pop-up. The course goes to Anthropic or OpenAI, training should be off first, it isn't the student's to share, AI can
/// be wrong, and the school's rules are theirs to follow. Asked until it's been understood (`version`) and, for each
/// assistant, the student has said training is off (Training.swift). Open the setting and Read the terms come back to
/// it, so the job waits. Ollama has no training to turn off.
enum AITerms {
    static let key = "aiTermsAccepted"
    static let version = "2026-10-16"
    static var termsURL: URL { Links.privacy }              // in the app's language (/sv/privacy, /nl/privacy)

    static var accepted: Bool { UserDefaults.standard.string(forKey: key) == version }

    /// What it means, said plainly: the pop-up's words, and the walk-through's (Onboarding.swift).
    static func points(_ who: Assistant) -> String {
        let company = who.company
        let product = who == .codex ? "ChatGPT" : "Claude"
        return tr("""
            \(who.local ? "• Your course stays on this Mac. Ollama runs the model here, so nothing is sent to an AI company." : "• Your course goes to \(company). To build the plan, \(who.name) reads your course and sends it to its company, under your account and their terms.\n• Turn off training first. Unless you do, \(company) may use your \(product) chats to train its models, and that includes this course. It takes a minute, and your plans work the same: \(Training.switchName(who)): off. Simeon waits until you have. Rather nothing left this Mac at all? Choose Ollama under Settings → Connection.")
            • It isn't yours to share. It belongs to your school and its authors: check that your school allows you to use it with an AI service, and keep it to your own revision.
            • AI can be wrong. Every number is checked, but check anything you'll rely on in the exam.
            • Your school's rules on AI and academic integrity are yours to follow. Simeon won't do graded work that's still open.
            """, """
            \(who.local ? "• Din kurs stannar på den här Macen. Ollama kör modellen här, så inget skickas till ett AI-företag." : "• Din kurs går till \(company). För att bygga planen läser \(who.name) din kurs och skickar den till sitt företag, under ditt konto och deras villkor.\n• Stäng av träning först. Annars kan \(company) använda dina chattar i \(product) för att träna sina modeller, och det gäller även den här kursen. Det tar en minut, och dina planer fungerar likadant: \(Training.switchName(who)): av. Simeon väntar tills du har gjort det. Vill du att inget alls lämnar den här Macen? Välj Ollama under Inställningar → Anslutning.")
            • Den är inte din att dela. Den tillhör din skola och dess upphovspersoner: ta reda på att din skola tillåter att du använder den med en AI-tjänst, och använd den bara för din egen repetition.
            • AI kan ha fel. Varje siffra kontrolleras, men kontrollera allt du ska förlita dig på på tentan.
            • Din skolas regler om AI och akademisk hederlighet är dina att följa. Simeon gör inte betygsatta uppgifter som fortfarande pågår.
            """, """
            \(who.local ? "• Je cursus blijft op deze Mac. Ollama draait het model hier, dus er wordt niets naar een AI-bedrijf gestuurd." : "• Je cursus gaat naar \(company). Om het plan te maken, leest \(who.name) je cursus en stuurt hem naar zijn bedrijf, onder je account en hun voorwaarden.\n• Zet eerst training uit. Anders mag \(company) je chats in \(product) gebruiken om zijn modellen te trainen, en dat geldt ook voor deze cursus. Het kost een minuut, en je plannen werken hetzelfde: \(Training.switchName(who)): uit. Simeon wacht tot je dat hebt gedaan. Wil je dat er helemaal niets deze Mac verlaat? Kies Ollama onder Instellingen → Verbinding.")
            • Hij is niet van jou om te delen. Hij is van je onderwijsinstelling en de makers ervan: ga na of je instelling toestaat dat je hem met een AI-dienst gebruikt, en gebruik hem alleen voor je eigen herhaling.
            • AI kan zich vergissen. Elk getal wordt gecontroleerd, maar controleer alles waar je op het tentamen op vertrouwt.
            • De regels van je instelling over AI en academische integriteit zijn aan jou om te volgen. Simeon maakt geen beoordeeld werk dat nog openstaat.
            """)
    }

    /// Understood, and training said to be off: what the walk-through's card and the pop-up both record.
    static func understood(_ who: Assistant) {
        UserDefaults.standard.set(version, forKey: key)
        if !who.local { UserDefaults.standard.set(Date(), forKey: Training.offKey(who)) }
    }

    /// Nothing left to ask for this assistant.
    static func done(_ who: Assistant) -> Bool { accepted && (who.local || Training.offSince(who) != nil) }

    private enum Choice { case understood, openSetting, readTerms, cancel }

    /// Runs `go` now if there's nothing to ask, or once the student says so. `again` asks even if there isn't.
    @MainActor static func ensure(_ who: Assistant, again: Bool = false, then go: () -> Void = {}) {
        if !again, done(who) { go(); return }
        var choices: [(String, Choice)] = [(who.local ? tr("I understand", "Jag förstår", "Ik begrijp het")
                                                      : tr("I understand, and training is off", "Jag förstår, och träning är avstängd", "Ik begrijp het, en training staat uit"), .understood)]
        if !who.local { choices.append((tr("Open the setting", "Öppna inställningen", "Open de instelling"), .openSetting)) }
        choices.append((tr("Read the terms…", "Läs villkoren…", "Lees de voorwaarden…"), .readTerms))
        choices.append((tr("Cancel", "Avbryt", "Annuleren"), .cancel))
        while true {
            let a = NSAlert()
            a.messageText = tr("Before Simeon reads your course", "Innan Simeon läser din kurs", "Voordat Simeon je cursus leest")
            a.informativeText = points(who)
            for (title, _) in choices { a.addButton(withTitle: title) }
            switch choices[a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue].1 {
            case .understood:
                understood(who)
                go()
                return
            case .openSetting:
                NSWorkspace.shared.open(Training.settingsURL(who))
            case .readTerms:
                NSWorkspace.shared.open(termsURL)
            case .cancel:
                return
            }
        }
    }
}
