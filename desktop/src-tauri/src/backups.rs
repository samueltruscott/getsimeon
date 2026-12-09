//! The page's progress, kept on the computer while the app is open (Backups.swift): the latest,
//! and one copy a day for two weeks, in a folder per page named for a person (Progress/Latest.json,
//! Shared plans/, Phone/). Same layout as the Mac app, in the app's own data folder.

use crate::store;
use serde_json::{json, Map, Value};
use std::path::PathBuf;

pub const KEEP_DAYS: i64 = 14;
pub const MAX_SIZE: usize = 12 * 1024 * 1024;
pub const LATEST: &str = "Latest.json";

pub fn dir() -> PathBuf {
    if let Ok(d) = std::env::var("SIMEON_BACKUP_DIR") {
        return PathBuf::from(d);
    }
    store::data_dir().join("Backups")
}

pub fn valid(key: &str) -> bool {
    !key.is_empty() && key.len() <= 40 && key.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
}

/// Keys the page used before, and the key each is now; and a test copy's own (desktop/try-on-mac.sh),
/// which this app, with a folder of its own, keeps as the progress.
pub fn canonical(key: &str) -> &str {
    if key == "be502_trainer_v1" || key == "simeon_test_v1" {
        "simeon_v1"
    } else {
        key
    }
}

pub fn folder_name(key: &str) -> String {
    match canonical(key) {
        "simeon_v1" => "Progress".into(),
        "simeon_shared_v1" => "Shared plans".into(),
        "simeon_phone_v1" => "Phone".into(),
        k => k.into(),
    }
}

fn folder(key: &str) -> PathBuf {
    dir().join(folder_name(key))
}

/// The page's whole saved state (a JSON object), as the latest and as today's copy.
pub fn save(key: &str, state: &Map<String, Value>) -> Result<(), String> {
    if !valid(key) {
        return Err("bad key".into());
    }
    let data = serde_json::to_vec(state).map_err(|e| e.to_string())?;
    if data.len() > MAX_SIZE {
        return Err("too big".into());
    }
    // one save at a time (two tabs, quick saves): the latest copy is the last one sent, never an older one after it
    static SAVING: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _one = SAVING.lock().unwrap_or_else(|e| e.into_inner());
    let days = folder(key);
    std::fs::create_dir_all(&days).map_err(|e| e.to_string())?;
    store::write_atomic(&days.join(LATEST), &data).map_err(|e| e.to_string())?;
    let today = store::today_iso();
    store::write_atomic(&days.join(format!("{today}.json")), &data).map_err(|e| e.to_string())?;
    // the daily copies older than two weeks go
    let cutoff = (chrono::Local::now() - chrono::Duration::days(KEEP_DAYS)).format("%Y-%m-%d").to_string() + ".json";
    if let Ok(rd) = std::fs::read_dir(&days) {
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if n.ends_with(".json") && n != LATEST && n < cutoff {
                let _ = std::fs::remove_file(e.path());
            }
        }
    }
    Ok(())
}

/// The latest backup of a page, when it was made, and the days there's a copy of.
pub fn load(key: &str) -> Option<Value> {
    if !valid(key) {
        return None;
    }
    let f = folder(key).join(LATEST);
    let data = std::fs::read(&f).ok()?;
    let state: Value = serde_json::from_slice(&data).ok()?;
    let at: chrono::DateTime<chrono::Utc> = std::fs::metadata(&f).ok()?.modified().ok()?.into();
    Some(json!({"ok": true, "at": at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true), "state": state, "days": days(key)}))
}

/// The copy kept for one day (yyyy-mm-dd), as `load` gives the latest: for Put a day back.
pub fn load_day(key: &str, day: &str) -> Option<Value> {
    if !valid(key) || !is_day(day) {
        return None;
    }
    let f = folder(key).join(format!("{day}.json"));
    let state: Value = serde_json::from_slice(&std::fs::read(&f).ok()?).ok()?;
    let at: chrono::DateTime<chrono::Utc> = std::fs::metadata(&f).ok()?.modified().ok()?.into();
    Some(json!({"ok": true, "at": at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true), "state": state, "day": day}))
}

fn is_day(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10 && b[4] == b'-' && b[7] == b'-' && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
}

/// Put a day back, in Settings (RestoreAsk in Today.swift): the day asked for here, which the study page puts back the next
/// time it's open (GET /backup/ask; merged there, anything newer kept, as its own Restore…), then says done (POST /backup/asked).
pub fn ask() -> Option<Value> {
    store::get("restoreAsk").filter(|v| v.is_object())
}

pub fn ask_for(day: &str) -> bool {
    if !is_day(day) {
        return false;
    }
    store::set("restoreAsk", json!({"day": day, "at": chrono::Utc::now().timestamp_millis() as f64}));
    true
}

pub fn ask_cancel() {
    store::set("restoreAsk", Value::Null);
}

/// The page did it (or the day had no copy): the ask goes, only if it's still the one the page did.
pub fn asked(j: &Value) -> bool {
    let Some(c) = ask() else { return false };
    let (Some(a), Some(mine)) = (j.get("at").and_then(|v| v.as_f64()), c.get("at").and_then(|v| v.as_f64())) else { return false };
    if a != mine {
        return false;
    }
    store::set("restoreAsk", Value::Null);
    store::set("restoreDone", json!({"day": c.get("day").cloned().unwrap_or(json!("")), "ok": j.get("ok").and_then(|v| v.as_bool()).unwrap_or(false),
                                     "when": chrono::Utc::now().timestamp_millis() as f64}));
    true
}

pub fn days(key: &str) -> Vec<String> {
    let mut out: Vec<String> = std::fs::read_dir(folder(key))
        .map(|rd| {
            rd.flatten()
                .map(|e| e.file_name().to_string_lossy().to_string())
                .filter(|n| n.ends_with(".json") && n != LATEST)
                .map(|n| n.trim_end_matches(".json").to_string())
                .collect()
        })
        .unwrap_or_default();
    out.sort_by(|a, b| b.cmp(a));
    out
}

/// Where every plan is today, as the page worked it out (sent with each backup): today.json,
/// beside the backups, for the home screen.
pub fn today_file() -> PathBuf {
    store::data_dir().join("today.json")
}

pub fn save_today(v: &Value) {
    let ok = v.get("date").and_then(|d| d.as_str()).is_some() && v.get("plans").and_then(|p| p.as_array()).is_some();
    if ok {
        let _ = store::write_atomic(&today_file(), &serde_json::to_vec(v).unwrap_or_default());
    }
}

pub fn load_today() -> Value {
    std::fs::read(today_file()).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or(Value::Null)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_a_backup() {
        let tmp = std::env::temp_dir().join(format!("simeon-bk-{}", std::process::id()));
        std::env::set_var("SIMEON_BACKUP_DIR", &tmp);
        let mut m = Map::new();
        m.insert("x".into(), json!(1));
        save("be502_trainer_v1", &m).unwrap();
        assert!(tmp.join("Progress").join(LATEST).is_file());
        let got = load("simeon_v1").unwrap();
        assert_eq!(got["state"]["x"], 1);
        assert_eq!(got["days"].as_array().unwrap().len(), 1);
        assert!(save("Bad Key", &m).is_err());
        let day = store::today_iso();
        assert_eq!(load_day("simeon_v1", &day).unwrap()["state"]["x"], 1);
        assert!(load_day("simeon_v1", "2001-01-01").is_none());
        assert!(load_day("simeon_v1", "../Latest").is_none());
        let _ = std::fs::remove_dir_all(tmp);
    }
}
