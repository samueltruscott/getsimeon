import SwiftUI
import AppKit

/// Install and sign in, with no Terminal: Simeon runs the official installer itself (claude.ai/install.sh,
/// chatgpt.com/codex/install.sh: into ~/.local/bin, no password, no Node, no Homebrew), then the sign-in
/// (`claude auth login`, `codex login`), which opens the browser and waits on a port of its own for the
/// student to approve. What's happening shows in Simeon's own window (InstallProgress); SignInWatch notices
/// when it's done. Codex's installer asks nothing with CODEX_NON_INTERACTIVE set; Claude's asks nothing.
/// Claude's sign-in also takes a code pasted back, for when the page shows one: InstallProgress has the box.
/// Ollama is set up the same way (ollamaScript). Terminal stays as the fallback (openInstallInTerminal,
/// openSignInInTerminal, openOllamaSetupInTerminal), and the command to copy under Other ways.
final class InstallRun: ObservableObject {
    static let shared = InstallRun()

    enum Stage: Equatable { case idle, installing, signingIn, failed }

    @Published private(set) var who: Assistant?
    @Published private(set) var stage: Stage = .idle
    /// The installer's latest line, for something to watch.
    @Published private(set) var line = ""
    /// The sign-in page, as the sign-in printed it: to open again if the browser didn't.
    @Published private(set) var signInURL: URL?
    @Published private(set) var problem = ""
    /// Everything it printed, for "What happened".
    @Published private(set) var log = ""
    /// Whether it failed while signing in (Terminal then only signs in).
    private(set) var failedSigningIn = false

    private var proc: Process?
    private var input: FileHandle?
    private var runId = 0             // the callbacks of a run that was stopped are dropped
    private var lastInstall = true
    private var lastBin: String?

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .simeonSignedIn, object: nil, queue: .main) { [weak self] _ in self?.cancel() }
        nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in self?.stop() }
    }

    func active(for who: Assistant) -> Bool { self.who == who && stage != .idle }

    /// install: the installer first, then the sign-in; otherwise only the sign-in, with `bin`.
    func start(_ who: Assistant, install: Bool, bin: String? = nil) {
        stop()
        self.who = who
        lastInstall = install; lastBin = bin
        log = ""; line = ""; signInURL = nil; problem = ""; failedSigningIn = false
        if install && who == .ollama {
            stage = .installing
            launch("/bin/bash", ["-c", Self.ollamaScript()]) { [weak self] ok in
                guard let self else { return }
                if ok { self.line = tr("Ready. One moment…", "Klart. Ett ögonblick…", "Klaar. Een ogenblik…") }
                else { self.fail(tr("Ollama didn't finish setting up. Check your connection and try again.",
                                    "Ollama blev inte klart. Kontrollera anslutningen och försök igen.",
                                    "Ollama is niet klaar met instellen. Controleer je verbinding en probeer het opnieuw.")) }
            }
        } else if install {
            stage = .installing
            let script = who == .claude ? "curl -fsSL https://claude.ai/install.sh | bash"
                                        : "curl -fsSL https://chatgpt.com/codex/install.sh | sh"
            launch("/bin/bash", ["-c", "set -o pipefail; " + script]) { [weak self] ok in
                guard let self else { return }
                guard ok else {
                    return self.fail(tr("It didn't install. Check your internet connection and try again.",
                                        "Det installerades inte. Kontrollera internetanslutningen och försök igen.",
                                        "Het is niet geïnstalleerd. Controleer je internetverbinding en probeer het opnieuw."))
                }
                let fresh = NSHomeDirectory() + "/.local/bin/" + who.binaryName
                if FileManager.default.isExecutableFile(atPath: fresh) { return self.signIn(who, fresh) }
                DispatchQueue.global(qos: .userInitiated).async {
                    let found = who.find(custom: "", fresh: true)
                    DispatchQueue.main.async {
                        guard self.who == who, self.stage == .installing else { return }
                        if let found { self.signIn(who, found) }
                        else { self.fail(tr("It installed, but Simeon can't find it. Try again, or do it in Terminal.",
                                            "Det installerades, men Simeon hittar det inte. Försök igen, eller gör det i Terminal.",
                                            "Het is geïnstalleerd, maar Simeon kan het niet vinden. Probeer het opnieuw, of doe het in Terminal.")) }
                    }
                }
            }
        } else if let bin {
            signIn(who, bin)
        }
        SignInWatch.start(who)
    }

    /// Ollama, all of it: Codex (which builds the plans on it) if it isn't here, Ollama itself from ollama.com if it isn't
    /// here (into Applications, or ~/Applications when that can't be written to; Ollama's own signed app, fetched
    /// over HTTPS from ollama.com, as its installer does), opened in the background, and the model that fits this Mac's memory. Each step says
    /// what it's doing, for the line InstallProgress shows.
    static func ollamaScript() -> String {
        let say = { (s: String) in "echo '" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let model = Assistant.ollamaSuggested
        return """
        set -o pipefail
        if [ ! -x "$HOME/.local/bin/codex" ] && ! command -v codex >/dev/null; then
          \(say(tr("Installing Codex, which builds your plans on Ollama…", "Installerar Codex, som bygger dina planer med Ollama…", "Codex installeren, dat je plannen maakt met Ollama…")))
          curl -fsSL https://chatgpt.com/codex/install.sh | sh || exit 1
        fi
        APP=""
        for a in /Applications/Ollama.app "$HOME/Applications/Ollama.app"; do [ -d "$a" ] && APP="$a" && break; done
        if [ -z "$APP" ] && ! command -v ollama >/dev/null; then
          \(say(tr("Downloading Ollama (about 230 MB)…", "Laddar ner Ollama (ungefär 230 MB)…", "Ollama downloaden (ongeveer 230 MB)…")))
          T="$(mktemp -d)"
          curl -fL -# https://ollama.com/download/Ollama-darwin.zip -o "$T/Ollama.zip" || exit 1
          ditto -x -k "$T/Ollama.zip" "$T" || exit 1
          DEST=/Applications; [ -w /Applications ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
          ditto "$T/Ollama.app" "$DEST/Ollama.app" || exit 1
          rm -rf "$T"
          APP="$DEST/Ollama.app"
        fi
        \(say(tr("Starting Ollama…", "Startar Ollama…", "Ollama starten…")))
        if [ -n "$APP" ]; then open -g -a "$APP"; else (nohup ollama serve >/dev/null 2>&1 &); fi
        for i in $(seq 1 90); do curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null && break; sleep 2; done
        curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null || exit 1
        O="$APP/Contents/Resources/ollama"; [ -x "$O" ] || O="$(command -v ollama)"
        \(say(Assistant.ollamaRoomy
              ? tr("Downloading the model, \(model): about 13 GB, once…", "Laddar ner modellen, \(model): ungefär 13 GB, en gång…", "Het model downloaden, \(model): ongeveer 13 GB, één keer…")
              : tr("Downloading a small model, \(model): 2 GB, once…", "Laddar ner en liten modell, \(model): 2 GB, en gång…", "Een klein model downloaden, \(model): 2 GB, één keer…")))
        "$O" pull \(model) || exit 1
        """
    }

    func retry() { if let who { start(who, install: lastInstall, bin: lastBin) } }

    /// Claude's sign-in, when the page shows a code to paste back.
    func sendCode(_ code: String) {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty, let input else { return }
        try? input.write(contentsOf: Data((c + "\n").utf8))
        line = tr("Checking the code…", "Kontrollerar koden…", "De code controleren…")
    }

    /// Stopped, or done: signed in.
    func cancel() {
        stop()
        stage = .idle
        who = nil
    }

    /// Terminal instead, from where it got to.
    func inTerminal() {
        guard let who else { return }
        let bin = lastBin ?? (FileManager.default.isExecutableFile(atPath: NSHomeDirectory() + "/.local/bin/" + who.binaryName)
                              ? NSHomeDirectory() + "/.local/bin/" + who.binaryName : nil)
        cancel()
        if failedSigningIn, let bin { who.openSignInInTerminal(bin) } else { who.openInstallInTerminal() }
    }

    private func signIn(_ who: Assistant, _ bin: String) {
        stage = .signingIn
        lastBin = bin
        line = ""
        launch(bin, who == .claude ? ["auth", "login"] : ["login"], stdin: true) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.line = tr("Signed in. One moment…", "Inloggad. Ett ögonblick…", "Ingelogd. Een ogenblik…")
            } else {
                self.failedSigningIn = true
                self.fail(tr("The sign-in didn't finish. Try again: your browser opens once more.",
                             "Inloggningen blev inte klar. Försök igen: webbläsaren öppnas en gång till.",
                             "Het inloggen is niet afgerond. Probeer het opnieuw: je browser opent nog een keer."))
            }
        }
    }

    private func fail(_ why: String) {
        stop()
        problem = why
        stage = .failed
    }

    private func stop() {
        runId += 1
        try? input?.close()
        input = nil
        if let p = proc, p.isRunning { p.terminate() }
        proc = nil
    }

    private func launch(_ exe: String, _ args: [String], stdin: Bool = false, done: @escaping (Bool) -> Void) {
        let mine = runId
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Shell.path(for: exe)
        env["CODEX_NON_INTERACTIVE"] = "1"
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        if stdin {
            let i = Pipe()
            p.standardInput = i
            input = i.fileHandleForWriting
        } else {
            p.standardInput = FileHandle.nullDevice
        }
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { h.readabilityHandler = nil; return }
            let s = String(decoding: d, as: UTF8.self)
            DispatchQueue.main.async { guard let self, self.runId == mine else { return }; self.took(s) }
        }
        p.terminationHandler = { [weak self] p in
            let ok = p.terminationReason == .exit && p.terminationStatus == 0
            // the last of what it printed first
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard let self, self.runId == mine else { return }
                self.proc = nil
                done(ok)
            }
        }
        do {
            try p.run()
            proc = p
        } catch {
            fail(tr("Simeon couldn't start it: \(error.localizedDescription)",
                    "Simeon kunde inte starta det: \(error.localizedDescription)",
                    "Simeon kon het niet starten: \(error.localizedDescription)"))
        }
    }

    private func took(_ s: String) {
        let clean = InstallRun.plain(s)
        log = String((log + clean).suffix(20_000))
        let lines = clean.components(separatedBy: CharacterSet(charactersIn: "\r\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if stage == .signingIn, signInURL == nil,
           let m = clean.range(of: #"https://\S+"#, options: .regularExpression) {
            signInURL = URL(string: String(clean[m]))
        }
        if stage == .installing, let last = lines.last { line = String(last.prefix(140)) }
    }

    /// Without the colours and cursor moves a terminal would read.
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"\u001B\[[0-9;?]*[ -/]*[@-~]"#, with: "", options: .regularExpression)
         .replacingOccurrences(of: #"\u001B\][^\u0007]*\u0007"#, with: "", options: .regularExpression)
    }
}

/// What InstallRun is doing, in the window that started it: installing, signing in (the page to open again,
/// and for Claude a box for a code), or what went wrong and what to do. Nothing when it isn't running.
struct InstallProgress: View {
    let who: Assistant
    var size: CGFloat = 12
    @ObservedObject private var run = InstallRun.shared
    @State private var code = ""
    @State private var reopened = false
    @State private var showLog = false

    var body: some View {
        if run.active(for: who) {
            VStack(alignment: .leading, spacing: 8) {
                switch run.stage {
                case .installing: installing
                case .signingIn: signingIn
                case .failed: failed
                case .idle: EmptyView()
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder private var installing: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(who == .ollama
                 ? tr("Setting up Ollama… the model is the long part.", "Installerar Ollama… modellen tar längst tid.", "Ollama instellen… het model duurt het langst.")
                 : tr("Installing \(who.name)… about a minute.", "Installerar \(who.name)… ungefär en minut.", "\(who.name) installeren… ongeveer een minuut."))
                .font(Theme.font(size, .medium)).foregroundStyle(Theme.text)
        }
        if !run.line.isEmpty {
            Text(run.line).font(.system(size: size - 1.5, design: .monospaced)).foregroundStyle(Theme.secondary)
                .lineLimit(1).truncationMode(.tail)
        }
    }

    @ViewBuilder private var signingIn: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ProgressView().controlSize(.small)
            Theme.md(tr("Now sign in, in your browser. \(who.signInHint)", "Logga nu in i webbläsaren. \(who.signInHint)", "Log nu in, in je browser. \(who.signInHint)"))
                .font(Theme.font(size)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        if !run.line.isEmpty {
            Text(run.line).font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
        }
        HStack(spacing: 8) {
            if let u = run.signInURL {
                Button(tr("Open the sign-in page again", "Öppna inloggningssidan igen", "De inlogpagina opnieuw openen")) {
                    NSWorkspace.shared.open(u)
                    reopened = true
                }
                .buttonStyle(SoftButtonStyle())
            }
            Button(tr("Stop", "Avbryt", "Stoppen")) { run.cancel() }.buttonStyle(QuietButtonStyle())
        }
        // the page opened again shows a code to paste back, instead of coming back by itself
        if who == .claude && reopened {
            Text(tr("Did the page give you a code? Paste it here.", "Gav sidan dig en kod? Klistra in den här.", "Gaf de pagina je een code? Plak hem hier."))
                .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
            HStack(spacing: 8) {
                TextField(tr("Code", "Kod", "Code"), text: $code)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { run.sendCode(code); code = "" }
                Button(tr("Sign in", "Logga in", "Inloggen")) { run.sendCode(code); code = "" }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder private var failed: some View {
        Text(run.problem).font(Theme.font(size, .medium)).foregroundStyle(Theme.bad)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
            Button(tr("Try again", "Försök igen", "Opnieuw proberen")) { run.retry() }.buttonStyle(PrimaryButtonStyle())
            Button(tr("Do it in Terminal", "Gör det i Terminal", "Doe het in Terminal")) { run.inTerminal() }.buttonStyle(SoftButtonStyle())
            if !run.log.isEmpty {
                Button(showLog ? tr("Hide", "Dölj", "Verbergen") : tr("What happened", "Vad som hände", "Wat er gebeurde")) { showLog.toggle() }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        if showLog {
            ScrollView {
                Text(run.log).font(.system(size: size - 2, design: .monospaced)).foregroundStyle(Theme.secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 140)
        }
    }
}
