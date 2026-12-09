import Foundation

/// A Canvas export that came, but not whole (review D-2): mapper.js writes what went wrong into the export's course.json
/// (`export_problems`). Read back here, and worded for the student; the export is still used, the plan made from the rest.
enum ExportProblems {
    /// What didn't come out of Canvas (the export's export_problems, mapper.js), in the student's language; nil for a
    /// whole export. Windows' exportMissing (desktop/ui/app.js) words it the same (review D-2).
    static func say(_ p: [String: Any]?) -> String? {
        guard let p else { return nil }
        func num(_ v: Any?) -> Int { max(0, (v as? Int) ?? Int((v as? Double) ?? 0)) }
        func name(_ l: Any?) -> String {
            let l = (l as? String) ?? ""
            switch l {
            case "modules": return tr("modules", "moduler", "modules")
            case "assignments": return tr("assignments", "uppgifter", "opdrachten")
            case "pages": return tr("pages", "sidor", "pagina's")
            case "discussions": return tr("discussions", "diskussioner", "discussies")
            case "announcements": return tr("announcements", "meddelanden", "aankondigingen")
            case "files": return tr("files", "filer", "bestanden")
            case "folders": return tr("folders", "mappar", "mappen")
            case "grading": return tr("grading", "betygsättning", "beoordeling")
            case "calendar": return tr("calendar", "kalender", "agenda")
            case "staff": return tr("teachers", "lärare", "docenten")
            default: return l.hasPrefix("items of module") ? tr("module items", "modulinnehåll", "module-items") : l
            }
        }
        var said = [String]()
        for l in p["lists_cut_short"] as? [[String: Any]] ?? [] {
            let n = name(l["list"]), page = num(l["page"]), st = num(l["status"])
            said.append(tr("the list of \(n) stopped at page \(page) (Canvas answered \(st))", "listan över \(n) stannade på sida \(page) (Canvas svarade \(st))", "de lijst met \(n) stopte bij pagina \(page) (Canvas antwoordde \(st))"))
        }
        for l in p["lists_failed"] as? [[String: Any]] ?? [] {
            let n = name(l["list"])
            said.append(tr("the list of \(n) couldn't be read", "listan över \(n) gick inte att läsa", "de lijst met \(n) kon niet worden gelezen"))
        }
        var n = num(p["pages_failed"])
        if n > 0 { said.append(tr("\(n) page\(n == 1 ? "" : "s") couldn't be read", "\(n) \(n == 1 ? "sida" : "sidor") gick inte att läsa", "\(n) \(n == 1 ? "pagina kon" : "pagina's konden") niet worden gelezen")) }
        n = num(p["files_failed"])
        if n > 0 { said.append(tr("\(n) file\(n == 1 ? "" : "s") couldn't be downloaded", "\(n) \(n == 1 ? "fil" : "filer") gick inte att ladda ner", "\(n) \(n == 1 ? "bestand kon" : "bestanden konden") niet worden gedownload")) }
        n = num(p["external_failed"])
        if n > 0 { said.append(tr("\(n) file\(n == 1 ? "" : "s") from outside Canvas couldn't be downloaded", "\(n) \(n == 1 ? "fil" : "filer") utanför Canvas gick inte att ladda ner", "\(n) \(n == 1 ? "bestand van buiten Canvas kon" : "bestanden van buiten Canvas konden") niet worden gedownload")) }
        n = num(p["pages_instead_of_files"])
        if n > 0 { said.append(tr("\(n) download\(n == 1 ? "" : "s") came back as a sign-in or error page, not the file", "\(n) \(n == 1 ? "nedladdning" : "nedladdningar") blev en inloggnings- eller felsida, inte filen", "\(n) download\(n == 1 ? "" : "s") gaf een inlog- of foutpagina, niet het bestand")) }
        guard !said.isEmpty else { return nil }
        let all = said.joined(separator: "; ")
        return tr("Part of the course is missing: \(all). The plan is made from the rest; get the course again later to fill it in.",
                  "En del av kursen saknas: \(all). Planen görs av resten; hämta kursen igen senare för att fylla i det som saknas.",
                  "Een deel van de cursus ontbreekt: \(all). Het plan wordt gemaakt van de rest; haal de cursus later opnieuw op om het aan te vullen.")
    }

    /// The export_problems in the course.json at the top of a saved export's one folder; nil for a whole export. Read from
    /// the zip, so it's there whichever of mapper.js's messages came first.
    static func read(zip path: String) -> [String: Any]? {
        let list = Process(), out = Pipe()
        list.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        list.arguments = ["-1", path]
        list.standardOutput = out; list.standardError = FileHandle.nullDevice
        guard (try? list.run()) != nil else { return nil }
        let names = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        list.waitUntilExit()
        guard let entry = names.split(separator: "\n").map(String.init)
                .first(where: { $0.hasSuffix("course.json") && $0.dropLast("course.json".count).filter { $0 == "/" }.count <= 1 }) else { return nil }
        let read = Process(), body = Pipe()
        read.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        // -p: to stdout; the name escaped so unzip takes it literally
        read.arguments = ["-p", path, entry.replacingOccurrences(of: "[", with: "[[]").replacingOccurrences(of: "*", with: "[*]").replacingOccurrences(of: "?", with: "[?]")]
        read.standardOutput = body; read.standardError = FileHandle.nullDevice
        guard (try? read.run()) != nil else { return nil }
        let data = body.fileHandleForReading.readDataToEndOfFile()
        read.waitUntilExit()
        let course = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return course?["export_problems"] as? [String: Any]
    }
}
