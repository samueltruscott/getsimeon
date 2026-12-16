import Foundation

/// Default locations: local/ in the Simeon repo. Found from where the app was built
/// (local/mac-app/build/Simeon.app), so it follows the repo if it moves; a copy of
/// the app kept elsewhere falls back to the repo's usual place. All overridable in Settings.
enum Defaults {
    static let projectRoot: String = {
        let local = Bundle.main.bundleURL
            .deletingLastPathComponent()      // build/
            .deletingLastPathComponent()      // mac-app/
            .deletingLastPathComponent()      // local/
        if FileManager.default.fileExists(atPath: local.appendingPathComponent("course_context").path) {
            return local.path
        }
        return NSHomeDirectory() + "/Documents/GitHub/simeon/local"
    }()
    /// The Simeon repo: local/'s parent. Claude Code works in here.
    static let simeonRoot = URL(fileURLWithPath: projectRoot).deletingLastPathComponent().path
    static let pythonPath = projectRoot + "/.venv/bin/python"
    static let outputDir = projectRoot + "/out"
    static let defaultModel = "llama3.2:3b"
}

/// The engine's own Python, inside the app (build.sh puts it in Resources/python), so a
/// Mac with no Python set up still runs the engine. Everything — this app, the skills,
/// Claude Code and Codex — looks for Python at local/.venv/bin/python, so at launch that
/// becomes a venv on this Python, unless it is a venv of someone's own, which is left
/// exactly as it is. Ours carries a marker naming the Python it was made from, and is
/// made again when that changes (the app moved, or was updated).
enum BundledPython {
    static let marker = ".simeon-bundled"

    static var python: String? {
        guard let res = Bundle.main.resourcePath else { return nil }
        let py = res + "/python/bin/python3"
        return FileManager.default.isExecutableFile(atPath: py) ? py : nil
    }

    enum Outcome: Equatable { case none, own, ready, made, failed(String) }

    /// The engine importable from anywhere, as `-m course_context` from the Simeon folder: a .pth
    /// in the environment's site-packages naming `local`. Every environment needs it, the app's own
    /// and one made by hand (a developer's copy, where a build otherwise can't read the course).
    @discardableResult
    static func linkEngine(local: String) -> Bool {
        let fm = FileManager.default, venv = local + "/.venv"
        guard fm.fileExists(atPath: local + "/course_context"),
              let lib = (try? fm.contentsOfDirectory(atPath: venv + "/lib"))?.first(where: { $0.hasPrefix("python") }) else { return false }
        let pth = "\(venv)/lib/\(lib)/site-packages/simeon-engine.pth"
        if (try? String(contentsOfFile: pth, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == local { return true }
        return (try? (local + "\n").write(toFile: pth, atomically: true, encoding: .utf8)) != nil
    }

    /// Make local/.venv run on the app's Python, if it needs to be.
    @discardableResult
    static func prepare(local: String, python: String? = BundledPython.python) -> Outcome {
        linkEngine(local: local)                      // whatever happens below, an existing one can find the engine
        guard let py = python else { return .none }
        let fm = FileManager.default
        guard fm.fileExists(atPath: local + "/course_context") else { return .none }
        let venv = local + "/.venv", mark = venv + "/" + marker
        if fm.fileExists(atPath: venv) {
            guard let was = try? String(contentsOfFile: mark, encoding: .utf8) else { return .own }
            if was == py && fm.isExecutableFile(atPath: venv + "/bin/python") { return .ready }
            try? fm.removeItem(atPath: venv)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: py)
        p.arguments = ["-m", "venv", "--system-site-packages", "--without-pip", venv]
        let err = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        do { try p.run() } catch { return .failed(error.localizedDescription) }
        let why = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0, fm.isExecutableFile(atPath: venv + "/bin/python") else {
            try? fm.removeItem(atPath: venv)
            return .failed(why.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        linkEngine(local: local)
        try? py.write(toFile: mark, atomically: true, encoding: .utf8)
        return .made
    }
}

/// One line of the engine's `--progress json` stream. Unknown keys are ignored.
struct EngineEvent: Decodable {
    let type: String
    let name: String?      // stage
    let index: Int?        // stage
    let count: Int?        // stage
    let stage: String?     // progress
    let done: Int?         // progress
    let total: Int?        // progress
    let line: String?      // log
    let output: String?    // done
    let seconds: Double?   // done
    let message: String?   // error
}

struct CheckResult: Decodable {
    let ok: Bool
    let problems: [String]
    let textModel: String?
    let embedModel: String?

    enum CodingKeys: String, CodingKey {
        case ok, problems
        case textModel = "text_model"
        case embedModel = "embed_model"
    }
}

struct ModelsResult: Decodable {
    let models: [String]
    let error: String?
}

/// Run an engine subcommand and capture its output synchronously (for short
/// commands like `check` / `models`). Not for the long `build` run.
enum EngineProcess {
    static func capture(pythonPath: String, workingDir: String, args: [String])
        -> (code: Int32, stdout: String, stderr: String)
    {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: pythonPath)
        p.arguments = ["-m", "course_context"] + args
        p.currentDirectoryURL = URL(fileURLWithPath: workingDir)
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do {
            try p.run()
        } catch {
            return (-1, "", tr("Couldn't start the engine: \(error.localizedDescription)", "Kunde inte starta motorn: \(error.localizedDescription)", "Kon de engine niet starten: \(error.localizedDescription)"))
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (
            p.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
