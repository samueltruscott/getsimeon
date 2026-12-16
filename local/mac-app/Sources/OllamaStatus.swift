import Combine
import Foundation

/// Preflight: runs `course_context check --json` and `models --json` to report
/// whether Ollama + the required models are ready, and to populate the dropdown.
final class OllamaStatus: ObservableObject {
    @Published var ready = false
    @Published var checking = false
    @Published var problems: [String] = []
    @Published var models: [String] = []
    @Published var lastError = ""

    /// `visionModel`: pass the selected vision model when Vision mode is on
    /// (empty otherwise); local tags are verified against the installed list so
    /// the "ready" pill can't be green while the vision model is missing.
    func refresh(pythonPath: String, workingDir: String, model: String = "",
                 visionModel: String = "") {
        guard !checking else { return }
        checking = true
        DispatchQueue.global(qos: .userInitiated).async {
            var checkArgs = ["check", "--json"]
            if !model.isEmpty { checkArgs += ["--model", model] }
            let chk = EngineProcess.capture(
                pythonPath: pythonPath, workingDir: workingDir, args: checkArgs)
            let mdl = EngineProcess.capture(
                pythonPath: pythonPath, workingDir: workingDir, args: ["models", "--json"])

            var ready = false
            var problems: [String] = []
            var models: [String] = []
            var err = ""

            if let d = chk.stdout.data(using: .utf8),
               let obj = try? JSONDecoder().decode(CheckResult.self, from: d) {
                ready = obj.ok
                problems = obj.problems
            } else {
                err = chk.stderr.isEmpty
                    ? tr("Could not run engine (check). Verify the Python path in Settings.",
                         "Kunde inte köra motorn (check). Kontrollera Python-sökvägen i Inställningar.", "Kon de engine niet uitvoeren (controle). Controleer het Python-pad in Instellingen.")
                    : chk.stderr
            }

            if let d = mdl.stdout.data(using: .utf8),
               let obj = try? JSONDecoder().decode(ModelsResult.self, from: d) {
                models = obj.models.filter { !Assistant.ollamaIsDerived($0) }   // Simeon's own copies with a longer context: never offered
            }

            // Vision mode: the selected local vision model must be installed.
            if !visionModel.isEmpty && !visionModel.hasSuffix("-cloud") {
                let installed = models.contains {
                    $0 == visionModel || $0 == visionModel + ":latest"
                        || $0.hasPrefix(visionModel + ":")
                }
                if !installed {
                    ready = false
                    problems.append(
                        tr("The vision model \(visionModel) isn't downloaded. In Terminal, run: ollama pull \(visionModel)", "Bildmodellen \(visionModel) är inte nedladdad. Kör i Terminal: ollama pull \(visionModel)", "Het beeldmodel \(visionModel) is niet gedownload. Voer in Terminal uit: ollama pull \(visionModel)"))
                }
            }

            DispatchQueue.main.async {
                self.ready = ready
                self.problems = problems
                self.models = models
                self.lastError = err
                self.checking = false
            }
        }
    }
}
