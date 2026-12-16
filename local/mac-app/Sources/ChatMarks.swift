import Foundation

/// Marks saved from a chat with Claude or Codex (simeon-mcp's save_mark, MCP/main.swift): a file each in Marks/ in the
/// data folder, waiting for the student's own Simeon page. The page asks for them (GET /marks, when /health says some
/// are waiting), takes them into its progress, newest mark winning, and says which it took (POST /marks), and those go.
/// A file each, so the server writing one and the app taking another never step on each other.
enum ChatMarks {
    nonisolated static var dir: URL { PageKey.folder.appendingPathComponent("Marks") }

    nonisolated static func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    nonisolated static var waiting: Bool { !files().isEmpty }

    /// Every mark waiting, oldest first (at most 500): only what the page needs, never anything else in the file.
    nonisolated static func pending() -> [[String: Any]] {
        var out: [[String: Any]] = []
        for f in files() {
            guard let d = try? Data(contentsOf: f), d.count < 64_000,
                  let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let id = m["id"] as? String, f.deletingPathExtension().lastPathComponent == id,
                  let plan = m["plan"] as? String, let q = m["q"] as? String, let hits = m["hits"] as? [Bool],
                  let at = m["at"] as? String else {
                try? FileManager.default.removeItem(at: f)          // not a mark: nothing will ever take it
                continue
            }
            var mark: [String: Any] = ["id": id, "plan": plan, "q": q, "hits": hits, "at": at, "via": m["via"] as? String ?? "Claude"]
            if let a = m["answer"] as? String { mark["answer"] = String(a.prefix(8000)) }
            out.append(mark)
        }
        return Array(out.sorted { ($0["at"] as? String ?? "") < ($1["at"] as? String ?? "") }.prefix(500))
    }

    /// The page took these: they go.
    nonisolated static func taken(_ ids: [String]) {
        for id in ids where id.range(of: #"^[a-z0-9-]{1,64}$"#, options: .regularExpression) != nil {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".json"))
        }
    }
}
