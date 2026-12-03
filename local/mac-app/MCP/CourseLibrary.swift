import Foundation

/// The course tools: a plan's course library (Make a course library: `course_context library`, no AI, in the plan's own folder,
/// src/subjects/<plan>/library/), for the student's assistant to search and read, cited by file and page. Reading and
/// searching it is CourseIndex.swift, shared with Ask Simeon's Reference the course. Like the rest of simeon-mcp it only
/// reads, fresh each call. A solutions file stays out of a search unless asked for (include_solutions), so a search on a
/// quiz's topic can't hand the assistant the answer before the student has tried. Pages whose meaning is in a picture (a
/// scan, handwriting, a chart) are kept as small JPEGs with what the build's assistant saw on them, and look_at_page
/// hands one to the assistant to read with its own vision.
///
/// Off unless the student turns it on (Settings → Connection, under Simeon inside Claude and Codex): the app writes
/// course-tools.on in the data folder. Without it these tools aren't offered at all, and the libraries stay with their plans
/// for Ask Simeon.

/// Read once, as the server starts, so the tools a client sees don't change under it.
let courseLibraryOn = FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("course-tools.on").path)

/// Pictures a tool hands back with its text (look_at_page), taken by the tools/call reply. One call at a time.
var courseImages: [[String: Any]] = []
func takeCourseImages() -> [[String: Any]] {
    defer { courseImages = [] }
    return courseImages
}

/// A page or slide number as the assistant gives it: 3, "3", "page 3".
func courseNumber(_ v: Any?) -> Int? {
    if let n = v as? NSNumber { return n.intValue }
    let digits = (v as? String ?? "").filter(\.isNumber)
    return digits.isEmpty ? nil : Int(digits)
}

/// Where the plans' course libraries are: in Simeon's folder, beside the page plans.json names. nil before a page is built.
var simeonRoot: URL? {
    guard let data = try? Data(contentsOf: plansFile),
          let page = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["page"] as? String, !page.isEmpty
    else { return nil }
    return URL(fileURLWithPath: page).deletingLastPathComponent()
}

extension CourseLibrary {
    /// The plans on this Mac with a course library, from each one's small about.json (not the whole library).
    static func all() -> [(id: String, course: String, code: String)] {
        guard let root = simeonRoot else { return [] }
        let fm = FileManager.default, dir = root.appendingPathComponent("src/subjects")
        return ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted().compactMap { id in
            guard !id.hasPrefix("."), !id.hasPrefix("_"), exists(root: root, plan: id) else { return nil }
            let about = (try? Data(contentsOf: folder(root: root, plan: id).appendingPathComponent("about.json")))
                .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
            return (id, about["course"] as? String ?? id, about["code"] as? String ?? "")
        }
    }

    static func howTo(_ id: String) -> String {
        "A plan gets a course library when it's built or updated with Make a course library ticked: update the plan in the Simeon "
            + "app with it ticked. By hand, in the Simeon folder: local/.venv/bin/python -m course_context library \"<the course export>\" --plan \(id)"
    }

    static func load(_ id: String) throws -> CourseLibrary {
        guard let root = simeonRoot, let lib = load(root: root, plan: id) else {
            throw Problem("The course library for \"\(id)\" couldn't be read. Make it again. " + howTo(id))
        }
        return lib
    }

    /// A file the assistant named: its id, its title or file name, or words of either.
    func doc(_ arg: Any?) throws -> Int {
        let want = (arg as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !want.isEmpty else { throw Problem("Which file? Find one with search_course or course_files.") }
        let w = want.lowercased()
        if let i = docs.firstIndex(where: { $0.id.lowercased() == w || $0.title.lowercased() == w || $0.file.lowercased() == w }) { return i }
        var hits = docs.indices.filter { docs[$0].title.lowercased().contains(w) || docs[$0].file.lowercased().contains(w) }
        if hits.isEmpty {
            let words = w.split(separator: " ").map(String.init)
            hits = docs.indices.filter { i in words.allSatisfy { docs[i].title.lowercased().contains($0) } }
        }
        if hits.count == 1 { return hits[0] }
        if hits.isEmpty { throw Problem("No file \"\(want)\" in \(name)'s course library. Find it with search_course or course_files.") }
        throw Problem("More than one file matches \"\(want)\": " + hits.prefix(12).map { "\"\(docs[$0].title)\"" }.joined(separator: ", ") + ". Say which.")
    }
}

/// The library for a plan the assistant named (as `plan` finds plans), or one whose plan isn't in plans.json, by its
/// id, code or course name. None named: the only plan in play that has one, or the only library.
func courseLibrary(_ s: Simeon, _ arg: Any?) throws -> CourseLibrary {
    let have = CourseLibrary.all()
    let ids = Set(have.map(\.id))
    let want = (arg as? String ?? "").trimmingCharacters(in: .whitespaces)
    func list() -> String {
        have.isEmpty ? "No plan has a course library yet." :
            "Courses with a library: " + have.map { lib in
                let named = s.plans.first { $0.id == lib.id }.map(s.name) ?? lib.course
                return "\(named) (plan: \"\(lib.id)\")"
            }.joined(separator: ", ") + "."
    }
    if want.isEmpty {
        let play = s.shown.filter(s.inPlay).filter { ids.contains($0.id) }
        if play.count == 1 { return try .load(play[0].id) }
        if have.count == 1 { return try .load(have[0].id) }
        if have.isEmpty, let only = try? s.plan(nil) {
            throw Problem("\(s.name(only)) has no course library yet. " + CourseLibrary.howTo(only.id))
        }
        throw Problem("Which course? " + list())
    }
    if let p = try? s.plan(want) {
        guard ids.contains(p.id) else { throw Problem("\(s.name(p)) has no course library yet. " + CourseLibrary.howTo(p.id)) }
        return try .load(p.id)
    }
    let w = want.lowercased()
    let hits = have.filter { $0.id.lowercased() == w || $0.code.lowercased() == w || $0.course.lowercased().contains(w) }
    if hits.count == 1 { return try .load(hits[0].id) }
    throw Problem((hits.isEmpty ? "No course called \"\(want)\". " : "More than one course matches \"\(want)\". ") + list())
}

// MARK: - showing a card or a concept as plain lines

func plainValue(_ v: Any) -> String {
    switch v {
    case let s as String: return s
    case let n as NSNumber: return CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "yes" : "no") : fmt(n.doubleValue)
    case let a as [Any]: return a.map(plainValue).filter { !$0.isEmpty }.joined(separator: "; ")
    case let d as [String: Any]:
        if let name = d["name"] as? String {
            let rest = d.filter { $0.key != "name" }
            return rest.isEmpty ? name : "\(name) — " + plainValue(rest)
        }
        return d.keys.sorted().compactMap { k in let x = plainValue(d[k]!); return x.isEmpty ? nil : "\(k.replacingOccurrences(of: "_", with: " ")): \(x)" }
            .joined(separator: ", ")
    default: return ""
    }
}

/// Lines for a card or concept: the fields in `first` in that order with their labels, then any others the build wrote.
func plainFields(_ d: [String: Any], first: [(String, String)], skip: Set<String>, cap: Int = 6000) -> [String] {
    var out: [String] = [], used = 0
    let rest = d.keys.filter { k in !skip.contains(k) && !first.contains { $0.0 == k } }.sorted()
    for (key, label) in first.map({ ($0.0, $0.1) }) + rest.map({ ($0, $0.replacingOccurrences(of: "_", with: " ").capitalized) }) {
        guard let v = d[key], used < cap else { continue }
        var lines: [String]
        switch v {
        case let a as [Any]: lines = a.map(plainValue).filter { !$0.isEmpty }.map { "  - " + $0 }
        case let m as [String: Any] where m["name"] == nil: lines = m.keys.sorted().map { "  - \($0): \(plainValue(m[$0]!))" }
        default: let x = plainValue(v); lines = x.isEmpty ? [] : ["  " + x]
        }
        guard !lines.isEmpty else { continue }
        var block = "\(label):\n" + lines.joined(separator: "\n")
        if block.count > 2500 { block = String(block.prefix(2500)) + "…" }
        used += block.count
        out.append(block)
    }
    return out
}

let cardFields: [(String, String)] = [
    ("teaches", "What it teaches"), ("concepts", "Concepts, as this course defines them"), ("methods", "Methods"),
    ("notation", "Notation"), ("examples", "Worked examples"), ("builds_on", "Builds on"),
    ("exam_signals", "What it says about the exam"), ("claim", "Its argument"), ("summary", "Summary"),
    ("limits", "Where it falls short"),
]

// MARK: - the tools

let courseArg: [String: Any] = ["type": "string", "description": "The plan or course: its id (from my_plans), course code or name. Leave out when only one has a course library."]
let courseKinds = ["lecture", "seminar", "reading", "exam", "solution", "page", "assignment", "announcement", "discussion", "data", "file"]

let courseTools: [Tool] = [
    Tool(name: "course_overview", title: "The course at a glance",
         description: "The course itself, from the student's own course export: its modules and what's in each (lectures, seminars, readings, pages, assignments), the key course pages (syllabus, how it's examined) and the concept map when the plan's build made one. Start here for questions about what the course covers or how it runs.",
         properties: ["plan": courseArg], required: []) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        var counts: [String: Int] = [:]
        for d in lib.docs { counts[d.kind, default: 0] += 1 }
        var out = ["\(lib.name): its course library, \(lib.docs.count) files from the course export (\(lib.built)).",
                   courseKinds.compactMap { k in counts[k].map { "\($0) \(k)\($0 == 1 ? "" : "s")" } }.joined(separator: " · "), ""]
        let key = lib.docs.indices.filter { lib.docs[$0].key }
        if !key.isEmpty {
            out.append("How the course runs (its own pages):")
            for i in key.prefix(6) {
                let first = lib.byDoc[i].first.map { lib.snippet($0, [], width: 420) } ?? ""
                out.append("- \(lib.docs[i].title): \(first)")
            }
            out.append("")
        }
        if !lib.modules.isEmpty {
            out.append("Modules, in the course's order:")
            for m in lib.modules {
                let titles = m.docs.map { lib.docs[$0].title }
                out.append("- \(m.name): " + titles.prefix(12).joined(separator: "; ") + (titles.count > 12 ? "; +\(titles.count - 12) more" : ""))
            }
            out.append("")
        }
        let due = lib.docs.filter { $0.kind == "assignment" }
        if !due.isEmpty {
            out.append("Assignments: " + due.map { d in d.title + (d.due.isEmpty ? "" : " (due \(d.due.prefix(10)))") }.joined(separator: "; "))
            out.append("")
        }
        if !lib.concepts.isEmpty {
            out.append("Concept map (\(lib.concepts.count) concepts, as the plan's build ordered them; course_concept for one):")
            out.append(lib.concepts.prefix(20).compactMap { $0["name"] as? String }.joined(separator: " · "))
            out.append("")
        }
        let cards = lib.docs.filter { $0.card != nil }.count
        if cards > 0 { out.append("\(cards) files have a lecture card (what they teach, the course's own definitions): read_course shows it.") }
        let pics = lib.docs.reduce(0) { $0 + $1.pictures.count }
        if pics > 0 { out.append("\(pics) pages are kept as pictures (scans, handwriting, charts, diagrams): look_at_page shows one, for your own vision.") }
        out.append("search_course finds where something is taught; read_course reads a file; course_files lists them all.")
        return out.joined(separator: "\n")
    },

    Tool(name: "course_files", title: "The course's files",
         description: "Every file in the course export (lectures, seminars, readings, past papers, pages, assignments, announcements) by module, with its kind and length. For finding the right one to read. Filter by module or kind.",
         properties: ["plan": courseArg,
                      "module": ["type": "string", "description": "Optional: words of a module's name."],
                      "kind": ["type": "string", "enum": courseKinds, "description": "Optional: only files of this kind."]],
         required: []) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        let wantMod = (a["module"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        let wantKind = (a["kind"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let titles = Dictionary(grouping: lib.docs.map(\.title), by: { $0 }).filter { $0.value.count > 1 }
        func line(_ i: Int) -> String {
            let d = lib.docs[i]
            var l = "- \(d.title) · \(d.kind) · \(d.size)"
            if d.card != nil { l += " · card" }
            if !d.pictures.isEmpty && d.parts > 0 { l += " · \(d.pictures.count) pictured" }
            if !d.due.isEmpty { l += " · due \(d.due.prefix(10))" }
            if titles[d.title] != nil { l += " · file: \"\(d.id)\"" }
            return l
        }
        let named = Set(lib.modules.map(\.name))
        let groups: [(String, [Int])] = lib.modules.map { ($0.name, $0.docs) }
            + [("Not in a module", lib.docs.indices.filter { !named.contains(lib.docs[$0].module) })]
        var out = ["Files in \(lib.name)'s course export:"], shown = 0
        for (name, idx) in groups {
            if !wantMod.isEmpty && !name.lowercased().contains(wantMod) { continue }
            let keep = idx.filter { wantKind == nil || lib.docs[$0].kind == wantKind }
            guard !keep.isEmpty else { continue }
            out.append(""); out.append("\(name):")
            for i in keep where shown < 300 { out.append(line(i)); shown += 1 }
        }
        if shown == 0 { return "No files match in \(lib.name). Modules: " + lib.modules.map(\.name).joined(separator: "; ") + "." }
        if shown == 300 { out.append(""); out.append("(Only the first 300: name a module or a kind for the rest.)") }
        out.append(""); out.append("read_course with a file's name reads it.")
        return out.joined(separator: "\n")
    },

    Tool(name: "search_course", title: "Search the course",
         description: "Searches the course's own text (every lecture slide, seminar, reading and course page in the export) and returns the best passages, each with where it comes from (file and page or slide), to quote and cite. For \"where did the lecture define X\", \"what does the course say about Y\". Solutions files are left out unless include_solutions is true: never search them during a quiz before the student has answered.",
         properties: ["plan": courseArg,
                      "query": ["type": "string", "description": "What to find: a term, a name, a question in a few words."],
                      "kind": ["type": "string", "enum": courseKinds, "description": "Optional: only files of this kind."],
                      "include_solutions": ["type": "boolean", "description": "Also search solutions files. Only once the student has answered, or asks for them."],
                      "limit": ["type": "integer", "minimum": 1, "maximum": 20, "description": "How many passages (default 8)."]],
         required: ["query"]) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        let q = (a["query"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { throw Problem("What should I search for?") }
        let solutions = (a["include_solutions"] as? Bool) == true
        let kind = (a["kind"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let limit = max(1, min(20, (a["limit"] as? NSNumber)?.intValue ?? 8))
        let (rare, hits) = lib.search(q, solutions: solutions, kind: kind, limit: limit)
        guard !hits.isEmpty else {
            let held = solutions ? "" : " (solutions files left out; include_solutions searches them too)"
            return "Nothing in \(lib.name)'s course text matches \"\(q)\"\(held). Try other words, or course_files to browse."
        }
        var out = ["\"\(q)\" in \(lib.name), best first" + (solutions ? ":" : " (solutions files left out):"), ""]
        for (n, p) in hits.enumerated() {
            let d = lib.docs[lib.passages[p].doc]
            out.append("\(n + 1). \(lib.cite(p)) · \(d.kind)" + (d.module.isEmpty ? "" : " · \(d.module)"))
            out.append("   \(lib.snippet(p, rare))")
        }
        out.append(""); out.append("read_course with the file and from: the page or slide reads on from there.")
        return out.joined(separator: "\n")
    },

    Tool(name: "read_course", title: "Read a course file",
         description: "The text of one file of the course (a lecture, seminar, reading or page), from a page or slide on, as the course has it. With the file's lecture card first (what it teaches, the course's own definitions and notation) when the plan's build made one. Use after search_course or course_files. A solutions file is marked as one: not during a quiz before the student has answered.",
         properties: ["plan": courseArg,
                      "file": ["type": "string", "description": "The file: its name as search_course or course_files gave it, or words of it."],
                      "from": ["type": "string", "description": "Optional: the page or slide number to start at (or a part's number)."],
                      "to": ["type": "string", "description": "Optional: the last page or slide to include."]],
         required: ["file"]) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        let i = try lib.doc(a["file"])
        let d = lib.docs[i], places = lib.places(i)
        var out = ["\(d.title) · \(d.kind)" + (d.module.isEmpty ? "" : " · \(d.module)") + " · \(d.file) · \(d.size)"]
        if !d.due.isEmpty || !d.points.isEmpty {
            out.append([d.due.isEmpty ? "" : "Due \(d.due)", d.points.isEmpty ? "" : "\(d.points) points"].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        if d.kind == "solution" { out.append("A solutions file: not during a quiz before the student has answered.") }
        guard !places.isEmpty else {
            if !d.pictures.isEmpty {
                out.append("No text could be read from it (a scan, photos or handwriting), but these \(d.unit == "slide" ? "slides" : "pages") "
                           + "are kept as pictures: \(d.pictured). look_at_page shows you one, to read with your own vision.")
            } else {
                out.append(d.status == "ok" ? "It has no text of its own." : "No text could be read from it (a scan or pictures), and none of its pages are pictured: the student can open the file itself.")
            }
            return out.joined(separator: "\n")
        }
        if !d.pictures.isEmpty {
            out.append("Pictured \(d.unit == "slide" ? "slides" : "pages") (a chart, diagram, scan or handwriting the text misses): \(d.pictured). look_at_page shows one.")
        }
        func index(_ v: Any?) -> Int? {
            guard let n = courseNumber(v) else { return nil }
            if d.unit != "part", let k = places.firstIndex(where: { Int($0.loc.filter(\.isNumber)) == n }) { return k }
            return max(0, min(places.count - 1, n - 1))
        }
        let start = index(a["from"]) ?? 0
        let stop = index(a["to"]).map { max($0, start) } ?? places.count - 1
        if start == 0, let card = d.card {
            out.append(""); out.append("Its lecture card, from the plan's build:")
            out += plainFields(card, first: cardFields, skip: ["file", "module", "kind", "title"])
        }
        var used = 0, k = start
        while k <= stop {
            let text = places[k].passages.map { lib.passages[$0].text }.joined(separator: "\n")
            if used > 0 && used + text.count > 14_000 { break }
            out.append(""); out.append("— \(places[k].loc) —"); out.append(text)
            used += text.count
            k += 1
        }
        if k < places.count {
            let next = d.unit == "part" ? String(k + 1) : String(places[k].loc.filter(\.isNumber))
            out.append(""); out.append("…\(places.count - k) more: read_course with from: \"\(next)\" reads on.")
        }
        return out.joined(separator: "\n")
    },

    Tool(name: "course_concept", title: "A concept, as this course teaches it",
         description: "A concept as this course teaches it: its definition in the course's own words, where it's taught (file and pages), what it builds on and how the past papers weigh it, from the concept map and lecture cards the plan's build wrote; and passages of the course that mention it.",
         properties: ["plan": courseArg,
                      "name": ["type": "string", "description": "The concept, as the course or the student names it."]],
         required: ["name"]) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        let want = (a["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !want.isEmpty else { throw Problem("Which concept?") }
        let w = want.lowercased()
        func names(_ c: [String: Any]) -> [String] {
            ([c["name"]] + ["aliases", "also", "other_names", "names"].map { c[$0] }).flatMap { v -> [String] in
                if let s = v as? String { return [s.lowercased()] }
                return ((v as? [Any]) ?? []).compactMap { ($0 as? String)?.lowercased() }
            }
        }
        let exact = lib.concepts.first { names($0).contains(w) }
        let near = exact == nil ? lib.concepts.filter { names($0).contains { $0.contains(w) || w.contains($0) } } : []
        let entry = exact ?? (near.count == 1 ? near[0] : nil)
        let title = (entry?["name"] as? String) ?? want
        var out = ["\(title) in \(lib.name):"]
        if let e = entry {
            out += plainFields(e, first: [("definition", "Definition"), ("taught", "Where it's taught"), ("taught_in", "Where it's taught"),
                                          ("where", "Where it's taught"), ("builds_on", "Builds on"), ("papers", "In the past papers"),
                                          ("marks", "Marks in the past papers")], skip: ["name"])
        } else if near.count > 1 {
            out.append("The concept map has more than one: " + near.compactMap { $0["name"] as? String }.joined(separator: ", ") + ". Say which.")
        }
        var defs: [String] = []
        for (i, d) in lib.docs.enumerated() {
            for c in ((d.card?["concepts"] as? [Any]) ?? []).compactMap({ $0 as? [String: Any] }) {
                guard let n = (c["name"] as? String)?.lowercased(), n == title.lowercased() || n == w || n.contains(w) else { continue }
                let def = plainValue(c["definition"] ?? c["meaning"] ?? "")
                let pages = plainValue(c["pages"] ?? c["slides"] ?? "")
                if !def.isEmpty { defs.append("- In \(lib.docs[i].title)\(pages.isEmpty ? "" : " (\(pages))"): \(def)") }
            }
        }
        if !defs.isEmpty { out.append(""); out.append("As the course defines it:"); out += defs.prefix(8) }
        if entry == nil && defs.isEmpty {
            out.append(lib.concepts.isEmpty && !lib.docs.contains { $0.card != nil }
                       ? "This course library has no concepts or cards yet."
                       : "It isn't in the concept map or the lecture cards under that name.")
        }
        let (rare, hits) = lib.search(title == want ? want : "\(title) \(want)", solutions: false, kind: nil, limit: 5)
        if !hits.isEmpty {
            out.append(""); out.append("Passages that mention it:")
            for p in hits { out.append("- \(lib.cite(p)): \(lib.snippet(p, rare, width: 360))") }
        } else if entry == nil && defs.isEmpty {
            out.append("Nothing in the course's text mentions \"\(want)\" either.")
        }
        return out.joined(separator: "\n")
    },

    Tool(name: "look_at_page", title: "Look at a course page",
         description: "A picture of one page or slide of a course file, for you to read with your own vision: the pages whose meaning is in a picture (a scanned page, a photo, handwriting, a chart or diagram), which search_course and read_course can't read. read_course and course_files say which pages of a file are pictured. Not on a solutions file during a quiz before the student has answered.",
         properties: ["plan": courseArg,
                      "file": ["type": "string", "description": "The file: its name as read_course or course_files gave it, or words of it."],
                      "page": ["type": "string", "description": "The page or slide number."]],
         required: ["file", "page"]) { s, a in
        let lib = try courseLibrary(s, a["plan"])
        let d = lib.docs[try lib.doc(a["file"])]
        let unit = d.unit == "slide" ? "slide" : "page"
        guard !d.pictures.isEmpty else {
            throw Problem("No \(unit) of \(d.title) is kept as a picture: its text is all there is (read_course).")
        }
        guard let n = courseNumber(a["page"]), let pic = d.pictures.first(where: { $0.page == n }) else {
            throw Problem("That \(unit) of \(d.title) isn't kept as a picture. Pictured: \(d.pictured).")
        }
        guard let file = lib.picture(pic.img), let data = try? Data(contentsOf: file) else {
            throw Problem("The picture of \(unit) \(n) is missing. Make the library again. " + CourseLibrary.howTo(lib.id))
        }
        courseImages.append(["type": "image", "data": data.base64EncodedString(), "mimeType": "image/jpeg"])
        var out = ["\(d.title) · \(unit) \(n) · \(d.kind)" + (pic.why.isEmpty ? "" : " · \(pic.why)"),
                   "The picture is attached: read it with your own vision, as the course's own \(unit), and cite it as \(d.title), \(unit) \(n)."]
        if !pic.about.isEmpty { out.append("What the plan's build saw on it: \(pic.about)") }
        if d.kind == "solution" { out.append("A solutions file: not during a quiz before the student has answered.") }
        return out.joined(separator: "\n")
    },
]
