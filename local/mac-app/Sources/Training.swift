import AppKit

/// Training off: where the switch is, and whether the student has said it's off. The asking is in Before Simeon reads
/// your course (AITerms.swift). We can't see the setting, so "training is off" is the student's word, kept here as a
/// date (`offKey`), once per assistant, for that pop-up and Settings. Never counted, never sent. Ollama has none:
/// nothing reaches a company.
enum Training {
    static func offKey(_ who: Assistant) -> String { "trainingOffConfirmed.\(who.rawValue)" }

    /// When the student said they'd turned it off, or nil.
    static func offSince(_ who: Assistant) -> Date? { UserDefaults.standard.object(forKey: offKey(who)) as? Date }

    /// Where the switch is (help's `training` article says the same, and is checked against the live sites).
    static func settingsURL(_ who: Assistant) -> URL {
        URL(string: who == .codex ? "https://chatgpt.com/#settings/DataControls" : "https://claude.ai/settings/data-privacy-controls")!
    }

    static func switchName(_ who: Assistant) -> String {
        who == .codex
            ? tr("Settings → Data controls → Improve the model for everyone", "Inställningar → Datakontroller → Förbättra modellen för alla", "Instellingen → Gegevensbeheer → Het model voor iedereen verbeteren")
            : tr("Settings → Privacy → Help improve Claude", "Inställningar → Integritet → Hjälp till att förbättra Claude", "Instellingen → Privacy → Help Claude te verbeteren")
    }
}
