//! Study reminders' own settings, kept by the app too (RemindShare in Today.swift; the page's remindShareOut and
//! remindShareTake), so they can be set in the app's Settings: on, where they're sent from, the times and days, the pause and
//! what they say, with when they last changed (ms, the page's S.setAt.remind). The newer side's wins. Each plan's own times
//! stay on the page. This app has no page out of sight: a change made here reaches the page when it next opens.

use crate::store;
use serde_json::{json, Map, Value};

pub fn at() -> f64 {
    store::get("remindShare").and_then(|v| v.get("at").and_then(|a| a.as_f64())).unwrap_or(0.0)
}

/// As the page reads it: {at, remind}; at 0 until a page has said how they're set.
pub fn current() -> Value {
    store::get("remindShare").unwrap_or_else(|| json!({"at": 0.0, "remind": {}}))
}

fn is_day(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10 && b[4] == b'-' && b[7] == b'-' && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
}

fn is_time(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 5 && b[2] == b':' && b.iter().enumerate().all(|(i, c)| i == 2 || c.is_ascii_digit())
}

/// What's kept of one: each setting checked, anything else left out.
pub fn clean(r: &Value) -> Value {
    let mut o = Map::new();
    if let Some(v) = r.get("on").and_then(|v| v.as_bool()) {
        o.insert("on".into(), json!(v));
    }
    if let Some(v) = r.get("via").and_then(|v| v.as_str()).filter(|v| ["app", "browser", "both"].contains(v)) {
        o.insert("via".into(), json!(v));
    }
    for k in ["skipDone", "stopAfterExam", "together", "sound"] {
        if let Some(v) = r.get(k).and_then(|v| v.as_bool()) {
            o.insert(k.into(), json!(v));
        }
    }
    if let Some(v) = r.get("pause").and_then(|v| v.as_str()).filter(|v| v.is_empty() || is_day(v)) {
        o.insert("pause".into(), json!(v));
    }
    if let Some(say) = r.get("say").and_then(|v| v.as_object()) {
        let mut s = Map::new();
        for k in ["step", "left", "exam"] {
            if let Some(v) = say.get(k).and_then(|v| v.as_bool()) {
                s.insert(k.into(), json!(v));
            }
        }
        o.insert("say".into(), Value::Object(s));
    }
    if let Some(t) = r.get("times").and_then(|v| v.as_array()) {
        let mut ok: Vec<String> = t.iter().filter_map(|x| x.as_str()).filter(|x| is_time(x)).map(String::from).collect();
        ok.sort();
        ok.dedup();
        ok.truncate(8);
        if !ok.is_empty() {
            o.insert("times".into(), json!(ok));
        }
    }
    if let Some(d) = r.get("days").and_then(|v| v.as_array()) {
        let mut d: Vec<i64> = d.iter().filter_map(|x| x.as_i64()).filter(|x| (0..=6).contains(x)).collect();
        d.sort();
        d.dedup();
        o.insert("days".into(), json!(d));
    }
    if let Some(v) = r.get("repeat").and_then(|v| v.as_str()).filter(|v| ["days", "every"].contains(v)) {
        o.insert("repeat".into(), json!(v));
    }
    if let Some(v) = r.get("every").and_then(|v| v.as_f64()) {
        o.insert("every".into(), json!((v as i64).clamp(1, 30)));
    }
    if let Some(v) = r.get("from").and_then(|v| v.as_str()).filter(|v| is_day(v)) {
        o.insert("from".into(), json!(v));
    }
    Value::Object(o)
}

/// The page's (or Settings'), if newer than what's kept. Returns whether it was taken.
pub fn take(j: &Value) -> bool {
    let Some(when) = j.get("at").and_then(|v| v.as_f64()) else { return false };
    let Some(r) = j.get("remind").filter(|r| r.is_object()) else { return false };
    if when <= at() {
        return false;
    }
    store::set("remindShare", json!({"at": when, "remind": clean(r)}));
    true
}

/// Changed in Settings: now the newest, for the page to take when it's next open.
pub fn set(r: &Value) -> bool {
    let when = (chrono::Utc::now().timestamp_millis() as f64).max(at() + 1.0);
    take(&json!({"at": when, "remind": r}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_setting_is_checked() {
        let c = clean(&json!({"on": true, "via": "phone", "skipDone": false, "sound": "yes", "pause": "2027-01-05",
                              "say": {"step": false, "left": 1}, "times": ["18:00", "7:00", "09:30", "18:00"], "days": [1, 1, 7, 3],
                              "repeat": "weekly", "every": 99, "from": "soon", "other": 1}));
        assert_eq!(c, json!({"on": true, "skipDone": false, "pause": "2027-01-05", "say": {"step": false},
                             "times": ["09:30", "18:00"], "days": [1, 3], "every": 30}));
    }

    #[test]
    fn the_newer_side_wins_and_a_put_back_goes_only_when_its_own_is_done() {
        std::env::set_var("SIMEON_DATA_DIR", std::env::temp_dir().join(format!("simeon-remind-{}", std::process::id())));
        assert!(take(&json!({"at": 5.0e15, "remind": {"on": true}})));
        assert!(!take(&json!({"at": 4.0e15, "remind": {"on": false}})));
        assert_eq!(current()["remind"]["on"], json!(true));
        assert!(!take(&json!({"at": 6.0e15})));
        assert!(crate::backups::ask_for("2027-01-02"));
        let a = crate::backups::ask().unwrap();
        assert!(!crate::backups::asked(&json!({"at": 1.0, "ok": true})));
        assert!(crate::backups::asked(&json!({"at": a["at"], "ok": true})));
        assert!(crate::backups::ask().is_none());
        assert!(!crate::backups::ask_for("soon"));
    }

    #[test]
    fn no_times_keeps_none() {
        assert!(clean(&json!({"times": ["noon"]})).get("times").is_none());
        assert_eq!(clean(&json!({"pause": ""}))["pause"], json!(""));
    }
}
