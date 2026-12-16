//! The plans in the Simeon folder (src/subjects), read through their own loader, the same one
//! build_app.py uses (Flashcards.plans in the Mac app); and each plan's reports.md (Reports.swift).

use crate::engine;
use regex::Regex;
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

const LIST: &str = r#"
import json, sys
sys.path.insert(0, "src")
import subjects
print(json.dumps([{"id": s["id"], "name": s.get("subject") or s.get("code", s["id"]),
                   "code": s.get("code", ""), "title": s.get("title", ""),
                   "topics": list((s.get("topics") or {}).values()),
                   "tags": list((s.get("topics") or {}).keys()),
                   "deck": len((s.get("flashcards") or {}).get("cards", [])),
                   "days": len(s.get("plan") or []),
                   "exam": s.get("examDate") or ""}
                  for s in subjects.load(None)]))
"#;

/// Every plan, as Simeon shows them.
pub fn list(root: &Path) -> Result<Value, String> {
    let r = engine::run(root, "-c", &[LIST], Duration::from_secs(120));
    if !r.ok {
        let why = engine::last_line(&r.err);
        return Err(if why.is_empty() { crate::lang::tr("Couldn't read the plans in the Simeon folder.", "Kunde inte läsa planerna i Simeon-mappen.", "Kon de plannen in de Simeon-map niet lezen.") } else { why });
    }
    let mut list: Value = serde_json::from_str(r.out.lines().last().unwrap_or("[]")).map_err(|e| e.to_string())?;
    let today = crate::backups::load_today();
    renamed(&mut list, &today);
    in_order(&mut list, &today);
    Ok(list)
}

/// The plans in the order the student put them in on the study page (today.json's `order`); any it doesn't name
/// keep their own order, after the ones it does.
pub fn in_order(list: &mut Value, today: &Value) {
    let Some(order) = today.get("order").and_then(|o| o.as_array()) else { return };
    let place = |p: &Value| {
        let id = p.get("id").and_then(|i| i.as_str()).unwrap_or("");
        order.iter().position(|o| o.as_str() == Some(id)).unwrap_or(usize::MAX)
    };
    if let Some(a) = list.as_array_mut() {
        a.sort_by_key(|p| place(p));                          // a stable sort: the rest keep their own order
    }
}

/// The names the student gave their plans on the study page (today.json's `names`), over the courses' own.
pub fn renamed(list: &mut Value, today: &Value) {
    let Some(names) = today.get("names").and_then(|n| n.as_object()) else { return };
    for p in list.as_array_mut().into_iter().flatten() {
        let id = p.get("id").and_then(|i| i.as_str()).unwrap_or("").to_string();
        if let Some(n) = names.get(&id).and_then(|n| n.as_str()).map(str::trim).filter(|n| !n.is_empty()) {
            p["name"] = Value::String(n.chars().take(80).collect());
        }
    }
}

fn subjects(root: &Path) -> PathBuf {
    root.join("src").join("subjects")
}

fn plan_dirs(root: &Path) -> Vec<PathBuf> {
    std::fs::read_dir(subjects(root))
        .map(|rd| {
            rd.flatten()
                .map(|e| e.path())
                .filter(|p| {
                    let n = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
                    p.is_dir() && !n.starts_with('_') && !n.starts_with('.') && (p.join("__init__.py").is_file() || p.join("subject.json").is_file())
                })
                .collect()
        })
        .unwrap_or_default()
}

/// What the page and the app write into a plan's folder themselves, which a build's own writing isn't
/// (Reports.notTheBuilds): its reports, the aim, the Desk, a course library, Simeon's own check.
pub const NOT_THE_BUILDS: [&str; 6] = ["reports.md", "goal.json", "desk", "library", "build", ".DS_Store"];

fn not_the_builds(name: &std::ffi::OsStr) -> bool {
    NOT_THE_BUILDS.iter().any(|n| name == *n)
}

/// Every plan folder in src/subjects by name, finished or not: what a build is given to compare with when it ends.
pub fn folders(root: &Path) -> Vec<String> {
    let mut out: Vec<String> = std::fs::read_dir(subjects(root))
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.path().is_dir())
        .map(|e| e.file_name().to_string_lossy().to_string())
        .filter(|n| !n.starts_with('_') && !n.starts_with('.'))
        .collect();
    out.sort();
    out
}

/// The plan folders a build made: there now, and not when it began (`before`, in its checkpoint). Newest first.
pub fn made(root: &Path, before: &[String]) -> Vec<PathBuf> {
    let at = |p: &Path| p.metadata().and_then(|m| m.modified()).unwrap_or(SystemTime::UNIX_EPOCH);
    let mut out: Vec<PathBuf> = folders(root).into_iter().filter(|n| !before.contains(n)).map(|n| subjects(root).join(n)).collect();
    out.sort_by(|a, b| at(b).cmp(&at(a)));
    out
}

/// The plan a build made (Reports.built): the new folder with a plan in it, when the build knows what was there before
/// it began; else (a checkpoint from before that was kept) the folder changed most recently. The page writing into
/// another plan meanwhile (the Desk) can't make that one look built (review X1-6).
pub fn built(root: &Path, since: SystemTime, before: Option<&[String]>) -> Option<PathBuf> {
    match before {
        None => touched(root, since),
        Some(b) => made(root, b).into_iter().find(|p| p.join("__init__.py").is_file() || p.join("subject.json").is_file()),
    }
}

/// The plan folder a run wrote to: the one with the newest file changed since it started, leaving out what the page
/// and the app write there themselves.
pub fn touched(root: &Path, since: SystemTime) -> Option<PathBuf> {
    let mut best: Option<(PathBuf, SystemTime)> = None;
    for dir in plan_dirs(root) {
        for e in std::fs::read_dir(&dir).into_iter().flatten().flatten() {
            if not_the_builds(&e.file_name()) {
                continue;
            }
            if let Ok(at) = e.metadata().and_then(|m| m.modified()) {
                if at >= since && best.as_ref().map(|b| at > b.1).unwrap_or(true) {
                    best = Some((dir.clone(), at));
                }
            }
        }
    }
    best.map(|b| b.0)
}

/// Did an update get anywhere? Its plan's folder changed since it began (the plan, its version record, a course
/// library), or it compared the exports (`changes/` in its work folder: Canvas had nothing new, or another course).
/// Neither, and it stopped before doing anything, whatever its last message says. goal.json and reports.md, the
/// app's own, don't count (Reports.updateGotAnywhere).
pub fn update_got_anywhere(root: &Path, plan: &str, since: SystemTime, work: &Path) -> bool {
    if work.join("changes").exists() {
        return true;
    }
    let Some(dir) = folder(root, plan) else { return false };
    std::fs::read_dir(&dir).into_iter().flatten().flatten().any(|e| {
        let name = e.file_name();
        (!not_the_builds(&name) || name == "library") && e.metadata().and_then(|m| m.modified()).map(|at| at >= since).unwrap_or(false)
    })
}

/// The folder of the plan with this id: by its usual name, or by reading the plan.
pub fn folder(root: &Path, id: &str) -> Option<PathBuf> {
    let usual = subjects(root).join(id.replace('-', "_"));
    if usual.join("__init__.py").is_file() || usual.join("subject.json").is_file() {
        return Some(usual);
    }
    plan_dirs(root).into_iter().find(|d| plan_id(d) == id)
}

/// The id of the plan in this folder, as the page knows it (#/<id>/dash).
pub fn plan_id(folder: &Path) -> String {
    let re = Regex::new(r#"(?:\bid\s*=\s*|"id"\s*:\s*)["']([A-Za-z0-9_\-]+)["']"#).unwrap();
    for f in ["subject.json", "__init__.py", "data.py"] {
        if let Ok(t) = std::fs::read_to_string(folder.join(f)) {
            if let Some(c) = re.captures(&t) {
                return c[1].to_string();
            }
        }
    }
    folder.file_name().map(|n| n.to_string_lossy().replace('_', "-")).unwrap_or_default()
}

/// Kept: added to the plan's reports.md, under what it was and when.
pub fn save_report(report: &str, kind: &str, folder: &Path) {
    // without the build's own "SIMEON STEP n/m" lines, as Reports.save
    let step = Regex::new(r"^[*_#>\s]*SIMEON STEP \d+/\d+").unwrap();
    let kept: Vec<&str> = report.lines().filter(|l| !step.is_match(l)).collect();
    let joined = kept.join("\n");
    let text = joined.trim();
    if text.is_empty() {
        return;
    }
    let f = folder.join("reports.md");
    let mut all = std::fs::read_to_string(&f).unwrap_or_else(|_| "# What Simeon reported\n".into());
    all += &format!("\n## {kind}, {}\n\n{text}\n", chrono::Local::now().format("%Y-%m-%d %H:%M"));
    let _ = std::fs::write(f, all);
}

/// The last report kept for a plan, without its heading.
pub fn last_report(root: &Path, id: &str) -> Option<String> {
    let all = std::fs::read_to_string(folder(root, id)?.join("reports.md")).ok()?;
    let i = all.rfind("\n## ")?;
    let after = &all[i + 4..];
    let body = after[after.find('\n')?..].trim();
    (!body.is_empty()).then(|| body.to_string())
}

/// What the course names that the export didn't have, from the plan's missing.json. A Canvas
/// file the student can't open either ("restricted", from an older build) isn't theirs to find: left out.
pub fn missing(root: &Path, id: &str) -> Value {
    let mut m: Value = folder(root, id)
        .and_then(|f| std::fs::read(f.join("missing.json")).ok())
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or(Value::Null);
    if let Some(items) = m.get_mut("items").and_then(Value::as_array_mut) {
        items.retain(|x| x["why"] != "restricted");
    }
    m
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn canvas_files_the_student_cant_open_arent_missing() {
        let root = std::env::temp_dir().join(format!("simeon-missing-{}", std::process::id()));
        let dir = root.join("src/subjects/fin201");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("subject.json"), r#"{"id": "fin201"}"#).unwrap();
        std::fs::write(dir.join("missing.json"), r#"{"made":"2026-10-04","items":[{"what":"Goal 2","where":"Files","why":"restricted"},{"what":"Exam 2023","where":"Announcement","why":"elsewhere"}]}"#).unwrap();
        let m = missing(&root, "fin201");
        let _ = std::fs::remove_dir_all(&root);
        assert_eq!(m["items"].as_array().map(|a| a.len()), Some(1), "{m}");
        assert_eq!(m["items"][0]["what"], "Exam 2023");
    }

    #[test]
    fn an_update_that_did_nothing_got_nowhere() {
        let root = std::env::temp_dir().join(format!("simeon-gotanywhere-{}", std::process::id()));
        let dir = root.join("src/subjects/be777");
        let work = root.join(".simeon-tmp/updates/be777-1");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::create_dir_all(&work).unwrap();
        let since = SystemTime::now() + Duration::from_secs(1);
        let at = |f: &str, t: SystemTime| {
            std::fs::write(dir.join(f), "{}").unwrap();
            std::fs::File::options().write(true).open(dir.join(f)).unwrap().set_modified(t).unwrap();
        };
        at("subject.json", since - Duration::from_secs(60));
        at("goal.json", since + Duration::from_secs(5));       // the app's own
        at("reports.md", since + Duration::from_secs(5));      // …and the report
        let nowhere = !update_got_anywhere(&root, "be777", since, &work);
        std::fs::create_dir_all(work.join("changes")).unwrap();
        let compared = update_got_anywhere(&root, "be777", since, &work);
        std::fs::remove_dir_all(work.join("changes")).unwrap();
        at("subject.json", since + Duration::from_secs(5));
        let changed = update_got_anywhere(&root, "be777", since, &work);
        let _ = std::fs::remove_dir_all(&root);
        assert!(nowhere, "nothing changed, nothing compared: it got nowhere");
        assert!(compared, "it compared the exports (Canvas had nothing new)");
        assert!(changed, "it changed the plan");
    }

    #[test]
    fn the_order_the_student_put_them_in() {
        let mut list = serde_json::json!([{"id": "a"}, {"id": "b"}, {"id": "c"}, {"id": "new"}]);
        in_order(&mut list, &serde_json::json!({"order": ["c", "a", "b"]}));
        let ids: Vec<&str> = list.as_array().unwrap().iter().map(|p| p["id"].as_str().unwrap()).collect();
        assert_eq!(ids, ["c", "a", "b", "new"]);              // one the page doesn't know yet goes last
        in_order(&mut list, &Value::Null);                    // an older page says nothing: unchanged
        assert_eq!(list[0]["id"], "c");
    }

    #[test]
    fn names_the_student_gave() {
        let mut list = serde_json::json!([{"id": "be302", "name": "Corporate Finance"}, {"id": "be601", "name": "Accounting"}]);
        renamed(&mut list, &serde_json::json!({"names": {"be302": "  Finance (retake)  "}}));
        assert_eq!(list[0]["name"], "Finance (retake)");
        assert_eq!(list[1]["name"], "Accounting");
        renamed(&mut list, &Value::Null);
        assert_eq!(list[0]["name"], "Finance (retake)");
    }
}
