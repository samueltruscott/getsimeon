import Foundation

/// The student's own plans, put back from their recovery code on a new Mac (POST /restore), and a plan deleted from
/// its page (POST /delete). `src/import_plan.py` does the work; this is the app's half. Plans from a friend aren't
/// added any more (docs/features.md, Why there's no sharing): each is built from the student's own course.
enum Imports {
    nonisolated static var dir: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_IMPORT_DIR"] { return URL(fileURLWithPath: d) }
        return Backups.dir.deletingLastPathComponent().appendingPathComponent("Imports", isDirectory: true)
    }
    /// Posted with the path of plans kept by a recovery code, to put back (after asking).
    static let restoring = Notification.Name("SimeonRestore")
    /// Posted when a plan was deleted from its page, for the window to list the plans again.
    static let deleted = Notification.Name("SimeonDeleted")

    /// Delete a plan, as its page asks once the student has said yes there (POST /delete): its
    /// folder goes to the Bin, and Simeon is rebuilt without it. If the rebuild fails, the folder
    /// comes back and nothing has changed. nil, or why not (in the student's words).
    nonisolated static func delete(simeonRoot: String, python: String, id: String) -> String? {
        let r = Versions.run(simeonRoot: simeonRoot, python: python, script: "src/import_plan.py", ["where", id])
        let line = r.out.split(separator: "\n").last.map(String.init) ?? ""
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              o["ok"] as? Bool == true, let folder = o["folder"] as? String,
              URL(fileURLWithPath: folder).resolvingSymlinksInPath().path
                .hasPrefix(URL(fileURLWithPath: simeonRoot).resolvingSymlinksInPath().path + "/src/subjects/") else {
            return tr("That plan isn't in this Simeon.", "Den planen finns inte i den här Simeon.", "Dat plan staat niet in deze Simeon.")
        }
        var binned: NSURL?
        do { try FileManager.default.trashItem(at: URL(fileURLWithPath: folder), resultingItemURL: &binned) }
        catch { return tr("Simeon couldn't move it to the Bin.", "Simeon kunde inte flytta den till papperskorgen.", "Simeon kon het niet naar de Prullenmand verplaatsen.") }
        if Versions.rebuild(simeonRoot: simeonRoot, python: python) != nil {
            if let b = binned as URL? { try? FileManager.default.moveItem(at: b, to: URL(fileURLWithPath: folder)) }
            return tr("Simeon couldn't be rebuilt without it, so nothing was deleted.",
                      "Simeon gick inte att bygga om utan den, så inget raderades.", "Simeon kon niet zonder het opnieuw worden gemaakt, dus er is niets verwijderd.")
        }
        return nil
    }

    enum Problem: Error { case notAPlan }


    /// Plans a recovery code kept, sent by the student's page on a new Mac: a file for
    /// `import_plan.py restore`, and their names, for the window to ask about.
    nonisolated static func receiveRestore(_ json: [String: Any]) throws -> (file: String, names: [String]) {
        let plans = (json["plans"] as? [[String: Any]] ?? []).filter { $0["id"] is String }
        guard !plans.isEmpty else { throw Problem.notAPlan }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        sweep()
        let f = dir.appendingPathComponent("incoming-restore-\(UUID().uuidString.prefix(8)).json")
        try JSONSerialization.data(withJSONObject: ["v": 1, "courses": plans]).write(to: f, options: .atomic)
        // a newer version of a plan already here (another Mac with the same code updated it) says so: it replaces this one
        let names = plans.map { p in
            [p["subject"] as? String, p["code"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                + (p["update"] as? Bool == true ? tr(" — a newer version, in place of this Mac's (saved, to go back to)",
                                                     " — en nyare version, i stället för den här Macens (sparad, så du kan gå tillbaka)",
                                                     " — een nieuwere versie, in plaats van die van deze Mac (bewaard, om naar terug te gaan)") : "")
        }
        return (f.path, names)
    }

    /// Put them back, and rebuild Simeon's page with them. How many were added or updated, or why not.
    static func restore(simeonRoot: String, python: String, file: String) -> (added: Int, error: String?) {
        let r = Versions.run(simeonRoot: simeonRoot, python: python, script: "src/import_plan.py", ["restore", file])
        guard let o = parse(r.out) else { return (0, failed(r.err)) }
        guard o["ok"] as? Bool == true else { return (0, words(o["error"] as? String)) }
        return (((o["added"] as? [Any])?.count ?? 0) + ((o["updated"] as? [Any])?.count ?? 0), nil)
    }

    /// Ones never answered (the app quit with the sheet open): gone after a day.
    nonisolated static func sweep(now: Date = Date()) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix("incoming-") {
            let p = dir.appendingPathComponent(f).path
            if let at = (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date, now.timeIntervalSince(at) > 86400 {
                try? fm.removeItem(atPath: p)
            }
        }
    }

    /// A file this app made to hold what a page sent: gone once it's been answered.
    nonisolated static func done(with file: String) {
        if file.hasPrefix(dir.path + "/incoming-") { try? FileManager.default.removeItem(atPath: file) }
    }

    private static func parse(_ out: String) -> [String: Any]? {
        out.split(separator: "\n").last.flatMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }

    private static func failed(_ err: String) -> String {
        err.split(separator: "\n").last.map(String.init)
            ?? tr("Couldn't read the plan.", "Kunde inte läsa planen.", "Kon het plan niet lezen.")
    }

    /// The importer's reasons, in words.
    static func words(_ code: String?) -> String {
        switch code {
        case "unreadable": return tr("That file couldn't be opened.", "Filen gick inte att öppna.", "Dat bestand kon niet worden geopend.")
        case "broken":     return tr("The plan in that file is incomplete, so it can't be put back.",
                                     "Planen i filen är ofullständig, så den kan inte läggas tillbaka.", "Het plan in dat bestand is onvolledig, dus het kan niet worden teruggezet.")
        case "build":      return tr("Simeon couldn't be rebuilt with it, so nothing was changed.",
                                     "Simeon gick inte att bygga om med den, så inget ändrades.", "Simeon kon er niet mee opnieuw worden gemaakt, dus er is niets veranderd.")
        default:           return tr("It couldn't be added.", "Den kunde inte läggas till.", "Het kon niet worden toegevoegd.")
        }
    }
}
