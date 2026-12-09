import AppKit
import Foundation

/// The Desk's files, kept in the plan's own folder too (src/subjects/<plan>/desk/), so a browser that loses its
/// IndexedDB (cleared site data, a new browser) doesn't lose them: the page sends each file it adds (`POST /desk/keep`),
/// asks for one back when its own copy has gone (`GET /desk/file`), and says when one comes off the board
/// (`POST /desk/drop`). Each file is kept twice: the PDF the Desk shows (`<file>.pdf`, the page's own id), and the
/// file as it was added, under its own name, in `originals/`. `desk.json` says which is which. Word and other text
/// documents are turned into a PDF here first (`POST /desk/convert`), with the Mac's own text system: no Office needed.
/// Only the student's own page (PageKey) reaches any of it; folder 0700, files 0600, kept out of git and of versions.
enum Desk {
    /// What a Desk file may be called on disk: the page's ids are short and plain.
    static func validFile(_ id: String) -> Bool { id.range(of: #"^[A-Za-z0-9_-]{1,40}$"#, options: .regularExpression) != nil }

    static func folder(simeonRoot: String, plan: String) -> URL? {
        guard CourseLibrary.validPlan(plan), let dir = Reports.folder(simeonRoot: simeonRoot, id: plan) else { return nil }
        return dir.appendingPathComponent("desk")
    }

    /// A name that is safe as a file's: no folders, nothing hidden, not too long.
    static func safeName(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        if s.isEmpty { s = "file" }
        return String(s.prefix(120))
    }

    private static func index(_ dir: URL) -> [String: [String: String]] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("desk.json")),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: [String: String]] else { return [:] }
        return j
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Keeps a Desk file: its PDF, and the original when it was something else. Nothing is overwritten that another file uses.
    static func keep(simeonRoot: String, plan: String, file: String, name: String, pdf: Data, original: Data?, originalName: String?) throws {
        guard validFile(file), let dir = folder(simeonRoot: simeonRoot, plan: plan) else { throw DeskProblem(tr("No such plan.", "Den planen finns inte.", "Dat plan bestaat niet.")) }
        let fm = FileManager.default, originals = dir.appendingPathComponent("originals")
        try fm.createDirectory(at: originals, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try write(pdf, to: dir.appendingPathComponent(file + ".pdf"))
        var entry = ["name": String(name.prefix(200)), "at": ISO8601DateFormatter().string(from: Date())]
        if let original, let originalName {
            // the original under its own name: "Lecture 3.docx", or "Lecture 3 (2).docx" when that's taken
            let base = safeName(originalName), ext = (base as NSString).pathExtension, stem = (base as NSString).deletingPathExtension
            var out = originals.appendingPathComponent(base), n = 2
            while fm.fileExists(atPath: out.path) {
                out = originals.appendingPathComponent(ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"); n += 1
            }
            try write(original, to: out)
            entry["original"] = out.lastPathComponent
        }
        var all = index(dir); all[file] = entry
        try write(try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]), to: dir.appendingPathComponent("desk.json"))
    }

    /// A kept Desk file's PDF, for a page that has lost its own copy.
    static func file(simeonRoot: String, plan: String, file: String) -> Data? {
        guard validFile(file), let dir = folder(simeonRoot: simeonRoot, plan: plan) else { return nil }
        return try? Data(contentsOf: dir.appendingPathComponent(file + ".pdf"))
    }

    /// Off the board: its PDF goes, and its original with it.
    static func drop(simeonRoot: String, plan: String, file: String) {
        guard validFile(file), let dir = folder(simeonRoot: simeonRoot, plan: plan) else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: dir.appendingPathComponent(file + ".pdf"))
        var all = index(dir)
        if let o = all[file]?["original"], !o.contains("/") { try? fm.removeItem(at: dir.appendingPathComponent("originals").appendingPathComponent(o)) }
        all[file] = nil
        if let d = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]) { try? write(d, to: dir.appendingPathComponent("desk.json")) }
    }

    /// The kinds of document the Mac reads itself, by their extension.
    static let documents: [String: NSAttributedString.DocumentType] = [
        "doc": .docFormat, "docx": .officeOpenXML, "rtf": .rtf, "odt": .openDocument, "txt": .plain, "md": .plain]

    /// A document as an A4 PDF, laid out by the Mac's own text system: its words, headings, lists and tables, black on white.
    @MainActor static func pdf(from data: Data, ext: String) throws -> Data {
        guard let type = documents[ext.lowercased()] else { throw DeskProblem(tr("Simeon can't read .\(ext) files.", "Simeon kan inte läsa .\(ext)-filer.", "Simeon kan geen .\(ext)-bestanden lezen.")) }
        let text: NSMutableAttributedString
        do {
            var opts: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: type]
            if type == .plain { opts[.characterEncoding] = String.Encoding.utf8.rawValue }
            text = NSMutableAttributedString(attributedString: try NSAttributedString(data: data, options: opts, documentAttributes: nil))
        } catch {
            throw DeskProblem(tr("That document couldn't be read. Save it again as .docx, or as a PDF, and add that.", "Dokumentet kunde inte läsas. Spara det igen som .docx, eller som PDF, och lägg till det.", "Dat document kon niet worden gelezen. Sla het opnieuw op als .docx, of als pdf, en voeg dat toe."))
        }
        guard text.length > 0 else { throw DeskProblem(tr("That document is empty.", "Dokumentet är tomt.", "Dat document is leeg.")) }
        // a document that names no colour is black: the Mac's own default would be white in Dark Mode
        let all = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(.foregroundColor, in: all) { v, r, _ in if v == nil { text.addAttribute(.foregroundColor, value: NSColor.black, range: r) } }
        if type == .plain { text.addAttribute(.font, value: NSFont.systemFont(ofSize: 11), range: all) }

        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)          // A4, in points
        info.topMargin = 56; info.bottomMargin = 56; info.leftMargin = 56; info.rightMargin = 56
        info.horizontalPagination = .fit; info.verticalPagination = .automatic
        info.isHorizontallyCentered = false; info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.textContainerInset = .zero
        view.backgroundColor = .white; view.drawsBackground = true
        view.textStorage?.setAttributedString(text)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.sizeToFit()

        // printed to a file, so it's cut into A4 pages (pdfOperation would make one page the length of the document)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("simeon-desk-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: out) }
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = out
        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = false; op.showsProgressPanel = false
        guard op.run(), let pdf = try? Data(contentsOf: out), !pdf.isEmpty else { throw DeskProblem(tr("That document couldn't be turned into a PDF.", "Dokumentet kunde inte göras om till en PDF.", "Dat document kon niet worden omgezet in een pdf.")) }
        return pdf
    }
}

/// Why a Desk file couldn't be kept or read, in words for the page.
struct DeskProblem: Error { let why: String; init(_ w: String) { why = w } }
