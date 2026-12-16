//! How Simeon looks and sounds, shared with the page (Prefs in Today.swift): the theme, accent,
//! font, text size, line spacing and voice, with when they changed; the newer side wins.

use crate::store;
use serde_json::{json, Map, Value};

const KEYS: [(&str, &str); 6] =
    [("theme", "appearance"), ("accent", "accent"), ("font", "font"), ("size", "textSize"), ("space", "lineSpacing"), ("voice", "voice")];

fn allowed(page_key: &str) -> &'static [&'static str] {
    match page_key {
        "theme" => &["auto", "light", "dark", "midnight"],
        "accent" => &["orange", "blue", "green", "purple", "pink", "graphite"],
        "font" => &["simeon", "system", "easy", "serif"],
        "size" => &["s", "m", "l", "xl"],
        "space" => &["normal", "relaxed"],
        "voice" => &["kind", "cheeky"],
        _ => &[],
    }
}

pub fn at() -> f64 {
    store::get("prefsAt").and_then(|v| v.as_f64()).unwrap_or(0.0)
}

/// As the page sends and reads them.
pub fn current() -> Value {
    let mut out = Map::new();
    out.insert("at".into(), json!(at()));
    for (page, app) in KEYS {
        let v = store::get_str(app);
        if !v.is_empty() {
            out.insert(page.into(), json!(v));
        }
    }
    Value::Object(out)
}

/// The page's, if they're newer than these. Returns whether they were.
pub fn take(j: &Value) -> bool {
    let Some(when) = j.get("at").and_then(|v| v.as_f64()) else { return false };
    if when <= at() {
        return false;
    }
    for (page, app) in KEYS {
        if let Some(v) = j.get(page).and_then(|v| v.as_str()) {
            if allowed(page).contains(&v) {
                store::set(app, json!(v));
            }
        }
    }
    store::set("prefsAt", json!(when));
    true
}

/// Changed here, in the app's Settings: now the newest, for the page to take.
pub fn set(page_key: &str, value: &str) -> bool {
    let Some((_, app)) = KEYS.iter().find(|(p, _)| *p == page_key) else { return false };
    if !allowed(page_key).contains(&value) {
        return false;
    }
    store::set(app, json!(value));
    store::set("prefsAt", json!(chrono::Utc::now().timestamp_millis() as f64));
    true
}
