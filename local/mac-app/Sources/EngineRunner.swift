import Combine
import Foundation

/// One log row with a stable identity, so SwiftUI can diff appends in O(1)
/// instead of re-identifying the whole list by array offset.
struct LogLine: Identifiable, Equatable {
    let id: Int
    let text: String
}

/// Drives the long-running `course_context build --progress json` process and
/// publishes parsed progress to the UI. Reads stdout line-by-line off the main
/// thread; all @Published mutations are marshalled back to main.
final class EngineRunner: ObservableObject {
    /// Cap on retained log rows — long enrich runs emit hundreds of lines and
    /// the UI only needs the recent tail.
    private static let maxLogLines = 500

    @Published var isRunning = false
    @Published var logLines: [LogLine] = []
    private var nextLogID = 0
    @Published var overall: Double = 0          // 0...1
    @Published var stageLabel = ""
    @Published var outputPath: String?
    @Published var errorMessage: String?

    private var process: Process?
    private var stageIndex = 0
    private var stageCount = 0
    private var buffer = Data()

    func run(pythonPath: String, workingDir: String, source: String,
             output: String, model: String, cacheDir: String,
             vision: Bool = false, visionModel: String = "") {
        guard !isRunning else { return }
        isRunning = true
        logLines = []
        overall = 0
        stageLabel = ""
        outputPath = nil
        errorMessage = nil
        stageIndex = 0
        stageCount = 0
        buffer = Data()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: pythonPath)
        var args = ["-m", "course_context", "build", source,
                    "-o", output, "--progress", "json",
                    "--config", workingDir + "/config.yaml",
                    "--cache", cacheDir]
        if !model.isEmpty {
            args += ["--model", model]
        }
        if vision {
            args += ["--vision"]
            if !visionModel.isEmpty {
                args += ["--vision-model", visionModel]
            }
        }
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: workingDir)

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe   // fold stderr into the log view
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.consume(data)
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRunning = false
                pipe.fileHandleForReading.readabilityHandler = nil
                if proc.terminationStatus != 0 && self.errorMessage == nil && self.outputPath == nil {
                    self.errorMessage = tr("Engine exited with code \(proc.terminationStatus).", "Motorn avslutades med kod \(proc.terminationStatus).", "De engine stopte met code \(proc.terminationStatus).")
                }
            }
        }

        process = p
        do {
            try p.run()
        } catch {
            isRunning = false
            errorMessage = tr("Failed to launch engine: \(error.localizedDescription)", "Kunde inte starta motorn: \(error.localizedDescription)", "Kon de engine niet starten: \(error.localizedDescription)")
        }
    }

    func cancel() {
        process?.terminate()
    }

    /// Append with a stable id, trimming to the most recent `maxLogLines`.
    private func appendLog(_ text: String) {
        logLines.append(LogLine(id: nextLogID, text: text))
        nextLogID += 1
        if logLines.count > Self.maxLogLines {
            logLines.removeFirst(logLines.count - Self.maxLogLines)
        }
    }

    // MARK: - stdout parsing (background thread)

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let line = String(data: lineData, encoding: .utf8) else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            handle(line: trimmed)
        }
    }

    private func handle(line: String) {
        if let d = line.data(using: .utf8),
           let ev = try? JSONDecoder().decode(EngineEvent.self, from: d) {
            DispatchQueue.main.async { self.apply(ev) }
        } else {
            DispatchQueue.main.async { self.appendLog(line) }
        }
    }

    // MARK: - apply events (main thread)

    private func apply(_ ev: EngineEvent) {
        switch ev.type {
        case "stage":
            stageIndex = ev.index ?? stageIndex
            stageCount = ev.count ?? stageCount
            stageLabel = tr("Stage", "Steg", "Fase") + " \(stageIndex)/\(stageCount): \(ev.name ?? "")"
            if stageCount > 0 {
                overall = Double(stageIndex - 1) / Double(stageCount)
            }
            appendLog("== \(ev.name ?? "")")
        case "progress":
            if stageCount > 0, let done = ev.done, let total = ev.total, total > 0 {
                overall = (Double(stageIndex - 1) + Double(done) / Double(total)) / Double(stageCount)
            }
        case "log":
            if let l = ev.line { appendLog(l) }
        case "done":
            overall = 1.0
            if let out = ev.output, !out.isEmpty { outputPath = out }
            appendLog(tr("Done in \(ev.seconds ?? 0)s", "Klart på \(ev.seconds ?? 0) s", "Klaar in \(ev.seconds ?? 0)s"))
        case "error":
            errorMessage = ev.message
            if let m = ev.message { appendLog("ERROR: \(m)") }
        default:
            break
        }
    }
}
