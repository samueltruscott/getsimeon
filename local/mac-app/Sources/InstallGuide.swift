import SwiftUI
import AppKit

/// Getting Claude Code or Codex onto the Mac, step by step, with the exact buttons to press:
/// the same few lines in Settings → Connection, the build screen's pill and Getting Started.
///
/// One button does it all: **Install and sign in** runs the official installer inside Simeon, with no
/// Terminal (claude.ai/install.sh, chatgpt.com/codex/install.sh: no Node, no Homebrew, into ~/.local/bin,
/// where Simeon looks), then the sign-in, which finishes in the browser (InstallRun.swift). Terminal is
/// the fallback if that fails, and for anyone who'd rather do it themselves the same command is there to copy.
extension Assistant {
    /// The official installer, then the sign-in, as one line for Terminal.
    var installCommand: String {
        switch self {
        case .claude: return "curl -fsSL https://claude.ai/install.sh | bash && ~/.local/bin/claude auth login"
        case .codex: return "curl -fsSL https://chatgpt.com/codex/install.sh | sh && ~/.local/bin/codex login"
        case .ollama: return "curl -fsSL https://chatgpt.com/codex/install.sh | sh && ollama pull \(Self.ollamaSuggested)"
        }
    }

    /// Ollama, set up inside Simeon with nothing to press (InstallRun.ollamaScript): Codex, Ollama itself, and a model.
    func openOllamaSetup() {
        InstallRun.shared.start(.ollama, install: true)
    }

    /// The fallback: Ollama set up in Terminal: Codex (which runs the builds on it; no ChatGPT account), Ollama itself (its
    /// download page, if it isn't on the Mac; opened, if it isn't running), and a model to run on, gpt-oss:20b.
    func openOllamaSetupInTerminal() {
        let say = { (s: String) in "echo '" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let model = Self.ollamaSuggested
        let body = """
        #!/bin/zsh
        \(say(tr("Setting up Ollama, so Simeon runs on this Mac with nothing sent anywhere.", "Installerar Ollama, så att Simeon körs på den här Macen utan att något skickas någonstans.", "Ollama instellen, zodat Simeon op deze Mac draait zonder dat er iets wordt verstuurd.")))
        echo
        if [ ! -x ~/.local/bin/codex ] && ! command -v codex >/dev/null; then
          \(say(tr("1. Codex, which builds your plans on Ollama (no ChatGPT account needed)…", "1. Codex, som bygger dina planer med Ollama (inget ChatGPT-konto behövs)…", "1. Codex, dat je plannen maakt met Ollama (geen ChatGPT-account nodig)…")))
          curl -fsSL https://chatgpt.com/codex/install.sh | sh || { \(say(tr("Codex didn't install. Check your connection and try again.", "Codex installerades inte. Kontrollera anslutningen och försök igen.", "Codex is niet geïnstalleerd. Controleer je verbinding en probeer het opnieuw."))); exit 1; }
        fi
        if ! command -v ollama >/dev/null && [ ! -d /Applications/Ollama.app ]; then
          \(say(tr("2. Ollama isn't on this Mac yet: its download page opens. Install it, open it, then come back here.", "2. Ollama finns inte på den här Macen än: nedladdningssidan öppnas. Installera det, öppna det och kom sedan tillbaka hit.", "2. Ollama staat nog niet op deze Mac: de downloadpagina opent. Installeer het, open het, en kom dan hier terug.")))
          open https://ollama.com/download/mac
        else
          open -a Ollama 2>/dev/null
        fi
        \(say(tr("Waiting for Ollama to be running…", "Väntar på att Ollama ska vara igång…", "Wachten tot Ollama draait…")))
        until curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null; do sleep 3; done
        PATH="$PATH:/Applications/Ollama.app/Contents/Resources:/usr/local/bin:/opt/homebrew/bin"
        echo
        \(say(Self.ollamaRoomy
              ? tr("3. The model, \(model): about 13 GB, once.", "3. Modellen, \(model): ungefär 13 GB, en gång.", "3. Het model, \(model): ongeveer 13 GB, één keer.")
              : tr("3. A small model, \(model) (2 GB): this Mac's memory is too small for a bigger one. Ask Simeon and the chat work well; plans come out rougher; a larger model on 32 GB of memory or more does better.", "3. En liten modell, \(model) (2 GB): den här Macens minne räcker inte till en större. Fråga Simeon och chatten fungerar bra; planerna blir grövre; en större modell med 32 GB minne eller mer klarar det bättre.", "3. Een klein model, \(model) (2 GB): het geheugen van deze Mac is te klein voor een groter. Vraag het Simeon en de chat werken goed; plannen worden ruwer; een groter model met 32 GB geheugen of meer doet het beter.")))
        ollama pull \(model) || { \(say(tr("The model didn't download. Check your connection and try again.", "Modellen laddades inte ner. Kontrollera anslutningen och försök igen.", "Het model is niet gedownload. Controleer je verbinding en probeer het opnieuw."))); exit 1; }
        echo
        \(say(tr("All done. Simeon comes back by himself: you can close this window.", "Klart. Simeon kommer tillbaka av sig själv: du kan stänga det här fönstret.", "Helemaal klaar. Simeon komt vanzelf terug: je kunt dit venster sluiten.")))
        """
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(tr("Set up Ollama.command", "Installera Ollama.command", "Ollama instellen.command"))
        try? body.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
        SignInWatch.start(self)
    }

    /// Installs and signs in inside Simeon, no Terminal (InstallRun); Ollama sets itself up the same way.
    func openInstall() {
        if self == .ollama { return openOllamaSetup() }
        InstallRun.shared.start(self, install: true)
    }

    /// Installs and signs in inside Simeon, when it's here but signed out.
    func openSignIn(_ bin: String) {
        if self == .ollama { return openOllamaSetup() }
        InstallRun.shared.start(self, install: false, bin: bin)
    }

    /// The fallback: Terminal on the install command, saying what's happening as it goes.
    func openInstallInTerminal() {
        if self == .ollama { return openOllamaSetupInTerminal() }
        let say = { (s: String) in "echo '" + s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let body = """
        #!/bin/zsh
        \(say(tr("Installing \(name)… (about a minute)", "Installerar \(name)… (ungefär en minut)", "\(name) installeren… (ongeveer een minuut)")))
        echo
        \(self == .claude ? "curl -fsSL https://claude.ai/install.sh | bash" : "curl -fsSL https://chatgpt.com/codex/install.sh | sh") || { echo; \(say(tr("It didn't install. Check your internet connection and press Install and sign in again.", "Det installerades inte. Kontrollera internetanslutningen och tryck på Installera och logga in igen.", "Het is niet geïnstalleerd. Controleer je internetverbinding en kies opnieuw Installeren en inloggen."))); exit 1; }
        echo
        \(say(tr("Installed. Now sign in: your browser opens. \(signInHint)", "Installerat. Logga nu in: webbläsaren öppnas. \(signInHint)", "Geïnstalleerd. Log nu in: je browser opent. \(signInHint)")))
        echo
        ~/.local/bin/\(binaryName) \(self == .claude ? "auth login" : "login")
        echo
        \(say(tr("All done. Simeon comes back by himself: you can close this window.", "Klart. Simeon kommer tillbaka av sig själv: du kan stänga det här fönstret.", "Helemaal klaar. Simeon komt vanzelf terug: je kunt dit venster sluiten.")))
        """
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(tr("Install \(name).command", "Installera \(name).command", "\(name) installeren.command"))
        try? body.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
        SignInWatch.start(self)
    }

    /// What to press in the browser.
    var signInHint: String {
        self == .ollama ? tr("Ollama opens, and a model that fits this Mac's memory downloads once.", "Ollama öppnas, och en modell som får plats i Macens minne laddas ner en gång.", "Ollama opent, en een model dat in het geheugen van deze Mac past wordt één keer gedownload.")
        : self == .claude
            ? tr("Sign in with your Claude account (Pro or Max) and press **Authorize**.",
                 "Logga in med ditt Claude-konto (Pro eller Max) och tryck på **Authorize**.", "Log in met je Claude-account (Pro of Max) en kies **Authorize**.")
            : tr("Choose **Sign in with ChatGPT**, sign in, and allow ChatGPT Codex.",
                 "Välj **Sign in with ChatGPT**, logga in och godkänn ChatGPT Codex.", "Kies **Sign in with ChatGPT**, log in, en sta ChatGPT Codex toe.")
    }
}

extension Notification.Name {
    /// Claude Code or Codex is on the Mac and signed in, seen by SignInWatch: the screens that show
    /// the connection look again.
    static let simeonSignedIn = Notification.Name("simeonSignedIn")
}

/// After Install and sign in or Sign in…: looks every few seconds (for up to 15 minutes) until the
/// assistant is on the Mac and signed in, then brings Simeon back to the front from the
/// browser and says so. No Recheck to press.
enum SignInWatch {
    private static var watching = 0   // only read and changed on the main thread

    static func start(_ who: Assistant) {
        watching += 1
        let mine = watching, until = Date().addingTimeInterval(15 * 60)
        let custom = UserDefaults.standard.string(forKey: who == .claude ? "claudePath" : "codexPath") ?? ""   // Ollama runs Codex
        func look() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                guard mine == watching, Date() < until else { return }
                DispatchQueue.global(qos: .utility).async {
                    let ok = who.find(custom: custom, fresh: true).map { who.signedIn($0) == true } ?? false
                    DispatchQueue.main.async {
                        guard mine == watching else { return }
                        guard ok else { return look() }
                        watching += 1
                        for w in NSApp.windows where w.isMiniaturized && w.canBecomeMain { w.deminiaturize(nil) }
                        NSApp.activate(ignoringOtherApps: true)
                        NotificationCenter.default.post(name: .simeonSignedIn, object: who.rawValue)
                    }
                }
            }
        }
        look()
    }
}

/// Not installed yet: the steps, the button, and the command to copy. Compact (the walk-through) is the button and a
/// line, with the other ways folded under it.
struct InstallGuide: View {
    let who: Assistant
    var size: CGFloat = 12
    var compact = false
    @State private var copied = false
    @State private var others = false
    @ObservedObject private var run = InstallRun.shared

    var body: some View {
        if who == .ollama { OllamaGuide(size: size) } else if compact { short } else { steps }
    }

    private var short: some View {
        VStack(alignment: .leading, spacing: 8) {
            if run.active(for: who) {
                InstallProgress(who: who, size: size)
            } else {
                HStack(spacing: 12) {
                    Button(tr("Install and sign in", "Installera och logga in", "Installeren en inloggen")) { who.openInstall() }
                        .buttonStyle(PrimaryButtonStyle())
                    Text(tr("About a minute, nothing to type. I'll notice when you're signed in.", "Ungefär en minut, inget att skriva. Jag märker när du är inloggad.", "Ongeveer een minuut, niets te typen. Ik merk het als je bent ingelogd."))
                        .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            DisclosureGroup(isExpanded: $others) {
                VStack(alignment: .leading, spacing: 8) {
                    if who.chatApp {
                        let app = who == .codex ? "ChatGPT" : "Claude"
                        Text(tr("The \(app) app is for chatting. This adds \(who.name), on the same account at no extra cost.",
                                "\(app)-appen är till för att chatta. Det här lägger till \(who.name), på samma konto utan extra kostnad.",
                                "De \(app)-app is om te chatten. Dit voegt \(who.name) toe, op hetzelfde account zonder extra kosten."))
                            .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    manual
                }
                .padding(.top, 6)
            } label: {
                Text(tr("Other ways", "Andra sätt", "Andere manieren")).font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            if who.chatApp {
                // the Claude or ChatGPT app is here, and taken for what Simeon needs: said plainly that they're different
                let app = who == .codex ? "ChatGPT" : "Claude"
                Text(tr("You have the \(app) app, which is for chatting. Simeon needs \(who.name), a separate program that comes with the same \(who.account) account at no extra cost. Install and sign in adds it, and the \(app) app stays as it is.",
                        "Du har \(app)-appen, som är till för att chatta. Simeon behöver \(who.name), ett separat program som ingår i samma \(who.account)-konto utan extra kostnad. Installera och logga in lägger till det, och \(app)-appen är kvar som den är.",
                        "Je hebt de \(app)-app, die is om te chatten. Simeon heeft \(who.name) nodig, een apart programma dat zonder extra kosten bij hetzelfde \(who.account)-account hoort. Installeren en inloggen voegt het toe, en de \(app)-app blijft zoals hij is."))
                    .font(Theme.font(size)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.bottom, 4)
            }
            step(1, tr("Press **Install and sign in**. Simeon installs \(who.name) (about a minute, nothing to type).",
                       "Tryck på **Installera och logga in**. Simeon installerar \(who.name) (ungefär en minut, inget att skriva).", "Kies **Installeren en inloggen**. Simeon installeert \(who.name) (ongeveer een minuut, niets te typen)."))
            step(2, tr("Your browser opens. \(who.signInHint)", "Webbläsaren öppnas. \(who.signInHint)", "Je browser opent. \(who.signInHint)"))
            step(3, tr("Simeon comes back by himself once you're signed in.", "Simeon kommer tillbaka av sig själv när du är inloggad.", "Simeon komt vanzelf terug zodra je bent ingelogd."))
            if run.active(for: who) {
                InstallProgress(who: who, size: size)
            } else {
                Button(tr("Install and sign in", "Installera och logga in", "Installeren en inloggen")) { who.openInstall() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.vertical, 2)
            }
            manual
        }
    }

    /// Doing it by hand: the command to paste, and (Claude) the desktop app's Code tab.
    @ViewBuilder private var manual: some View {
        Text(tr("Or do it yourself: open Terminal (⌘ Space, type Terminal, press Return), paste this and press Return.",
                "Eller gör det själv: öppna Terminal (⌘ Mellanslag, skriv Terminal, tryck Retur), klistra in det här och tryck Retur.", "Of doe het zelf: open Terminal (⌘ Spatie, typ Terminal, druk op Return), plak dit en druk op Return."))
            .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .top, spacing: 6) {
            Text(who.installCommand)
                .font(.system(size: size - 1, design: .monospaced)).foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(who.installCommand, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            } label: {
                Label(copied ? tr("Copied", "Kopierat", "Gekopieerd") : tr("Copy", "Kopiera", "Kopiëren"),
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(Theme.font(size - 1, .medium))
                    .foregroundStyle(copied ? Theme.good : Theme.secondary)
            }
            .buttonStyle(QuietButtonStyle())
        }
        .padding(8)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardStroke))
        if who == .claude {
            Theme.md(tr("Already have the Claude desktop app? Open it, click its **Code** tab once, then press **Recheck**.",
                    "Har du redan Claudes skrivbordsapp? Öppna den, klicka på fliken **Code** en gång och tryck sedan på **Kontrollera igen**.", "Heb je de Claude-desktopapp al? Open hem, klik één keer op het tabblad **Code**, en kies dan **Opnieuw controleren**."))
                .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ n: Int, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(n)").font(Theme.font(size - 1, .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 12, alignment: .trailing)
            Theme.md(s).font(Theme.font(size)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Installed but not signed in: what to press, in order.
struct SignInGuide: View {
    let who: Assistant
    let bin: String
    var size: CGFloat = 12
    @ObservedObject private var run = InstallRun.shared

    var body: some View {
        if who == .ollama { OllamaGuide(size: size) } else { signIn }
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: 8) {
            if run.active(for: who) {
                InstallProgress(who: who, size: size)
            } else {
                Theme.md(tr("\(who.name) is on this Mac. Sign in once: press **Sign in…**, and your browser opens. \(who.signInHint) Simeon comes back by himself once you're signed in.",
                                           "\(who.name) finns på den här Macen. Logga in en gång: tryck på **Logga in…** så öppnas webbläsaren. \(who.signInHint) Simeon kommer tillbaka av sig själv när du är inloggad.", "\(who.name) staat op deze Mac. Log één keer in: kies **Inloggen…**, en je browser opent. \(who.signInHint) Simeon komt vanzelf terug zodra je bent ingelogd."))
                    .font(Theme.font(size)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button(tr("Sign in…", "Logga in…", "Inloggen…")) { who.openSignIn(bin) }.buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}


/// Ollama, not ready yet (Codex missing, Ollama not running, or no model that fits): the steps, one button that does
/// them all inside Simeon (openOllamaSetup, InstallRun.ollamaScript), and what to expect, honestly.
struct OllamaGuide: View {
    var size: CGFloat = 12
    @ObservedObject private var run = InstallRun.shared
    @State private var installed = Assistant.ollamaAll() != nil || FileManager.default.fileExists(atPath: "/Applications/Ollama.app")

    var body: some View {
        let model = Assistant.ollamaSuggested
        VStack(alignment: .leading, spacing: 8) {
            Theme.md(tr("**Ollama runs the AI on this Mac**: free, no account, and your course never leaves it.",
                                       "**Ollama kör AI:n på den här Macen**: gratis, inget konto, och din kurs lämnar den aldrig.",
                                       "**Ollama draait de AI op deze Mac**: gratis, geen account, en je cursus verlaat hem nooit."))
                .font(Theme.font(size)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            step(1, tr("Press **Set up Ollama**. Simeon installs Codex, which builds your plans on it. Nothing to type.",
                       "Tryck på **Installera Ollama**. Simeon installerar Codex, som bygger dina planer med det. Inget att skriva.",
                       "Kies **Ollama instellen**. Simeon installeert Codex, dat er je plannen mee maakt. Niets te typen."))
            step(2, installed
                 ? tr("Ollama opens.", "Ollama öppnas.", "Ollama opent.")
                 : tr("Ollama downloads (about 230 MB), goes in Applications and opens.",
                      "Ollama laddas ner (ungefär 230 MB), läggs i Program och öppnas.",
                      "Ollama wordt gedownload (ongeveer 230 MB), komt in Apps en opent."))
            step(3, Assistant.ollamaRoomy
                 ? tr("The model downloads once: \(model), about 13 GB.", "Modellen laddas ner en gång: \(model), ungefär 13 GB.", "Het model wordt één keer gedownload: \(model), ongeveer 13 GB.")
                 : tr("A small model downloads once: \(model), 2 GB, as this Mac's memory is too small for a bigger one.",
                      "En liten modell laddas ner en gång: \(model), 2 GB, eftersom Macens minne är för litet för en större.",
                      "Een klein model wordt één keer gedownload: \(model), 2 GB, omdat het geheugen van deze Mac te klein is voor een groter."))
            step(4, tr("Simeon comes back by himself once it's ready.", "Simeon kommer tillbaka av sig själv när det är klart.", "Simeon komt vanzelf terug zodra het klaar is."))
            if run.active(for: .ollama) {
                InstallProgress(who: .ollama, size: size)
            } else {
                Button(tr("Set up Ollama", "Installera Ollama", "Ollama instellen")) { Assistant.ollama.openOllamaSetup() }
                    .buttonStyle(PrimaryButtonStyle()).padding(.vertical, 2)
            }
            Text(Assistant.ollamaRoomy
                 ? tr("What to expect: plans take much longer and come out rougher than with Claude or ChatGPT, and the Mac works hard while it builds. Marking a photo needs a model that can see pictures.",
                      "Vad du kan vänta dig: planerna tar mycket längre tid och blir grövre än med Claude eller ChatGPT, och Macen jobbar hårt medan den bygger. Att rätta ett foto kräver en modell som kan se bilder.",
                      "Wat je kunt verwachten: plannen duren veel langer en worden ruwer dan met Claude of ChatGPT, en de Mac werkt hard terwijl hij bouwt. Een foto nakijken vraagt een model dat afbeeldingen kan zien.")
                 : tr("What to expect on this Mac: Ask Simeon and the chat work, but a small model gets things wrong more often, and plans come out rough: a larger model on 32 GB of memory or more does much better. Marking a photo and the cheat sheet may not work.",
                      "Vad du kan vänta dig på den här Macen: Fråga Simeon och chatten fungerar, men en liten modell har fel oftare, och planerna blir grova: en större modell med 32 GB minne eller mer klarar det mycket bättre. Att rätta ett foto och fusklappen kanske inte fungerar.",
                      "Wat je op deze Mac kunt verwachten: Vraag het Simeon en de chat werken, maar een klein model vergist zich vaker, en plannen worden ruw: een groter model met 32 GB geheugen of meer doet het veel beter. Een foto nakijken en het spiekbriefje werken misschien niet."))
                .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ n: Int, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(n)").font(Theme.font(size - 1, .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 12, alignment: .trailing)
            Theme.md(s).font(Theme.font(size)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
