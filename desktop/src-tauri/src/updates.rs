//! Updating itself, without asking, as the Mac app does (Updates.swift): it looks for a newer
//! release when it opens and every 15 minutes, downloads it quietly, and installs it when the
//! student quits, or after 10 minutes in the background with nothing running. Tauri's updater
//! installs only what's signed with the owner's key (the public half is in tauri.conf.json).
//!
//! Releases live on github.com/samueltruscott/getsimeon, beside the Mac's zip and dmg: the Windows
//! installer, its .sig and latest.json (desktop/release_json.py writes it). A copy built from the
//! repo (a debug build) never updates, nor one with SIMEON_NO_UPDATE.
//!
//! Versions: a release tag v2026.10.15.2 is the app version 2026.1015.2 (semver, in order: release_json.py).

use serde::Serialize;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri_plugin_updater::{Update, UpdaterExt};

/// Waiting to be installed: the update and its bytes.
static READY: Mutex<Option<(Update, Vec<u8>)>> = Mutex::new(None);
/// When the window last went to the background (None while it's in front).
static AWAY: Mutex<Option<Instant>> = Mutex::new(None);
static STATUS: Mutex<Status> = Mutex::new(Status { checked: false, newest: None, error: None });

#[derive(Clone, Serialize)]
pub struct Status {
    pub checked: bool,
    /// a newer version, downloaded and waiting
    pub newest: Option<String>,
    pub error: Option<String>,
}

pub fn enabled() -> bool {
    !cfg!(debug_assertions) && std::env::var("SIMEON_NO_UPDATE").is_err() && std::env::var("SIMEON_TEST_COPY").is_err()
}

pub fn status() -> Status {
    STATUS.lock().unwrap().clone()
}

/// Looks, and downloads a newer one if there is: returns its version.
pub async fn check(app: &tauri::AppHandle) -> Result<Option<String>, String> {
    if READY.lock().unwrap().is_some() {
        return Ok(STATUS.lock().unwrap().newest.clone());
    }
    // a stalled connection gives up, so Check for Updates never sits on "Checking…" for ever
    let found = app.updater_builder().timeout(Duration::from_secs(180)).build().map_err(|e| e.to_string())?.check().await.map_err(|e| e.to_string());
    let mut st = STATUS.lock().unwrap().clone();
    st.checked = true;
    let out = match found {
        Ok(Some(u)) => {
            let v = u.version.clone();
            match u.download(|_, _| {}, || {}).await {
                Ok(bytes) => {
                    *READY.lock().unwrap() = Some((u, bytes));
                    st.newest = Some(v.clone());
                    st.error = None;
                    Ok(Some(v))
                }
                Err(e) => {
                    st.error = Some(e.to_string());
                    Err(e.to_string())
                }
            }
        }
        Ok(None) => {
            st.error = None;
            Ok(None)
        }
        Err(e) => {
            st.error = Some(e.clone());
            Err(e)
        }
    };
    *STATUS.lock().unwrap() = st;
    out
}

/// Installs what's waiting, now: the installer takes over and the app closes (Windows reopens it).
pub fn install_now() -> bool {
    let Some((u, bytes)) = READY.lock().unwrap().take() else { return false };
    u.install(bytes).is_ok()
}

pub fn went_away(away: bool) {
    *AWAY.lock().unwrap() = if away { Some(Instant::now()) } else { None };
}

/// The clock: a look at start and every 15 minutes; installed after 10 minutes in the background
/// with no job running.
pub fn start(app: tauri::AppHandle) {
    if !enabled() {
        return;
    }
    tauri::async_runtime::spawn(async move {
        tokio_sleep(Duration::from_secs(20)).await;
        let mut last = Instant::now() - Duration::from_secs(3600);
        loop {
            if last.elapsed() >= Duration::from_secs(15 * 60) {
                let _ = check(&app).await;
                last = Instant::now();
            }
            let quiet = AWAY.lock().unwrap().map(|t| t.elapsed() >= Duration::from_secs(10 * 60)).unwrap_or(false);
            if quiet && !crate::jobs::state().running && READY.lock().unwrap().is_some() {
                install_now();
            }
            tokio_sleep(Duration::from_secs(30)).await;
        }
    });
}

async fn tokio_sleep(d: Duration) {
    let (tx, rx) = std::sync::mpsc::channel::<()>();
    std::thread::spawn(move || {
        std::thread::sleep(d);
        let _ = tx.send(());
    });
    let _ = tauri::async_runtime::spawn_blocking(move || rx.recv()).await;
}

/// A version as the release it is, for the student to read: the updater needs 2026.1028.0 (release_json.py's
/// version(), so releases keep their order), but the release is v2026.10.28, and 2026.1015.2 is v2026.10.15.2.
/// Anything else (a copy built from the repo) is shown as it is.
pub fn shown(v: &str) -> String {
    let p: Vec<&str> = v.split('.').collect();
    match (p.len(), p.first().and_then(|y| y.parse::<u32>().ok()), p.get(1).and_then(|m| m.parse::<u32>().ok()), p.get(2).and_then(|n| n.parse::<u32>().ok())) {
        (3, Some(y), Some(md), Some(n)) if y >= 2000 && (101..=1231).contains(&md) => {
            let day = format!("v{y}.{:02}.{:02}", md / 100, md % 100);
            if n > 0 { format!("{day}.{n}") } else { day }
        }
        _ => v.to_string(),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn shown_as_the_release() {
        assert_eq!(super::shown("2026.1028.0"), "v2026.10.28");
        assert_eq!(super::shown("2026.1015.2"), "v2026.10.15.2");
        assert_eq!(super::shown("2027.103.0"), "v2027.01.03");
        assert_eq!(super::shown("0.1.0"), "0.1.0");
    }
}
