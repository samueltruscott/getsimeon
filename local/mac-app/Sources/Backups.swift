import Foundation

/// Simeon's page keeps progress in the browser, and clearing the browser's data clears it.
/// So while the app is open, the page hands it every save (POST /backup, a couple of seconds
/// after the last change) and this keeps it on the Mac: the latest, and one copy per day for
/// two weeks — so even a backup overwritten with less can be undone.
///
/// In ~/Library/Application Support/Simeon/Backups, not the Simeon folder: an update replaces
/// everything in that folder except the plans, and for a developer it's a git repo. One file
/// per page, in a folder named for it (Progress; a plan shared with a friend keeps its own, Shared plans),
/// never sent anywhere.
enum Backups {
    nonisolated static var dir: URL {
        if let d = ProcessInfo.processInfo.environment["SIMEON_BACKUP_DIR"] { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Simeon/Backups", isDirectory: true)
    }
    nonisolated static let keep = 14                         // days of daily copies
    nonisolated static let maxSize = 12 * 1024 * 1024

    /// A page's storage key, as the page names it: simeon_v1, simeon_shared_v1.
    nonisolated static func valid(_ key: String) -> Bool {
        key.range(of: #"^[a-z0-9_]{1,40}$"#, options: .regularExpression) != nil
    }

    /// Keys the page used before, and the key each is now. Simeon began as one course's trainer and
    /// kept every plan's progress as be502_trainer_v1 until October 2026; a tab of the older page can
    /// still send it, and it lands with the rest.
    nonisolated static let renamed = ["be502_trainer_v1": "simeon_v1"]
    nonisolated static func canonical(_ key: String) -> String { renamed[key] ?? key }

    /// The folder a page's backups are kept in, named for a person: Progress/Latest.json and a copy a day.
    nonisolated static func folderName(_ key: String) -> String {
        switch canonical(key) {
        case "simeon_v1": return "Progress"
        case "simeon_shared_v1": return "Shared plans"
        case "simeon_phone_v1": return "Phone"
        default: return key
        }
    }
    nonisolated static let latest = "Latest.json"
    private nonisolated static func folder(_ key: String) -> URL {
        dir.appendingPathComponent(folderName(key), isDirectory: true)
    }

    /// Backups kept before the folders had names (<key>.json beside a <key> folder of days) move into
    /// them, once, the first time anything here is asked: nothing is overwritten, and nothing is lost.
    nonisolated static func moveOld() {
        let fm = FileManager.default
        for old in ["be502_trainer_v1", "simeon_v1", "simeon_shared_v1", "simeon_phone_v1"] {
            let oldFile = dir.appendingPathComponent(old + ".json"), oldDays = dir.appendingPathComponent(old, isDirectory: true)
            let to = folder(old)
            guard fm.fileExists(atPath: oldFile.path) || (fm.fileExists(atPath: oldDays.path) && oldDays.path != to.path) else { continue }
            try? fm.createDirectory(at: to, withIntermediateDirectories: true)
            if oldDays.path != to.path {
                for f in (try? fm.contentsOfDirectory(atPath: oldDays.path)) ?? [] where f.hasSuffix(".json") {
                    let dest = to.appendingPathComponent(f)
                    if !fm.fileExists(atPath: dest.path) { try? fm.moveItem(at: oldDays.appendingPathComponent(f), to: dest) }
                }
                if ((try? fm.contentsOfDirectory(atPath: oldDays.path)) ?? []).allSatisfy({ $0 == ".DS_Store" }) {
                    try? fm.removeItem(at: oldDays)
                }
            }
            if fm.fileExists(atPath: oldFile.path) {
                let dest = to.appendingPathComponent(latest)
                func modified(_ u: URL) -> Date { ((try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date) ?? .distantPast }
                if !fm.fileExists(atPath: dest.path) { try? fm.moveItem(at: oldFile, to: dest) }
                else if modified(oldFile) > modified(dest) { _ = try? fm.replaceItemAt(dest, withItemAt: oldFile) }
                else { try? fm.removeItem(at: oldFile) }
            }
        }
    }
    private nonisolated static func ready() { Moved.shared.once(dir.path, moveOld) }
    private final class Moved: @unchecked Sendable {
        static let shared = Moved()
        private let lock = NSLock(); private var done = Set<String>()
        func once(_ d: String, _ f: () -> Void) {
            lock.lock(); defer { lock.unlock() }
            if done.insert(d).inserted { f() }
        }
    }

    private nonisolated static func day(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    /// The page's whole saved state (a JSON object), as the latest and as today's copy.
    @discardableResult
    nonisolated static func save(key: String, state: Data, now: Date = Date()) throws -> Date {
        guard valid(key) else { throw Problem.badKey }
        guard state.count <= maxSize else { throw Problem.tooBig }
        guard (try? JSONSerialization.jsonObject(with: state)) is [String: Any] else { throw Problem.notJSON }
        ready()
        let fm = FileManager.default
        let days = folder(key)
        try fm.createDirectory(at: days, withIntermediateDirectories: true)
        try state.write(to: days.appendingPathComponent(latest), options: .atomic)
        try state.write(to: days.appendingPathComponent(day(now) + ".json"), options: .atomic)
        // the daily copies older than two weeks go
        let cutoff = day(now.addingTimeInterval(-Double(keep) * 86400))
        for f in (try? fm.contentsOfDirectory(atPath: days.path)) ?? [] where f.hasSuffix(".json") && f != latest && f < cutoff + ".json" {
            try? fm.removeItem(at: days.appendingPathComponent(f))
        }
        return now
    }

    /// The latest backup of a page, and when it was made.
    nonisolated static func load(key: String) -> (state: Data, at: Date)? {
        guard valid(key) else { return nil }
        ready()
        let f = folder(key).appendingPathComponent(latest)
        guard let data = try? Data(contentsOf: f),
              let at = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date
        else { return nil }
        return (data, at)
    }

    /// The copy kept for one day (yyyy-MM-dd), and when it was written.
    nonisolated static func load(key: String, day: String) -> (state: Data, at: Date)? {
        guard valid(key), day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        ready()
        let f = folder(key).appendingPathComponent(day + ".json")
        guard let data = try? Data(contentsOf: f),
              let at = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date
        else { return nil }
        return (data, at)
    }

    /// The days there's a copy of, newest first.
    nonisolated static func days(key: String) -> [String] {
        guard valid(key) else { return [] }
        ready()
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder(key).path)) ?? [])
            .filter { $0.hasSuffix(".json") && $0 != latest }.map { String($0.dropLast(5)) }.sorted(by: >)
    }

    enum Problem: Error { case badKey, tooBig, notJSON }
}
