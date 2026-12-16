//! Study reminders, sent for Simeon's page (Reminders.swift). The page works out every reminder,
//! when and what it says, and hands the finished list to /reminders whenever it changes; this
//! shows each as a notification when its time comes.
//!
//! Unlike the Mac app's (macOS delivers those with the app shut), these come while the app is
//! open: desktop/README.md. Kept in reminders.json, so a restart doesn't lose them.

use crate::store;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::sync::Mutex;
use std::time::Duration;
use tauri_plugin_notification::NotificationExt;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Item {
    pub id: String,
    /// when, in ms since 1970
    pub at: f64,
    pub title: String,
    pub body: String,
    pub plan: String,
}

static LIST: Mutex<Option<Vec<Item>>> = Mutex::new(None);

fn file() -> std::path::PathBuf {
    store::data_dir().join("reminders.json")
}

fn cut(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

/// The page's list, as it sends it: at most 64.
pub fn items(j: &Value) -> Vec<Item> {
    j.get("list")
        .and_then(|l| l.as_array())
        .map(|a| {
            a.iter()
                .take(64)
                .filter_map(|r| {
                    Some(Item {
                        id: cut(r.get("id")?.as_str()?, 80),
                        at: r.get("at")?.as_f64()?,
                        title: cut(r.get("title")?.as_str()?, 120),
                        body: cut(r.get("body").and_then(|b| b.as_str()).unwrap_or(""), 400),
                        plan: cut(r.get("plan").and_then(|b| b.as_str()).unwrap_or(""), 40),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn load() -> Vec<Item> {
    std::fs::read(file()).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
}

fn save(list: &[Item]) {
    let _ = store::write_atomic(&file(), &serde_json::to_vec(list).unwrap_or_default());
}

/// Everything waiting becomes this list; with `test`, it's shown now and what was waiting stays.
pub fn schedule(app: &tauri::AppHandle, j: &Value, test: bool) -> Result<(), String> {
    let list = items(j);
    if test {
        for i in list.iter().take(3) {
            show(app, i);
        }
        return Ok(());
    }
    let now = chrono::Utc::now().timestamp_millis() as f64;
    let future: Vec<Item> = list.into_iter().filter(|i| i.at > now).collect();
    save(&future);
    *LIST.lock().unwrap() = Some(future);
    Ok(())
}

fn show(app: &tauri::AppHandle, i: &Item) {
    let _ = app.notification().builder().title(&i.title).body(&i.body).show();
}

/// Any still to come: then closing the window leaves Simeon in the tray to send them.
pub fn waiting() -> bool {
    !LIST.lock().unwrap().get_or_insert_with(load).is_empty()
}

/// The clock: every 20 seconds, what's due is shown and forgotten.
pub fn start(app: tauri::AppHandle) {
    std::thread::spawn(move || loop {
        let now = chrono::Utc::now().timestamp_millis() as f64;
        let due: Vec<Item> = {
            let mut g = LIST.lock().unwrap();
            let list = g.get_or_insert_with(load);
            let (due, rest): (Vec<Item>, Vec<Item>) = list.drain(..).partition(|i| i.at <= now);
            *list = rest;
            if !due.is_empty() {
                save(list);
            }
            due
        };
        // one missed by more than an hour (the computer was asleep) isn't worth showing late
        for i in due.iter().filter(|i| now - i.at < 3_600_000.0) {
            show(&app, i);
        }
        std::thread::sleep(Duration::from_secs(20));
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reads_the_list() {
        let l = items(&json!({"list": [{"id": "a", "at": 1.0, "title": "Day 3"}, {"id": "b"}]}));
        assert_eq!(l.len(), 1);
        assert_eq!(l[0].title, "Day 3");
    }
}
