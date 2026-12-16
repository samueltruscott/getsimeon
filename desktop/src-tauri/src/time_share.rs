//! Your time a day, shared with the page (TimeShare in Today.swift; the page's timeShareOut and timeShareTake), so the
//! home screen's sliders and the page's are the same: the newer side wins. hours: none while it's Simeon's guess;
//! own: each plan's minutes a day, 0 when it shares your time (Auto), -1 paused. The rest of Your time rides along, each part
//! only when it's there (so a slider moved here never clears what the page sent): weekend (hours, -1 the same as the week),
//! off (weekdays off, 0 Sunday), away (dates), starts (each plan's "not before", "" none) and aims (pass, good or top).

use crate::store;
use serde_json::{json, Map, Value};

pub fn at() -> f64 {
    store::get("timeShare").and_then(|v| v.get("at").and_then(|a| a.as_f64())).unwrap_or(0.0)
}

/// As the page reads it.
pub fn current() -> Value {
    store::get("timeShare").unwrap_or_else(|| json!({"at": 0.0, "own": {}}))
}

/// What's kept of one: quarter hours, 15 minutes, -1 for paused; anything else left out.
pub fn clean(j: &Value, when: f64) -> Value {
    let mut out = Map::new();
    out.insert("at".into(), json!(when));
    if let Some(h) = j.get("hours").and_then(|v| v.as_f64()) {
        if (0.25..=14.0).contains(&h) {
            out.insert("hours".into(), json!((h * 4.0).round() / 4.0));
        }
    }
    let mut own = Map::new();
    if let Some(o) = j.get("own").and_then(|v| v.as_object()) {
        for (k, v) in o {
            let Some(n) = v.as_f64() else { continue };
            if k.len() > 200 {
                continue;
            }
            if n == -1.0 {
                own.insert(k.clone(), json!(-1));
            } else if (0.0..=240.0).contains(&n) {
                own.insert(k.clone(), json!(((n as i64) / 15) * 15));
            }
        }
    }
    out.insert("own".into(), Value::Object(own));
    if j.get("weekend").is_some() {
        let w = j.get("weekend").and_then(|v| v.as_f64()).filter(|w| (0.25..=14.0).contains(w));
        out.insert("weekend".into(), w.map(|w| json!((w * 4.0).round() / 4.0)).unwrap_or(json!(-1.0)));
    }
    if let Some(a) = j.get("off").and_then(|v| v.as_array()) {
        let mut d: Vec<i64> = a.iter().filter_map(|x| x.as_i64()).filter(|x| (0..=6).contains(x)).collect();
        d.sort();
        d.dedup();
        out.insert("off".into(), json!(d));
    }
    if let Some(a) = j.get("away").and_then(|v| v.as_array()) {
        let mut d: Vec<String> = a.iter().filter_map(|x| x.as_str()).filter(|x| is_day(x)).map(String::from).collect();
        d.sort();
        d.dedup();
        d.truncate(400);
        out.insert("away".into(), json!(d));
    }
    if let Some(o) = j.get("starts").and_then(|v| v.as_object()) {
        let mut m = Map::new();
        for (k, v) in o.iter().take(200) {
            if let Some(d) = v.as_str().filter(|d| d.is_empty() || is_day(d)) {
                if k.chars().count() <= 200 {
                    m.insert(k.clone(), json!(d));
                }
            }
        }
        out.insert("starts".into(), Value::Object(m));
    }
    if let Some(o) = j.get("aims").and_then(|v| v.as_object()) {
        let mut m = Map::new();
        for (k, v) in o.iter().take(200) {
            if let Some(a) = v.as_str().filter(|a| ["pass", "good", "top"].contains(a)) {
                if k.chars().count() <= 200 {
                    m.insert(k.clone(), json!(a));
                }
            }
        }
        out.insert("aims".into(), Value::Object(m));
    }
    Value::Object(out)
}

fn is_day(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10 && b[4] == b'-' && b[7] == b'-' && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
}

const REST: [&str; 5] = ["weekend", "off", "away", "starts", "aims"];

/// The page's (or the home screen's), if newer than what's kept. Returns whether it was taken.
pub fn take(j: &Value) -> bool {
    let Some(when) = j.get("at").and_then(|v| v.as_f64()) else { return false };
    if when <= at() {
        return false;
    }
    store::set("timeShare", clean(j, when));
    true
}

/// Moved on the home screen: now the newest, for the page to take when it's next open.
pub fn set(hours: Option<f64>, own: &Value) -> bool {
    let when = (chrono::Utc::now().timestamp_millis() as f64).max(at() + 1.0);
    let mut j = json!({"at": when, "own": own});
    if let Some(h) = hours {
        j["hours"] = json!(h);
    }
    let c = current();
    for k in REST {
        if let Some(v) = c.get(k) {
            j[k] = v.clone();
        }
    }
    take(&j)
}

/// Changed in Settings → Your time: the whole of it (hours, none while it's Simeon's guess; weekend, none the same as the
/// week; off, away, starts, aims, own), now the newest, for the page to take when it's next open.
pub fn set_all(v: &Value) -> bool {
    let when = (chrono::Utc::now().timestamp_millis() as f64).max(at() + 1.0);
    let mut j = json!({"at": when, "own": v.get("own").cloned().unwrap_or(json!({})),
                       "weekend": v.get("weekend").cloned().unwrap_or(Value::Null)});
    if let Some(h) = v.get("hours").filter(|h| h.is_number()) {
        j["hours"] = h.clone();
    }
    for k in ["off", "away", "starts", "aims"] {
        j[k] = v.get(k).cloned().unwrap_or_else(|| if k == "off" || k == "away" { json!([]) } else { json!({}) });
    }
    take(&j)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kept_in_quarter_hours_and_fifteen_minutes() {
        let c = clean(&json!({"hours": 3.1, "own": {"a": 95, "b": -1, "c": 999, "d": "x"}}), 5.0);
        assert_eq!(c["at"], json!(5.0));
        assert_eq!(c["hours"], json!(3.0));
        assert_eq!(c["own"], json!({"a": 90, "b": -1}));
    }

    #[test]
    fn a_guess_has_no_hours() {
        let c = clean(&json!({"own": {"a": 0}}), 1.0);
        assert!(c.get("hours").is_none());
        assert_eq!(c["own"]["a"], json!(0));
    }

    #[test]
    fn the_rest_of_your_time_is_checked() {
        let c = clean(&json!({"own": {}, "weekend": 5.1, "off": [6, 0, 0, 9, "x"], "away": ["2027-01-03", "2027-01-02", "soon", "2027-01-02"],
                              "starts": {"a": "2027-01-10", "b": "", "c": "later"}, "aims": {"a": "top", "b": "best"}}), 2.0);
        assert_eq!(c["weekend"], json!(5.0));
        assert_eq!(c["off"], json!([0, 6]));
        assert_eq!(c["away"], json!(["2027-01-02", "2027-01-03"]));
        assert_eq!(c["starts"], json!({"a": "2027-01-10", "b": ""}));
        assert_eq!(c["aims"], json!({"a": "top"}));
    }

    #[test]
    fn weekend_none_is_minus_one_and_left_out_when_not_sent() {
        assert_eq!(clean(&json!({"weekend": null}), 1.0)["weekend"], json!(-1.0));
        assert_eq!(clean(&json!({"weekend": 30}), 1.0)["weekend"], json!(-1.0));
        let c = clean(&json!({"hours": 2}), 1.0);
        for k in REST {
            assert!(c.get(k).is_none(), "{k}");
        }
    }
}
