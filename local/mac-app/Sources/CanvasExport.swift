import AppKit
import Combine
import Foundation
import SwiftUI
import WebKit

/// One course on Canvas, as mapper.js reports it.
struct CanvasCourse: Identifiable, Equatable {
    let id: String
    let name: String
    let code: String
    let term: String
    /// Its next exam on the Canvas calendar, YYYY-MM-DD, or "" (mapper.js's nextExams).
    var exam = ""
    var label: String {
        let base = term.isEmpty ? name : "\(name) · \(term)"
        guard let d = CanvasCourse.day(exam) else { return base }
        return base + " · " + tr("exam \(CanvasCourse.short(d))", "tenta \(CanvasCourse.short(d))", "tentamen \(CanvasCourse.short(d))")
    }

    static func day(_ s: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return s.isEmpty ? nil : f.date(from: s)
    }
    static func short(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Lang.locale; f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: d)
    }
}

/// Exports a Canvas course without the Chrome extension, by running the extension's
/// own mapper.js in a web view here.
///
/// Canvas will only answer someone who is signed in, which is the whole reason the
/// export lived in Chrome: the extension inherited the session you already had. A web
/// view has a session of its own, so you sign in here and it behaves the same way (Canvas's
/// sign-in lasts until the app quits, so usually once a session). Everything past that point is mapper.js — the
/// same code the extension runs, loaded from extension/ and not modified.
@MainActor
final class CanvasExporter: NSObject, ObservableObject {
    enum Phase: Equatable {
        case starting                  // the web view is loading Canvas
        case signIn                    // Canvas says you are signed out: show it
        case ready                     // courses listed, waiting on a choice
        case exporting
        case done(file: String, path: String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var courses: [CanvasCourse] = []
    @Published private(set) var progress = ""
    @Published var pick = ""
    /// Update a plan's one press: the plan's own course is got as soon as Canvas lists it, with no Get this course to press.
    var auto = false

    let host: String
    private(set) var webView: WKWebView!
    private var zip = ZipInbox()
    private var injected = false
    /// Which page's question about the courses is the latest: each page Canvas finishes loading asks again,
    /// and only the newest answer counts.
    private var asking = 0

    init(host: String) {
        self.host = host
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()            // the sign-in outlives the app
        // The export carries on after its sheet closes, from a web view that's off screen:
        // it isn't to be slowed down for being out of sight.
        config.preferences.inactiveSchedulingPolicy = .none
        // what canvas-bridge.js posts to. Before the web view is made, not after: it
        // takes a copy of the configuration and never looks at the original again.
        config.userContentController.add(self, contentWorld: Self.world, name: "simeon")
        webView = WKWebView(frame: .init(x: 0, y: 0, width: 900, height: 700), configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self                       // sign-in pages that open a pop-up
        guard let url = URL(string: "https://\(host)/") else {
            phase = .failed(tr("“\(host)” is not a Canvas address.", "”\(host)” är ingen Canvas-adress.", "“\(host)” is geen Canvas-adres."))
            return
        }
        webView.load(URLRequest(url: url))
    }

    // MARK: - the scripts

    /// canvas-bridge.js from this app, then JSZip and mapper.js from extension/ — the
    /// extension's files, byte for byte, so there is one copy of the export logic.
    private enum Scripts {
        case ok([String])
        case missing(String)
    }

    private static func scripts() -> Scripts {
        var out: [String] = []
        for name in ["canvas-bridge", "jszip.min", "mapper"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let src = try? String(contentsOf: url, encoding: .utf8) else {
                return .missing(tr("\(name).js is missing from the app. Rebuild it with ./build.sh.",
                                   "\(name).js saknas i appen. Bygg om den med ./build.sh.", "\(name).js ontbreekt in de app. Bouw hem opnieuw met ./build.sh."))
            }
            out.append(src)
        }
        return .ok(out)
    }

    private static let world = WKContentWorld.world(name: "simeon")
    /// How long the school's sign-in may take to send you back to Canvas by itself before it's shown.
    static let bounce: Duration = .seconds(3)

    private func inject() async {
        if injected { return }
        switch Self.scripts() {
        case .missing(let why):
            phase = .failed(why)
        case .ok(let sources):
            for src in sources {
                // Every script ends on a value. On macOS 14 the async evaluateJavaScript traps
                // when a script's last value is undefined (as a library's is), and took the
                // whole app down just after signing in to Canvas.
                do { _ = try await webView.evaluateJavaScript(src + "\n;0;", in: nil, contentWorld: Self.world) }
                catch { phase = .failed(tr("The export script would not load: \(error.localizedDescription)",
                                           "Exportskriptet gick inte att ladda: \(error.localizedDescription)", "Het exportscript wilde niet laden: \(error.localizedDescription)")); return }
            }
            injected = true
        }
    }

    private func ask(_ message: [String: Any]) async -> Result<[String: Any], Error> {
        do {
            let r = try await webView.callAsyncJavaScript(
                "const r = await window.__simeonAsk(msg); return r === undefined ? null : r;",   // never undefined: see inject()
                arguments: ["msg": message], in: nil, contentWorld: Self.world)
            return .success((r as? [String: Any]) ?? [:])
        } catch {
            return .failure(error)
        }
    }

    // MARK: - what the sheet calls

    func loadCourses() async {
        asking += 1
        let mine = asking
        let page = webView.url
        await inject()
        if case .failed = phase { return }
        let answer = await ask(["type": "SIMEON_COURSES"])
        // Signing in ends on a few pages in a row (the school sends you back, Canvas sends you on to its
        // dashboard), and each one asks. A question cut off because the page moved on fails ("Load failed"),
        // though the next page's answer lists the courses: only a failure on the page still there counts.
        guard mine == asking else { return }
        switch phase { case .exporting, .done: return; default: break }
        let r: [String: Any]
        switch answer {
        case .success(let got): r = got
        case .failure(let error):
            if webView.isLoading || webView.url != page || phase == .ready { return }
            phase = .failed(error.localizedDescription); return
        }
        if (r["login"] as? Bool) == true { phase = .signIn; return }
        guard (r["ok"] as? Bool) == true else {
            if webView.isLoading || webView.url != page || phase == .ready { return }
            phase = .failed(Self.says(r, field: "error") ?? tr("Canvas would not answer.", "Canvas svarade inte.", "Canvas gaf geen antwoord."))
            return
        }
        courses = ((r["courses"] as? [[String: Any]]) ?? []).map {
            CanvasCourse(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "",
                         code: $0["code"] as? String ?? "", term: $0["term"] as? String ?? "",
                         exam: $0["exam"] as? String ?? "")
        }
        // the course asked for (the one a plan came from), when it's still on the list
        let found = !pick.isEmpty && courses.contains(where: { $0.id == pick })
        if !found { pick = courses.first?.id ?? "" }
        phase = courses.isEmpty ? .failed(tr("No current courses on \(host).", "Inga pågående kurser på \(host).", "Geen lopende cursussen op \(host).")) : .ready
        if auto && found { auto = false; await export() }
    }

    func export() async {
        guard !pick.isEmpty else { return }
        phase = .exporting
        progress = tr("Starting…", "Startar…", "Starten…")
        zip = ZipInbox()
        // always with its files: the slides and past papers are what a plan is made from
        if case .failure(let error) = await ask(["type": "SIMEON_EXPORT", "courseId": pick, "includeFiles": true]) {
            phase = .failed(error.localizedDescription)
        }
        // the rest arrives as events, through the message handler
    }

    /// The sheet is closing. Let go of the page, and of ourselves — the content
    /// controller holds the message handler, and would hold this object with it.
    func cancel() {
        webView.stopLoading()
        webView.configuration.userContentController
            .removeScriptMessageHandler(forName: "simeon", contentWorld: Self.world)
    }
}

// MARK: - the zip, arriving in pieces

private struct ZipInbox {
    var file = ""
    var expected = 0
    var parts: [Int: Data] = [:]
    var complete: Bool { expected > 0 && parts.count == expected }
    var data: Data { (0..<expected).compactMap { parts[$0] }.reduce(into: Data()) { $0.append($1) } }
}

// MARK: - what mapper.js says, in the student's language

extension CanvasExporter {
    /// What mapper.js says it's doing (its `step`, extension/mapper.js generateMap) or what went wrong (its
    /// `code`), worded here; its English `text` (or `error`) only for one this doesn't know. The study page's
    /// canvasSays (build_app.py) and Windows' exportSays (desktop/ui/app.js) word the same steps.
    static func says(_ m: [String: Any], field: String = "text") -> String? {
        func int(_ k: String) -> Int { (m[k] as? Int) ?? Int((m[k] as? Double) ?? 0) }
        let n = int("n"), d = int("done"), t = int("total"), f = int("failed")
        let size = (m["size"] as? String) ?? "", name = (m["name"] as? String) ?? ""
        let of = t > 0 ? " (\(d)/\(t))" : ""
        let bad = f > 0 ? tr(" · \(f) failed", " · \(f) misslyckades", " · \(f) mislukt") : ""
        let s = n == 1
        switch (m["step"] as? String) ?? "" {
        case "course": return tr("Fetching the course…", "Hämtar kursen…", "De cursus ophalen…")
        case "load": return tr("Reading “\(name)”…", "Läser ”\(name)”…", "“\(name)” lezen…")
        case "modules": return tr("Fetching what's in \(n) module\(s ? "" : "s")…", "Hämtar innehållet i \(n) \(s ? "modul" : "moduler")…", "De inhoud van \(n) module\(s ? "" : "s") ophalen…")
        case "pages": return tr("Fetching \(n) page\(s ? "" : "s")…", "Hämtar \(n) \(s ? "sida" : "sidor")…", "\(n) pagina\(s ? "" : "'s") ophalen…")
        case "topics": return tr("Fetching \(n) discussion\(s ? "" : "s")…", "Hämtar \(n) \(s ? "diskussion" : "diskussioner")…", "\(n) discussie\(s ? "" : "s") ophalen…")
        case "replies": return tr("Fetching the replies in \(n) discussion\(s ? "" : "s")…", "Hämtar svaren i \(n) \(s ? "diskussion" : "diskussioner")…", "De reacties in \(n) discussie\(s ? "" : "s") ophalen…")
        case "resolve": return tr("Finding \(n) more file\(s ? "" : "s")…", "Letar upp \(n) \(s ? "fil" : "filer") till…", "Nog \(n) bestand\(s ? "" : "en") opzoeken…")
        case "notes": return tr("Writing the notes…", "Skriver anteckningarna…", "De aantekeningen schrijven…")
        case "nofiles":
            return n > 0 ? tr("No files to download: \(n) \(s ? "is" : "are") closed to students.", "Inga filer att ladda ner: \(n) \(s ? "är stängd" : "är stängda") för studenter.", "Geen bestanden om te downloaden: \(n) \(s ? "is" : "zijn") afgesloten voor studenten.")
                         : tr("No files to download in this course.", "Inga filer att ladda ner i den här kursen.", "Geen bestanden om te downloaden in deze cursus.")
        case "files":
            return d == 0 && !size.isEmpty ? tr("Downloading \(t) files (~\(size))…", "Laddar ner \(t) filer (~\(size))…", "\(t) bestanden downloaden (~\(size))…")
                                           : tr("Downloading files\(of)\(bad)…", "Laddar ner filer\(of)\(bad)…", "Bestanden downloaden\(of)\(bad)…")
        case "external": return tr("Downloading files from outside Canvas\(of)\(bad)…", "Laddar ner filer utanför Canvas\(of)\(bad)…", "Bestanden van buiten Canvas downloaden\(of)\(bad)…")
        case "zip": return tr("Packing it up…", "Packar ihop…", "Inpakken…")
        case "save":
            let sz = size.isEmpty ? "" : " (\(size))"
            return tr("Saving it\(sz)…", "Sparar\(sz)…", "Opslaan\(sz)…")
        default: break
        }
        let status = int("status"), st = status > 0 ? " (\(status))" : ""
        switch (m["code"] as? String) ?? "" {
        case "login":
            return (m["kind"] as? String) == "error"
                ? tr("Your Canvas sign-in has run out. Log in to Canvas again, then get the course again.", "Din inloggning på Canvas har gått ut. Logga in på Canvas igen och hämta sedan kursen igen.", "Je inlog bij Canvas is verlopen. Log opnieuw in bij Canvas en haal de cursus dan opnieuw op.")
                : tr("Log in to Canvas, then try again.", "Logga in på Canvas och försök sedan igen.", "Log in bij Canvas en probeer het dan opnieuw.")
        case "course": return tr("Canvas wouldn't open this course\(st).", "Canvas ville inte öppna den här kursen\(st).", "Canvas wilde deze cursus niet openen\(st).")
        case "nocourse": return tr("Canvas didn't send this course.", "Canvas skickade inte den här kursen.", "Canvas heeft deze cursus niet gestuurd.")
        case "notcourse": return tr("That isn't a Canvas course.", "Det är ingen Canvas-kurs.", "Dat is geen Canvas-cursus.")
        default: return m[field] as? String
        }
    }
}

// MARK: - messages from the page

extension CanvasExporter: WKScriptMessageHandler {
    nonisolated func userContentController(_ controller: WKUserContentController,
                                           didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { handle(message.body) }
    }

    private func handle(_ raw: Any) {
        guard let body = raw as? [String: Any], let kind = body["kind"] as? String else { return }
        switch kind {
        case "progress":
            progress = Self.says(body) ?? ""
        case "error":
            phase = .failed(Self.says(body) ?? tr("The export failed.", "Exporten misslyckades.", "De export is mislukt."))
        case "fetchExternal":
            let id = (body["id"] as? Int) ?? 0
            let url = (body["url"] as? String) ?? ""
            Task { await fetchExternal(id: id, url: url) }
        case "zipStart":
            zip = ZipInbox()
            zip.file = (body["file"] as? String) ?? "Simeon export.zip"
            zip.expected = (body["chunks"] as? Int) ?? 0
        case "zipChunk":
            if let i = body["index"] as? Int, let s = body["data"] as? String,
               let d = Data(base64Encoded: s) { zip.parts[i] = d }
        case "zipEnd":
            save()
        default:
            break
        }
    }

    /// A file hosted off Canvas: fetched here, with no cookies attached, exactly as the
    /// extension's service worker does it.
    private func fetchExternal(id: Int, url: String) async {
        var payload: [String: Any] = ["ok": false]
        if let u = URL(string: url) {
            var req = URLRequest(url: u)
            req.httpShouldHandleCookies = false
            req.timeoutInterval = 60
            // Only a 2xx answer is the file (a 404 page isn't), and never more than 40 MB: a bigger one is stopped as soon
            // as it says or shows it's bigger, not read whole first (as the extension and Windows do).
            let cap = 40 * 1024 * 1024
            if let (bytes, resp) = try? await URLSession.shared.bytes(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               http.expectedContentLength <= Int64(cap) {
                var data = Data()
                data.reserveCapacity(max(0, Int(http.expectedContentLength)))
                var tooBig = false
                do {
                    for try await b in bytes {
                        data.append(b)
                        if data.count > cap { tooBig = true; break }
                    }
                } catch { tooBig = true }      // cut off part-way: not the whole file
                if !tooBig {
                    payload = ["ok": true, "base64": data.base64EncodedString(),
                               "contentType": http.value(forHTTPHeaderField: "Content-Type") ?? ""]
                }
            }
        }
        _ = try? await webView.callAsyncJavaScript("window.__simeonReply(id, resp); return 0;",   // a value: see inject()
                                                   arguments: ["id": id, "resp": payload],
                                                   in: nil, contentWorld: Self.world)
    }

    /// Where courses got from Canvas are kept: Application Support → Simeon → Courses, so the student has them for
    /// later (to build again, or update), and Downloads doesn't fill up. Not Documents: macOS asks before an app may
    /// touch Documents, Downloads or Desktop, and with Simeon's signature it asks again after every update; this folder
    /// never asks, and an update leaves it alone (~/Simeon is replaced). One per course, under the Chrome extension's
    /// name ("Simeon - <course>.zip"): getting a course again replaces its older export. Older copies of Simeon kept
    /// them in Documents → Simeon; those stay there, for the student to pick, never looked at by Simeon itself.
    nonisolated static var folder: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_COURSES_DIR"] { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Simeon/Courses", isDirectory: true)
    }

    /// Where to start looking for an export: Simeon's Courses once there's one there, else Downloads (a picker
    /// opening there never asks: only Simeon reading it by itself would).
    nonisolated static var lookIn: URL? {
        FileManager.default.fileExists(atPath: folder.path) ? folder
            : FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    private func save() {
        guard zip.complete else { phase = .failed(tr("The export arrived incomplete.", "Exporten kom inte fram hel.", "De export kwam onvolledig binnen.")); return }
        let dir = Self.folder
        let url = dir.appendingPathComponent(zip.file)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try zip.data.write(to: url, options: .atomic)
            progress = ""
            phase = .done(file: zip.file, path: url.path)
        } catch {
            phase = .failed(tr("Could not save the export: \(error.localizedDescription)",
                               "Kunde inte spara exporten: \(error.localizedDescription)", "Kon de export niet opslaan: \(error.localizedDescription)"))
        }
    }
}

// MARK: - navigation

extension CanvasExporter: WKNavigationDelegate {
    /// Signed in at the school and sent back to Canvas: Canvas goes out of sight again at once, so the
    /// student doesn't watch its dashboard load while the courses are asked for. Canvas's own sign-in
    /// pages (/login…, for a school without one of its own) stay on screen.
    nonisolated func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Task { @MainActor in
            guard phase == .signIn, let url = webView.url, url.host == host,
                  !url.path.hasPrefix("/login") else { return }
            phase = .starting
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            // Every page, the school's sign-in included, drawn now: a web view made before
            // it was on screen could otherwise wait for a click elsewhere to show it.
            webView.needsLayout = true
            webView.needsDisplay = true
            // Signing in walks through the university's own pages; only act once it is
            // back on Canvas, which is the only origin the export can run from.
            guard webView.url?.host == host else {
                // Canvas sent us to the school's sign-in. Often that only bounces straight back
                // (Canvas forgets you when the app quits, the school doesn't), so the page is shown
                // only if it's still there a moment later: a real sign-in. Until then Canvas loads
                // out of sight, and a student already signed in never sees it flash up and go again.
                if phase == .starting {
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: Self.bounce)
                        guard let self, self.phase == .starting,
                              let here = self.webView.url?.host, here != self.host else { return }
                        self.phase = .signIn
                    }
                }
                return
            }
            if case .exporting = phase { return }
            injected = false                     // a new page is a new JS world
            await loadCourses()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in navigationFailed(error) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                             withError error: Error) {
        Task { @MainActor in navigationFailed(error) }
    }

    /// A page that didn't load. Not a failure when it was only cut short by the next one (signing in
    /// redirects several times, and each redirect cancels the page before it), nor once the courses are
    /// listed or the export is under way: the page they came from is still there.
    private func navigationFailed(_ error: Error) {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { return }   // frame load interrupted; handled by a plug-in
        switch phase {
        case .ready, .exporting, .done: return
        default: phase = .failed(error.localizedDescription)
        }
    }
}

// MARK: - pop-ups

/// Some schools' sign-in ("Sign in with Microsoft", say) opens a pop-up window. A web view
/// has nowhere to put one and silently drops it, which looked like signing in doing
/// nothing. It's opened in the same view instead, and comes back to Canvas from there.
extension CanvasExporter: WKUIDelegate {
    nonisolated func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                             for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let request = navigationAction.request
        MainActor.assumeIsolated { _ = webView.load(request) }
        return nil
    }
}

// MARK: - the web view in SwiftUI

/// The web view, in a holder of its own. The same web view moves from the sheet (signing
/// in, choosing the course) to a speck in the main window (the export, carrying on after
/// the sheet has closed), and a holder lets it be taken in by the new place whatever order
/// SwiftUI takes the old one down in.
struct CanvasWebView: NSViewRepresentable {
    let webView: WKWebView
    var focus = true

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        adopt(into: holder)
        if focus {
            // The web view was made, and started loading, before the sheet was on screen. Once
            // it's in the window: the app in front, the page drawn, and typing going into it.
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                webView.window?.makeFirstResponder(webView)
                webView.needsLayout = true
                webView.needsDisplay = true
            }
        }
        return holder
    }

    func updateNSView(_ holder: NSView, context: Context) { adopt(into: holder) }

    private func adopt(into holder: NSView) {
        guard webView.superview !== holder else { return }
        webView.removeFromSuperview()
        webView.frame = holder.bounds
        webView.autoresizingMask = [.width, .height]
        holder.addSubview(webView)
    }
}

/// The export, owned by the window rather than the sheet: once the course is chosen the
/// sheet closes and the export carries on in the background, with Simeon at work on the
/// screen it was started from.
@MainActor
final class CanvasJob: ObservableObject {
    enum Target { case build, update }

    @Published private(set) var exporter: CanvasExporter?
    @Published var showSheet = false
    private(set) var target: Target = .build
    private(set) var course: String?
    /// Called with the saved zip, and which screen it's for.
    /// …and the course's next exam on its Canvas calendar (YYYY-MM-DD, or ""), for the build's exam date.
    var onDone: ((Target, String, String) -> Void)?
    /// Called when an export starts and stops, so the window's background work follows it.
    var onRunning: ((Bool, Bool) -> Void)?           // (running, ok)
    private var watch: AnyCancellable?
    private var wasExporting = false

    var exporting: Bool { if case .exporting = exporter?.phase { return true }; return false }
    var failure: String? { if case .failed(let why) = exporter?.phase, wasStarted { return why }; return nil }
    private var wasStarted = false
    /// Asked for from the walk-through: Canvas loads out of sight, the sheet is only for signing in, and the courses are
    /// listed on the walk-through itself.
    @Published private(set) var inline = false
    var progress: String { exporter?.progress ?? "" }
    /// What the last export couldn't get from Canvas, worded (ExportProblems); nil when it was whole.
    @Published var missing: String?
    @Published private(set) var missingFor: Target = .build

    /// The sheet, for a new course (or the one a plan came from). While an export is
    /// running it's that one; a fresh one otherwise.
    func open(host: String, course: String?, for t: Target, auto: Bool = false, inline: Bool = false) {
        if exporting { return }
        exporter?.cancel()
        missing = nil
        let ex = CanvasExporter(host: host)
        if let course { ex.pick = course; ex.auto = auto }
        exporter = ex
        target = t
        self.course = course
        self.inline = inline
        wasStarted = false
        watch = ex.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.changed() }
        }
        showSheet = !inline
    }

    /// The sheet closed. Without an export under way, that's the end of it (but for the walk-through's, which closes
    /// by itself once signed in: the courses are listed there).
    func sheetClosed() {
        showSheet = false
        if inline, let p = exporter?.phase {
            switch p {
            case .starting, .signIn: break            // closed by hand, before the courses came
            default: return
            }
        }
        if !exporting && !wasStarted { exporter?.cancel(); exporter = nil; watch = nil }
    }

    /// The walk-through's Canvas let go of, before an export: another school, or Skip.
    func drop() {
        guard !exporting else { return }
        showSheet = false
        exporter?.cancel(); exporter = nil; watch = nil; wasStarted = false; inline = false
    }

    func stop() {
        exporter?.cancel(); exporter = nil; watch = nil
        if wasExporting { wasExporting = false; onRunning?(false, false) }
    }

    func dismissFailure() { if !exporting { exporter = nil; watch = nil; wasStarted = false } }

    private func changed() {
        objectWillChange.send()
        guard let ex = exporter else { return }
        if inline {
            switch ex.phase {
            case .signIn: if !showSheet { showSheet = true }
            case .ready, .failed: if showSheet { showSheet = false }
            default: break
            }
        }
        if exporting && !wasExporting {
            wasExporting = true; wasStarted = true
            showSheet = false                          // on with it, in the background
            onRunning?(true, true)
        }
        if !exporting && wasExporting {
            wasExporting = false
            if case .done(_, let path) = ex.phase {
                missing = ExportProblems.say(ExportProblems.read(zip: path)); missingFor = target
                onRunning?(false, true)
                onDone?(target, path, ex.courses.first(where: { $0.id == ex.pick })?.exam ?? "")
                ex.cancel(); exporter = nil; watch = nil; wasStarted = false
            } else {
                onRunning?(false, false)
            }
        }
    }
}

// MARK: - the sheet

/// Sign in to Canvas and pick a course. The export itself runs after the sheet has closed
/// (CanvasJob), so this is only ever the part that needs the student.
struct CanvasSheet: View {
    @ObservedObject var ex: CanvasExporter
    /// A Canvas course id already picked: the one a plan came from, when updating it.
    let course: String?
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(tr("From Canvas", "Från Canvas", "Uit Canvas")).font(Theme.font(16, .semibold)).foregroundStyle(Theme.text)
                Text(ex.host).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                Spacer()
                Button(tr("Close", "Stäng", "Sluiten")) { close() }.buttonStyle(SoftButtonStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            Divider().overlay(Theme.cardStroke)
            content
        }
        .frame(width: signingIn ? 900 : 520, height: signingIn ? 680 : 300)
        .background(Backdrop())
    }

    /// Only for signing in is Canvas itself on screen. Opening it, and listing the courses,
    /// happen behind a spinner: signed in already, the sheet goes straight to the course.
    private var signingIn: Bool { ex.phase == .signIn }

    @ViewBuilder private var content: some View {
        switch ex.phase {
        case .starting:
            ZStack {
                // in the window, so it loads and draws as it would on screen, but out of sight
                CanvasWebView(webView: ex.webView, focus: false)
                    .frame(width: 2, height: 2).opacity(0.01)
                    .allowsHitTesting(false).accessibilityHidden(true)
                centred {
                    ProgressView().controlSize(.small)
                    Text(ex.auto ? tr("Getting the latest from Canvas…", "Hämtar det senaste från Canvas…", "Het nieuwste uit Canvas ophalen…")
                                 : tr("Opening Canvas…", "Öppnar Canvas…", "Canvas openen…"))
                        .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                }
            }
        case .signIn:
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Sign in to Canvas, and Simeon carries on by himself.",
                        "Logga in på Canvas, så fortsätter Simeon av sig själv.", "Log in bij Canvas, dan gaat Simeon vanzelf verder."))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                CanvasWebView(webView: ex.webView)
            }
        case .ready:
            form
        case .exporting, .done:
            centred {                                // only for the moment before the sheet closes
                ProgressView().controlSize(.small)
            }
        case .failed(let why):
            centred {
                Image(systemName: "exclamationmark.triangle.fill").font(Theme.font(22)).foregroundStyle(Theme.warn)
                Text(why).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Which course?", "Vilken kurs?", "Welke cursus?")).font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
            if let course, course == ex.pick {
                Text(tr("The course this plan came from is picked.", "Kursen som planen kom från är vald.", "De cursus waar dit plan vandaan komt, is gekozen."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
            }
            Picker("", selection: $ex.pick) {
                ForEach(ex.courses) { c in Text(c.label).tag(c.id) }
            }
            .labelsHidden()
            // the list comes nearest exam first (mapper.js): the first is picked, and said why
            if course == nil, let first = ex.courses.first, first.id == ex.pick, let d = CanvasCourse.day(first.exam) {
                Text(tr("Picked: the course with the nearest exam on Canvas, \(CanvasCourse.short(d)). The plan runs up to it.",
                        "Vald: kursen med närmast tenta på Canvas, \(CanvasCourse.short(d)). Planen går fram till den.",
                        "Gekozen: de cursus met het eerstvolgende tentamen op Canvas, \(CanvasCourse.short(d)). Het plan loopt tot dan."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("Simeon copies all of it, every page and file, in the background. You can carry on with something else meanwhile.",
                    "Simeon hämtar allt, varje sida och fil, i bakgrunden. Du kan göra något annat under tiden.", "Simeon kopieert alles, elke pagina en elk bestand, op de achtergrond. Je kunt intussen iets anders doen."))
                .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            HStack {
                Spacer()
                Button { Task { await ex.export() } } label: { Label(tr("Get this course", "Hämta den här kursen", "Deze cursus ophalen"), systemImage: "arrow.down.circle") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(ex.pick.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private func centred<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 10) { Spacer(); content(); Spacer() }
            .frame(maxWidth: .infinity)
            .padding(24)
    }
}
