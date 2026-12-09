import Foundation

/// The app in English, Swedish or Dutch. Every line the app shows is written in all three, side by
/// side where it's used — `tr("Open Simeon", "Öppna Simeon", "Open Simeon")` — so neither language can be
/// missing a line, and a change to one is a change made next to the other.
///
/// Which one: Settings → Language, or with Auto, the Mac's own — including a language set
/// for Simeon alone (System Settings → General → Language & Region → Applications), which
/// is the same AppleLanguages setting the picker writes, so the two agree.
///
/// What the assistants are told stays in English: the procedures are long and written once,
/// and Claude Code and Codex follow English instructions best. What they write back to the
/// student follows the language (`Lang.replyLine`).
enum Lang {
    /// "auto" | "en" | "sv" | "nl", saved as `language`.
    static let key = "language"
    static let codes = ["en", "sv", "nl"]

    /// The language the app is in: "en", "sv" or "nl".
    private(set) static var code = resolve()
    static var isSwedish: Bool { code == "sv" }
    static var isDutch: Bool { code == "nl" }

    /// Call after the setting changes. Explicit choices also become Simeon's AppleLanguages,
    /// so macOS's own parts (the menu bar, open panels, the share menu) follow at next launch.
    static func refresh() {
        let pick = UserDefaults.standard.string(forKey: key) ?? "auto"
        if codes.contains(pick) {
            UserDefaults.standard.set([pick], forKey: "AppleLanguages")
        } else if UserDefaults.standard.string(forKey: "languageWrote") != nil {
            // only undo what this picker set, never a choice made in System Settings
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
        if codes.contains(pick) { UserDefaults.standard.set(pick, forKey: "languageWrote") }
        else { UserDefaults.standard.removeObject(forKey: "languageWrote") }
        code = resolve()
    }

    private static func resolve() -> String {
        let pick = UserDefaults.standard.string(forKey: key) ?? "auto"
        if codes.contains(pick) { return pick }
        // Simeon's own language in System Settings, else the Mac's
        let own = Bundle.main.bundleIdentifier
            .flatMap { UserDefaults.standard.persistentDomain(forName: $0)?["AppleLanguages"] as? [String] }
        let mac = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                         kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        let first = (own?.first ?? mac?.first ?? Locale.preferredLanguages.first ?? "en").lowercased()
        return first.hasPrefix("sv") ? "sv" : first.hasPrefix("nl") ? "nl" : "en"
    }

    /// For dates and numbers: Swedish, Dutch, or the Mac's own English (a British Mac keeps "23 Sep").
    static var locale: Locale {
        if isSwedish { return Locale(identifier: "sv_SE") }
        if isDutch { return Locale(identifier: "nl_NL") }
        return Locale.current.language.languageCode?.identifier == "en" ? Locale.current : Locale(identifier: "en_GB")
    }

    /// Added to a build, an update or a deck: the procedure stays English, but what the
    /// student reads — the progress lines, the report, and a new plan itself — comes in
    /// their language. (The procedures' Language rule says the rest.)
    static var replyLine: String {
        let name = isSwedish ? "Swedish" : isDutch ? "Dutch" : ""
        guard !name.isEmpty else { return "" }
        return "The student uses Simeon in \(name). Follow the procedure's Language rule: a new "
            + "plan is written in \(name), with lang: \"\(code)\"; an update or a deck keeps the plan's "
            + "own language. Either way, write the text after each SIMEON STEP marker, and your "
            + "final report, in \(name), and keep the markers themselves exactly as the procedure "
            + "gives them."
    }

    /// getsimeon.com in the app's language: "", "/sv" or "/nl".
    static var sitePath: String { code == "en" ? "" : "/" + code }
}

/// One line of the app, in English, Swedish and Dutch.
func tr(_ en: String, _ sv: String, _ nl: String) -> String { Lang.isSwedish ? sv : Lang.isDutch ? nl : en }
