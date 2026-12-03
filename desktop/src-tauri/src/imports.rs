//! The student's own plans, back from a recovery code (Imports.swift). The page can only ask: nothing is
//! added until the student says yes in the window. src/import_plan.py does the adding. Plans from a friend
//! aren't added any more: each is built from the student's own course.

use crate::lang::tr;
use crate::{engine, store};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::time::Duration;

pub fn dir() -> PathBuf {
    if let Ok(d) = std::env::var("SIMEON_IMPORT_DIR") {
        return PathBuf::from(d);
    }
    store::data_dir().join("Imports")
}

fn incoming(stem: &str) -> PathBuf {
    dir().join(format!("incoming-{stem}{}.json", store::uid()))
}

/// Plans a recovery code kept, sent by the student's page on a new computer: a file for
/// `import_plan.py restore`, and their names, to ask about.
pub fn receive_restore(j: &Value) -> Option<(PathBuf, Vec<String>)> {
    let plans: Vec<Value> = j.get("plans")?.as_array()?.iter().filter(|p| p.get("id").and_then(|i| i.as_str()).is_some()).cloned().collect();
    if plans.is_empty() {
        return None;
    }
    sweep();
    let f = incoming("restore-");
    store::write_atomic(&f, &serde_json::to_vec(&json!({"v": 1, "courses": plans})).ok()?).ok()?;
    let names = plans
        .iter()
        .map(|p| {
            // a newer version of a plan already here (another computer with the same code updated it) says so
            let name = ["subject", "code"].iter().filter_map(|k| p.get(*k).and_then(|v| v.as_str())).filter(|s| !s.is_empty()).collect::<Vec<_>>().join(" · ");
            if p.get("update").and_then(|u| u.as_bool()) == Some(true) {
                name + &tr(
                    " — a newer version, in place of this computer's (saved, to go back to)",
                    " — en nyare version, i stället för den här datorns (sparad, så du kan gå tillbaka)",
                    " — een nieuwere versie, in plaats van die van deze computer (bewaard, om naar terug te gaan)",
                )
            } else {
                name
            }
        })
        .collect();
    Some((f, names))
}

/// Ones never answered: gone after a day.
fn sweep() {
    let now = std::time::SystemTime::now();
    for e in std::fs::read_dir(dir()).into_iter().flatten().flatten() {
        if e.file_name().to_string_lossy().starts_with("incoming-") {
            if let Ok(at) = e.metadata().and_then(|m| m.modified()) {
                if now.duration_since(at).map(|d| d.as_secs() > 86400).unwrap_or(false) {
                    let _ = std::fs::remove_file(e.path());
                }
            }
        }
    }
}

/// A file this app made to hold what a page sent: gone once it's been answered.
pub fn done_with(file: &Path) {
    if file.starts_with(dir()) && file.file_name().map(|n| n.to_string_lossy().starts_with("incoming-")).unwrap_or(false) {
        let _ = std::fs::remove_file(file);
    }
}

fn parse(out: &str) -> Option<Value> {
    out.lines().last().and_then(|l| serde_json::from_str(l).ok())
}

/// The importer's reasons, in words.
pub fn words(code: Option<&str>) -> String {
    match code {
        Some("unreadable") => tr("That file couldn't be opened.", "Filen gick inte att öppna.", "Dat bestand kon niet worden geopend."),
        Some("broken") => tr(
            "The plan in that file is incomplete, so it can't be put back.",
            "Planen i filen är ofullständig, så den kan inte läggas tillbaka.",
            "Het plan in dat bestand is onvolledig, dus het kan niet worden teruggezet.",
        ),
        Some("build") => tr(
            "Simeon couldn't be rebuilt with it, so nothing was changed.",
            "Simeon gick inte att bygga om med den, så inget ändrades.",
            "Simeon kon er niet mee opnieuw worden gemaakt, dus er is niets veranderd.",
        ),
        _ => tr("It couldn't be added.", "Den kunde inte läggas till.", "Het kon niet worden toegevoegd."),
    }
}

fn importer(root: &Path, args: &[&str]) -> Result<Value, String> {
    let r = engine::run(root, "src/import_plan.py", args, Duration::from_secs(600));
    let o = parse(&r.out).ok_or_else(|| {
        let why = engine::last_line(&r.err);
        if why.is_empty() { tr("Couldn't read the plan.", "Kunde inte läsa planen.", "Kon het plan niet lezen.") } else { why }
    })?;
    if o.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        return Err(words(o.get("error").and_then(|e| e.as_str())));
    }
    Ok(o)
}

/// Puts the plans a recovery code kept back (or a newer version in place of one here), and rebuilds the page. How many.
pub fn restore(root: &Path, file: &Path) -> Result<usize, String> {
    let o = importer(root, &["restore", &file.to_string_lossy()])?;
    done_with(file);
    let n = |k: &str| o.get(k).and_then(|a| a.as_array()).map(|a| a.len()).unwrap_or(0);
    Ok(n("added") + n("updated"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_what_a_page_sent() {
        let tmp = std::env::temp_dir().join(format!("simeon-imp-{}", std::process::id()));
        std::env::set_var("SIMEON_IMPORT_DIR", &tmp);
        let (r, names) = receive_restore(&json!({"plans": [{"id": "a", "subject": "Finance", "code": "BE302"}]})).unwrap();
        assert!(r.is_file());
        assert_eq!(names, vec!["Finance · BE302"]);
        let _ = std::fs::remove_dir_all(tmp);
    }
}
