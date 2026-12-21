import AppKit
import Foundation

/// Is there a newer Simeon? A release build carries RELEASE, the tag it was published under
/// (make_distributable.py writes it), and the newest release is on GitHub. Updating is the
/// install script, the same one getsimeon.com gives: it closes the app, swaps it for the
/// new one, keeps every plan and all progress, and opens it again.
///
/// Only a release the owner signed is installed (ReleaseSignature): as soon as one is found, its Simeon.zip and
/// Simeon.zip.sig are downloaded and checked (prepare), and the update runs the install script from inside that
/// checked zip, with the zip itself (never the script on the website). An unsigned or altered release is refused.
///
/// The check asks GitHub for the latest release when the app opens, whenever it comes back to the
/// front, and every 15 minutes while it's open (never more often than that: GitHub allows 60 a hour
/// without signing in). It sends nothing about the student or their Mac. A
/// copy without RELEASE (built from the repo, or older than this) can't tell, so it never
/// offers an update.
@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()

    struct Release: Equatable {
        let tag: String
        let name: String
        let notes: String
        let published: Date?
        let url: URL?
    }

    enum State: Equatable { case idle, checking, upToDate, available(Release), failed(String) }

    @Published private(set) var state: State = .idle
    @Published private(set) var current: String?            // this copy's tag, from RELEASE
    /// Updating in place, from the app itself (one click): what it's doing, or why it stopped.
    @Published private(set) var installing = false
    @Published private(set) var installError: String?
    /// The newer release, downloaded and its signature checked: what an update installs.
    struct Prepared: Equatable { let tag: String; let zip: URL; let script: URL }
    @Published private(set) var prepared: Prepared?
    private var preparing: String?

    /// The Simeon this app belongs to: the folder it was installed in (…/local/mac-app/build/
    /// Simeon.app inside it), not the Simeon folder in Settings — every copy on a Mac shares
    /// that setting, and it may point at another copy (a developer's repo, say). The version
    /// and the update are this app's own.
    nonisolated static var home: String { Defaults.simeonRoot }

    static let latestURL = URL(string: "https://api.github.com/repos/samueltruscott/getsimeon/releases/latest")!
    nonisolated static let installCommand = "curl -fsSL https://getsimeon.com/install | bash"
    static let every: TimeInterval = 15 * 60
    /// Updates happen by themselves, without asking: on quitting, or once Simeon has been in the
    /// background a while with nothing running. Set this to true to bring back the Update now button
    /// (and, after an update, the What's new window) for everyone.
    static let ask = false
    /// How long in the background, with nothing running, before he updates himself and reopens behind.
    static let quietAfter: TimeInterval = 10 * 60
    private var keeping = false

    /// Checking for updates is always on: a release can't be switched off or skipped, so every
    /// copy keeps up (an older app that had it off checks again from this one on).
    static var auto: Bool { true }

    var available: Release? { if case .available(let r) = state { return r }; return nil }
    /// A newer release, offered until it's installed: Later puts the sheet away, never the offer.
    var nudge: Release? { available }

    // MARK: - versions

    /// "v2026.10.01.2" → [2026, 10, 1, 2]; the day's first release is .1.
    nonisolated static func parts(_ tag: String) -> [Int]? {
        let s = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("v") else { return nil }
        let p = s.dropFirst().split(separator: ".").map { Int($0) }
        guard p.count == 3 || p.count == 4, p.allSatisfy({ $0 != nil }) else { return nil }
        let n = p.map { $0! }
        return n.count == 3 ? n + [1] : n
    }

    /// Is `latest` newer than `mine`? Unknown either way is no.
    nonisolated static func newer(_ latest: String, than mine: String?) -> Bool {
        guard let mine, let a = parts(latest), let b = parts(mine) else { return false }
        return a.lexicographicallyPrecedes(b) == false && a != b
    }

    /// This copy's tag: RELEASE in the Simeon folder.
    nonisolated static func tag(simeonRoot: String) -> String? {
        let f = URL(fileURLWithPath: simeonRoot).appendingPathComponent("RELEASE")
        guard let s = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        let t = s.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces)
        return t.flatMap { parts($0) != nil ? $0 : nil }
    }

    /// GitHub's answer for the latest release.
    nonisolated static func parse(_ data: Data) -> Release? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = o["tag_name"] as? String, parts(tag) != nil else { return nil }
        if (o["draft"] as? Bool) == true || (o["prerelease"] as? Bool) == true { return nil }
        // Only once its Simeon.zip is there: a release published before the file is
        // attached would send the student to a download that doesn't exist.
        // (and its signature: a release without one is never installed, so it isn't offered)
        if let assets = o["assets"] as? [[String: Any]] {
            let has = { (n: String) in assets.contains(where: { ($0["name"] as? String) == n && ($0["state"] as? String ?? "uploaded") == "uploaded" }) }
            if !has(zipName) || !has(zipName + ".sig") { return nil }
        }
        let when = (o["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? tag
        return Release(tag: tag, name: name, notes: o["body"] as? String ?? "",
                       published: when, url: (o["html_url"] as? String).flatMap(URL.init(string:)))
    }

    // MARK: - checking

    /// At launch: when it's switched on, and not checked in the last day.
    func checkIfDue(simeonRoot: String) {
        current = Self.tag(simeonRoot: simeonRoot)
        guard Self.auto, current != nil else { return }
        keepChecking(simeonRoot: simeonRoot)
        if state == .checking { return }
        let last = UserDefaults.standard.double(forKey: "updatesLast")
        if Date().timeIntervalSince1970 - last < Self.every {
            if available == nil { restore() }
            return
        }
        check(simeonRoot: simeonRoot)
    }

    /// From the first check on: again every 15 minutes, and whenever Simeon comes back to the front.
    private func keepChecking(simeonRoot: String) {
        guard !keeping else { return }
        keeping = true
        Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue(simeonRoot: simeonRoot) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue(simeonRoot: simeonRoot) }
        }
    }

    /// The last answer, kept, so a launch within the day still knows an update is out.
    private func restore() {
        guard let tag = UserDefaults.standard.string(forKey: "updatesLatest"),
              Self.newer(tag, than: current),
              let data = UserDefaults.standard.data(forKey: "updatesLatestJSON"),
              let r = Self.parse(data) else { return }
        state = .available(r)
    }

    func check(simeonRoot: String) {
        current = Self.tag(simeonRoot: simeonRoot)
        guard current != nil else {
            state = .failed(tr("This copy of Simeon doesn't know its version, so it can't compare. Install the latest from getsimeon.com.",
                               "Den här kopian av Simeon vet inte sin version, så den kan inte jämföra. Installera den senaste från getsimeon.com.", "Deze Simeon weet zijn versie niet, dus hij kan niet vergelijken. Installeer de nieuwste vanaf getsimeon.com."))
            return
        }
        state = .checking
        var req = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Simeon-mac-app", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            let r = ok ? data.flatMap(Self.parse) : nil
            Task { @MainActor in
                guard let r, let data else {
                    self.state = .failed(tr("Couldn't reach GitHub to check. Try again later.",
                                            "Kunde inte nå GitHub för att kontrollera. Försök igen senare.", "Kon GitHub niet bereiken om te controleren. Probeer het later opnieuw."))
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updatesLast")
                UserDefaults.standard.set(r.tag, forKey: "updatesLatest")
                UserDefaults.standard.set(data, forKey: "updatesLatestJSON")
                self.state = Self.newer(r.tag, than: self.current) ? .available(r) : .upToDate
                if case .available(let r) = self.state { self.prepare(r.tag) }
            }
        }.resume()
    }

    // MARK: - what's new, after an update

    /// Simeon has just become a newer version (by himself or by a click): what's in it, once.
    /// A fresh install (nothing seen before, and nothing offered) just notes its version.
    func whatsNewAfterUpdate(simeonRoot: String, show: @escaping (Release) -> Void) {
        guard let now = Self.tag(simeonRoot: simeonRoot) else { return }
        let d = UserDefaults.standard, seen = d.string(forKey: "updatesSeen")
        d.set(now, forKey: "updatesSeen")
        guard seen != now else { return }
        if seen == nil && d.string(forKey: "updatesLatest") != now { return }     // first run, not an update
        if let data = d.data(forKey: "updatesLatestJSON"), let r = Self.parse(data), r.tag == now { show(r); return }
        guard let url = URL(string: "https://api.github.com/repos/samueltruscott/getsimeon/releases/tags/" + now) else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Simeon-mac-app", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let r = data.flatMap(Self.parse) else { return }
            Task { @MainActor in show(r) }
        }.resume()
    }

    // MARK: - updating

    /// The install command, in Terminal, for this copy's folder: it closes Simeon, updates
    /// it in place with every plan kept, and opens it again. The fallback, if updating from
    /// the app (installQuietly) stops: in Terminal, where every step can be seen.
    nonisolated static func script(simeonRoot: String, prepared: Prepared?) -> String {
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        guard let p = prepared else {
            return "#!/bin/zsh\necho \(q(tr("The update is still downloading. Close this window and try again in a minute.", "Uppdateringen laddas fortfarande ner. Stäng fönstret och försök igen om en minut.", "De update wordt nog gedownload. Sluit dit venster en probeer het over een minuut opnieuw.")))\n"
        }
        return "#!/bin/zsh\nexport SIMEON_DIR=\(q(simeonRoot)) SIMEON_ZIP_URL=\(q(p.zip.absoluteString))\n/bin/bash \(q(p.script.path))\n"
    }

    /// This Mac's zip: Simeon.zip for Apple silicon, Simeon-Intel.zip (the same Simeon built for Intel) for an Intel
    /// Mac. The hardware decides, as in site/install.sh, not what this copy was built for: the Intel copy on an Apple
    /// silicon Mac (downloaded by hand) runs under Rosetta, which macOS 28 drops, so its next update is Simeon.zip.
    nonisolated static var zipName: String { zipName(appleSilicon: isAppleSilicon) }

    nonisolated static func zipName(appleSilicon: Bool) -> String {
        appleSilicon ? "Simeon.zip" : "Simeon-Intel.zip"
    }

    /// Whether this Mac is Apple silicon. hw.optional.arm64 is asked of the hardware, so it's 1 under Rosetta too.
    nonisolated static var isAppleSilicon: Bool {
        var v: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.optional.arm64", &v, &size, nil, 0) == 0 else {
            #if arch(arm64)
            return true
            #else
            return false
            #endif
        }
        return v == 1
    }

    /// Where a release is downloaded to be checked: beside the backups, not the Simeon folder (which it replaces).
    nonisolated static var downloads: URL {
        Backups.dir.deletingLastPathComponent().appendingPathComponent("Updates")
    }

    /// The release's Simeon.zip and its signature, downloaded and checked; then the install script out of the
    /// checked zip. Only then is the update ready (prepared). A bad signature is said, and never installed.
    func prepare(_ tag: String) {
        guard prepared?.tag != tag, preparing != tag else { return }
        preparing = tag
        Task.detached(priority: .utility) {
            let result = await Self.fetchAndCheck(tag)
            await MainActor.run {
                self.preparing = nil
                switch result {
                case .success(let p): self.prepared = p; if self.installError != nil && !self.installing { self.installError = nil }
                case .failure(let why): self.installError = why.message
                }
            }
        }
    }

    struct Refused: Error { let message: String }

    nonisolated static func fetchAndCheck(_ tag: String) async -> Result<Prepared, Refused> {
        let fm = FileManager.default
        let dir = downloads.appendingPathComponent(tag)
        try? fm.removeItem(at: downloads)                         // older ones go
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        catch { return .failure(Refused(message: error.localizedDescription)) }
        let base = "https://github.com/samueltruscott/getsimeon/releases/download/\(tag)/"
        func get(_ name: String) async -> Data? {
            guard let u = URL(string: base + name) else { return nil }
            var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 600)
            req.setValue("Simeon-mac-app", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        guard let sig = await get(Self.zipName + ".sig").flatMap({ String(data: $0, encoding: .utf8) }),
              let zip = await get(Self.zipName) else {
            return .failure(Refused(message: tr("Couldn't download the update. Check your connection; Simeon tries again later.",
                                                "Kunde inte ladda ner uppdateringen. Kontrollera anslutningen; Simeon försöker igen senare.",
                                                "Kon de update niet downloaden. Controleer je verbinding; Simeon probeert het later opnieuw.")))
        }
        guard ReleaseSignature.valid(zip: zip, tag: tag, signature: sig) else {
            Counts.event("update_fail")
            return .failure(Refused(message: tr("This update isn't signed by Simeon, so it wasn't installed.",
                                                "Den här uppdateringen är inte signerad av Simeon, så den installerades inte.",
                                                "Deze update is niet ondertekend door Simeon, dus hij is niet geïnstalleerd.")))
        }
        let zipFile = dir.appendingPathComponent("Simeon.zip"), script = dir.appendingPathComponent("install.sh")
        do { try zip.write(to: zipFile) } catch { return .failure(Refused(message: error.localizedDescription)) }
        // the install script, out of the checked zip
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", zipFile.path, "Simeon/install.sh"]
        let out = Pipe()
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(Refused(message: error.localizedDescription)) }
        let body = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, !body.isEmpty else {
            return .failure(Refused(message: tr("The update has no install script.", "Uppdateringen har inget installationsskript.", "De update heeft geen installatiescript.")))
        }
        do { try body.write(to: script) } catch { return .failure(Refused(message: error.localizedDescription)) }
        return .success(Prepared(tag: tag, zip: zipFile, script: script))
    }

    /// One click: the same install command, run here in the background rather than in Terminal.
    /// It's started on its own (so it outlives this app, which it closes and opens again on the
    /// new version), writes what it does to a log, and its last line says how it ended; until
    /// Simeon is closed for the swap, the app watches that and says if it stopped.
    /// After the swap: open the new Simeon in front (the student pressed Update now), behind the
    /// other windows (it updated by itself while unused), or not at all (it updated on quitting).
    enum Reopen { case front, quiet, none }

    func installQuietly(simeonRoot: String, reopen: Reopen = .front) {
        guard !installing else { return }
        // only the release downloaded and checked (prepare): quitting can't wait for a download, so it's skipped
        // until next time; otherwise it's got ready first
        guard let ready = prepared, ready.tag == available?.tag else {
            if reopen != .none, let tag = available?.tag {
                prepare(tag)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, self.prepared?.tag == tag else { return }
                    self.installQuietly(simeonRoot: simeonRoot, reopen: reopen)
                }
            }
            return
        }
        installing = true; installError = nil
        let fm = FileManager.default
        let log = fm.temporaryDirectory.appendingPathComponent("simeon-update.log").path
        try? fm.removeItem(atPath: log)
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let open = reopen == .none ? " SIMEON_NO_OPEN=1" : reopen == .quiet ? " SIMEON_OPEN_QUIET=1" : ""
        let job = "export SIMEON_DIR=\(q(simeonRoot)) SIMEON_PLAIN=1 SIMEON_ZIP_URL=\(q(ready.zip.absoluteString))\(open); /bin/bash \(q(ready.script.path)); echo \"SIMEON-UPDATE-EXIT:$?\""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        // nohup and &: the job is handed to the system, so closing Simeon doesn't stop it
        p.arguments = ["-c", "nohup /bin/bash -c \(q(job)) > \(q(log)) 2>&1 &"]
        do { try p.run() } catch {
            installing = false; installError = error.localizedDescription; return
        }
        watch(log: log, since: Date())
    }

    private func watch(log: String, since: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.installing else { return }
            let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
            if let r = text.range(of: #"SIMEON-UPDATE-EXIT:(\d+)"#, options: .regularExpression) {
                let code = text[r].split(separator: ":").last.map(String.init) ?? "1"
                if code != "0" {
                    // what it said last is why: the installer's own words ("Couldn't download…")
                    let why = text.components(separatedBy: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .last { !$0.isEmpty && !$0.hasPrefix("SIMEON-UPDATE-EXIT") } ?? ""
                    Counts.event("update_fail")
                    self.installing = false
                    self.installError = why.isEmpty ? tr("The update stopped.", "Uppdateringen stannade.", "Het bijwerken is gestopt.") : why
                }
                return                                  // 0: it's done, and Simeon is being reopened
            }
            if Date().timeIntervalSince(since) > 900 {
                Counts.event("update_fail")
                self.installing = false
                self.installError = tr("The update is taking too long. Check your connection, or update in Terminal.",
                                       "Uppdateringen tar för lång tid. Kontrollera anslutningen, eller uppdatera i Terminal.", "Het bijwerken duurt te lang. Controleer je verbinding, of werk bij in Terminal.")
                return
            }
            self.watch(log: log, since: since)
        }
    }

    nonisolated static func install(simeonRoot: String, prepared: Prepared?) {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(tr("Update Simeon.command", "Uppdatera Simeon.command", "Simeon bijwerken.command"))
        try? script(simeonRoot: simeonRoot, prepared: prepared).write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}
