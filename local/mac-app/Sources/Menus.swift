import AppKit
import SwiftUI

/// The menu bar. Everything here does something the window already offers — the menus are
/// the same doors, with keyboard shortcuts — so they ask the window to do it, by name.
enum MenuAction: String {
    case settings, connection, miniSimeon, checkUpdates, changelog, build, update, cards, summary, openSimeon, gettingStarted

    static let note = Notification.Name("SimeonMenu")
    func post() { NotificationCenter.default.post(name: Self.note, object: rawValue) }
}

struct SimeonCommands: Commands {
    var body: some Commands {
        // Simeon
        CommandGroup(replacing: .appInfo) {
            Button(tr("About Simeon", "Om Simeon", "Over Simeon")) { About.show() }
            Button(tr("Check for Updates…", "Leta efter uppdateringar…", "Zoek naar updates…")) { MenuAction.checkUpdates.post() }
            Button(tr("All Updates…", "Alla uppdateringar…", "Alle updates…")) { MenuAction.changelog.post() }
            Button(tr("Report a Bug…", "Rapportera ett fel…", "Een bug melden…")) { Links.open(Links.bug()) }
        }
        CommandGroup(replacing: .appSettings) {
            Button(tr("Settings…", "Inställningar…", "Instellingen…")) { MenuAction.settings.post() }
                .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button(tr("Show Simeon Folder", "Visa Simeon-mappen", "Toon Simeon-map")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: About.simeonRoot)])
            }
            Button(tr("Support Simeon…", "Stöd Simeon…", "Simeon steunen…")) { Links.open(Links.support) }
        }
        // File: the welcome screen's cards
        CommandGroup(replacing: .newItem) {
            Button(tr("Build a Study Plan…", "Bygg en studieplan…", "Maak een studieplan…")) { MenuAction.build.post() }
                .keyboardShortcut("n", modifiers: .command)
            Button(tr("Update a Plan…", "Uppdatera en plan…", "Een plan bijwerken…")) { MenuAction.update.post() }
            Button(tr("Make Flashcards…", "Gör flashcards…", "Flashcards maken…")) { MenuAction.cards.post() }
            Button(tr("Make a Summary…", "Gör en sammanfattning…", "Samenvatting maken…")) { MenuAction.summary.post() }
            Divider()
            Button(tr("Open Simeon", "Öppna Simeon", "Open Simeon")) { MenuAction.openSimeon.post() }
                .keyboardShortcut("o", modifiers: .command)
        }
        // Share, in the menu bar: Simeon himself, by any of macOS's ways; never a plan, which is built from the student's own course
        CommandMenu(tr("Share", "Dela", "Delen")) {
            Button(tr("Tell a Friend about Simeon…", "Berätta om Simeon för en kompis…", "Vertel een vriend over Simeon…")) { Links.shareSimeon() }
            Button(tr("Copy Link to Simeon", "Kopiera länken till Simeon", "Link naar Simeon kopiëren")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Links.shareURL.absoluteString, forType: .string)
            }
        }
        // Help: where the answers are
        CommandGroup(replacing: .help) {
            Button(tr("Simeon Help", "Hjälp för Simeon", "Simeon-hulp")) { Links.open(Links.help) }
                .keyboardShortcut("?", modifiers: .command)
            Button(tr("Getting Started with Simeon", "Kom igång med Simeon", "Aan de slag met Simeon")) { MenuAction.gettingStarted.post() }
            Divider()
            Button(tr("Simeon on the Web", "Simeon på webben", "Simeon op het web")) { Links.open(Links.home) }
            Button(tr("Privacy and Terms", "Integritet och villkor", "Privacy en voorwaarden")) { Links.open(Links.privacy) }
            Divider()
            Button(tr("Report a Bug…", "Rapportera ett fel…", "Een bug melden…")) { Links.open(Links.bug()) }
            Button(tr("Email Simeon…", "Mejla Simeon…", "Mail Simeon…")) { Links.open(Links.mail) }
            Divider()
            Button(tr("Support Simeon…", "Stöd Simeon…", "Steun Simeon…")) { Links.open(Links.support) }
        }
    }
}

enum Links {
    static var home: URL { URL(string: "https://getsimeon.com" + Lang.sitePath)! }
    /// The help centre: every feature, with search (site/help.py)
    static var help: URL { URL(string: "https://getsimeon.com" + Lang.sitePath + "/help")! }
    static var countsHelp: URL { URL(string: "https://getsimeon.com" + Lang.sitePath + "/help#counts")! }
    static var privacy: URL { URL(string: "https://getsimeon.com" + Lang.sitePath + "/privacy")! }
    /// The example plan, lived in (site/app.html, built by build_site.py): the first home's Look around first.
    static let demo = URL(string: "https://getsimeon.com/demo")!
    static let support = URL(string: "https://buymeacoffee.com/getsimeon")!
    static let mail = URL(string: "mailto:hello@getsimeon.com")!
    static let bugAddress = "bug@getsimeon.com"
    /// A bug report: an email to bug@getsimeon.com, with which Simeon and which Mac already filled in.
    static func bug() -> URL {
        let v = About.version(simeonRoot: About.simeonRoot)
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        var c = URLComponents(); c.scheme = "mailto"; c.path = bugAddress
        c.queryItems = [URLQueryItem(name: "subject", value: tr("Simeon bug", "Fel i Simeon", "Simeon-bug")),
                        URLQueryItem(name: "body", value: tr("What happened, and what did you expect?\n\n\nA screenshot helps: paste it here (⌘V), or drag it in.\n\n\n\n",
                                                                     "Vad hände, och vad väntade du dig?\n\n\nEn skärmbild hjälper: klistra in den här (⌘V), eller dra in den.\n\n\n\n", "Wat gebeurde er, en wat verwachtte je?\n\n\nEen screenshot helpt: plak hem hier (⌘V), of sleep hem erin.\n\n\n\n")
                            + "—\nSimeon \(v.release ?? "dev") \(v.build ?? "") · macOS \(os)")]
        return c.url ?? URL(string: "mailto:" + bugAddress)!
    }
    static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    /// Simeon's link, for sharing him: the same one the window's Share Simeon sends
    static var shareURL: URL { URL(string: "https://getsimeon.com" + (Lang.sitePath.isEmpty ? "/" : Lang.sitePath) + "?s=mac")! }
    static var shareText: String {
        tr("Simeon turns your Canvas course into a day-by-day plan to your exam, with past papers to practise. Free for Mac.",
           "Simeon gör din Canvas-kurs till en plan dag för dag fram till tentan, med gamla tentor att öva på. Gratis för Mac.", "Simeon maakt van je Canvas-cursus een plan per dag tot je tentamen, met oude tentamens om te oefenen. Gratis voor Mac.")
    }
    /// macOS's own share menu (Messages, AirDrop, Mail, Copy…), from the top of the window
    static func shareSimeon() {
        NSApp.activate(ignoringOtherApps: true)
        guard let view = (NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain })?.contentView else {
            NSWorkspace.shared.open(home); return
        }
        let anchor = NSRect(x: view.bounds.midX - 1, y: view.bounds.maxY - 40, width: 2, height: 2)
        NSSharingServicePicker(items: [shareText, shareURL]).show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }
}

/// About Simeon: the release this copy is (RELEASE, the tag it was published under) and the
/// build it came from (VERSION: the day and the commit), rather than the bundle's own number.
enum About {
    static var simeonRoot: String { UserDefaults.standard.string(forKey: "simeonRoot") ?? Defaults.simeonRoot }

    /// ("2026.10.01.2", "fe1b3aa") — or nil and the commit, for a copy built from the repo.
    static func version(simeonRoot: String) -> (release: String?, build: String?) {
        let release = Updates.tag(simeonRoot: simeonRoot).map { String($0.dropFirst()) }
        let v = (try? String(contentsOfFile: simeonRoot + "/VERSION", encoding: .utf8)) ?? ""
        let build = v.range(of: #"\(([0-9a-f]{6,})\)"#, options: .regularExpression)
            .map { String(v[$0].dropFirst().dropLast()) }
        return (release, build)
    }

    static func show() {
        let v = version(simeonRoot: Updates.home)
        let credits = NSMutableAttributedString(
            string: tr("Your study partner. Free, at ", "Din pluggkompis. Gratis, på ", "Je studiemaatje. Gratis, op "),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        credits.append(NSAttributedString(string: "getsimeon.com",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .link: Links.home]))
        // the squirrel's pixel art: alizard's, on OpenGameArt (free to use; credited because we want to)
        credits.append(NSAttributedString(string: tr("\nSquirrel by ", "\nEkorre av ", "\nEekhoorn door "),
            attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.tertiaryLabelColor]))
        credits.append(NSAttributedString(string: "alizard",
            attributes: [.font: NSFont.systemFont(ofSize: 10), .link: URL(string: "https://opengameart.org/users/alizard")!]))
        credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Simeon",
            .applicationVersion: v.release ?? tr("Development copy", "Utvecklingskopia", "Ontwikkelversie"),
            .version: v.build ?? "",
            .credits: credits,
        ])
    }
}
