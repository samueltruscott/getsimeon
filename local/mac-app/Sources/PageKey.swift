import AppKit
import Foundation
import Security

/// The key the app and the student's own study page share, so only that page may use the helper on
/// 127.0.0.1 (AskServer). A page opened from disk has the origin "null", and any website can send
/// that too (a sandboxed frame), so the origin alone proves nothing. build_app.py writes the key into
/// the page it builds (`_page_key`, from this same file); a shared copy, the phone and the demo get none.
///
/// `page-key` in ~/Library/Application Support/Simeon (SIMEON_DATA_DIR in a test), beside the backups,
/// readable only by the student; made by whichever comes first, the app or build_app.py.
enum PageKey {
    nonisolated static var folder: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_DATA_DIR"], !d.isEmpty { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Simeon")
    }
    nonisolated static var file: URL { folder.appendingPathComponent("page-key") }

    /// The key, made if there isn't one yet.
    nonisolated static var value: String {
        if let k = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           k.count >= 32, k.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) {
            return k
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return "" }
        let k = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: file.path, contents: Data(k.utf8), attributes: [.posixPermissions: 0o600])
        return k
    }

    /// The one a request carries is the page's own.
    nonisolated static func matches(_ sent: String?) -> Bool {
        let k = value
        guard let sent, !k.isEmpty, sent.utf8.count == k.utf8.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(sent.utf8, k.utf8) { diff |= a ^ b }
        return diff == 0
    }

    /// Simeon's study page in the Simeon folder: Simeon.html, or index.html (its name until Oct 2026) in a copy not
    /// yet built again since it was renamed.
    nonisolated static func studyPage(simeonRoot: String) -> URL {
        let root = URL(fileURLWithPath: simeonRoot), page = root.appendingPathComponent("Simeon.html")
        return FileManager.default.fileExists(atPath: page.path) ? page : root.appendingPathComponent("index.html")
    }

    /// The study page, or a place in it, in Chrome when it's there.
    static func open(_ page: URL) {
        let url = hop(page)
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// macOS drops the # from a file link it hands a browser, so a place in the page ("#/<plan>/day/3") goes through
    /// a little page of our own that sends the browser on (desktop's open_study does the same on Windows). It sits
    /// beside the page, hidden: Safari won't follow a file link out of the folder of the file it was given. A link
    /// with no #, or if that page can't be written, is opened as it is.
    nonisolated static func hop(_ page: URL) -> URL {
        guard page.isFileURL, page.fragment != nil,
              let json = try? JSONSerialization.data(withJSONObject: page.absoluteString, options: .fragmentsAllowed),
              let target = String(data: json, encoding: .utf8) else { return page }
        // JSONSerialization writes "/" as "\/", so nothing in the link can close the script
        let html = "<!doctype html><meta charset=\"utf-8\"><title>Simeon</title><script>location.replace(\(target))</script>\n"
        let file = page.deletingLastPathComponent().appendingPathComponent(".simeon-open.html")
        return (try? html.write(to: file, atomically: true, encoding: .utf8)) != nil ? file : page
    }

    /// A study page built before there was a key doesn't send it: the app builds it again, once.
    nonisolated static func pageHasIt(simeonRoot: String) -> Bool {
        guard let html = try? String(contentsOf: studyPage(simeonRoot: simeonRoot), encoding: .utf8) else { return true }
        return html.contains(value)
    }
}
