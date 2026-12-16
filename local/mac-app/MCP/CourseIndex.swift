import Foundation

/// A plan's course library (course_context/library.py, Make a course library), read and searched: shared by Ask Simeon's
/// Reference the course (AskServer.courseNote) and simeon-mcp's course tools (MCP/CourseLibrary.swift, which compiles
/// this same file through a link). Only reads. `library.json` in the plan's folder holds every file of the course
/// export, its text cut into passages at its own pages and slides (a pictured page's description in its place), the
/// modules, and the cards and concepts the build's assistant wrote.

struct CourseDoc {
    let id: String, title: String, kind: String, module: String, file: String, unit: String
    let parts: Int, status: String, key: Bool, due: String, points: String
    let card: [String: Any]?
    let pictures: [(page: Int, why: String, img: String, about: String)]   // pages kept as pictures, and what they show

    var pictured: String { pictures.map { String($0.page) }.joined(separator: ", ") }

    /// "24 pages", "18 slides", "5 parts", or why there's no text.
    var size: String {
        if parts == 0 && !pictures.isEmpty { return "no text, \(pictures.count) pictured \(unit == "slide" ? "slide" : "page")\(pictures.count == 1 ? "" : "s")" }
        if parts == 0 { return status == "ok" ? "no text" : "no text (\(status == "empty" ? "a scan or pictures" : status))" }
        let unit = self.unit == "part" ? "part" : self.unit
        return "\(parts) \(unit)\(parts == 1 ? "" : "s")"
    }
}

struct CoursePassage { let doc: Int; let loc: String; let text: String }

struct CourseLibrary {
    let id: String, course: String, code: String, built: String
    let docs: [CourseDoc]
    let passages: [CoursePassage]
    let byDoc: [[Int]]                              // each document's passages, in order
    let modules: [(name: String, docs: [Int])]
    let concepts: [[String: Any]]
    let folder: URL                                 // src/subjects/<id>/library

    var name: String { code.isEmpty || course.hasPrefix(code) ? course : "\(course) (\(code))" }

    /// A plan's course library, in its folder in Simeon's src/subjects. `plan` is the folder's name (the MCP's) or the
    /// plan's id (the page's), which can differ: be302b-2 lives in be302b_2. As Reports.folder, by its usual name or by
    /// reading the plan.
    static func folder(root: URL, plan: String) -> URL {
        let fm = FileManager.default, subjects = root.appendingPathComponent("src/subjects")
        func lib(_ name: String) -> URL { subjects.appendingPathComponent(name).appendingPathComponent("library") }
        for name in [plan, plan.replacingOccurrences(of: "-", with: "_")]
        where fm.fileExists(atPath: lib(name).appendingPathComponent("library.json").path) { return lib(name) }
        for name in ((try? fm.contentsOfDirectory(atPath: subjects.path)) ?? []).sorted() where !name.hasPrefix("_") && !name.hasPrefix(".") {
            for f in ["subject.json", "__init__.py"] {
                if let t = try? String(contentsOf: subjects.appendingPathComponent(name).appendingPathComponent(f), encoding: .utf8),
                   t.contains("\"id\": \"\(plan)\"") || t.contains("\"id\":\"\(plan)\"") || t.contains("id=\"\(plan)\"") { return lib(name) }
            }
        }
        return lib(plan)
    }

    /// Whether the plan has a course library: Ask Simeon offers Reference the course only then.
    static func exists(root: URL, plan: String) -> Bool {
        validPlan(plan) && FileManager.default.fileExists(atPath: folder(root: root, plan: plan).appendingPathComponent("library.json").path)
    }

    static func validPlan(_ id: String) -> Bool { id.range(of: #"^[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil }

    /// The library, read fresh; nil when there's none or it can't be read.
    static func load(root: URL, plan id: String) -> CourseLibrary? {
        guard validPlan(id) else { return nil }
        let folder = folder(root: root, plan: id)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("library.json")),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        func str(_ d: [String: Any], _ k: String) -> String { d[k] as? String ?? "" }
        let docs: [CourseDoc] = ((j["documents"] as? [[String: Any]]) ?? []).map { d in
            CourseDoc(id: str(d, "id"), title: str(d, "title"), kind: str(d, "kind"), module: str(d, "module"),
                      file: str(d, "file"), unit: str(d, "unit"), parts: (d["parts"] as? NSNumber)?.intValue ?? 0,
                      status: str(d, "status"), key: (d["key"] as? Bool) == true, due: str(d, "due"),
                      points: str(d, "points"), card: d["card"] as? [String: Any],
                      pictures: ((d["pictures"] as? [[String: Any]]) ?? []).compactMap { p in
                          guard let n = (p["page"] as? NSNumber)?.intValue, let img = p["img"] as? String else { return nil }
                          return (n, p["why"] as? String ?? "", img, p["about"] as? String ?? "")
                      })
        }
        let passages: [CoursePassage] = ((j["passages"] as? [[String: Any]]) ?? []).compactMap { p in
            guard let d = (p["d"] as? NSNumber)?.intValue, d >= 0, d < docs.count else { return nil }
            return CoursePassage(doc: d, loc: p["loc"] as? String ?? "", text: p["t"] as? String ?? "")
        }
        var byDoc = [[Int]](repeating: [], count: docs.count)
        for (i, p) in passages.enumerated() { byDoc[p.doc].append(i) }
        let modules: [(name: String, docs: [Int])] = ((j["modules"] as? [[String: Any]]) ?? []).map { m in
            (m["name"] as? String ?? "", ((m["docs"] as? [NSNumber]) ?? []).map(\.intValue).filter { $0 < docs.count })
        }
        return CourseLibrary(id: id, course: str(j, "course"), code: str(j, "code"), built: str(j, "built"), docs: docs,
                             passages: passages, byDoc: byDoc, modules: modules,
                             concepts: (j["concepts"] as? [[String: Any]]) ?? [], folder: folder)
    }

    /// A pictured page's JPEG, only from the library's own pages folder.
    func picture(_ img: String) -> URL? {
        guard img.hasPrefix("pages/"), !img.contains(".."), !img.contains("/", after: 6) else { return nil }
        let f = folder.appendingPathComponent(img)
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    /// The document's distinct places (pages, slides, parts) in order, each with its passages.
    func places(_ d: Int) -> [(loc: String, passages: [Int])] {
        var out: [(loc: String, passages: [Int])] = []
        for p in byDoc[d] {
            if let last = out.last, last.loc == passages[p].loc { out[out.count - 1].passages.append(p) }
            else { out.append((passages[p].loc, [p])) }
        }
        return out
    }

    func cite(_ p: Int) -> String { "\(docs[passages[p].doc].title) · \(passages[p].loc)" }
}

extension String {
    /// Whether `c` comes anywhere from offset `after` on.
    func contains(_ c: Character, after: Int) -> Bool { dropFirst(after).contains(c) }
}

// MARK: - searching

/// Words that say nothing about where a thing is taught, in the three languages Simeon speaks.
let courseStopWords: Set<String> = [
    "the", "and", "or", "of", "to", "in", "on", "for", "is", "are", "was", "be", "it", "its", "this", "that", "these",
    "with", "by", "as", "at", "from", "about", "what", "how", "why", "when", "where", "which", "who", "does", "do", "did",
    "an", "can", "my", "me", "we", "you", "lecture", "course", "slide", "slides", "page",
    "och", "att", "det", "som", "en", "ett", "är", "på", "för", "med", "av", "om", "vad", "hur", "den",
    "het", "een", "van", "op", "te", "dat", "die", "voor", "met", "wat", "hoe", "de",
]

/// A query's words, lower case, a plural's "s" off ("bonds" finds "bond"), each once.
func searchTerms(_ q: String) -> [String] {
    var seen = Set<String>(), out: [String] = []
    for raw in q.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
        var t = String(raw)
        guard t.count >= 2 || t.allSatisfy(\.isNumber), !courseStopWords.contains(t) else { continue }
        if t.count > 4, t.hasSuffix("s"), !t.hasSuffix("ss") { t.removeLast() }
        if seen.insert(t).inserted { out.append(t) }
    }
    return out
}

func occurrences(_ term: String, in hay: NSString) -> Int {
    var n = 0, start = 0
    while start < hay.length {
        let r = hay.range(of: term, options: .literal, range: NSRange(location: start, length: hay.length - start))
        if r.location == NSNotFound { break }
        n += 1
        start = r.location + r.length
    }
    return n
}

extension CourseLibrary {
    /// The passages that best match, best first (BM25 over the passages, with a lift for passages that have more of the
    /// words, the whole phrase, or a title that names it), at most three from one file. Rarest words first, for snippets.
    func search(_ q: String, solutions: Bool, kind: String?, limit: Int) -> (rare: [String], hits: [Int]) {
        let terms = searchTerms(q)
        guard !terms.isEmpty else { return ([], []) }
        let pool = passages.indices.filter { i in
            let d = docs[passages[i].doc]
            return (solutions || d.kind != "solution") && (kind == nil || d.kind == kind)
        }
        guard !pool.isEmpty else { return (terms, []) }
        let lower = pool.map { passages[$0].text.lowercased() as NSString }
        var tf = [[Int]](repeating: [], count: pool.count), df = [Int](repeating: 0, count: terms.count)
        var total = 0.0
        for (k, l) in lower.enumerated() {
            total += Double(l.length)
            tf[k] = terms.map { occurrences($0, in: l) }
            for t in terms.indices where tf[k][t] > 0 { df[t] += 1 }
        }
        let n = Double(pool.count), avg = max(1, total / n)
        let idf = df.map { log(1 + (n - Double($0) + 0.5) / (Double($0) + 0.5)) }
        let phrase = terms.count > 1 ? q.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") : ""
        var scored: [(p: Int, s: Double)] = []
        for k in pool.indices where tf[k].contains(where: { $0 > 0 }) {
            let len = Double(lower[k].length)
            var s = 0.0
            for t in terms.indices where tf[k][t] > 0 {
                let f = Double(tf[k][t])
                s += idf[t] * f * 2.2 / (f + 1.2 * (0.25 + 0.75 * len / avg))
            }
            let title = docs[passages[pool[k]].doc].title.lowercased()
            for t in terms.indices where title.contains(terms[t]) { s += 0.4 * idf[t] }
            s *= 0.5 + 0.5 * Double(tf[k].filter { $0 > 0 }.count) / Double(terms.count)
            if !phrase.isEmpty && lower[k].contains(phrase) { s *= 1.6 }
            scored.append((pool[k], s))
        }
        scored.sort { $0.s > $1.s }
        var per: [Int: Int] = [:], hits: [Int] = []
        for h in scored {
            let d = passages[h.p].doc
            if per[d, default: 0] < 3 { per[d, default: 0] += 1; hits.append(h.p) }
            if hits.count == limit { break }
        }
        let rare = terms.indices.sorted { idf[$0] > idf[$1] }.map { terms[$0] }
        return (rare, hits)
    }

    /// A few lines around the rarest word the passage has, on whole words, on one line.
    func snippet(_ p: Int, _ rare: [String], width: Int = 600) -> String {
        let ns = passages[p].text as NSString
        var at = 0
        for t in rare {
            let r = ns.range(of: t, options: .caseInsensitive)
            if r.location != NSNotFound { at = r.location; break }
        }
        var start = max(0, at - width / 3), end = min(ns.length, start + width)
        start = max(0, min(start, end - width))
        let r = ns.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        var s = ns.substring(with: r)
        if r.location > 0, let sp = s.firstIndex(of: " ") { s = String(s[s.index(after: sp)...]) }
        if r.location + r.length < ns.length, let sp = s.lastIndex(of: " ") { s = String(s[..<sp]) }
        s = s.split(whereSeparator: \.isNewline).joined(separator: " ")
        return (r.location > 0 ? "…" : "") + s + (r.location + r.length < ns.length ? "…" : "")
    }
}
