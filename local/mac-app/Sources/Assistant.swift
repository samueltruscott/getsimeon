import AppKit
import Foundation

/// The login shell's PATH. Apps opened from the Dock get a bare one, and either
/// assistant's tools need python3 and node from wherever they happen to be installed.
enum Shell {
    static let path: String = {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "echo $PATH"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        var path = ""
        if (try? p.run()) != nil {
            path = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            p.waitUntilExit()
        }
        let extra = ["/usr/local/bin", "/opt/homebrew/bin", NSHomeDirectory() + "/.local/bin",
                     "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        return (path.split(separator: ":").map(String.init) + extra)
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .joined(separator: ":")
    }()

    /// The PATH to run a program with: its own folder first. A version manager (nvm,
    /// Volta) keeps node beside claude, and a script that starts "env node" needs it.
    static func path(for bin: String) -> String {
        let dir = (bin as NSString).deletingLastPathComponent
        let rest = path.split(separator: ":").map(String.init).filter { $0 != dir }
        return ([dir] + rest).joined(separator: ":")
    }
}

/// Which assistant Simeon talks to. Everyone brings their own subscription: Claude Code
/// runs on a Claude account, Codex on a ChatGPT one. Both are local programs that take a
/// prompt and hand back text, which is the only thing the rest of the app depends on —
/// so this is the one file that knows how they differ.
///
/// The flags below are the part most likely to age. Both CLIs move quickly and rename
/// things between releases; if one of them starts refusing to run, check
/// `claude --help` / `codex exec --help` and fix it here, not in five places.
enum Assistant: String, CaseIterable, Identifiable {
    case claude
    case codex
    /// Ollama, on this computer: Codex run on a local model (`--oss --local-provider ollama`), so it reads and
    /// builds as Codex does and nothing leaves the Mac. Needs Codex installed (no ChatGPT account) and Ollama
    /// running with a model.
    case ollama

    var id: String { rawValue }
    static func from(_ raw: String) -> Assistant { Assistant(rawValue: raw) ?? .claude }

    /// What it calls itself, and whose subscription pays for it.
    var name: String { self == .claude ? "Claude Code" : self == .codex ? "ChatGPT Codex" : "Ollama" }
    var account: String { self == .claude ? "Claude" : self == .codex ? "ChatGPT" : "Ollama" }
    var binaryName: String { self == .claude ? "claude" : "codex" }
    /// Runs on this computer, nothing sent to an AI company (Ollama).
    var local: Bool { self == .ollama }
    /// Who the course goes to: the company, or nobody.
    var company: String { self == .claude ? "Anthropic" : self == .codex ? "OpenAI" : "" }

    /// The same company's chat app is on this Mac (Claude, ChatGPT), which students take for Claude Code or
    /// Codex: where it isn't found, InstallGuide says they're different (assistant::chat_app on Windows).
    var chatApp: Bool {
        guard self != .ollama else { return false }
        let app = self == .claude ? "Claude.app" : "ChatGPT.app"
        return ["/Applications/\(app)", NSHomeDirectory() + "/Applications/\(app)"].contains { FileManager.default.fileExists(atPath: $0) }
    }
    /// "on your own Claude account", or for Ollama "on this computer".
    var onAccount: String {
        local ? tr("on this computer", "på den här datorn", "op deze computer")
              : tr("on your own \(account) account", "på ditt eget \(account)-konto", "op je eigen \(account)-account")
    }
    /// Where the course goes when it runs, and the school's rules: one line, for each screen that starts a job.
    var aiLine: String {
        local ? tr("Runs Ollama on this computer, so the course material stays here: nothing goes to an AI company.",
                   "Kör Ollama på den här datorn, så kursmaterialet stannar här: inget går till ett AI-företag.",
                   "Gebruikt Ollama op deze computer, dus het cursusmateriaal blijft hier: er gaat niets naar een AI-bedrijf.")
              : tr("Runs \(name) on your own \(account) account, so the course material goes to \(company). Check your school's rules on AI allow that.",
                   "Kör \(name) på ditt eget \(account)-konto, så kursmaterialet skickas till \(company). Kolla att din skolas regler om AI tillåter det.",
                   "Gebruikt \(name) op je eigen \(account)-account, dus het cursusmateriaal gaat naar \(company). Controleer of de regels van je onderwijsinstelling over AI dat toestaan.")
    }

    // MARK: - Ollama, on this computer

    nonisolated static let ollamaURL = "http://127.0.0.1:11434"
    /// What a build runs on when none is chosen and it's there: OpenAI's open model, made for agents like this one.
    nonisolated static let ollamaPreferred = "gpt-oss:20b"

    /// What a model may take: the Mac's memory less 3 GB for everything else. A model bigger than this fills the
    /// memory and freezes the whole Mac (it did, on an 8 GB Mac with a 9.6 GB model), so it's never offered or run.
    nonisolated static var ollamaBudget: Int64 {
        Int64(ProcessInfo.processInfo.physicalMemory) - 3 * 1_073_741_824
    }
    /// Plans need a model this size or more to come out well (gpt-oss:20b); a Mac with less memory can still
    /// use Ollama for Ask Simeon and the chat, with a small model, and is told plans will be rougher.
    nonisolated static var ollamaRoomy: Bool { ProcessInfo.processInfo.physicalMemory >= 15 * 1_073_741_824 }
    /// The model the setup downloads: gpt-oss:20b where it fits, else a small one (Llama 3.2, 2 GB).
    nonisolated static var ollamaSuggested: String { ollamaRoomy ? ollamaPreferred : "llama3.2:3b" }

    /// The models Ollama has here that fit this Mac's memory (`ollamaBudget`), or nil when Ollama isn't running.
    nonisolated static func ollamaModels() -> [String]? {
        ollamaAll().map { $0.filter { $0.size <= ollamaBudget }.map(\.name) }
    }
    /// Every model Ollama has here, with its size; nil when Ollama isn't running.
    nonisolated static func ollamaAll() -> [(name: String, size: Int64)]? {
        guard let url = URL(string: ollamaURL + "/api/tags") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        req.httpMethod = "GET"
        let done = DispatchSemaphore(value: 0)
        var names: [(name: String, size: Int64)]?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data,
               let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let ms = o["models"] as? [[String: Any]] {
                // embedding models (nomic-embed-text…) can't answer anything: left out
                names = ms.compactMap { m in
                    guard let n = m["name"] as? String, !n.contains("embed") else { return nil }
                    return (n, (m["size"] as? NSNumber)?.int64Value ?? Int64.max)
                }
            }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 4)
        return names
    }

    /// The model a job runs on: the one chosen if Ollama has it and it fits, else gpt-oss if it's there and fits,
    /// else the first that fits. Never one too big for this Mac: with none that fits there's no job (not "ready").
    nonisolated static func ollamaModel(chosen: String) -> String? {
        let have = ollamaModels() ?? []
        if !chosen.isEmpty && have.contains(chosen) { return chosen }
        return have.first(where: { $0.hasPrefix("gpt-oss") }) ?? have.first
    }

    /// Codex's own folder when it runs on Ollama: one of Simeon's, never signed in. A Codex signed in to ChatGPT
    /// talks to chatgpt.com even when its model is local (seen: 8 to 10 connections a question); one never signed
    /// in talks only to Ollama on this computer. So "nothing leaves this Mac" holds for every student.
    nonisolated static var ollamaCodexHome: String {
        let dir = PageKey.folder.appendingPathComponent("codex-local")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.path
    }

    /// Codex's flags for running on Ollama, with the model.
    nonisolated static func ollamaFlags(model: String) -> [String] {
        // no model that fits: one that can't exist, so Codex stops at once with a clear error, never a frozen Mac
        guard let m = ollamaModel(chosen: model) else { return ["--oss", "--local-provider", "ollama", "-m", "no-model-fits-this-mac"] }
        var flags = ["--oss", "--local-provider", "ollama", "-m", m]
        // Codex asks a model to think first; a small one that can't (Llama 3.2) refuses, so it's told not to
        if !ollamaThinks(m) { flags += ["-c", "model_reasoning_effort=\"none\""] }
        return flags
    }

    /// Can this model think before answering (Ollama's own word for it, in /api/show's capabilities)?
    nonisolated static func ollamaThinks(_ model: String) -> Bool {
        guard let url = URL(string: ollamaURL + "/api/show") else { return false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        req.httpMethod = "POST"
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["model": model])
        let done = DispatchSemaphore(value: 0)
        var thinks = false
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let caps = o["capabilities"] as? [String] { thinks = caps.contains("thinking") }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 4)
        return thinks
    }

    /// Installing it: `installCommand`, `openInstall` and the steps (InstallGuide.swift).

    // MARK: - finding it

    private var installs: [String] {
        let home = NSHomeDirectory()
        switch self {
        case .claude:
            return [home + "/.local/bin/claude", home + "/.claude/local/claude",
                    "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                    home + "/.npm-global/bin/claude"]
        case .codex, .ollama:
            return [home + "/.local/bin/codex", home + "/.codex/bin/codex",
                    "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                    home + "/.npm-global/bin/codex", home + "/.bun/bin/codex",
                    home + "/.cargo/bin/codex"]
        }
    }

    /// The one set in Settings, a command-line install, for Claude the copy the desktop
    /// app keeps for itself (newest version first), and last whatever your own shell
    /// would run.
    ///
    /// A Mac can have more than one: Claude Code in Terminal (updated by `claude update`) and
    /// the copy the Claude app keeps for itself (updated by the app). The first one found
    /// used to win, and it could be the old one: a model the student picked then failed as
    /// "too old" after they'd updated. So every copy is asked its version and the newest
    /// is used, remembered for the session; `fresh` (Recheck) looks again.
    func find(custom: String, fresh: Bool = false) -> String? {
        let fm = FileManager.default
        if !custom.isEmpty { return fm.isExecutableFile(atPath: custom) ? custom : nil }
        if !fresh, let known = Self.chosen.get(self), fm.isExecutableFile(atPath: known) { return known }
        var all = installs.filter { fm.isExecutableFile(atPath: $0) }
        if self == .claude,
           let hit = Self.desktopCopy(NSHomeDirectory() + "/Library/Application Support/Claude/claude-code") {
            all.append(hit)
        }
        if let shell = fromShell() { all.append(shell) }
        var seen = Set<String>(), copies: [String] = []
        for b in all {
            let real = URL(fileURLWithPath: b).resolvingSymlinksInPath().path
            if seen.insert(real).inserted { copies.append(b) }
        }
        let best = Self.newest(copies, version: { Self.version($0) })
        if let best { Self.chosen.set(self, best) }
        return best
    }

    /// The newest of several copies by their versions; one whose version can't be read
    /// counts as oldest, and a tie keeps the order they were found in.
    static func newest(_ bins: [String], version: (String) -> String?) -> String? {
        guard bins.count > 1 else { return bins.first }
        let v = bins.map { version($0) }
        var best = 0
        for i in 1..<bins.count where newer(v[i], than: v[best]) { best = i }
        return bins[best]
    }

    static func newer(_ a: String?, than b: String?) -> Bool {
        guard let a else { return false }
        guard let b else { return true }
        return a.compare(b, options: .numeric) == .orderedDescending
    }

    /// "2.1.286" from `claude --version` ("2.1.286 (Claude Code)") or `codex --version`.
    static func version(_ bin: String) -> String? {
        guard let r = capture(bin, ["--version"], timeout: 8) else { return nil }
        let text = r.out + " " + r.err
        guard let m = text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else { return nil }
        return String(text[m])
    }

    private static let chosen = Found()

    /// The Claude Code the Claude desktop app keeps for itself once its Code tab has been
    /// opened, newest version first: <version>/claude.app, or (since 2.1.28x)
    /// <version>/<build id>/claude.app. A copy that moved without this knowing showed as
    /// not installed on a Mac that had it.
    static func desktopCopy(_ desktop: String) -> String? {
        let fm = FileManager.default
        let versions = ((try? fm.contentsOfDirectory(atPath: desktop)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for v in versions {
            let dir = "\(desktop)/\(v)"
            let inner = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }
            for sub in [""] + inner.sorted().map({ "/" + $0 }) {
                let bin = "\(dir)\(sub)/claude.app/Contents/MacOS/claude"
                if fm.isExecutableFile(atPath: bin) { return bin }
            }
        }
        return nil
    }

    /// A Mac app gets no shell PATH, so an install that only your shell knows about (nvm,
    /// Volta, asdf, a custom npm prefix) is asked of the shell itself: interactive and
    /// login, so both .zprofile and .zshrc are read. Only the last resort, because it
    /// runs your startup files. Those can print, prompt or leave things running, so the
    /// answer goes to a file of its own, not a pipe, and the shell gets a few seconds.
    private func fromShell(timeout: TimeInterval = 5) -> String? {
        let fm = FileManager.default
        // Ask Simeon looks it up for every question: a found one is remembered.
        if let known = Self.shellFound.get(self), fm.isExecutableFile(atPath: known) { return known }
        let out = fm.temporaryDirectory.appendingPathComponent("simeon-which-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: out) }
        let env = ProcessInfo.processInfo.environment
        let sh = env["SHELL"].flatMap { fm.isExecutableFile(atPath: $0) ? $0 : nil } ?? "/bin/zsh"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: sh)
        p.arguments = ["-ilc", "command -v \(binaryName) > \"$SIMEON_WHICH_OUT\""]
        var e = env
        e["SIMEON_WHICH_OUT"] = out.path
        p.environment = e
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        p.waitUntilExit()
        killer.cancel()
        guard let text = try? String(contentsOf: out, encoding: .utf8) else { return nil }
        // Only a real program counts: an alias or a function prints something else.
        let hit = text.split(whereSeparator: \.isNewline).map(String.init)
            .last { $0.hasPrefix("/") && fm.isExecutableFile(atPath: $0) }
        if let hit { Self.shellFound.set(self, hit) }
        return hit
    }

    /// The check runs off the main thread and Ask Simeon on it, so the memory is locked.
    private final class Found: @unchecked Sendable {
        private let lock = NSLock()
        private var paths: [Assistant: String] = [:]
        func get(_ a: Assistant) -> String? { lock.lock(); defer { lock.unlock() }; return paths[a] }
        func set(_ a: Assistant, _ p: String) { lock.lock(); paths[a] = p; lock.unlock() }
    }
    private static let shellFound = Found()

    // MARK: - signing in

    /// true signed in, false signed out, **nil when it cannot be told** — a CLI that does
    /// not recognise the question is not the same as one that is signed out, and guessing
    /// would put a red light on a perfectly good install. The ask itself reports the truth.
    func signedIn(_ bin: String) -> Bool? {
        switch self {
        case .claude:
            guard let r = Self.capture(bin, ["auth", "status", "--json"]) else { return nil }
            let obj = (try? JSONSerialization.jsonObject(with: Data(r.out.utf8))) as? [String: Any]
            if let b = obj?["loggedIn"] as? Bool { return b }
            return Self.readsAsSignedOut(r) ? false : nil
        case .codex:
            guard let r = Self.capture(bin, ["login", "status"]) else { return nil }
            if Self.readsAsSignedOut(r) { return false }
            if Self.readsAsUnsupported(r) { return nil }
            return r.status == 0
        case .ollama:
            // "signed in": Ollama running, with a model to run on
            return !(Self.ollamaModels() ?? []).isEmpty
        }
    }

    private static func readsAsSignedOut(_ r: Capture) -> Bool {
        let all = (r.out + " " + r.err).lowercased()
        return all.contains("not logged in") || all.contains("not signed in")
            || all.contains("not authenticated") || all.contains("please log in")
            || all.contains("run `codex login`") || all.contains("run 'codex login'")
    }

    private static func readsAsUnsupported(_ r: Capture) -> Bool {
        let all = (r.out + " " + r.err).lowercased()
        return all.contains("unrecognized") || all.contains("unknown command")
            || all.contains("unexpected argument") || all.contains("usage:")
    }

    /// The fallback: Terminal on the sign-in command, which finishes in the browser. (openSignIn
    /// signs in inside Simeon: InstallGuide.swift.)
    func openSignInInTerminal(_ bin: String) {
        if self == .ollama { return openOllamaSetup() }
        let quoted = "'" + bin.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let cmd = self == .claude ? "\(quoted) auth login" : "\(quoted) login"
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(tr("Sign in to \(name).command", "Logga in i \(name).command", "Inloggen bij \(name).command"))
        let back = tr("Signed in? Simeon comes back by himself: you can close this window.", "Inloggad? Simeon kommer tillbaka av sig själv: du kan stänga det här fönstret.", "Ingelogd? Simeon komt vanzelf terug: je kunt dit venster sluiten.")
        let body = "#!/bin/zsh\n\(cmd)\necho\necho '\(back)'\n"
        try? body.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
        SignInWatch.start(self)
    }

    /// A failure that comes down to being signed out: never signed in here, or a sign-in
    /// that has expired. However each version words it.
    static func signedOut(_ error: String) -> Bool {
        let e = error.lowercased()
        return ["not logged in", "not signed in", "please run /login", "run /login", "oauth token has expired",
                "token has expired", "invalid api key", "authentication_error", "authentication failed",
                "invalid bearer token", "please log in", "session expired", "401 unauthorized",
                "run `codex login`", "run 'codex login'", "codex login"].contains { e.contains($0) }
            || e.range(of: #"(api error|status|status code|http)\W{0,3}401\b"#, options: .regularExpression) != nil
    }

    /// Codex turned down the model it was asked for: the list it keeps can name a model the student's plan
    /// can't use ("The 'gpt-…' model is not supported when using Codex with a ChatGPT account", model_not_found).
    static func modelRefused(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("model_not_found") || t.contains("model_not_in_accessible_catalog")
            || (t.contains("model is not supported") && t.contains("codex"))
            // Claude Code: "There's an issue with the selected model (…). It may not exist or you may not have access to it."
            || t.contains("issue with the selected model") || t.contains("may not exist or you may not have access")
            || (t.contains("not_found_error") && t.contains("model"))
    }

    /// Codex saying its sandbox let it do nothing ("This session is read-only, and policy rejected both
    /// file-reading commands"). On lower-cased text or not.
    static func sandboxBlocked(_ text: String) -> Bool {
        let t = text.lowercased()
        return (t.contains("read-only") || t.contains("read only") || t.contains("sandbox"))
            && (t.contains("policy") || t.contains("rejected") || t.contains("not permitted") || t.contains("write access"))
    }

    /// A failure Simeon mends by itself (BuildRunner.heal): too old for the model asked for. Not Ollama, which runs on this Mac.
    static func canHeal(_ a: Assistant, bin: String, said: String) -> Bool {
        switch a {
        case .codex: return modelRefused(said) || tooOld(said)
        case .claude: return tooOld(said) || modelRefused(said)   // the Claude app's copy can't be updated from here: started again on a model it knows
        case .ollama: return false
        }
    }

    /// Kept up to date by Simeon: once a day, when the app opens, `codex update` or `claude update`, quietly, so a
    /// model the student's plan offers is never one this copy is too old for. Not the Claude Code inside the Claude app
    /// (it updates with the app), not Ollama's Codex (run with Ollama only).
    func dueForUpdate(_ bin: String, now: Date = Date()) -> Bool {
        guard self != .ollama, !(self == .claude && Self.isDesktopCopy(bin)) else { return false }
        let last = UserDefaults.standard.object(forKey: "assistantUpdated." + rawValue) as? Date ?? .distantPast
        return now.timeIntervalSince(last) > 20 * 3600
    }

    /// Update it (see dueForUpdate). The new version, when it changed.
    func keepCurrent(_ bin: String) -> String? {
        UserDefaults.standard.set(Date(), forKey: "assistantUpdated." + rawValue)
        let before = Self.version(bin)
        _ = Self.capture(bin, ["update"], timeout: 300)
        let after = Self.version(bin)
        if after != before { forgetRefused() }
        return after != before ? after : nil
    }

    /// A model it turned down, remembered, so the everyday model skips it. Forgotten when the assistant updates
    /// (keepCurrent, BuildRunner.heal): a newer copy may well take it.
    func refuse(_ model: String) {
        var list = UserDefaults.standard.stringArray(forKey: "refusedModels." + rawValue) ?? []
        if !model.isEmpty && !list.contains(model) { list.append(model); UserDefaults.standard.set(list, forKey: "refusedModels." + rawValue) }
    }
    var refusedModels: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "refusedModels." + rawValue) ?? []) }
    func forgetRefused() { UserDefaults.standard.removeObject(forKey: "refusedModels." + rawValue) }

    /// A build that failed because this copy is older than the model asked for needs:
    /// "Claude Code 2.1.221 does not support this model; version 2.1.280 or newer is required."
    static func tooOld(_ error: String) -> Bool {
        let e = error.lowercased()
        return e.contains("does not support this model") || (e.contains("or newer is required") && e.contains("version"))
    }

    /// The copy the Claude desktop app keeps for itself is updated by the app, not by
    /// `claude update`: then it's the app that's opened.
    static func isDesktopCopy(_ bin: String) -> Bool { bin.contains("/Application Support/Claude/claude-code/") }

    /// Brings it up to date: `claude update` in Terminal, or the Claude app, which updates
    /// its own copy. Codex: its own upgrade, as it was installed.
    func openUpdate(_ bin: String) {
        if self == .claude && Self.isDesktopCopy(bin) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Claude.app"))
            return
        }
        let quoted = "'" + bin.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let cmd = self == .claude ? "\(quoted) update"
            : "if command -v brew >/dev/null && brew list codex >/dev/null 2>&1; then brew upgrade codex; else npm i -g @openai/codex@latest; fi"
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(tr("Update \(name).command", "Uppdatera \(name).command", "\(name) bijwerken.command"))
        let back = tr("Updated? Go back to Simeon and press Build again.", "Uppdaterat? Gå tillbaka till Simeon och tryck på Bygg igen.", "Bijgewerkt? Ga terug naar Simeon en kies opnieuw Maken.")
        let body = "#!/bin/zsh\n\(cmd)\necho\necho '\(back)'\n"
        try? body.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }

    // MARK: - asking it something

    /// Ask Simeon: a prompt in, plain text out, nothing allowed to touch the machine.
    ///
    /// The two get there differently. Claude Code denies tools by name, so it cannot open
    /// a file at all. Codex has no per-tool deny list — its lever is the sandbox, and
    /// read-only still means read. That is why the ask runs in an empty directory
    /// (`AskServer.askDir`): read-only, with nothing to read.
    /// `image`: a page picture in the ask folder (a scanned PDF page, from the Canvas). Claude
    /// Code may then Read, and nothing else, in a folder holding only that picture; Codex
    /// is handed it with -i.
    func askArguments(prompt: String, image: String? = nil, images more: [String] = []) -> [String] {
        let pictures = (image.map { [$0] } ?? []) + more
        switch self {
        case .claude:
            var args = ["-p", prompt,
                        "--output-format", "text",
                        "--no-session-persistence",
                        "--disallowedTools", "Bash", "Edit", "Write", "Glob", "Grep",
                        "Task", "WebFetch", "WebSearch", "NotebookEdit"]
            if !pictures.isEmpty { args += ["--allowedTools", "Read"] } else { args.insert("Read", at: 9) }
            return args
        case .codex, .ollama:
            var args = ["exec", prompt,
                        "--sandbox", "read-only",
                        // never stop to ask: as a setting, not --ask-for-approval, which
                        // newer Codex no longer takes after `exec` (it stops at once, code 2)
                        "-c", "approval_policy=\"never\"",
                        "--skip-git-repo-check"]
            for pic in pictures { args += ["-i", pic] }
            if self == .ollama { args += Self.ollamaFlags(model: UserDefaults.standard.string(forKey: "claudeModel") ?? "") }
            return args
        }
    }

    // MARK: - dials

    /// The models worth offering, as (what to pass, what it is good for).
    ///
    /// Claude Code's are named here because they are known. Codex's are not: this was
    /// built without a `codex` binary to try, and a model name that turns out to be wrong
    /// fails a build twenty minutes in. So Codex is left on whatever its own config says,
    /// which is the setting its users already have. `buildArguments` will pass `--model`
    /// the moment there is something true to put in this list.
    /// Exact model ids, not the "opus" / "sonnet" aliases (those mean "the newest one"),
    /// so the student can see and choose the very model a plan is built with. Each is one
    /// Claude Code itself knows by that id. (id, name, what it's good for).
    var models: [(String, String, String)] {
        switch self {
        case .claude: return [("claude-opus-5-5", "Opus 5.5", tr("the most careful reader", "den noggrannaste läsaren", "de zorgvuldigste lezer")),
                              ("claude-opus-5", "Opus 5", tr("careful, a little quicker", "noggrann, lite snabbare", "zorgvuldig, iets sneller")),
                              ("claude-sonnet-5-5", "Sonnet 5.5", tr("faster, usually enough", "snabbare, räcker oftast", "sneller, meestal genoeg"))]
        case .codex, .ollama: return []
        }
    }

    /// The models this copy can actually use, as (id, name, what it's good for): read from
    /// the program itself, so a new model shows up the day Claude Code knows it, with no
    /// Simeon release in between, and a model the copy is too old for never shows at all.
    /// Claude Code: the model ids written into it. Codex: the list it keeps of the models
    /// on the student's account (~/.codex/models_cache.json). The list above is only for a
    /// copy that can't be read.
    func availableModels(_ bin: String?, codexCache: String = NSHomeDirectory() + "/.codex/models_cache.json") -> [(String, String, String)] {
        switch self {
        case .claude:
            guard let bin else { return models }
            let key = "models.claude." + bin + "." + (Self.version(bin) ?? "")
            if let kept = UserDefaults.standard.stringArray(forKey: key), !kept.isEmpty {
                return Self.claudeModels(fromIds: kept)
            }
            let ids = Self.modelIds(in: bin)
            if !ids.isEmpty { UserDefaults.standard.set(ids, forKey: key) }
            let found = Self.claudeModels(fromIds: ids)
            return found.isEmpty ? models : found
        case .ollama:
            return (Self.ollamaModels() ?? []).map { ($0, $0, tr("on this computer", "på den här datorn", "op deze computer")) }
        case .codex:
            // the list is shared by every Codex on the Mac: the Codex app's newer copy writes models this one may be
            // too old for ("not supported when using Codex with a ChatGPT account"), so it's read only when this copy wrote it
            if let data = FileManager.default.contents(atPath: codexCache),
               Self.codexCacheIsFor(data, version: bin.flatMap { Self.version($0) }) { return Self.codexModels(cache: data) }
            // just installed, it keeps no list yet: its own catalog, which it prints without asking any model
            if let bin, let r = Self.capture(bin, ["debug", "models"]), let data = r.out.data(using: .utf8) {
                let found = Self.codexModels(cache: data)
                if !found.isEmpty { return found }
            }
            return models
        }
    }

    /// Every "claude-<family>-<n>" written into the program (a Mach-O binary, or the npm
    /// package's JavaScript), without the dated ones.
    static func modelIds(in bin: String) -> [String] {
        let real = URL(fileURLWithPath: bin).resolvingSymlinksInPath().path
        guard let r = capture("/usr/bin/grep", ["-aoE", "claude-(opus|sonnet|haiku|fable)-[0-9][0-9-]*", real], timeout: 30) else { return [] }
        var out: [String] = []
        for raw in r.out.split(whereSeparator: \.isNewline) {
            let id = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            if id.range(of: #"^claude-[a-z]+-\d+(-\d{1,2})?$"#, options: .regularExpression) != nil, !out.contains(id) { out.append(id) }
        }
        return out
    }

    /// The ones worth offering, from every id a copy knows: the newest of each family (and
    /// the Opus before the newest), most careful first. Only families from the newest
    /// generation or the one before, so a name kept for old times' sake doesn't show.
    static func claudeModels(fromIds ids: [String]) -> [(String, String, String)] {
        struct M { let id: String, family: String, major: Int, minor: Int }
        let ms: [M] = ids.compactMap { id in
            let p = id.split(separator: "-").map(String.init)
            guard p.count >= 3, p[0] == "claude", let major = Int(p[2]) else { return nil }
            return M(id: id, family: p[1], major: major, minor: p.count > 3 ? Int(p[3]) ?? 0 : 0)
        }
        guard let top = ms.map(\.major).max() else { return [] }
        func newest(_ f: String, skip: Int = 0) -> M? {
            let all = ms.filter { $0.family == f && $0.major >= top - 1 }
                .sorted { ($0.major, $0.minor) > ($1.major, $1.minor) }
            return all.count > skip ? all[skip] : nil
        }
        var out: [(String, String, String)] = []
        let blurb: [String: String] = [
            "opus": tr("the most careful reader", "den noggrannaste läsaren", "de zorgvuldigste lezer"),
            "sonnet": tr("faster, usually enough", "snabbare, räcker oftast", "sneller, meestal genoeg"),
            "haiku": tr("the quickest, for a light course", "snabbast, för en lätt kurs", "de snelste, voor een lichte cursus"),
        ]
        if let o = newest("opus") { out.append((o.id, modelName(o.id), blurb["opus"]!)) }
        if let o = newest("opus", skip: 1) { out.append((o.id, modelName(o.id), tr("the Opus before it", "Opus före den", "de Opus van daarvoor"))) }
        for f in ["fable", "sonnet", "haiku"] {
            if let m = newest(f) { out.append((m.id, modelName(m.id), blurb[f] ?? tr("another of Claude's models", "en annan av Claudes modeller", "een ander model van Claude"))) }
        }
        return out
    }

    /// Whether the list was written by this copy of Codex (its "client_version"). With no version to compare, trusted.
    static func codexCacheIsFor(_ cache: Data, version: String?) -> Bool {
        guard let version, let obj = try? JSONSerialization.jsonObject(with: cache) as? [String: Any],
              let wrote = obj["client_version"] as? String else { return true }
        return wrote == version
    }

    /// Codex's own list: the models it shows its users ("visibility": "list"), as it names them.
    static func codexModels(cache: Data) -> [(String, String, String)] {
        guard let obj = try? JSONSerialization.jsonObject(with: cache) as? [String: Any],
              let list = obj["models"] as? [[String: Any]] else { return [] }
        // in Codex's own order: its ranking ("priority", 1 the model its picker recommends), the ones retiring
        // (an "upgrade" to move to) last
        let ranked = list.enumerated().sorted { a, b in
            func key(_ e: (offset: Int, element: [String: Any])) -> (Int, Int, Int) {
                let retiring = e.element["upgrade"] is [String: Any] ? 1 : 0
                return (retiring, e.element["priority"] as? Int ?? Int.max, e.offset)
            }
            return key(a) < key(b)
        }.map(\.element)
        return ranked.compactMap { m in
            guard let slug = m["slug"] as? String, (m["visibility"] as? String ?? "list") == "list" else { return nil }
            let name = (m["display_name"] as? String) ?? slug
            var about = (m["description"] as? String) ?? ""
            if about.count > 60 { about = String(about.prefix(58)).trimmingCharacters(in: .whitespaces) + "…" }
            return (slug, name, about)
        }
    }

    /// A Codex model's family and version, from its id: "gpt-6.2-sol" is ("sol", [6, 2]).
    static func codexFamily(_ slug: String) -> (family: String, version: [Int]) {
        let parts = slug.lowercased().split(separator: "-").map(String.init)
        let family = parts.last { Int($0.replacingOccurrences(of: ".", with: "")) == nil && $0 != "gpt" } ?? ""
        let version = parts.first { $0.first?.isNumber == true }?.split(separator: ".").compactMap { Int($0) } ?? []
        return (family, version)
    }

    /// How big a Codex job's conversation gets before it's summed up, and how much of one command's
    /// output it keeps (tokens): see buildArguments.
    static let codexCompactAt = 160_000, codexOutputCap = 6_000
    /// What a Codex job is told, so it stays light on the student's ChatGPT limits.
    static let codexLightLine = "Keep this light on the student's ChatGPT usage limits, because everything in this conversation "
        + "is sent again at every step. Read files in parts (rg to find the place, then sed -n or head), never a whole long file "
        + "when a part will do, and never print back a file you've just written. Keep what you'll need later in the work "
        + "folder's files (PROGRESS.md and your drafts) as you go: this conversation is summed up when it grows long, "
        + "and the files are what carries the detail."

    /// Codex's everyday model: what a build uses unless the student picks another, chosen so a new Codex needs nothing
    /// changed here. Its list comes in its own ranking (codexModels), so:
    /// 1. the best-ranked model it calls its everyday or go-to one, not one it calls legacy or previous;
    /// 2. else, the newest of the family chosen last time (the Sol line), however the wording has changed;
    /// 3. else nothing: Codex's own default.
    /// A model the student's plan turned down (`refuse`) is skipped.
    static func codexEveryday(_ all: [(String, String, String)]) -> String {
        let refused = Assistant.codex.refusedModels
        let choices = all.filter { !refused.contains($0.0) }
        let say = { (c: (String, String, String)) in c.2.lowercased() }
        let old = { (c: (String, String, String)) in ["legacy", "previous", "retir", "older"].contains { say(c).contains($0) } }
        let everyday = { (c: (String, String, String)) in ["everyday", "go-to", "workhorse", "default"].contains { say(c).contains($0) } }
        if let c = choices.first(where: { everyday($0) && !old($0) }) {
            let fam = codexFamily(c.0).family
            if !fam.isEmpty && UserDefaults.standard.string(forKey: "codexEverydayFamily") != fam {
                UserDefaults.standard.set(fam, forKey: "codexEverydayFamily")
            }
            return c.0
        }
        if let fam = UserDefaults.standard.string(forKey: "codexEverydayFamily"), !fam.isEmpty {
            let same = choices.filter { codexFamily($0.0).family == fam }
            if let newest = same.max(by: { codexFamily($0.0).version.lexicographicallyPrecedes(codexFamily($1.0).version) }) {
                return newest.0
            }
        }
        return ""
    }

    /// Claude's everyday model: the newest Sonnet this copy of Claude Code knows (from its own list, so
    /// Sonnet 5.5 the day it's there, never an older one Claude Code still defaults to). With no list,
    /// the "sonnet" alias, which Claude Code takes as its newest Sonnet. Every build out of Advanced
    /// runs on this: on a Max plan Claude Code's own default is Opus, which uses far more of it.
    /// One the account turned down (`refuse`) is skipped, for the Sonnet before it.
    static func claudeEveryday(_ choices: [(String, String, String)]) -> String {
        let refused = Assistant.claude.refusedModels
        if let s = choices.first(where: { $0.0.hasPrefix("claude-sonnet-") && !refused.contains($0.0) }) { return s.0 }
        return refused.contains("sonnet") ? "" : "sonnet"
    }

    /// A model that uses much more of the student's usage than the everyday one: Opus, and Fable.
    /// Measured on this course's builds: the same course took 15.8M tokens on Opus, 5–7M on Sonnet.
    static func heavyModel(_ id: String) -> Bool {
        let s = id.lowercased()
        return s.contains("opus") || s.contains("fable")
    }

    /// Effort levels that think much longer at every step.
    static func heavyEffort(_ level: String) -> Bool { level == "xhigh" || level == "max" }

    /// A model id as a person would say it: "claude-opus-5-5" is "Opus 5.5". The old
    /// aliases still saved from earlier versions read as "the newest" of their family.
    static func modelName(_ id: String) -> String {
        var s = id.lowercased().replacingOccurrences(of: "[1m]", with: "")
        if ["opus", "sonnet", "haiku", "fable"].contains(s) { return s.capitalized + tr(" (newest)", " (senaste)", " (nieuwste)") }
        guard s.hasPrefix("claude-") else { return id }
        s = String(s.dropFirst(7))
        var parts = s.split(separator: "-").map(String.init)
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }   // a date
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().filter { Int($0) != nil }.joined(separator: ".")
        return family.capitalized + (version.isEmpty ? "" : " " + version)
    }

    /// Same reasoning: Claude Code takes `--effort`, and that is known. The Codex
    /// equivalent in `buildArguments` is a config override that has not been run.
    var offersEffort: Bool { self == .claude }

    /// Where its dials live when Simeon does not offer them.
    var ownSettingsNote: String {
        tr("ChatGPT Codex uses the model and reasoning effort from its own config "
           + "(~/.codex/config.toml). Simeon doesn't override them.",
           "ChatGPT Codex använder modellen och resonemangsnivån från sin egen konfiguration "
           + "(~/.codex/config.toml). Simeon ändrar inte dem.",
           "ChatGPT Codex gebruikt het model en de denkinspanning uit zijn eigen configuratie "
           + "(~/.codex/config.toml). Simeon verandert die niet.")
    }

    // MARK: - building a subject

    /// Claude Code loads `/build-subject` as a skill. Codex has no such thing, so its
    /// prompt carries the procedure itself — see BuildRunner.prompt.
    var needsSkillInlined: Bool { self != .claude }

    /// Codex prints what it is doing as plain text; Claude Code can stream it as JSON.
    var streamsJSON: Bool { self == .claude }

    /// Simeon's Python, every way a build writes it: from the Simeon folder (as the procedure
    /// does), from inside local/ after a `cd local`, or by its whole path. A rule matches only the
    /// command as written, and a build stops on the first one it isn't allowed.
    static func pythonRules(simeonRoot: String) -> [String] {
        var starts = ["local/.venv/bin/python", "./local/.venv/bin/python", ".venv/bin/python", "./.venv/bin/python"]
        if !simeonRoot.isEmpty { starts.append(simeonRoot + "/local/.venv/bin/python") }
        return starts.map { "Bash(\($0):*)" }
    }

    /// How a job runs Simeon's Python: as the procedure writes it, from the Simeon folder, alone.
    static let pythonLine = "Run Simeon's Python exactly as the procedure writes it, local/.venv/bin/python ..., "
        + "from the Simeon folder, as its own command: no cd first, no && or ; chains. That is what you have "
        + "permission to run. Quote a path with spaces in it; don't copy or link a file to get around them."

    func buildArguments(prompt: String, sourceDir: String, alsoRead: [String] = [],
                        model: String, effort: String, simeonRoot: String = "") -> [String] {
        switch self {
        case .claude:
            var args = ["-p", prompt,
                        "--output-format", "stream-json", "--verbose",
                        "--permission-mode", "acceptEdits"]
            // the export's own folder, when there is one: flashcards from a plan have none
            if !sourceDir.isEmpty { args += ["--add-dir", sourceDir] }
            for d in alsoRead where !d.isEmpty { args += ["--add-dir", d] }
            // Task/Agent: a reading-heavy course is read a batch of articles to a helper (/build-subject, Readings)
            args += ["--allowedTools", "Read", "Write", "Edit", "Glob", "Grep", "Skill", "Task", "Agent",
                     "Bash(python3:*)", "Bash(node:*)",
                     "Bash(ls:*)", "Bash(mkdir:*)", "Bash(unzip:*)",
                     // read-only, for a long output cut short: `… | tail -15`
                     "Bash(tail:*)", "Bash(head:*)", "Bash(wc:*)", "Bash(cat:*)"]
                + Self.pythonRules(simeonRoot: simeonRoot)
            if !model.isEmpty { args += ["--model", model] }
            if !effort.isEmpty { args += ["--effort", effort] }   // how long it thinks first
            return args
        case .codex, .ollama:
            // workspace-write, because building a subject writes one; the export's folder
            // is added so it can be read where it was downloaded.
            var args = ["exec", prompt,
                        "--sandbox", "workspace-write",
                        // never stop to ask: as a setting, not --ask-for-approval, which
                        // newer Codex no longer takes after `exec` (it stops at once, code 2)
                        "-c", "approval_policy=\"never\"",
                        "--skip-git-repo-check",
                        // Lighter on a ChatGPT plan's limits. An agent sends its whole conversation again at
                        // every step, so a long build pays for all it has read dozens of times over: a test
                        // build grew to 220k tokens and sent 6 million in all, half of it command output.
                        // Past 160k it's summed up and carries on (the build keeps what matters on disk,
                        // PROGRESS.md and its drafts), and a command's output keeps at most 6k tokens.
                        "-c", "model_auto_compact_token_limit=\(Self.codexCompactAt)",
                        "-c", "tool_output_token_limit=\(Self.codexOutputCap)"]
            if !sourceDir.isEmpty { args += ["--add-dir", sourceDir] }
            for d in alsoRead where !d.isEmpty { args += ["--add-dir", d] }
            if self == .ollama { return args + Self.ollamaFlags(model: model) }
            if !model.isEmpty { args += ["--model", model] }
            if !effort.isEmpty { args += ["-c", "model_reasoning_effort=\"\(effort)\""] }
            return args
        }
    }

    // MARK: - running one

    struct Capture { let status: Int32; let out: String; let err: String }

    /// Run it and wait, with a short leash. nil means it would not start at all.
    static func capture(_ bin: String, _ args: [String], timeout: TimeInterval = 20) -> Capture? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Shell.path(for: bin)
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        guard (try? p.run()) != nil else { return nil }
        // A CLI that sits waiting for something would otherwise hang the check forever.
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        // Read before waiting: a full pipe buffer would deadlock the child.
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return Capture(status: p.terminationStatus,
                       out: String(decoding: o, as: UTF8.self),
                       err: String(decoding: e, as: UTF8.self))
    }
}
