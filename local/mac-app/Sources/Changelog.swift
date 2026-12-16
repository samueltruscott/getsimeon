import SwiftUI

/// Every update to Simeon, newest first: the Simeon folder's CHANGELOG.md (every release's notes, as published, and the
/// weeks before releases summed up), read on the Mac, so it works offline. Simeon → All Updates…, and Settings → General.
/// The version this copy is comes first, as "v2026.10.20.3 (Installed)", with its notes: from the changelog, or, for a copy
/// whose changelog was made before its own notes went in, from its release on GitHub.
enum Changelog {
    struct Entry: Identifiable {
        let id: Int
        let title: String       // "v2026.10.19.4", or "Before releases: 6–13 October 2026"
        let date: String        // "19 October 2026", or ""
        let tag: String?        // the release tag, when it is one
        let notes: String
    }

    /// The entries in a changelog's text: each "## " heading and what's under it, up to the next.
    static func parse(_ text: String) -> [Entry] {
        var out: [Entry] = []
        var head: String?, body: [String] = []
        func close() {
            guard let h = head else { return }
            let notes = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            var title = h, date = "", tag: String?
            if let m = h.range(of: #"^(v[0-9][0-9.]*)\s*\((.+)\)\s*$"#, options: .regularExpression), m.lowerBound == h.startIndex {
                let parts = h.split(separator: "(", maxSplits: 1)
                title = parts[0].trimmingCharacters(in: .whitespaces)
                date = parts.count > 1 ? String(parts[1].dropLast()).trimmingCharacters(in: .whitespaces) : ""
                tag = title
            }
            out.append(Entry(id: out.count, title: title, date: date, tag: tag, notes: notes))
        }
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { close(); head = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces); body = [] }
            else if head != nil { body.append(line) }
        }
        close()
        return out
    }

    static func load(simeonRoot: String) -> [Entry] {
        let f = URL(fileURLWithPath: simeonRoot).appendingPathComponent("CHANGELOG.md")
        guard let t = try? String(contentsOf: f, encoding: .utf8) else { return [] }
        return parse(t)
    }
}

struct ChangelogSheet: View {
    /// The installed release's notes from GitHub: kept from the update check when it's the same tag, else asked for.
    private func installedFromGitHub(_ tag: String) {
        let entry = { (r: Updates.Release) in
            Changelog.Entry(id: -1, title: r.tag, date: r.published.map { $0.formatted(Date.FormatStyle().day().month(.wide).year().locale(Lang.locale)) } ?? "",
                            tag: r.tag, notes: r.notes)
        }
        if let d = UserDefaults.standard.data(forKey: "updatesLatestJSON"), let r = Updates.parse(d), r.tag == tag { fromGitHub = entry(r); return }
        guard let url = URL(string: "https://api.github.com/repos/samueltruscott/getsimeon/releases/tags/" + tag) else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Simeon-mac-app", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let r = data.flatMap(Updates.parse) else { return }
            Task { @MainActor in fromGitHub = entry(r) }
        }.resume()
    }

    let simeonRoot: String
    let current: String?
    let close: () -> Void
    @State private var entries: [Changelog.Entry] = []
    @State private var query = ""
    @State private var fromGitHub: Changelog.Entry?       // the installed release's notes, when the changelog hasn't them

    /// The release this copy is, pinned at the top while nothing is searched for.
    private var yours: Changelog.Entry? {
        guard query.trimmingCharacters(in: .whitespaces).isEmpty, let c = current else { return nil }
        return entries.first { $0.tag == c } ?? fromGitHub
    }
    private var shown: [Changelog.Entry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries.filter { $0.id != yours?.id } }
        return entries.filter { ($0.title + " " + $0.date + " " + $0.notes).lowercased().contains(q) }
    }
    private var releases: Int { entries.filter { $0.tag != nil }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SimeonSprite(pixel: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Everything new in Simeon", "Allt nytt i Simeon", "Alles wat nieuw is in Simeon")).font(Theme.font(16, .semibold)).foregroundStyle(Theme.text)
                    Text(entries.isEmpty ? tr("No changelog in this copy of Simeon.", "Ingen ändringslogg i den här kopian av Simeon.", "Geen wijzigingslog in deze kopie van Simeon.")
                         : tr("\(releases) updates, newest first, and how it began.", "\(releases) uppdateringar, nyast först, och hur det började.", "\(releases) updates, nieuwste eerst, en hoe het begon."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            if !entries.isEmpty {
                TextField(tr("Search the updates…", "Sök bland uppdateringarna …", "Zoek in de updates…"), text: $query)
                    .simeonField().padding(.horizontal, 20).padding(.bottom, 12)
            }
            Divider().overlay(Theme.cardStroke)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if entries.isEmpty {
                        Button(tr("See them on GitHub", "Se dem på GitHub", "Bekijk ze op GitHub")) {
                            Links.open(URL(string: "https://github.com/samueltruscott/getsimeon/releases")!)
                        }
                        .buttonStyle(SoftButtonStyle())
                    }
                    if let e = yours {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(e.title).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
                                Text(tr("(Installed)", "(Installerad)", "(Geïnstalleerd)")).font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.accent)
                                if !e.date.isEmpty { Text(e.date).font(Theme.font(11.5)).foregroundStyle(Theme.secondary) }
                            }
                            if e.notes.isEmpty {
                                Text(tr("No notes for this version.", "Inga anteckningar för den här versionen.", "Geen notities bij deze versie."))
                                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                            } else { ContentView.notesView(e.notes) }
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.accent.opacity(0.25)))
                        if !shown.isEmpty {
                            Text(tr("Every update", "Alla uppdateringar", "Alle updates")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.secondary)
                                .textCase(.uppercase).padding(.top, 4)
                        }
                    }
                    ForEach(shown) { e in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(e.title).font(e.tag != nil ? .system(size: 13, weight: .semibold, design: .monospaced) : Theme.font(14, .semibold))
                                    .foregroundStyle(Theme.text)
                                if !e.date.isEmpty { Text(e.date).font(Theme.font(11.5)).foregroundStyle(Theme.secondary) }
                                if let t = e.tag, t == current {
                                    Text(tr("You have this", "Den här har du", "Deze heb je")).font(Theme.font(10.5, .semibold)).foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 7).padding(.vertical, 1.5).background(Theme.accent.opacity(0.14), in: Capsule())
                                }
                            }
                            ContentView.notesView(e.notes)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if e.id != shown.last?.id { Divider().overlay(Theme.cardStroke) }
                    }
                    if !query.isEmpty && shown.isEmpty {
                        Text(tr("Nothing matches.", "Inget matchar.", "Niets gevonden.")).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(20)
            }
            Divider().overlay(Theme.cardStroke)
            HStack { Spacer(); Button(tr("Done", "Klar", "Klaar")) { close() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction) }
                .padding(16)
        }
        .frame(width: 560, height: 620)
        .background(Backdrop())
        .onAppear {
            entries = Changelog.load(simeonRoot: simeonRoot)
            if let c = current, !entries.contains(where: { $0.tag == c }) { installedFromGitHub(c) }
        }
    }
}
