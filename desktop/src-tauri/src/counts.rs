//! Anonymous counts (Counts.swift): one bare install total (installed, below), and the rest only if
//! the student says yes: the name of something that happened ("a computer opened Simeon today", "a plan was built") and, with some, a plain
//! category (Claude or Codex, the language, Windows or Mac, roughly how long a build took, why
//! one stopped). Never an ID, a name, a course, a plan or progress. getsimeon.com/api/count keeps
//! only running totals, by day. A copy without RELEASE (the repo's) never sends, nor SIMEON_NO_COUNT.

use chrono::Datelike;
use crate::store;
use serde_json::{json, Map, Value};
use std::time::Duration;

fn url() -> String {
    std::env::var("SIMEON_COUNT_URL").unwrap_or_else(|_| "https://getsimeon.com/api/count".into())
}

/// "yes", "no", or None until asked.
pub fn choice() -> Option<bool> {
    match store::get_str("countsChoice").as_str() {
        "yes" => Some(true),
        "no" => Some(false),
        _ => None,
    }
}

/// This copy's release (RELEASE in its Simeon folder); None in the repo's.
pub fn release() -> Option<String> {
    let root = store::simeon_root()?;
    let t = std::fs::read_to_string(root.join("RELEASE")).ok()?;
    let tag = t.lines().next()?.trim().to_string();
    regex::Regex::new(r"^v\d{4}\.\d{2}\.\d{2}(\.\d+)?$").unwrap().is_match(&tag).then_some(tag)
}

pub fn can_count() -> bool {
    std::env::var("SIMEON_NO_COUNT").is_err() && release().is_some()
}
pub fn should_ask() -> bool {
    can_count() && choice().is_none()
}
fn on() -> bool {
    can_count() && choice() == Some(true)
}

pub fn choose(yes: bool) {
    store::set("countsChoice", json!(if yes { "yes" } else { "no" }));
    let waiting: Vec<Map<String, Value>> = store::get("countsWaiting").and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default();
    store::set("countsWaiting", Value::Null);
    if !yes {
        return;
    }
    opened();
    for mut w in waiting {
        if let Some(Value::String(n)) = w.remove("e") {
            event(&[&n], w);
        }
    }
}

fn platform() -> &'static str {
    if cfg!(windows) {
        "win"
    } else {
        "mac"
    }
}

/// One thing that happened, with its categories. Nothing is sent when it's off.
pub fn event(names: &[&str], attrs: Map<String, Value>) {
    if !on() || names.is_empty() {
        return;
    }
    let mut body = attrs;
    body.insert("e".into(), json!(names));
    send(Value::Object(body));
}

pub fn attrs(pairs: &[(&str, &str)]) -> Map<String, Value> {
    pairs.iter().map(|(k, v)| (k.to_string(), json!(v))).collect()
}

/// At most once a day for this computer (kept here, never sent).
pub fn daily(name: &str) {
    if on() && first_time(name, &store::today_iso()) {
        event(&[name], Map::new());
    }
}

/// Once ever (the walk-through, the first plan). Before the student is asked, it waits here,
/// and goes only on a yes.
pub fn once(name: &str, a: Map<String, Value>) {
    if should_ask() {
        if !first_time(name, "ever") {
            return;
        }
        let mut w: Vec<Value> = store::get("countsWaiting").and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default();
        let mut x = a;
        x.insert("e".into(), json!(name));
        w.push(Value::Object(x));
        store::set("countsWaiting", json!(w));
        return;
    }
    if on() && first_time(name, "ever") {
        event(&[name], a);
    }
}

/// A new install, as the Mac's install command counts it (site/install.sh): one anonymous total with
/// the release, before anything is asked, and nothing else. A Simeon folder set up again isn't counted.
pub fn installed() {
    if let (true, Some(r)) = (std::env::var("SIMEON_NO_COUNT").is_err(), release()) {
        send(json!({"e": "install", "v": r}));
    }
}

/// Simeon opened: once a day, a week and a month, with what to test on; and, the first time a new
/// release opens, that an update went in.
pub fn opened() {
    if !on() {
        return;
    }
    let d = store::today_iso();
    let now = chrono::Local::now();
    let week = format!("{}-W{}", now.format("%G"), now.format("%V"));
    let mut names: Vec<&str> = vec![];
    if first_time("open", &d) {
        names.push("open");
    }
    let band = note_day(&d);
    if first_time("open_week", &week) {
        names.push("open_week");
        if let Some(b) = band {
            event(&["active_week"], attrs(&[("a", crate::assistant::Assistant::chosen().raw()), ("p", platform()), ("d", b)]));
        }
    }
    if first_time("open_month", &d[..7]) {
        names.push("open_month");
    }
    let r = release().unwrap_or_default();
    let seen = store::get("countsRelease").and_then(|v| v.as_str().map(String::from));
    if seen.as_deref() != Some(r.as_str()) {
        if seen.is_some() {
            names.push("update_ok");
        }
        store::set("countsRelease", json!(r));
    }
    if names.is_empty() {
        return;
    }
    let mut a = attrs(&[("a", crate::assistant::Assistant::chosen().raw()), ("l", &crate::lang::code()), ("p", platform()), ("v", &r)]);
    if let Some(os) = os_major() {
        a.insert("os".into(), json!(os));
    }
    event(&names, a);
}

/// The days this computer opened Simeon, kept here (the last 21, never sent). On the first open of a
/// new week, the band for the week just ended: "1", "2-3" or "4-7"; None if it wasn't opened.
fn note_day(d: &str) -> Option<&'static str> {
    let mut days: Vec<String> = store::get("countsDays").and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default();
    if !days.iter().any(|x| x == d) {
        days.push(d.to_string());
    }
    let keep = days.len().saturating_sub(21);
    days.drain(..keep);
    store::set("countsDays", json!(days));
    let today = chrono::Local::now().date_naive();
    let start = today - chrono::Duration::days(today.weekday().num_days_from_monday() as i64 + 7);
    let n = days
        .iter()
        .filter_map(|s| chrono::NaiveDate::parse_from_str(s, "%Y-%m-%d").ok())
        .filter(|x| *x >= start && *x < start + chrono::Duration::days(7))
        .count();
    match n {
        0 => None,
        1 => Some("1"),
        2 | 3 => Some("2-3"),
        _ => Some("4-7"),
    }
}

/// The macOS version (two digits, as the Mac app sends). Windows says only that it's Windows (p).
fn os_major() -> Option<String> {
    #[cfg(target_os = "macos")]
    {
        let o = std::process::Command::new("sw_vers").arg("-productVersion").output().ok()?;
        let v = String::from_utf8_lossy(&o.stdout).trim().split('.').next()?.to_string();
        return (v.len() == 2).then_some(v);
    }
    #[allow(unreachable_code)]
    None
}

/// How long a job took, roughly: never the minutes themselves.
pub fn took(secs: f64) -> &'static str {
    if secs < 900.0 {
        "lt15"
    } else if secs < 1800.0 {
        "15-30"
    } else if secs < 3600.0 {
        "30-60"
    } else {
        "gt60"
    }
}

fn first_time(name: &str, period: &str) -> bool {
    let mut sent: Map<String, Value> = store::get("countsSent").and_then(|v| v.as_object().cloned()).unwrap_or_default();
    if sent.get(name).and_then(|v| v.as_str()) == Some(period) {
        return false;
    }
    sent.insert(name.into(), json!(period));
    store::set("countsSent", Value::Object(sent));
    true
}

/// Fire and forget: a few seconds at most, never retried, no cookies.
fn send(body: Value) {
    std::thread::spawn(move || {
        let Ok(tls) = native_tls::TlsConnector::new() else { return };
        let agent = ureq::AgentBuilder::new().tls_connector(std::sync::Arc::new(tls)).timeout(Duration::from_secs(8)).build();
        let _ = agent.post(&url()).set("Content-Type", "application/json").send_string(&body.to_string());
    });
}
