import AppKit
import Foundation

/// Simeon inside Claude and Codex (Settings → Connection): one switch puts simeon-mcp, the MCP server beside this app
/// (MCP/main.swift), and its skill (MCP/SKILL.md) into every assistant on this Mac, and takes them out again.
///
/// - Claude Code: `claude mcp add --scope user`, or the same entry written into ~/.claude.json when there's no `claude`
/// - Codex (the app and the command line share it): `codex mcp add`, or a [mcp_servers.simeon] block in ~/.codex/config.toml
/// - their skills: SKILL.md into ~/.claude/skills/simeon and ~/.agents/skills/simeon, as Goldfish does
/// - Claude Desktop: Simeon.mcpb opened in it (the student presses Install there), and its chat's skill as a zip to upload
///
/// Everything points at this app's own simeon-mcp, which updates with it in place. Off until the student turns it on.
enum SimeonInClaude {
    static let key = "simeonInClaude"
    static let name = "simeon"

    /// The student's home (SIMEON_HOME in a test, so nothing touches the real one).
    nonisolated static var home: String { ProcessInfo.processInfo.environment["SIMEON_HOME"] ?? NSHomeDirectory() }
    /// This app's own simeon-mcp and skill (SIMEON_MCP_SERVER and SIMEON_SKILL_FILE in a test).
    nonisolated static var server: String {
        ProcessInfo.processInfo.environment["SIMEON_MCP_SERVER"] ?? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/simeon-mcp").path
    }
    nonisolated static var skill: URL? {
        ProcessInfo.processInfo.environment["SIMEON_SKILL_FILE"].map(URL.init(fileURLWithPath:))
            ?? Bundle.main.url(forResource: "SKILL", withExtension: "md", subdirectory: "simeon-skill")
    }
    nonisolated static var extensionFile: URL? { Bundle.main.url(forResource: "Simeon", withExtension: "mcpb") }
    nonisolated static var chatSkill: URL? { Bundle.main.url(forResource: "simeon-skill", withExtension: "zip") }

    nonisolated static var claudeJSON: String { home + "/.claude.json" }
    nonisolated static var codexTOML: String { home + "/.codex/config.toml" }
    nonisolated static var skillDirs: [String] { [home + "/.claude/skills/" + name, home + "/.agents/skills/" + name] }
    /// Each skill folder's assistant, by the folder it keeps in the home: no skill for an assistant that isn't there.
    nonisolated static var skillOwners: [String] { [home + "/.claude", home + "/.codex"] }
    nonisolated static var claudeDesktop: String? {
        ["/Applications/Claude.app", home + "/Applications/Claude.app"].first { FileManager.default.fileExists(atPath: $0) }
    }

    // MARK: - what's set up

    struct Status: Equatable {
        var claudeCode = false, codex = false, skills = false
    }

    nonisolated static func status() -> Status {
        Status(claudeCode: claudeCodeEntry() == server, codex: codexEntry() == server,
               skills: skillDirs.contains { FileManager.default.fileExists(atPath: $0 + "/SKILL.md") })
    }

    // MARK: - their course too (optional, off until the student turns it on)

    /// Whether Claude and Codex get the course tools too (MCP/CourseLibrary.swift): course-tools.on in the data folder,
    /// which simeon-mcp looks for as it starts. They read the course libraries plans have (Make a course library, kept in each
    /// plan's folder for Ask Simeon too): turning this off only takes the tools away, and the libraries stay.
    nonisolated static var courseToolsFile: URL { PageKey.folder.appendingPathComponent("course-tools.on") }
    nonisolated static var courseLibraryOn: Bool { FileManager.default.fileExists(atPath: courseToolsFile.path) }
    nonisolated static func setCourseLibrary(_ on: Bool) {
        let fm = FileManager.default
        if on {
            try? fm.createDirectory(at: PageKey.folder, withIntermediateDirectories: true)
            fm.createFile(atPath: courseToolsFile.path, contents: Data(), attributes: [.posixPermissions: 0o600])
        } else {
            try? fm.removeItem(at: courseToolsFile)
        }
    }

    /// Where this app's simeon-mcp is, for any other copy to hand over to as it starts (MCP/main.swift): Claude's app runs the
    /// one packed into Simeon.mcpb when it was installed, and this way it still gets every update.
    nonisolated static var serverPointer: URL { PageKey.folder.appendingPathComponent("simeon-mcp.path") }
    nonisolated static func pointAtServer(_ on: Bool) {
        let fm = FileManager.default
        if on {
            try? fm.createDirectory(at: PageKey.folder, withIntermediateDirectories: true)
            fm.createFile(atPath: serverPointer.path, contents: Data((server + "\n").utf8), attributes: [.posixPermissions: 0o600])
        } else {
            try? fm.removeItem(at: serverPointer)
        }
    }

    /// The command ~/.claude.json gives for simeon, at user scope.
    nonisolated static func claudeCodeEntry() -> String? {
        guard let data = FileManager.default.contents(atPath: claudeJSON),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let s = (j["mcpServers"] as? [String: Any])?[name] as? [String: Any] else { return nil }
        return s["command"] as? String
    }

    /// The command config.toml gives for simeon.
    nonisolated static func codexEntry() -> String? {
        guard let text = try? String(contentsOfFile: codexTOML, encoding: .utf8) else { return nil }
        guard let r = tomlBlock(text) else { return nil }
        for line in text[r].split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("command"), let q = t.firstIndex(of: "\""), let e = t.lastIndex(of: "\""), q < e {
                return String(t[t.index(after: q)..<e]).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
            }
        }
        return nil
    }

    /// [mcp_servers.simeon] and its sub-tables ([mcp_servers.simeon.env]), up to the next table that isn't one of them.
    nonisolated static func tomlBlock(_ text: String) -> Range<String.Index>? {
        let head = "[mcp_servers.\(name)]"
        guard let start = text.range(of: head) else { return nil }
        // only a table header at the start of a line counts
        if start.lowerBound != text.startIndex && text[text.index(before: start.lowerBound)] != "\n" { return nil }
        var end = text.endIndex
        var i = start.upperBound
        while let nl = text[i...].firstIndex(of: "\n") {
            let next = text.index(after: nl)
            let rest = text[next...]
            if rest.hasPrefix("[") && !rest.hasPrefix("[mcp_servers.\(name).") { end = next; break }
            i = next
        }
        return start.lowerBound..<end
    }

    // MARK: - turning it on and off

    /// Into every assistant there is: what it did, a line each, for Settings to show.
    @discardableResult
    nonisolated static func install(claude: String?, codex: String?) -> [String] {
        var done: [String] = []
        if hasClaudeCode(claude), addClaudeCode(claude) { done.append("Claude Code") }
        if hasCodex(codex), addCodex(codex) { done.append("Codex") }
        copySkills()
        pointAtServer(true)
        return done
    }

    nonisolated static func uninstall(claude: String?, codex: String?) {
        removeClaudeCode(claude)
        removeCodex(codex)
        for d in skillDirs where ourSkill(d) { try? FileManager.default.removeItem(atPath: d) }
        pointAtServer(false)
    }

    /// After an update, or the app moved: the entries point at this copy again, and the skill is this version's.
    nonisolated static func refresh(claude: String?, codex: String?) {
        let s = status()
        if claudeCodeEntry() != nil && !s.claudeCode { _ = addClaudeCode(claude) }
        if codexEntry() != nil && !s.codex { _ = addCodex(codex) }
        if claudeCodeEntry() != nil || codexEntry() != nil { copySkills() }
        pointAtServer(true)
    }

    nonisolated static func hasClaudeCode(_ bin: String?) -> Bool {
        bin != nil || FileManager.default.fileExists(atPath: claudeJSON) || FileManager.default.fileExists(atPath: home + "/.claude")
    }
    nonisolated static func hasCodex(_ bin: String?) -> Bool {
        bin != nil || FileManager.default.fileExists(atPath: home + "/.codex")
    }

    // Claude Code: its own command when there is one (it knows its file), else the entry it would write.
    nonisolated static func addClaudeCode(_ bin: String?) -> Bool {
        if claudeCodeEntry() != nil { removeClaudeCode(bin) }
        if let bin, run(bin, ["mcp", "add", "--scope", "user", name, "--", server]), claudeCodeEntry() == server { return true }
        return editClaudeJSON { $0[name] = ["type": "stdio", "command": server, "args": [String](), "env": [String: String]()] }
    }
    nonisolated static func removeClaudeCode(_ bin: String?) {
        guard claudeCodeEntry() != nil else { return }
        if let bin, run(bin, ["mcp", "remove", "--scope", "user", name]), claudeCodeEntry() == nil { return }
        _ = editClaudeJSON { $0.removeValue(forKey: name) }
    }
    /// ~/.claude.json's user-scope servers, changed and written back whole (the rest of the file untouched).
    nonisolated static func editClaudeJSON(_ change: (inout [String: Any]) -> Void) -> Bool {
        var j: [String: Any] = [:]
        if let data = FileManager.default.contents(atPath: claudeJSON) {
            guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }   // not ours to fix
            j = parsed
        }
        var servers = j["mcpServers"] as? [String: Any] ?? [:]
        change(&servers)
        j["mcpServers"] = servers
        guard let out = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }
        return (try? out.write(to: URL(fileURLWithPath: claudeJSON), options: .atomic)) != nil
    }

    // Codex: the same, with config.toml.
    nonisolated static func addCodex(_ bin: String?) -> Bool {
        if codexEntry() != nil { removeCodex(bin) }
        if let bin, run(bin, ["mcp", "add", name, "--", server]), codexEntry() == server { return true }
        var text = (try? String(contentsOfFile: codexTOML, encoding: .utf8)) ?? ""
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        let quoted = server.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        text += (text.isEmpty ? "" : "\n") + "[mcp_servers.\(name)]\ncommand = \"\(quoted)\"\nargs = []\n"
        try? FileManager.default.createDirectory(atPath: (codexTOML as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        return (try? text.write(toFile: codexTOML, atomically: true, encoding: .utf8)) != nil
    }
    nonisolated static func removeCodex(_ bin: String?) {
        guard codexEntry() != nil else { return }
        if let bin, run(bin, ["mcp", "remove", name]), codexEntry() == nil { return }
        guard var text = try? String(contentsOfFile: codexTOML, encoding: .utf8), let r = tomlBlock(text) else { return }
        text.removeSubrange(r)
        try? text.write(toFile: codexTOML, atomically: true, encoding: .utf8)
    }

    // The skill: this version's, into both folders; a folder of the same name that isn't ours is left alone.
    nonisolated static func copySkills() {
        guard let skill, let data = FileManager.default.contents(atPath: skill.path) else { return }
        let fm = FileManager.default
        for (d, owner) in zip(skillDirs, skillOwners) where fm.fileExists(atPath: owner) {
            if fm.fileExists(atPath: d) && !ourSkill(d) { continue }
            try? fm.createDirectory(atPath: d, withIntermediateDirectories: true)
            if fm.contents(atPath: d + "/SKILL.md") != data { fm.createFile(atPath: d + "/SKILL.md", contents: data) }
        }
    }
    nonisolated static func ourSkill(_ dir: String) -> Bool {
        guard let text = try? String(contentsOfFile: dir + "/SKILL.md", encoding: .utf8) else {
            return !FileManager.default.fileExists(atPath: dir)
        }
        return text.hasPrefix("---\nname: \(name)\ndescription: Study with Simeon")
    }

    // Claude Desktop: the extension opened in it, for the student to press Install; the chat's skill shown in Finder.
    static func openInClaudeDesktop() {
        guard let file = extensionFile else { return }
        if let app = claudeDesktop {
            NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: app), configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(file)
        }
    }
    static func showChatSkill() {
        guard let zip = chatSkill else { return }
        // a copy in Application Support → Simeon, shown in Finder, not inside the app; not Downloads, which
        // macOS asks about before Simeon may write there (Protected)
        let dir = PageKey.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let to = dir.appendingPathComponent("Simeon skill.zip")
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.copyItem(at: zip, to: to)
        NSWorkspace.shared.activateFileViewerSelecting([FileManager.default.fileExists(atPath: to.path) ? to : zip])
    }

    /// A program run to its end; true when it says it worked.
    nonisolated static func run(_ bin: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Shell.path(for: bin)
        env["HOME"] = home
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        let deadline = Date().addingTimeInterval(30)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        if p.isRunning { p.terminate(); return false }
        return p.terminationStatus == 0
    }
}
