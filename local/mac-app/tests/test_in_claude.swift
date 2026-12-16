import Foundation

// Simeon inside Claude and Codex (SimeonInClaude.swift): turned on and off in a home of the test's own (SIMEON_HOME), by
// the config files Claude Code and Codex read, as when neither command is installed. Never the real ~/.claude.json.

var fails = 0
func check(_ what: String, _ ok: Bool) { print((ok ? "  ok   " : "  FAIL ") + what); if !ok { fails += 1 } }
let fm = FileManager.default
let home = SimeonInClaude.home
func read(_ p: String) -> String { (try? String(contentsOfFile: home + p, encoding: .utf8)) ?? "" }

print("Simeon inside Claude and Codex (the Settings switch):")

// a Mac with both, each already with something of its own
try! fm.createDirectory(atPath: home + "/.claude", withIntermediateDirectories: true)
try! fm.createDirectory(atPath: home + "/.codex", withIntermediateDirectories: true)
try! #"{"numStartups": 7, "mcpServers": {"goldfish": {"type": "stdio", "command": "/Applications/Goldfish.app/x"}}}"#
    .write(toFile: home + "/.claude.json", atomically: true, encoding: .utf8)
let toml = """
model = "gpt-5"

[mcp_servers.goldfish]
command = "/Applications/Goldfish.app/x"
args = []

[mcp_servers.simeon]
command = "/old/Simeon.app/Contents/MacOS/simeon-mcp"

[mcp_servers.simeon.env]
X = "1"

[profiles.fast]
model = "gpt-5-mini"
"""
try! toml.write(toFile: home + "/.codex/config.toml", atomically: true, encoding: .utf8)

check("Codex's old entry is read, sub-table and all", SimeonInClaude.codexEntry() == "/old/Simeon.app/Contents/MacOS/simeon-mcp")
check("not set up yet", SimeonInClaude.status() == SimeonInClaude.Status(claudeCode: false, codex: false, skills: false))

let did = SimeonInClaude.install(claude: nil, codex: nil)
check("turned on: Claude Code and Codex", did == ["Claude Code", "Codex"])
check("everything set up", SimeonInClaude.status() == SimeonInClaude.Status(claudeCode: true, codex: true, skills: true))
check("Claude Code's entry is this app's simeon-mcp", SimeonInClaude.claudeCodeEntry() == SimeonInClaude.server)
let j = (try? JSONSerialization.jsonObject(with: Data(read("/.claude.json").utf8))) as? [String: Any] ?? [:]
check("…and the rest of ~/.claude.json is as it was", (j["numStartups"] as? Int) == 7 && ((j["mcpServers"] as? [String: Any])?["goldfish"]) != nil)
let t = read("/.codex/config.toml")
check("Codex's entry is this app's, once", SimeonInClaude.codexEntry() == SimeonInClaude.server && t.components(separatedBy: "[mcp_servers.simeon]").count == 2)
check("…the old one gone with its sub-table", !t.contains("/old/") && !t.contains("[mcp_servers.simeon.env]"))
check("…and the rest of config.toml kept", t.contains("[mcp_servers.goldfish]") && t.contains("[profiles.fast]") && t.contains("model = \"gpt-5-mini\""))
check("the skill, in both", read("/.claude/skills/simeon/SKILL.md").hasPrefix("---\nname: simeon") && read("/.agents/skills/simeon/SKILL.md").hasPrefix("---\nname: simeon"))

// turned on twice: still one of each
SimeonInClaude.install(claude: nil, codex: nil)
check("on again: still one entry in config.toml", read("/.codex/config.toml").components(separatedBy: "[mcp_servers.simeon]").count == 2)

// after an update that moved the app: refresh points both at the new copy
setenv("SIMEON_MCP_SERVER", home + "/New Simeon.app/Contents/MacOS/simeon-mcp", 1)
SimeonInClaude.refresh(claude: nil, codex: nil)
check("refresh follows the app to where it is now", SimeonInClaude.claudeCodeEntry() == SimeonInClaude.server && SimeonInClaude.codexEntry() == SimeonInClaude.server)
check("…and any other copy is told where it is", (try? String(contentsOf: SimeonInClaude.serverPointer, encoding: .utf8)) == SimeonInClaude.server + "\n")
check("…with the quotes TOML needs", read("/.codex/config.toml").contains("command = \"\(home)/New Simeon.app/Contents/MacOS/simeon-mcp\""))

// a skill called simeon that isn't ours is left alone
try! "---\nname: simeon\ndescription: someone else's\n---\n".write(toFile: home + "/.agents/skills/simeon/SKILL.md", atomically: true, encoding: .utf8)
SimeonInClaude.uninstall(claude: nil, codex: nil)
check("turned off: out of Claude Code and Codex", SimeonInClaude.claudeCodeEntry() == nil && SimeonInClaude.codexEntry() == nil)
check("…their own servers kept", read("/.claude.json").contains("goldfish") && read("/.codex/config.toml").contains("[mcp_servers.goldfish]"))
check("…our skill gone, someone else's kept", !fm.fileExists(atPath: home + "/.claude/skills/simeon") && read("/.agents/skills/simeon/SKILL.md").contains("someone else's"))
check("…and nothing left to hand over to", !fm.fileExists(atPath: SimeonInClaude.serverPointer.path))
check("refresh when it's off adds nothing", { SimeonInClaude.refresh(claude: nil, codex: nil); return SimeonInClaude.claudeCodeEntry() == nil && SimeonInClaude.codexEntry() == nil }())

// a Mac with neither: nothing written
let bare = home + "/bare"
try! fm.createDirectory(atPath: bare, withIntermediateDirectories: true)
setenv("SIMEON_HOME", bare, 1)
check("with neither on the Mac, nothing is set up", SimeonInClaude.install(claude: nil, codex: nil).isEmpty
      && !fm.fileExists(atPath: bare + "/.claude.json") && !fm.fileExists(atPath: bare + "/.codex"))

forgetOwnDefaults()
print(fails == 0 ? "All passed." : "\(fails) failed.")
exit(fails == 0 ? 0 : 1)

// UserDefaults.standard, which the app's code uses, is this binary's own settings domain: forgotten, so no
// ~/Library/Preferences/<name>.plist is left behind (run.plist and harness.plist were, before the binaries had these names)
func forgetOwnDefaults() {
    let me = ProcessInfo.processInfo.processName
    UserDefaults.standard.removePersistentDomain(forName: me)
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(me).plist")
}
