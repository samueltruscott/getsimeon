//! miniSimeon, on the side of your screen (EdgeTab.swift in the Mac app): a small tab on the screen's edge, over
//! every app, with Simeon in it, that opens into today. Its window is `minisimeon` (ui/minisimeon.html): clear,
//! undecorated, always on top, out of the taskbar, never taking the keyboard until it's opened, on every virtual
//! desktop. What doesn't draw is ui/minisimeon-logic.js (tested by desktop/tests/test_minisimeon.js); this is
//! only what needs the computer: the window, the screens' work areas, and the settings it keeps.
//!
//! The open is smooth because the window never animates: it grows at once, clear, to the card's size, and only the
//! shape inside it springs; shut, it goes back to the tab's size, so it never covers clicks meant for the app behind.
//! Coordinates to and from the window are a monitor's work area (clear of the taskbar), from its top left, in that
//! monitor's logical pixels: what the window's CSS pixels are there.

use crate::store;
use serde_json::{json, Value};
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, Manager, Monitor, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

pub const LABEL: &str = "minisimeon";

pub fn on() -> bool {
    store::get_bool("edgeOn")
}

/// Whether `value` may be kept as `key`, for a miniSimeon setting (None: not one of them). As
/// minisimeon-logic.js's `valid`, which the window keeps to.
pub fn valid(key: &str, value: &Value) -> Option<bool> {
    let one_of = |xs: &[&str]| value.as_str().map(|s| xs.contains(&s)).unwrap_or(false);
    let between = |lo: f64, hi: f64| value.as_f64().map(|f| (lo..=hi).contains(&f)).unwrap_or(false);
    Some(match key {
        "edgeOn" | "edgeDot" | "edgeHover" | "edgeHello" | "edgeGoal" | "edgePlans" | "edgeOnlyLeft" | "edgeCountdown"
        | "edgeBars" | "edgeButtons" | "edgeFullScreen" | "edgeNudge" => value.is_boolean(),
        "edgeSide" => one_of(&["left", "right"]),
        "edgeColour" => one_of(&["black", "white", "offwhite", "grey", "auto", "orange", "blue", "green", "purple", "pink", "graphite"]),
        "edgeSize" => one_of(&["s", "m", "l"]),
        "edgeShows" => one_of(&["simeon", "ring", "left", "exam"]),
        "edgeMotion" => one_of(&["bouncy", "smooth"]),
        "edgePlace" => between(0.0, 1.0),
        "edgeOpacity" => between(0.35, 1.0),
        "edgeScreen" | "edgeNudged" => value.as_str().map(|s| s.len() <= 200).unwrap_or(false),
        _ => return None,
    })
}

/// Every setting back to how it came (Put it all back as it came); whether it's on stays as it is.
pub fn reset(app: &AppHandle) {
    for (k, _) in store::all() {
        if k.starts_with("edge") && k != "edgeOn" && k != "edgeNudged" {
            store::set(&k, Value::Null);
        }
    }
    changed(app);
}

/// A setting changed: the window comes or goes, and hears of it.
pub fn changed(app: &AppHandle) {
    sync(app);
    let _ = app.emit_to(LABEL, "mini-settings", json!({}));
    let _ = app.emit_to("main", "mini-settings", json!({}));
}

/// The window there while it's on, and closed (not only hidden) while it's off.
pub fn sync(app: &AppHandle) {
    let have = app.get_webview_window(LABEL);
    if on() && have.is_none() {
        if let Err(e) = make(app) {
            eprintln!("miniSimeon: {e}");
        }
    } else if !on() {
        if let Some(w) = have {
            let _ = w.destroy();
        }
    }
}

fn make(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    let b = WebviewWindowBuilder::new(app, LABEL, WebviewUrl::App("minisimeon.html".into()))
        .title("miniSimeon")
        .transparent(true)
        .decorations(false)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .minimizable(false)
        .maximizable(false)
        .focused(false)
        .focusable(false)
        .visible_on_all_workspaces(true)
        // 1 × 1 and clear until the page puts it where it goes (mini_frame)
        .inner_size(1.0, 1.0)
        .position(0.0, 0.0)
        .additional_browser_args(crate::canvas::BROWSER_ARGS);
    let w = b.build()?;
    #[cfg(windows)]
    win::tool_window(&w);
    Ok(w)
}

// ---------- screens

/// The screen it was left on (its name), or the main one.
fn screen(app: &AppHandle) -> Option<Monitor> {
    let want = store::get_str("edgeScreen");
    let all = app.available_monitors().unwrap_or_default();
    all.iter().find(|m| !want.is_empty() && m.name().map(|n| *n == want).unwrap_or(false)).cloned()
        .or_else(|| app.primary_monitor().ok().flatten())
        .or_else(|| all.into_iter().next())
}

fn area(m: &Monitor) -> Value {
    let s = m.scale_factor();
    let a = m.work_area();
    json!({"name": m.name().cloned().unwrap_or_default(), "w": a.size.width as f64 / s, "h": a.size.height as f64 / s})
}

/// The screen the tab is on: its name and its work area's size.
#[tauri::command]
pub fn mini_screen(app: AppHandle) -> Value {
    screen(&app).map(|m| area(&m)).unwrap_or(json!({"name": "", "w": 1280, "h": 760}))
}

/// The window at `x, y` (from the work area's top left), `w × h`, on the tab's screen, in one move.
#[tauri::command]
pub fn mini_frame(app: AppHandle, x: f64, y: f64, w: f64, h: f64) -> Result<(), String> {
    let win = app.get_webview_window(LABEL).ok_or("no window")?;
    let m = screen(&app).ok_or("no screen")?;
    let s = m.scale_factor();
    let a = m.work_area();
    let (px, py) = (a.position.x + (x * s).round() as i32, a.position.y + (y * s).round() as i32);
    let (pw, ph) = (((w * s).round() as u32).max(1), ((h * s).round() as u32).max(1));
    place(&win, px, py, pw, ph).map_err(|e| e.to_string())
}

fn place(win: &WebviewWindow, x: i32, y: i32, w: u32, h: u32) -> tauri::Result<()> {
    #[cfg(windows)]
    if win::place(win, x, y, w, h) {
        return Ok(());
    }
    win.set_size(tauri::PhysicalSize::new(w, h))?;
    win.set_position(tauri::PhysicalPosition::new(x, y))
}

/// Dragged: the window moved by `dx, dy` (the page's pixels) from where it was when the drag began.
static DRAG_FROM: Mutex<Option<(i32, i32)>> = Mutex::new(None);

#[tauri::command]
pub fn mini_drag(app: AppHandle, dx: f64, dy: f64) -> Result<(), String> {
    let win = app.get_webview_window(LABEL).ok_or("no window")?;
    let s = win.scale_factor().unwrap_or(1.0);
    let mut from = DRAG_FROM.lock().unwrap_or_else(|e| e.into_inner());
    if from.is_none() {
        let p = win.outer_position().map_err(|e| e.to_string())?;
        *from = Some((p.x, p.y));
    }
    let (x, y) = from.unwrap();
    win.set_position(tauri::PhysicalPosition::new(x + (dx * s).round() as i32, y + (dy * s).round() as i32)).map_err(|e| e.to_string())
}

/// Let go after a drag, the tab's middle `tx, ty` in the window: the screen it's over, its work area, and that middle
/// and the window's corner in it, for the page to snap it to the nearer edge.
#[tauri::command]
pub fn mini_drop(app: AppHandle, tx: f64, ty: f64) -> Result<Value, String> {
    *DRAG_FROM.lock().unwrap_or_else(|e| e.into_inner()) = None;
    let win = app.get_webview_window(LABEL).ok_or("no window")?;
    let s = win.scale_factor().unwrap_or(1.0);
    let p = win.outer_position().map_err(|e| e.to_string())?;
    let (cx, cy) = (p.x as f64 + tx * s, p.y as f64 + ty * s);
    let all = app.available_monitors().unwrap_or_default();
    let inside = |m: &Monitor| {
        let (o, z) = (m.position(), m.size());
        cx >= o.x as f64 && cy >= o.y as f64 && cx < o.x as f64 + z.width as f64 && cy < o.y as f64 + z.height as f64
    };
    let m = all.iter().find(|m| inside(m)).cloned().or_else(|| screen(&app)).ok_or("no screen")?;
    let ms = m.scale_factor();
    let a = m.work_area();
    let mut out = area(&m);
    out["x"] = json!((cx - a.position.x as f64) / ms);
    out["y"] = json!((cy - a.position.y as f64) / ms);
    out["wx"] = json!((p.x - a.position.x) as f64 / ms);
    out["wy"] = json!((p.y - a.position.y) as f64 / ms);
    Ok(out)
}

// ---------- what it shows

/// Everything the window draws from: today.json, its settings, the look shared with the page, the student's name.
#[tauri::command]
pub fn mini_state() -> Value {
    let settings: serde_json::Map<String, Value> = store::all().into_iter().filter(|(k, _)| k.starts_with("edge")).collect();
    json!({
        "today": crate::backups::load_today(),
        "settings": settings,
        "lang": crate::lang::code(),
        "prefs": crate::prefs::current(),
        "name": store::get_str("profileName"),
        "platform": std::env::consts::OS,
    })
}

/// What the tab keeps itself: where it was left, the day it peeked, and Hide miniSimeon.
#[tauri::command]
pub fn mini_set(app: AppHandle, key: String, value: Value) -> Result<(), String> {
    let mine = matches!(key.as_str(), "edgeSide" | "edgePlace" | "edgeScreen" | "edgeNudged") || (key == "edgeOn" && value == json!(false));
    if !mine || valid(&key, &value) != Some(true) {
        return Err(format!("not a setting: {key}"));
    }
    store::set(&key, value);
    if key == "edgeOn" || key == "edgeSide" {
        changed(&app);
    } else {
        let _ = app.emit_to("main", "mini-settings", json!({}));
    }
    Ok(())
}

/// Opened: it takes the keyboard (for Escape). Shut, it gives it back to the app that had it (`give_back`), unless
/// it was shut by a click in another app, which has it now.
#[tauri::command]
pub fn mini_focus(app: AppHandle, on: bool, give_back: bool) {
    let Some(w) = app.get_webview_window(LABEL) else { return };
    if on {
        #[cfg(windows)]
        win::remember();
        let _ = w.set_focusable(true);
        let _ = w.set_focus();
    } else {
        let _ = w.set_focusable(false);
        #[cfg(windows)]
        if give_back {
            win::give_back();
        }
        let _ = give_back;
    }
}

/// Simeon's window, from the tab's ⋯; `settings`: at Settings → Appearance, where miniSimeon's settings are.
#[tauri::command]
pub fn mini_main(app: AppHandle, settings: bool) {
    crate::show_main(&app);
    if settings {
        let _ = app.emit_to("main", "mini-open-settings", json!({}));
    }
}

#[tauri::command]
pub fn mini_quit(app: AppHandle) {
    crate::quit(&app);
}

/// Settings' Show me: the tab peeks out, as it does in the afternoon.
#[tauri::command]
pub fn mini_peek(app: AppHandle) {
    let _ = app.emit_to(LABEL, "mini-peek", json!({}));
}

#[tauri::command]
pub fn mini_reset(app: AppHandle) {
    reset(&app);
}

// ---------- over full-screen apps

/// Off over full-screen apps unless chosen: Windows says when one is in front (a game, a video, a slideshow), and the
/// tab steps aside and lets clicks through until it's gone. A Mac keeps a window off full-screen Spaces itself.
pub fn start(app: AppHandle) {
    sync(&app);
    // for screenshots only, as the Mac's ShotHook: SIMEON_SHOT_SCREEN=edge opens the card a moment after launch
    if std::env::var("SIMEON_SHOT_SCREEN").as_deref() == Ok("edge") {
        let h = app.clone();
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(2500));
            let _ = h.emit_to(LABEL, "mini-open", json!({}));
        });
    }
    #[cfg(windows)]
    std::thread::spawn(move || {
        let mut away = false;
        loop {
            std::thread::sleep(std::time::Duration::from_millis(1500));
            let Some(w) = app.get_webview_window(LABEL) else {
                away = false;
                continue;
            };
            let now = !store::get_bool("edgeFullScreen") && win::full_screen_in_front();
            if now != away {
                away = now;
                let _ = w.set_ignore_cursor_events(away);
                let _ = app.emit_to(LABEL, "mini-away", json!({"away": away}));
            }
        }
    });
}

#[cfg(windows)]
mod win {
    use std::sync::atomic::{AtomicIsize, Ordering};
    use windows_sys::Win32::Foundation::HWND;
    use windows_sys::Win32::UI::Shell::{SHQueryUserNotificationState, QUNS_BUSY, QUNS_PRESENTATION_MODE, QUNS_RUNNING_D3D_FULL_SCREEN};
    use windows_sys::Win32::UI::WindowsAndMessaging::{
        GetForegroundWindow, GetWindowLongPtrW, IsWindow, SetForegroundWindow, SetWindowLongPtrW, SetWindowPos, GWL_EXSTYLE,
        SWP_NOACTIVATE, SWP_NOZORDER, WS_EX_APPWINDOW, WS_EX_TOOLWINDOW,
    };

    fn hwnd(w: &tauri::WebviewWindow) -> Option<HWND> {
        w.hwnd().ok().map(|h| h.0 as HWND)
    }

    /// Out of Alt+Tab as well as the taskbar, and so on every virtual desktop.
    pub fn tool_window(w: &tauri::WebviewWindow) {
        if let Some(h) = hwnd(w) {
            unsafe {
                let ex = GetWindowLongPtrW(h, GWL_EXSTYLE);
                SetWindowLongPtrW(h, GWL_EXSTYLE, (ex | WS_EX_TOOLWINDOW as isize) & !(WS_EX_APPWINDOW as isize));
            }
        }
    }

    /// Size and place in one move, so no frame shows it half-way.
    pub fn place(w: &tauri::WebviewWindow, x: i32, y: i32, cx: u32, cy: u32) -> bool {
        match hwnd(w) {
            Some(h) => unsafe { SetWindowPos(h, std::ptr::null_mut(), x, y, cx as i32, cy as i32, SWP_NOZORDER | SWP_NOACTIVATE) != 0 },
            None => false,
        }
    }

    static BEFORE: AtomicIsize = AtomicIsize::new(0);

    pub fn remember() {
        BEFORE.store(unsafe { GetForegroundWindow() } as isize, Ordering::SeqCst);
    }

    pub fn give_back() {
        let h = BEFORE.swap(0, Ordering::SeqCst) as HWND;
        if !h.is_null() && unsafe { IsWindow(h) } != 0 {
            unsafe { SetForegroundWindow(h) };
        }
    }

    pub fn full_screen_in_front() -> bool {
        let mut s = 0;
        (unsafe { SHQueryUserNotificationState(&mut s) }) == 0 && [QUNS_BUSY, QUNS_RUNNING_D3D_FULL_SCREEN, QUNS_PRESENTATION_MODE].contains(&s)
    }
}

#[cfg(test)]
mod same_as_the_page {
    use super::valid;
    use serde_json::json;
    use std::path::PathBuf;

    /// The rules (rows, rings, the peek, where it goes), in node like the home screen's deck.
    #[test]
    fn the_rules() {
        let test = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../tests/test_minisimeon.js");
        let out = std::process::Command::new("node").arg(test).output().expect("node, to run desktop/tests/test_minisimeon.js");
        let said = String::from_utf8_lossy(&out.stdout).to_string() + &String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "{said}");
    }

    /// Every setting the page has is one the core keeps, and what each may be.
    #[test]
    fn every_setting_kept() {
        let js = std::fs::read_to_string(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../ui/minisimeon-logic.js")).unwrap();
        let block = &js[js.find("const DEFAULTS = {").unwrap()..js.find("const KEPT").unwrap()];
        let keys: Vec<&str> = block.split('\n').filter_map(|l| l.trim().split(':').next()).filter(|k| k.starts_with("edge")).collect();
        assert!(keys.len() >= 18, "{keys:?}");
        for k in keys {
            assert!(valid(k, &json!(null)).is_some(), "{k} isn't a setting the core keeps");
        }
        assert_eq!(valid("edgeColour", &json!("black")), Some(true));
        assert_eq!(valid("edgeColour", &json!("teal")), Some(false));
        assert_eq!(valid("edgeOpacity", &json!(0.2)), Some(false));
        assert_eq!(valid("edgePlace", &json!(0.62)), Some(true));
        assert_eq!(valid("edgeOn", &json!("yes")), Some(false));
        assert_eq!(valid("theme", &json!("dark")), None);
    }
}
