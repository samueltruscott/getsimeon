//! A plan's versions, the app's half (Versions.swift). The versions are src/versions.py's: its log and the saved copies.

use crate::engine;
use crate::lang::tr;
use serde_json::Value;
use std::path::Path;
use std::time::Duration;

fn why(err: &str, or: String) -> String {
    let last = engine::last_line(err);
    if last.is_empty() { or } else { last }
}

/// This plan's history, as `versions.py list --json` describes it; Null when it has none.
pub fn history(root: &Path, plan: &str) -> Result<Value, String> {
    let r = engine::run(root, "src/versions.py", &["list", "--json"], Duration::from_secs(60));
    if !r.ok {
        return Err(why(&r.err, tr("Couldn't read the plans' versions.", "Kunde inte läsa planernas versioner.", "Kon de versies van de plannen niet lezen.")));
    }
    let all: Value = serde_json::from_str(r.out.trim()).map_err(|e| e.to_string())?;
    Ok(all.get(plan).cloned().unwrap_or(Value::Null))
}

/// Every plan's history at once (`versions.py list --json`), by plan id.
pub fn all(root: &Path) -> Result<Value, String> {
    let r = engine::run(root, "src/versions.py", &["list", "--json"], Duration::from_secs(60));
    if !r.ok {
        return Err(why(&r.err, tr("Couldn't read the plans' versions.", "Kunde inte läsa planernas versioner.", "Kon de versies van de plannen niet lezen.")));
    }
    serde_json::from_str(r.out.trim()).map_err(|e| e.to_string())
}

/// Save the plan as it is, before the assistant touches it, so there's a copy to go back to whatever it does. The
/// version it was saved as, when it said (Versions.saved), for throwing the update away.
pub fn snapshot(root: &Path, plan: &str) -> Result<Option<u32>, String> {
    let r = engine::run(root, "src/versions.py", &["snapshot", plan], Duration::from_secs(120));
    if r.ok { Ok(saved_version(&r.out)) } else { Err(why(&r.err, tr("Couldn't save the plan first.", "Kunde inte spara planen först.", "Kon het plan niet eerst bewaren."))) }
}

/// "Saved version N of <plan>": N.
pub fn saved_version(said: &str) -> Option<u32> {
    let at = said.find("version ")? + "version ".len();
    let rest = &said[at..];
    let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
    if digits.is_empty() || !rest[digits.len()..].starts_with(" of") {
        return None;
    }
    digits.parse().ok()
}

/// An update thrown away (review X1-4): the plan back as the copy saved when it began, with no new version when it
/// recorded none (versions.py revert), and the study page again. The half-changed plan is kept beside that copy.
pub fn revert(root: &Path, plan: &str, version: u32) -> Result<(), String> {
    let r = engine::run(root, "src/versions.py", &["revert", plan, &version.to_string()], Duration::from_secs(120));
    if !r.ok {
        return Err(why(&r.err, tr("Couldn't put the plan back.", "Kunde inte lägga tillbaka planen.", "Kon het plan niet terugzetten.")));
    }
    engine::rebuild(root)?;
    Ok(())
}

/// Put a saved version back (the one it's at now is saved first, so this can be undone), and the study page again.
pub fn restore(root: &Path, plan: &str, version: u32) -> Result<String, String> {
    let r = engine::run(root, "src/versions.py", &["restore", plan, &version.to_string()], Duration::from_secs(120));
    if !r.ok {
        return Err(why(&r.err, tr("Couldn't restore it.", "Kunde inte återställa den.", "Kon het niet herstellen.")));
    }
    engine::rebuild(root)?;
    Ok(r.out.trim().to_string())
}

#[cfg(test)]
mod tests {
    #[test]
    fn reads_the_version_saved() {
        assert_eq!(super::saved_version("Saved version 3 of be302 (before update)."), Some(3));
        assert_eq!(super::saved_version("saved version 12 of x"), Some(12));
        assert_eq!(super::saved_version("nothing to save"), None);
        assert_eq!(super::saved_version("version x of"), None);
    }
}
