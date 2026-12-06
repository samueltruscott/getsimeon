//! A plan's versions, the app's half (Versions.swift). The versions are src/versions.py's: its log and the saved copies.

use crate::engine;
use serde_json::Value;
use std::path::Path;
use std::time::Duration;

fn why(err: &str, or: &str) -> String {
    let last = engine::last_line(err);
    if last.is_empty() { or.to_string() } else { last }
}

/// This plan's history, as `versions.py list --json` describes it; Null when it has none.
pub fn history(root: &Path, plan: &str) -> Result<Value, String> {
    let r = engine::run(root, "src/versions.py", &["list", "--json"], Duration::from_secs(60));
    if !r.ok {
        return Err(why(&r.err, "Couldn't read the plans' versions."));
    }
    let all: Value = serde_json::from_str(r.out.trim()).map_err(|e| e.to_string())?;
    Ok(all.get(plan).cloned().unwrap_or(Value::Null))
}

/// Every plan's history at once (`versions.py list --json`), by plan id.
pub fn all(root: &Path) -> Result<Value, String> {
    let r = engine::run(root, "src/versions.py", &["list", "--json"], Duration::from_secs(60));
    if !r.ok {
        return Err(why(&r.err, "Couldn't read the plans' versions."));
    }
    serde_json::from_str(r.out.trim()).map_err(|e| e.to_string())
}

/// Save the plan as it is, before the assistant touches it, so there's a copy to go back to whatever it does.
pub fn snapshot(root: &Path, plan: &str) -> Result<(), String> {
    let r = engine::run(root, "src/versions.py", &["snapshot", plan], Duration::from_secs(120));
    if r.ok { Ok(()) } else { Err(why(&r.err, "Couldn't save the plan first.")) }
}

/// Put a saved version back (the one it's at now is saved first, so this can be undone), and the study page again.
pub fn restore(root: &Path, plan: &str, version: u32) -> Result<String, String> {
    let r = engine::run(root, "src/versions.py", &["restore", plan, &version.to_string()], Duration::from_secs(120));
    if !r.ok {
        return Err(why(&r.err, "Couldn't restore it."));
    }
    engine::rebuild(root)?;
    Ok(r.out.trim().to_string())
}
