//! This exam season, kept by the app too (SeasonShare in Today.swift; the page's seasonShareOut and seasonShareTake), so it
//! can be set up on the home screen: the exams written down and the plans finished by hand, as the page's S.season, with when
//! it last changed (ms). The newer side wins. What the app sends can also carry what was done here to plans: `dates` (a
//! plan's exam moved), `build` (Build pressed for an exam written down: which, when, and the plans there were then) and
//! `bring` (Bring back pressed for a past exam: which, its new date, and whether it starts clean). And `names` (a plan
//! renamed), `hide` (hidden, or shown again) and `gone` (deleted: its folder is in the Bin, and the page forgets its progress).

use crate::store;
use serde_json::{json, Map, Value};

pub fn at() -> f64 {
    store::get("seasonShare").and_then(|v| v.get("at").and_then(|a| a.as_f64())).unwrap_or(0.0)
}

/// As the page reads it.
pub fn current() -> Value {
    store::get("seasonShare").unwrap_or_else(|| json!({"at": 0.0, "exams": [], "done": {}}))
}

fn is_day(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10 && b[4] == b'-' && b[7] == b'-' && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
}

fn cut(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

/// The exams written down: an id and a name each, a date only if it's one; at most 40.
pub fn clean_exams(v: Option<&Value>) -> Vec<Value> {
    let Some(a) = v.and_then(|v| v.as_array()) else { return vec![] };
    a.iter()
        .take(40)
        .filter_map(|e| {
            let id = cut(e.get("id")?.as_str()?, 40);
            let name = cut(e.get("name")?.as_str()?.trim(), 80);
            if id.is_empty() || name.is_empty() {
                return None;
            }
            let date = e.get("date").and_then(|d| d.as_str()).filter(|d| is_day(d)).unwrap_or("");
            let mut o = json!({"id": id, "name": name, "date": date});
            if let Some(w) = e.get("at").and_then(|d| d.as_str()).filter(|d| is_day(d)) {
                o["at"] = json!(w);
            }
            Some(o)
        })
        .collect()
}

/// What's kept of one, each part checked.
pub fn clean(j: &Value, when: f64) -> Value {
    let mut out = Map::new();
    out.insert("at".into(), json!(when));
    out.insert("exams".into(), Value::Array(clean_exams(j.get("exams"))));
    let mut done = Map::new();
    if let Some(o) = j.get("done").and_then(|v| v.as_object()) {
        for (k, v) in o.iter().take(200) {
            let s = v.as_str().map(|s| s.to_string()).unwrap_or_else(|| v.to_string());
            done.insert(cut(k, 80), json!(cut(&s, 40)));
        }
    }
    out.insert("done".into(), Value::Object(done));
    let mut dates = Map::new();
    if let Some(o) = j.get("dates").and_then(|v| v.as_object()) {
        for (k, v) in o.iter().take(60) {
            if let Some(d) = v.as_str().filter(|d| is_day(d)) {
                if k.chars().count() <= 80 {
                    dates.insert(k.clone(), json!(d));
                }
            }
        }
    }
    if !dates.is_empty() {
        out.insert("dates".into(), Value::Object(dates));
    }
    let mut names = Map::new();
    let mut hide = Map::new();
    for (k, v) in j.get("names").and_then(|v| v.as_object()).into_iter().flatten().take(60) {
        let n = cut(v.as_str().unwrap_or("").trim(), 80);
        if !n.is_empty() && k.chars().count() <= 80 {
            names.insert(k.clone(), json!(n));
        }
    }
    for (k, v) in j.get("hide").and_then(|v| v.as_object()).into_iter().flatten().take(60) {
        if v.is_boolean() && k.chars().count() <= 80 {
            hide.insert(k.clone(), v.clone());
        }
    }
    let gone: Vec<Value> = j.get("gone").and_then(|v| v.as_array()).into_iter().flatten().take(60)
        .filter(|v| v.as_str().is_some_and(|s| !s.is_empty() && s.chars().count() <= 80)).cloned().collect();
    if !names.is_empty() {
        out.insert("names".into(), Value::Object(names));
    }
    if !hide.is_empty() {
        out.insert("hide".into(), Value::Object(hide));
    }
    if !gone.is_empty() {
        out.insert("gone".into(), Value::Array(gone));
    }
    if let Some(g) = j.get("bring") {
        if let Some(id) = g.get("id").and_then(|v| v.as_str()).filter(|s| !s.is_empty() && s.chars().count() <= 80) {
            let d = g.get("date").and_then(|v| v.as_str()).filter(|d| is_day(d)).unwrap_or("");
            out.insert("bring".into(), json!({"id": id, "date": d, "clean": g.get("clean").and_then(|v| v.as_bool()).unwrap_or(true)}));
        }
    }
    if let Some(b) = j.get("build") {
        if let (Some(id), Some(bat)) = (b.get("id").and_then(|v| v.as_str()).filter(|s| !s.is_empty()), b.get("at").and_then(|v| v.as_str())) {
            let had: Vec<Value> = b.get("had").and_then(|v| v.as_array()).map(|a| a.iter().take(300).filter_map(|x| x.as_str().map(|s| json!(cut(s, 80)))).collect()).unwrap_or_default();
            out.insert("build".into(), json!({"id": cut(id, 40), "at": cut(bat, 40), "had": had}));
        }
    }
    Value::Object(out)
}

/// The page's (or the home screen's), if newer than what's kept. Returns whether it was taken.
pub fn take(j: &Value) -> bool {
    let Some(when) = j.get("at").and_then(|v| v.as_f64()) else { return false };
    if when <= at() {
        return false;
    }
    store::set("seasonShare", clean(j, when));
    true
}

/// The season in the app's copy of the progress (backups), the page's own list as last backed up: `at` in ms.
fn backed_up() -> Option<(f64, Value, Value)> {
    let b = crate::backups::load("simeon_v1")?;
    let s = b.get("state")?.get("season")?;
    let when = s.get("at").and_then(|v| v.as_str()).and_then(|t| chrono::DateTime::parse_from_rfc3339(t).ok()).map(|d| d.timestamp_millis() as f64).unwrap_or(0.0);
    Some((when, Value::Array(clean_exams(s.get("exams"))), s.get("done").cloned().unwrap_or(json!({}))))
}

/// The freshest list there is to change: this app's, or the page's as last backed up if that's newer.
pub fn base() -> (f64, Value, Value) {
    let c = current();
    let mine = (at(), Value::Array(clean_exams(c.get("exams"))), c.get("done").cloned().unwrap_or(json!({})));
    match backed_up() {
        Some(b) if b.0 > mine.0 => b,
        _ => mine,
    }
}

/// Changed on the home screen: now the newest, for the page to take when it's next open. `exams` is the whole new list
/// (none: as it is), `dates` a plan's exam moved here, `build` Build pressed for an exam written down, `bring` Bring back
/// pressed for a past exam, `finished` plans finished here (added to `done`), `plans` what was done to plans themselves
/// ({names, hide, gone}, added to what the page hasn't taken yet). `page_at` is the
/// summary's seasonAt: what was done here and not yet taken by the page stays; once taken it goes, so an old date never
/// comes back over one changed on the page since.
pub fn set(exams: Option<Value>, moved: &Value, build: Option<Value>, bring: Option<Value>, finished: &Value, plans: &Value, page_at: f64) -> bool {
    let (b_at, b_exams, mut b_done) = base();
    if let (Some(d), Some(f)) = (b_done.as_object_mut(), finished.as_object()) {
        for (k, v) in f {
            d.insert(k.clone(), v.clone());
        }
    }
    let now = at();
    let pending = now > page_at && b_at <= now;
    let c = current();
    let mut dates = if pending { c.get("dates").and_then(|v| v.as_object()).cloned().unwrap_or_default() } else { Map::new() };
    if let Some(o) = moved.as_object() {
        for (k, v) in o {
            dates.insert(k.clone(), v.clone());
        }
    }
    let when = (chrono::Utc::now().timestamp_millis() as f64).max(b_at + 1.0).max(now + 1.0).max(page_at + 1.0);
    let mut j = json!({"at": when, "exams": exams.unwrap_or(b_exams), "done": b_done, "dates": Value::Object(dates)});
    for k in ["names", "hide"] {
        let mut m = if pending { c.get(k).and_then(|v| v.as_object()).cloned().unwrap_or_default() } else { Map::new() };
        m.extend(plans.get(k).and_then(|v| v.as_object()).cloned().unwrap_or_default());
        j[k] = Value::Object(m);
    }
    let mut gone = if pending { c.get("gone").and_then(|v| v.as_array()).cloned().unwrap_or_default() } else { vec![] };
    for id in plans.get("gone").and_then(|v| v.as_array()).into_iter().flatten() {
        if !gone.contains(id) {
            gone.push(id.clone());
        }
    }
    j["gone"] = Value::Array(gone);
    if let Some(b) = build {
        j["build"] = b;
    } else if pending {
        if let Some(old) = c.get("build") {
            j["build"] = old.clone();
        }
    }
    if let Some(g) = bring {
        j["bring"] = g;
    } else if pending {
        if let Some(old) = c.get("bring") {
            j["bring"] = old.clone();
        }
    }
    take(&j)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exams_are_checked() {
        let c = clean(&json!({"exams": [{"id": "x1", "name": " Law ", "date": "2027-01-12"}, {"id": "", "name": "No id"}, {"id": "x2", "name": "Tax", "date": "soon"}],
                              "dates": {"be1": "2027-02-01", "be2": "later"}, "done": {"a": "2026-12-01T10:00:00Z"}}), 9.0);
        assert_eq!(c["at"], json!(9.0));
        assert_eq!(c["exams"], json!([{"id": "x1", "name": "Law", "date": "2027-01-12"}, {"id": "x2", "name": "Tax", "date": ""}]));
        assert_eq!(c["dates"], json!({"be1": "2027-02-01"}));
        assert_eq!(c["done"]["a"], json!("2026-12-01T10:00:00Z"));
        assert!(c.get("build").is_none());
    }

    #[test]
    fn a_build_keeps_which_exam_and_the_plans_then() {
        let c = clean(&json!({"exams": [], "build": {"id": "x1", "at": "2026-12-02T09:00:00.000Z", "had": ["a", "b"]}}), 1.0);
        assert_eq!(c["build"], json!({"id": "x1", "at": "2026-12-02T09:00:00.000Z", "had": ["a", "b"]}));
    }

    #[test]
    fn a_bring_back_keeps_which_its_date_and_a_clean_start() {
        let c = clean(&json!({"bring": {"id": "be1", "date": "2027-03-01", "clean": false}}), 1.0);
        assert_eq!(c["bring"], json!({"id": "be1", "date": "2027-03-01", "clean": false}));
        let c = clean(&json!({"bring": {"id": "be1", "date": "March"}}), 1.0);
        assert_eq!(c["bring"], json!({"id": "be1", "date": "", "clean": true}));
        assert!(clean(&json!({"bring": {"id": ""}}), 1.0).get("bring").is_none());
    }

    #[test]
    fn what_was_done_to_plans_is_checked() {
        let c = clean(&json!({"names": {"be1": " Macro II ", "be2": " ", "be3": 4}, "hide": {"be1": true, "be2": "yes", "be3": false}, "gone": ["be4", "", 7]}), 1.0);
        assert_eq!(c["names"], json!({"be1": "Macro II"}));
        assert_eq!(c["hide"], json!({"be1": true, "be3": false}));
        assert_eq!(c["gone"], json!(["be4"]));
        let c = clean(&json!({"names": [], "gone": {}}), 1.0);
        assert!(c.get("names").is_none() && c.get("hide").is_none() && c.get("gone").is_none());
    }

    #[test]
    fn days_are_days() {
        assert!(is_day("2027-01-12"));
        assert!(!is_day("2027-1-12"));
        assert!(!is_day("12/01/2027"));
    }
}
