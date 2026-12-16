import SwiftUI

/// The card under Settings → Connection: the switch, what's set up where, and Claude Desktop's two steps.
struct SimeonInClaudeCard: View {
    @AppStorage(SimeonInClaude.key) private var on = false
    @State private var status = SimeonInClaude.Status()
    @State private var busy = false
    @State private var found = (claude: false, codex: false)
    @State private var looked = false              // the status only once it's been looked for: nothing to flash first
    @State private var library = SimeonInClaude.courseLibraryOn   // their course too: off until turned on

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(isOn: Binding(get: { on }, set: { turn($0) })) {
                    Text(tr("Use Simeon inside Claude and Codex", "Använd Simeon i Claude och Codex", "Simeon gebruiken in Claude en Codex"))
                        .font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                }
                .toggleStyle(.switch).controlSize(.small).disabled(busy)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            Text(tr("Ask Claude or Codex to quiz you on today's questions, find your weakest topic or say what to study next. "
                    + "They read your plans and progress from this Mac, and keep only the marks you agree on; what you ask goes to Anthropic or OpenAI "
                    + "under your account, as with Ask Simeon.",
                    "Be Claude eller Codex att förhöra dig på dagens frågor, hitta ditt svagaste ämne eller säga vad du ska plugga härnäst. "
                    + "De läser dina planer och framsteg från den här Macen, och sparar bara de poäng ni kommer överens om; det du frågar går till Anthropic eller OpenAI "
                    + "under ditt konto, som med Fråga Simeon.",
                    "Vraag Claude of Codex je te overhoren op de vragen van vandaag, je zwakste onderwerp te vinden of te zeggen wat je nu moet leren. "
                    + "Ze lezen je plannen en voortgang op deze Mac, en bewaren alleen de punten waar jullie het over eens zijn; wat je vraagt gaat naar Anthropic of OpenAI "
                    + "onder je account, net als bij Vraag het Simeon."))
                .font(Theme.font(11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            if on && looked {
                line(status.claudeCode, "Claude Code", found.claude)
                line(status.codex, tr("Codex (the app and Terminal)", "Codex (appen och Terminal)", "Codex (de app en Terminal)"), found.codex)
                if !found.claude && !found.codex {
                    Text(tr("Neither is on this Mac yet: Install and sign in, above, then turn this off and on.",
                            "Ingen av dem finns på den här Macen än: Installera och logga in, ovan, och slå sedan av och på det här.",
                            "Geen van beide staat al op deze Mac: Installeren en inloggen, hierboven, en zet dit dan uit en weer aan."))
                        .font(Theme.font(11)).foregroundStyle(Theme.warn)
                } else {
                    Text(tr("Start a new chat there and ask: \"Quiz me on today's Simeon questions.\"",
                            "Starta en ny chatt där och fråga: \"Förhör mig på dagens Simeon-frågor.\"",
                            "Begin daar een nieuwe chat en vraag: \"Overhoor me op de Simeon-vragen van vandaag.\""))
                        .font(Theme.font(11)).foregroundStyle(Theme.secondary)
                }
                Divider().overlay(Theme.cardStroke)
                Toggle(isOn: Binding(get: { library }, set: { yes in SimeonInClaude.setCourseLibrary(yes); library = yes })) {
                    Text(tr("Let them read your course too", "Låt dem läsa din kurs också", "Laat ze ook je cursus lezen"))
                        .font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text)
                }
                .toggleStyle(.switch).controlSize(.small)
                Text(tr("They can then search and read the course itself, for the plans with a course library (Make a course library, when you build or "
                        + "update a plan): its slides, readings and pages, what's on its scanned and handwritten pages, and the concepts "
                        + "linking them, and say which file and page an answer comes from. Everything stays on this Mac.",
                        "Då kan de söka i och läsa själva kursen, för de planer som har ett kursbibliotek (Gör ett kursbibliotek, när du bygger eller "
                        + "uppdaterar en plan): dess föreläsningsbilder, texter och sidor, vad som står på inskannade och handskrivna sidor, "
                        + "och begreppen som binder ihop dem, och säga vilken fil och sida ett svar kommer från. Allt stannar på den här Macen.",
                        "Dan kunnen ze de cursus zelf doorzoeken en lezen, voor de plannen met een cursusbibliotheek (Maak een cursusbibliotheek, "
                        + "als je een plan bouwt of bijwerkt): de slides, teksten en pagina's, wat er op gescande en handgeschreven "
                        + "pagina's staat, en de begrippen die ze verbinden, en zeggen uit welk bestand en welke pagina een antwoord komt. "
                        + "Alles blijft op deze Mac."))
                    .font(Theme.font(11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                if SimeonInClaude.claudeDesktop != nil {
                    Divider().overlay(Theme.cardStroke)
                    Text(tr("Claude, the app", "Claude, appen", "Claude, de app")).font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text)
                    step("1", tr("Add Simeon to it, then press Install in Claude. He's then in Connectors, under +.",
                                 "Lägg till Simeon, och tryck sedan på Installera i Claude. Då finns han under Kopplingar, under +.",
                                 "Voeg Simeon toe en kies dan Installeren in Claude. Hij staat dan bij Connectoren, onder +."),
                         tr("Add to Claude", "Lägg till i Claude", "Toevoegen aan Claude")) { SimeonInClaude.openInClaudeDesktop() }
                    step("2", tr("So Claude knows how to quiz you: press Show the skill, then in Claude, Settings → Capabilities → Skills → Upload, and drag Simeon skill.zip from the Finder window that opened.",
                                 "Så att Claude vet hur den ska förhöra dig: tryck på Visa färdigheten, och sedan i Claude, Inställningar → Funktioner → Färdigheter → Ladda upp, och dra Simeon skill.zip från Finder-fönstret som öppnades.",
                                 "Zodat Claude weet hoe het je moet overhoren: kies Vaardigheid tonen, en dan in Claude, Instellingen → Mogelijkheden → Vaardigheden → Uploaden, en sleep Simeon skill.zip uit het Finder-venster dat openging."),
                         tr("Show the skill", "Visa färdigheten", "Vaardigheid tonen")) { SimeonInClaude.showChatSkill() }
                }
            }
        }
        .padding(12)
        .panel()
        .onAppear { look() }
    }

    private func line(_ ok: Bool, _ what: String, _ there: Bool) -> some View {
        HStack(spacing: 8) {
            Circle().fill(ok ? Theme.good : Theme.stroke2).frame(width: 8, height: 8)
            Text(what).font(Theme.font(12, .medium)).foregroundStyle(Theme.text)
            Text(ok ? tr("set up, with its skill", "klart, med sin färdighet", "ingesteld, met zijn vaardigheid")
                 : there ? tr("not set up: turn this off and on", "inte klart: slå av och på det här", "niet ingesteld: zet dit uit en weer aan")
                 : tr("not on this Mac", "finns inte på den här Macen", "niet op deze Mac"))
                .font(Theme.font(11)).foregroundStyle(Theme.secondary)
        }
    }

    private func step(_ n: String, _ text: String, _ button: String, _ act: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(n).font(Theme.font(11, .semibold)).foregroundStyle(Theme.secondary).frame(width: 12)
            Text(text).font(Theme.font(11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(button, action: act).buttonStyle(SoftButtonStyle())
        }
    }

    /// Which assistants there are, and what's set up: looked for off the main thread (finding one can ask the shell).
    private func look(then: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let c = Assistant.claude.find(custom: ""), x = Assistant.codex.find(custom: "")
            let f = (SimeonInClaude.hasClaudeCode(c), SimeonInClaude.hasCodex(x)), s = SimeonInClaude.status()
            DispatchQueue.main.async { found = f; status = s; looked = true; then?() }
        }
    }

    private func turn(_ yes: Bool) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let c = Assistant.claude.find(custom: ""), x = Assistant.codex.find(custom: "")
            if yes { SimeonInClaude.install(claude: c, codex: x) } else { SimeonInClaude.uninstall(claude: c, codex: x) }
            if !yes { SimeonInClaude.setCourseLibrary(false) }     // the course tools go with it (the maps stay with their plans)
            DispatchQueue.main.async { on = yes; if !yes { library = false }; look { busy = false } }
        }
    }
}
