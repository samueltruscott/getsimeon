//! A plan's course library (course_context/library.py, Make a course library), searched for Ask Simeon's Reference the course:
//! the same as the Mac app's CourseIndex.swift and AskServer.courseLookup. `library.json` in the plan's folder,
//! src/subjects/<id>/library/, holds the course's text in passages, each with its file and page or slide.

use serde_json::{json, Value};
use std::path::Path;

/// Words that say nothing about where a thing is taught, in the three languages Simeon speaks.
const STOP: &[&str] = &[
    "the", "and", "or", "of", "to", "in", "on", "for", "is", "are", "was", "be", "it", "its", "this", "that", "these",
    "with", "by", "as", "at", "from", "about", "what", "how", "why", "when", "where", "which", "who", "does", "do", "did",
    "an", "can", "my", "me", "we", "you", "lecture", "course", "slide", "slides", "page",
    "och", "att", "det", "som", "en", "ett", "är", "på", "för", "med", "av", "om", "vad", "hur", "den",
    "het", "een", "van", "op", "te", "dat", "die", "voor", "met", "wat", "hoe", "de",
];

pub struct Passage {
    pub doc: usize,
    pub loc: String,
    pub text: String,
}

pub struct Doc {
    pub title: String,
    pub kind: String,
}

pub struct Library {
    pub docs: Vec<Doc>,
    pub passages: Vec<Passage>,
}

fn valid(plan: &str) -> bool {
    !plan.is_empty() && plan.len() <= 64 && plan.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// Whether any plan has a course library. This app can look in one (Reference the course) but can't make one: that is
/// the Mac app's Make a course library. So it tells the page it can reference only when there is one to look in,
/// or the page would offer a "Make a course library…" that goes nowhere here.
pub fn any(root: &Path) -> bool {
    std::fs::read_dir(root.join("src").join("subjects"))
        .map(|d| d.flatten().any(|e| e.path().join("library").join("library.json").is_file()))
        .unwrap_or(false)
}

impl Library {
    pub fn load(root: &Path, plan: &str) -> Option<Library> {
        if !valid(plan) {
            return None;
        }
        // the page's id, which can differ from the folder's name (be302b-2 lives in be302b_2): found as plans::folder finds it
        let named = root.join("src").join("subjects").join(plan);
        let dir = if named.join("library").join("library.json").is_file() { named } else { crate::plans::folder(root, plan)? };
        let f = dir.join("library").join("library.json");
        let j: Value = serde_json::from_slice(&std::fs::read(f).ok()?).ok()?;
        let s = |v: &Value, k: &str| v.get(k).and_then(|x| x.as_str()).unwrap_or("").to_string();
        let docs: Vec<Doc> = j.get("documents").and_then(|d| d.as_array()).map(|a| {
            a.iter().map(|d| Doc { title: s(d, "title"), kind: s(d, "kind") }).collect()
        }).unwrap_or_default();
        let passages = j.get("passages").and_then(|p| p.as_array()).map(|a| {
            a.iter().filter_map(|p| {
                let d = p.get("d")?.as_u64()? as usize;
                (d < docs.len()).then(|| Passage { doc: d, loc: s(p, "loc"), text: s(p, "t") })
            }).collect()
        }).unwrap_or_default();
        Some(Library { docs, passages })
    }

    /// The passages that best match, best first: BM25, lifted for more of the words, the whole phrase, or a title that
    /// names it; at most three from one file. As CourseLibrary.search.
    pub fn search(&self, q: &str, solutions: bool, limit: usize) -> Vec<usize> {
        let terms = terms(q);
        if terms.is_empty() {
            return vec![];
        }
        let pool: Vec<usize> = (0..self.passages.len()).filter(|&i| solutions || self.docs[self.passages[i].doc].kind != "solution").collect();
        if pool.is_empty() {
            return vec![];
        }
        let lower: Vec<String> = pool.iter().map(|&i| self.passages[i].text.to_lowercase()).collect();
        let mut df = vec![0usize; terms.len()];
        let mut tf: Vec<Vec<usize>> = Vec::with_capacity(pool.len());
        let mut total = 0.0;
        for l in &lower {
            total += utf16_len(l) as f64;
            let row: Vec<usize> = terms.iter().map(|t| l.matches(t.as_str()).count()).collect();
            for (k, &n) in row.iter().enumerate() {
                if n > 0 {
                    df[k] += 1;
                }
            }
            tf.push(row);
        }
        let n = pool.len() as f64;
        let avg = (total / n).max(1.0);
        let idf: Vec<f64> = df.iter().map(|&d| (1.0 + (n - d as f64 + 0.5) / (d as f64 + 0.5)).ln()).collect();
        let phrase = if terms.len() > 1 { q.to_lowercase().split_whitespace().collect::<Vec<_>>().join(" ") } else { String::new() };
        let mut scored: Vec<(usize, f64)> = vec![];
        for k in 0..pool.len() {
            if !tf[k].iter().any(|&x| x > 0) {
                continue;
            }
            let len = utf16_len(&lower[k]) as f64;
            let mut s = 0.0;
            for t in 0..terms.len() {
                if tf[k][t] > 0 {
                    let f = tf[k][t] as f64;
                    s += idf[t] * f * 2.2 / (f + 1.2 * (0.25 + 0.75 * len / avg));
                }
            }
            let title = self.docs[self.passages[pool[k]].doc].title.to_lowercase();
            for t in 0..terms.len() {
                if title.contains(terms[t].as_str()) {
                    s += 0.4 * idf[t];
                }
            }
            s *= 0.5 + 0.5 * tf[k].iter().filter(|&&x| x > 0).count() as f64 / terms.len() as f64;
            if !phrase.is_empty() && lower[k].contains(phrase.as_str()) {
                s *= 1.6;
            }
            scored.push((pool[k], s));
        }
        scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
        let mut per = std::collections::HashMap::new();
        let mut hits = vec![];
        for (p, _) in scored {
            let c = per.entry(self.passages[p].doc).or_insert(0);
            if *c < 3 {
                *c += 1;
                hits.push(p);
            }
            if hits.len() == limit {
                break;
            }
        }
        hits
    }
}

fn utf16_len(s: &str) -> usize {
    s.encode_utf16().count()
}

/// A query's words, lower case, a plural's "s" off ("bonds" finds "bond"), each once.
pub fn terms(q: &str) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for raw in q.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()) {
        let mut t = raw.to_string();
        if !(t.chars().count() >= 2 || t.chars().all(|c| c.is_numeric())) || STOP.contains(&t.as_str()) {
            continue;
        }
        if t.chars().count() > 4 && t.ends_with('s') && !t.ends_with("ss") {
            t.pop();
        }
        if !out.contains(&t) {
            out.push(t);
        }
    }
    out
}

/// Reference the course: the best passages for the prompt, and where each is from for the page. None when the plan
/// has no library or nothing matches: the answer is then the usual one, from the brief.
pub fn lookup(body: &Value, root: &Path) -> Option<(String, Vec<Value>)> {
    let s = |k: &str| body.get(k).and_then(|v| v.as_str()).unwrap_or("").to_string();
    let lib = Library::load(root, &s("plan"))?;
    let last = body.get("thread").and_then(|t| t.as_array()).and_then(|a| a.last())
        .and_then(|t| t.get("q")).and_then(|q| q.as_str()).unwrap_or("");
    let q = [s("question"), s("aboutLabel"), last.chars().take(300).collect()].join(" ");
    let hits = lib.search(&q.chars().take(2000).collect::<String>(), false, 8);
    if hits.is_empty() {
        return None;
    }
    let (mut text, mut sources, mut seen, mut used) = (String::new(), vec![], std::collections::HashSet::new(), 0);
    for (n, &p) in hits.iter().enumerate() {
        let (d, loc) = (&lib.docs[lib.passages[p].doc], &lib.passages[p].loc);
        let body: String = lib.passages[p].text.chars().take(1500).collect();
        let len = body.chars().count();
        if used + len > 12_000 {
            break;
        }
        used += len;
        text += &format!("[{}] {}, {}\n{}\n\n", n + 1, d.title, loc, body);
        if seen.insert(format!("{}|{}", d.title, loc)) {
            sources.push(json!({"file": d.title, "at": loc}));
        }
    }
    Some((format!("\n{}\n\n<course>\n{}</course>\n", crate::prompts::COURSE_NOTE, text), sources))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_a_passage_and_leaves_solutions_out() {
        let dir = std::env::temp_dir().join(format!("simeon-lib-{}", std::process::id()));
        let lib = dir.join("src/subjects/be999/library");
        std::fs::create_dir_all(&lib).unwrap();
        std::fs::write(lib.join("library.json"), json!({
            "documents": [{"title": "Lecture 3", "kind": "lecture"}, {"title": "Exam 2024 solutions", "kind": "solution"}],
            "passages": [{"d": 0, "loc": "slide 12", "t": "Working capital is current assets minus current liabilities."},
                         {"d": 0, "loc": "slide 13", "t": "Nothing here."},
                         {"d": 1, "loc": "page 1", "t": "Working capital: 120."}]
        }).to_string()).unwrap();
        let (text, sources) = lookup(&json!({"plan": "be999", "question": "what is working capital?"}), &dir).unwrap();
        assert!(text.contains("[1] Lecture 3, slide 12"), "{text}");
        assert!(!text.contains("120"), "a solutions file stays out");
        assert_eq!(sources, vec![json!({"file": "Lecture 3", "at": "slide 12"})]);
        assert!(lookup(&json!({"plan": "../x", "question": "working capital"}), &dir).is_none());
        assert!(lookup(&json!({"plan": "nope", "question": "working capital"}), &dir).is_none());
        assert_eq!(terms("What are the bonds' yields?"), vec!["bond", "yield"]);
        // the page's id, not the folder's name: be999-2 lives in be999_2
        std::fs::create_dir_all(dir.join("src/subjects/be999_2")).unwrap();
        std::fs::write(dir.join("src/subjects/be999_2/subject.json"), r#"{"id": "be999-2"}"#).unwrap();
        std::fs::rename(&lib, dir.join("src/subjects/be999_2/library")).unwrap();
        assert!(lookup(&json!({"plan": "be999-2", "question": "what is working capital?"}), &dir).is_some());
        assert!(any(&dir), "a plan with a library");
        std::fs::remove_dir_all(dir.join("src/subjects/be999_2/library")).unwrap();
        assert!(!any(&dir), "no library: the page isn't told it can reference");
        let _ = std::fs::remove_dir_all(dir);
    }
}
