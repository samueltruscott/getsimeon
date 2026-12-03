// swift-tools-version: 5.9
import PackageDescription

// Builds the "Simeon" macOS app without any external tooling
// (no Homebrew / XcodeGen needed) — just the installed Swift toolchain.
// `swift build` compiles the executable; `./build.sh` wraps it into a .app.
let package = Package(
    name: "CourseContext",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CourseContext",
            path: "Sources"
        ),
        // simeon-mcp: Simeon inside Claude and Codex (MCP/main.swift), shipped beside the app in Contents/MacOS
        .executableTarget(
            name: "SimeonMCP",
            path: "MCP",
            exclude: ["SKILL.md"]       // the skill that goes with it: build.sh puts it in Resources/simeon-skill
        )
    ]
)
