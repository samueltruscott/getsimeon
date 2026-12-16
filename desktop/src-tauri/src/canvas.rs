//! Getting a course from Canvas without the Chrome extension (CanvasExport.swift): the school's
//! Canvas in a window of its own, signed in once (the window keeps its session), running the
//! extension's own mapper.js and JSZip, unchanged, from the Simeon folder's extension/.
//!
//! What the Canvas page may do is one thing: `canvas_message` (capabilities/canvas.json), from
//! this window only. The finished zip lands in Documents\Simeon under the extension's own name, so a
//! build sees exactly what it always saw.

use crate::lang::tr;
use crate::store;
use base64::Engine as _;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::io::Read;
use std::sync::mpsc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;
use tauri::{Emitter, Manager, WebviewUrl, WebviewWindowBuilder};

const LABEL: &str = "canvas";

/// WebView2's flags for every window (tauri.conf.json's main window has the same: windows that
/// share a WebView2 profile must agree). Tauri's own three, and Chromium's slowing of windows
/// that are behind another, minimised or in the background switched off: the export runs in the
/// Canvas window while it's behind Simeon, and was much slower on Windows than on a Mac for it.
pub const BROWSER_ARGS: &str = "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection,CalculateNativeWinOcclusion --disable-background-timer-throttling --disable-renderer-backgrounding --disable-backgrounding-occluded-windows";

/// A course is on its way: the Canvas window is doing the work, and mustn't go.
static EXPORTING: AtomicBool = AtomicBool::new(false);
/// Signed in: from here the window is only where the export runs, so it's kept out of sight.
static SIGNED_IN: AtomicBool = AtomicBool::new(false);
/// Which Canvas window this is (each open() makes a new one): a late check of an older one leaves the new one alone.
static OPENED: AtomicU64 = AtomicU64::new(0);
/// How long Canvas may take to say who you are before its window is shown anyway.
const SHOW_AFTER: Duration = Duration::from_secs(20);
/// How long the school's sign-in may take to send you back to Canvas by itself before it's shown.
const BOUNCE: Duration = Duration::from_secs(3);

pub fn exporting(on: bool) {
    EXPORTING.store(on, Ordering::SeqCst);
    if on {
        log_reset();
    }
}

/// Each step mapper.js reports, with the seconds since the export began, in canvas.log beside
/// the app's settings: when an export is slow, it says which step.
static STARTED: Mutex<Option<std::time::Instant>> = Mutex::new(None);
fn log_reset() {
    *STARTED.lock().unwrap() = Some(std::time::Instant::now());
    let _ = std::fs::write(store::data_dir().join("canvas.log"), "");
}
fn log(line: &str) {
    use std::io::Write;
    let t = STARTED.lock().unwrap().map(|s| s.elapsed().as_secs()).unwrap_or(0);
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(store::data_dir().join("canvas.log")) {
        let _ = writeln!(f, "{:>4}:{:02}  {line}", t / 60, t % 60);
    }
}

/// The Canvas window's own events. Once you're signed in it's where the export runs, so
/// closing it only hides it: the course carries on coming down. If it goes anyway (it can't,
/// short of the app quitting), Simeon says the export stopped rather than waiting for ever.
pub fn window_event(app: &tauri::AppHandle, w: &tauri::Window, e: &tauri::WindowEvent) {
    if w.label() != LABEL {
        return;
    }
    match e {
        tauri::WindowEvent::CloseRequested { api, .. } if SIGNED_IN.load(Ordering::SeqCst) || EXPORTING.load(Ordering::SeqCst) => {
            api.prevent_close();
            let _ = w.hide();
        }
        tauri::WindowEvent::Destroyed => {
            SIGNED_IN.store(false, Ordering::SeqCst);
            if EXPORTING.swap(false, Ordering::SeqCst) {
                log("the Canvas window was closed");
                let _ = app.emit("canvas", json!({"phase": "failed", "text": tr(
                    "The Canvas window was closed, so getting the course stopped. Open Canvas again to start over.",
                    "Canvas-fönstret stängdes, så hämtningen av kursen avbröts. Öppna Canvas igen för att börja om.",
                    "Het Canvas-venster is gesloten, dus het ophalen van de cursus is gestopt. Open Canvas opnieuw om opnieuw te beginnen.")}));
            } else {
                // closed before signing in: the window stops waiting (an Update's "Getting the latest…")
                let _ = app.emit("canvas", json!({"phase": "closed"}));
            }
        }
        _ => {}
    }
}

struct Zip {
    file: String,
    expected: usize,
    parts: HashMap<usize, Vec<u8>>,
}

static ZIP: Mutex<Option<Zip>> = Mutex::new(None);
static ASKS: OnceLock<Mutex<HashMap<u64, mpsc::Sender<Value>>>> = OnceLock::new();

fn asks() -> &'static Mutex<HashMap<u64, mpsc::Sender<Value>>> {
    ASKS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// "canvas.school.edu", from whatever the student typed: an address, with or without https://.
pub fn host_of(typed: &str) -> Option<String> {
    let t = typed.trim().trim_start_matches("https://").trim_start_matches("http://");
    let host = t.split(['/', '?', '#']).next()?.to_lowercase();
    let ok = host.contains('.') && host.len() <= 200 && host.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == ':');
    ok.then_some(host)
}

/// The scripts the window runs on every page of that Canvas (and nowhere else: a school's
/// sign-in page on another address gets nothing).
fn scripts(root: &std::path::Path, host: &str) -> Result<String, String> {
    // the repo's extension/, or where the copy handed out keeps the two (make_distributable.py)
    let read = |a: &str, b: &str| {
        std::fs::read_to_string(root.join(a))
            .or_else(|_| std::fs::read_to_string(root.join(b)))
            .map_err(|_| {
                let f = a.rsplit('/').next().unwrap_or(a);
                tr(&format!("{f} is missing from Simeon's folder."), &format!("{f} saknas i Simeons mapp."), &format!("{f} ontbreekt in de map van Simeon."))
            })
    };
    let jszip = read("extension/lib/jszip.min.js", "local/mac-app/Resources/canvas/jszip.min.js")?;
    let mapper = read("extension/mapper.js", "local/mac-app/Resources/canvas/mapper.js")?;
    let bridge = include_str!("../scripts/canvas-bridge.js");
    Ok(format!(
        "if (location.host === {host}) {{\n{bridge}\n;{jszip}\n;{mapper}\n}}",
        host = serde_json::to_string(host).unwrap()
    ))
}

/// Opens (or brings back) the Canvas window on the school's Canvas.
pub fn open(app: &tauri::AppHandle, typed: &str) -> Result<String, String> {
    let host = host_of(typed).ok_or_else(|| tr("That isn't a Canvas address.", "Det är ingen Canvas-adress.", "Dat is geen Canvas-adres."))?;
    let root = store::simeon_root().ok_or_else(|| tr("Simeon's folder isn't there.", "Simeons mapp finns inte.", "De map van Simeon is er niet."))?;
    // destroyed, not closed: closing is only asked for, and the new window needs its label now
    EXPORTING.store(false, Ordering::SeqCst);
    SIGNED_IN.store(false, Ordering::SeqCst);
    if let Some(w) = app.get_webview_window(LABEL) {
        let _ = w.destroy();
    }
    *ZIP.lock().unwrap() = None;
    let url = format!("https://{host}/").parse().map_err(|e| format!("{e}"))?;
    let gen = OPENED.fetch_add(1, Ordering::SeqCst) + 1;
    let canvas_host = host.clone();
    // Out of sight to begin with: signed in already, the student never sees Canvas flash up and go
    // again (signed_in). It's shown only when Canvas sends them to sign in: to the school's own
    // sign-in page (here), or Canvas's (sign_in_again, when mapper.js says so).
    WebviewWindowBuilder::new(app, LABEL, WebviewUrl::External(url))
        .title(tr("Canvas — sign in, then go back to Simeon", "Canvas — logga in och gå sedan tillbaka till Simeon", "Canvas — log in en ga dan terug naar Simeon"))
        .inner_size(980.0, 760.0)
        .visible(false)
        .additional_browser_args(BROWSER_ARGS)
        .initialization_script(&scripts(&root, &host)?)
        .on_page_load(move |w, load| {
            if SIGNED_IN.load(Ordering::SeqCst) {
                return;
            }
            let off = |u: &tauri::Url| u.host_str().is_some_and(|h| !h.eq_ignore_ascii_case(&canvas_host));
            if matches!(load.event(), tauri::webview::PageLoadEvent::Started) {
                // signed in at the school and sent back to Canvas: out of sight again at once, so the student
                // doesn't watch its dashboard load while the courses are asked for (Canvas's own /login stays)
                if !off(load.url()) && !load.url().path().starts_with("/login") && w.is_visible().unwrap_or(false) {
                    let _ = w.hide();
                    let _ = w.app_handle().emit("canvas", json!({"phase": "opening"}));
                    front(w.app_handle());
                }
                return;
            }
            if !off(load.url()) {
                return;
            }
            // the school's sign-in, which often only bounces straight back to Canvas (Canvas forgets
            // you, the school doesn't): shown only if it's still there a moment later
            let canvas_host = canvas_host.clone();
            std::thread::spawn(move || {
                std::thread::sleep(BOUNCE);
                let still_off = w.url().ok().is_some_and(|u| u.host_str().is_some_and(|h| !h.eq_ignore_ascii_case(&canvas_host)));
                if still_off && !SIGNED_IN.load(Ordering::SeqCst) {
                    show_to_sign_in(w.app_handle());
                }
            });
        })
        .build()
        .map_err(|e| e.to_string())?;
    store::set("canvasHost", json!(host));
    // Canvas slow to answer, or not answering at all: the window comes out rather than Simeon waiting unseen.
    let a = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(SHOW_AFTER);
        if OPENED.load(Ordering::SeqCst) == gen && !SIGNED_IN.load(Ordering::SeqCst) && !EXPORTING.load(Ordering::SeqCst) {
            show_to_sign_in(&a);
        }
    });
    Ok(host)
}

/// The Canvas window on screen, for signing in, and Simeon's own window told so.
fn show_to_sign_in(app: &tauri::AppHandle) {
    if let Some(w) = app.get_webview_window(LABEL) {
        if w.is_visible().unwrap_or(false) {
            return;
        }
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
        let _ = app.emit("canvas", json!({"phase": "signin"}));
    }
}

/// Signed in (Canvas listed the courses): the Canvas window is put out of sight and Simeon
/// comes forward, to pick the course. It's hidden, not closed, because the export runs in it
/// (BROWSER_ARGS keep it running at full speed); it closes itself once the course is saved.
pub fn signed_in(app: &tauri::AppHandle) {
    SIGNED_IN.store(true, Ordering::SeqCst);
    if let Some(w) = app.get_webview_window(LABEL) {
        let _ = w.hide();
    }
    front(app);
}

/// Canvas wants you to sign in (again): the window comes back, if it was put out of sight.
pub fn sign_in_again(app: &tauri::AppHandle) {
    SIGNED_IN.store(false, Ordering::SeqCst);
    show_to_sign_in(app);
}

fn front(app: &tauri::AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.unminimize();
        let _ = w.show();
        let _ = w.set_focus();
    }
}

/// Asks mapper.js something (SIMEON_COURSES, SIMEON_EXPORT) and waits for its answer.
pub fn ask(app: &tauri::AppHandle, msg: Value, wait: Duration) -> Result<Value, String> {
    let w = app.get_webview_window(LABEL).ok_or_else(|| tr("Open Canvas first.", "Öppna Canvas först.", "Open eerst Canvas."))?;
    static N: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
    let id = N.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let (tx, rx) = mpsc::channel();
    asks().lock().unwrap().insert(id, tx);
    let js = format!("window.__simeonAsk && window.__simeonAsk({id}, {})", msg);
    w.eval(&js).map_err(|e| e.to_string())?;
    let r = rx.recv_timeout(wait);
    asks().lock().unwrap().remove(&id);
    r.map_err(|_| tr("Canvas didn't answer. Is it signed in?", "Canvas svarade inte. Är du inloggad?", "Canvas gaf geen antwoord. Ben je ingelogd?"))
}

/// What mapper.js said (its text, and its step or code with their numbers), as a "canvas" event in `phase`.
fn with_phase(body: &Value, phase: &str) -> Value {
    let mut v = json!({"phase": phase});
    for k in ["text", "step", "n", "done", "total", "failed", "size", "name", "code", "status"] {
        if let Some(x) = body.get(k) {
            v[k] = x.clone();
        }
    }
    v
}

/// What the Canvas page said. Only from the Canvas window.
pub fn message(app: &tauri::AppHandle, from: &str, body: Value) -> Result<(), String> {
    if from != LABEL {
        return Err("not the Canvas window".into());
    }
    let kind = body.get("kind").and_then(|k| k.as_str()).unwrap_or("");
    if std::env::var("SIMEON_TEST_CANVAS").is_ok() {
        eprintln!("canvas said: {kind}");
    }
    let say = |v: Value| {
        let _ = app.emit("canvas", v);
    };
    match kind {
        "ready" => say(json!({"phase": "ready"})),
        // mapper.js's step or code goes along with its English text: the window words it (exportSays in app.js)
        "progress" => {
            log(body.get("text").and_then(|t| t.as_str()).unwrap_or(""));
            say(with_phase(&body, "exporting"))
        }
        "error" => {
            EXPORTING.store(false, Ordering::SeqCst);
            log(&format!("failed: {}", body.get("text").and_then(|t| t.as_str()).unwrap_or("")));
            say(with_phase(&body, "failed"))
        }
        "answer" => {
            let id = body.get("id").and_then(|i| i.as_u64()).unwrap_or(0);
            if let Some(tx) = asks().lock().unwrap().get(&id) {
                let _ = tx.send(body.get("data").cloned().unwrap_or(Value::Null));
            }
        }
        "fetchExternal" => {
            let id = body.get("id").and_then(|i| i.as_u64()).unwrap_or(0);
            let url = body.get("url").and_then(|u| u.as_str()).unwrap_or("").to_string();
            let app = app.clone();
            std::thread::spawn(move || {
                let resp = fetch_external(&url);
                if let Some(w) = app.get_webview_window(LABEL) {
                    let _ = w.eval(format!("window.__simeonReply({id}, {resp})"));
                }
            });
        }
        "fetchFile" => {
            let id = body.get("id").and_then(|i| i.as_u64()).unwrap_or(0);
            let url = body.get("url").and_then(|u| u.as_str()).unwrap_or("").to_string();
            let app = app.clone();
            // its own thread: on Windows, reading the window's cookies from a command deadlocks
            std::thread::spawn(move || fetch_file(&app, id, &url));
        }
        "zipStart" => {
            let file = safe_name(body.get("file").and_then(|f| f.as_str()).unwrap_or(""));
            let expected = body.get("chunks").and_then(|c| c.as_u64()).unwrap_or(0) as usize;
            if expected == 0 || expected > 400 {
                return Err("not a zip".into());
            }
            *ZIP.lock().unwrap() = Some(Zip { file, expected, parts: HashMap::new() });
        }
        "zipChunk" => {
            let i = body.get("index").and_then(|c| c.as_u64()).unwrap_or(u64::MAX) as usize;
            let data = body.get("data").and_then(|d| d.as_str()).unwrap_or("");
            let mut g = ZIP.lock().unwrap();
            if let Some(z) = g.as_mut() {
                if i < z.expected {
                    if let Ok(b) = base64::engine::general_purpose::STANDARD.decode(data) {
                        z.parts.insert(i, b);
                    }
                }
            }
        }
        "zipEnd" => {
            EXPORTING.store(false, Ordering::SeqCst);
            log("saving the zip");
            let z = ZIP.lock().unwrap().take();
            match z.filter(|z| z.parts.len() == z.expected) {
                None => say(json!({"phase": "failed", "text": tr("The export arrived incomplete.", "Exporten kom inte fram hel.", "De export kwam onvolledig binnen.")})),
                Some(z) => {
                    let dir = exports_folder();
                    let path = dir.join(&z.file);
                    match save_export(&path, &z.parts, z.expected) {
                        Ok(()) => {
                            say(json!({"phase": "done", "path": path.display().to_string(), "file": z.file, "problems": export_problems(&path)}));
                            // the course is saved: the Canvas window has done its job
                            SIGNED_IN.store(false, Ordering::SeqCst);
                            // off this command's thread: on Windows, windows are changed from the event loop
                            let app = app.clone();
                            std::thread::spawn(move || {
                                if let Some(w) = app.get_webview_window(LABEL) {
                                    let _ = w.destroy();
                                }
                                front(&app);
                            });
                        }
                        Err(e) => say(json!({"phase": "failed", "text": tr(&format!("Could not save the export: {e}"),
                            &format!("Kunde inte spara exporten: {e}"), &format!("Kon de export niet opslaan: {e}"))})),
                    }
                }
            }
        }
        _ => {}
    }
    Ok(())
}

/// The name mapper.js gives the zip, kept to a plain file name in Documents\Simeon.
fn safe_name(raw: &str) -> String {
    let base: String = raw.rsplit(['/', '\\']).next().unwrap_or("").chars().filter(|c| !"<>:\"|?*".contains(*c) && !c.is_control()).collect();
    let base = base.trim().trim_start_matches('.').to_string();
    if base.is_empty() {
        return "Simeon export.zip".into();
    }
    if base.to_lowercase().ends_with(".zip") {
        base
    } else {
        base + ".zip"
    }
}

/// A Canvas file (`/files/<id>/download`), which Canvas sends on to where it's stored (Amazon's S3).
/// The page can't follow it there: Chromium (WebView2) blocks the page from reading another site
/// that doesn't allow it, which the Chrome extension gets round with its host permission and the
/// Mac's WebKit doesn't enforce. So the app fetches it: the window's own Canvas cookies go to the
/// Canvas address only, and the redirects (signed links) are followed without them. The bytes go
/// back to the page in pieces (`__simeonPart`), then `__simeonReply` with the status.
fn fetch_file(app: &tauri::AppHandle, id: u64, url: &str) {
    let Some(w) = app.get_webview_window(LABEL) else { return };
    let reply = |v: Value| {
        let _ = w.eval(format!("window.__simeonReply({id}, {v})"));
    };
    let Ok(start) = tauri::Url::parse(url) else { return reply(json!({"ok": false})) };
    let Some(canvas) = start.host_str().map(String::from) else { return reply(json!({"ok": false})) };
    if start.scheme() != "https" || !start.path().contains("/files/") {
        return reply(json!({"ok": false}));
    }
    let Ok(tls) = native_tls::TlsConnector::new() else { return reply(json!({"ok": false})) };
    let agent = ureq::AgentBuilder::new()
        .tls_connector(std::sync::Arc::new(tls))
        .redirects(0)
        .timeout_connect(Duration::from_secs(30))
        .timeout_read(Duration::from_secs(120))
        .build();
    let mut at = start;
    for _ in 0..8 {
        let mut req = agent.get(at.as_str()).set("User-Agent", "Simeon");
        if at.host_str() == Some(canvas.as_str()) {
            let jar = w.cookies_for_url(at.clone()).unwrap_or_default();
            let cookie = jar.iter().map(|c| format!("{}={}", c.name(), c.value())).collect::<Vec<_>>().join("; ");
            if !cookie.is_empty() {
                req = req.set("Cookie", &cookie);
            }
        }
        let resp = match req.call() {
            Ok(r) => r,
            Err(ureq::Error::Status(code, r)) => {
                let limit = r.header("X-Rate-Limit-Remaining").unwrap_or("").to_string();
                return reply(json!({"ok": true, "status": code, "rateLimit": limit}));
            }
            Err(_) => return reply(json!({"ok": false})),
        };
        if (300..400).contains(&resp.status()) {
            match resp.header("Location").and_then(|l| at.join(l).ok()) {
                Some(next) if next.scheme() == "https" => {
                    at = next;
                    continue;
                }
                _ => return reply(json!({"ok": false})),
            }
        }
        let ctype = resp.header("Content-Type").unwrap_or("").to_string();
        let mut reader = resp.into_reader().take(2 * 1024 * 1024 * 1024);
        let mut buf = vec![0u8; 6 * 1024 * 1024];
        loop {
            // pieces of 6 MB, filled up before they go
            let mut n = 0;
            while n < buf.len() {
                match reader.read(&mut buf[n..]) {
                    Ok(0) => break,
                    Ok(k) => n += k,
                    Err(_) => return reply(json!({"ok": false})),
                }
            }
            if n == 0 {
                break;
            }
            let b64 = base64::engine::general_purpose::STANDARD.encode(&buf[..n]);
            let _ = w.eval(format!("window.__simeonPart({id}, \"{b64}\")"));
            if n < buf.len() {
                break;
            }
        }
        return reply(json!({"ok": true, "status": 200, "contentType": ctype}));
    }
    reply(json!({"ok": false}))
}

/// A file hosted off Canvas, fetched with no cookies, as the extension's service worker does.
fn fetch_external(url: &str) -> String {
    let fail = r#"{"ok":false}"#.to_string();
    if !url.starts_with("https://") && !url.starts_with("http://") {
        return fail;
    }
    let Ok(tls) = native_tls::TlsConnector::new() else { return fail };
    let agent = ureq::AgentBuilder::new().tls_connector(std::sync::Arc::new(tls)).timeout(Duration::from_secs(60)).build();
    let Ok(resp) = agent.get(url).call() else { return fail };
    let ctype = resp.header("Content-Type").unwrap_or("").to_string();
    let mut buf = Vec::new();
    if std::io::Read::read_to_end(&mut std::io::Read::take(resp.into_reader(), 40 * 1024 * 1024 + 1), &mut buf).is_err() || buf.len() > 40 * 1024 * 1024 {
        return fail;
    }
    json!({"ok": true, "base64": base64::engine::general_purpose::STANDARD.encode(buf), "contentType": ctype}).to_string()
}

/// The zip's parts, joined and saved over the course's older export by a write to a temporary file and a rename:
/// an interrupted save (the app closed, the disk full, the PC asleep) leaves the old export as it was, not a broken one.
/// What didn't come out of Canvas (mapper.js's export_problems, in the course.json at the top of the export's one
/// folder), or null for a whole export: the window says so, so a plan isn't built on half a course unsaid (D-2).
/// Read from the saved zip, so it's there whichever of mapper.js's messages came first.
pub fn export_problems(zip: &std::path::Path) -> Value {
    let read = || -> Option<Value> {
        let mut a = zip::ZipArchive::new(std::fs::File::open(zip).ok()?).ok()?;
        let name = a.file_names().find(|n| n.ends_with("course.json") && n.trim_end_matches("course.json").matches('/').count() <= 1)?.to_string();
        let mut f = a.by_name(&name).ok()?;
        let mut text = String::new();
        std::io::Read::read_to_string(&mut f, &mut text).ok()?;
        let v: Value = serde_json::from_str(&text).ok()?;
        v.get("export_problems").filter(|p| p.is_object()).cloned()
    };
    read().unwrap_or(Value::Null)
}

fn save_export(path: &std::path::Path, parts: &HashMap<usize, Vec<u8>>, expected: usize) -> std::io::Result<()> {
    let mut all = Vec::new();
    for i in 0..expected {
        all.extend_from_slice(parts.get(&i).ok_or_else(|| std::io::Error::other("a part of the export is missing"))?);
    }
    store::write_atomic(path, &all)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_partial_export_says_what_is_missing() {
        use std::io::Write;
        let dir = std::env::temp_dir().join(format!("simeon-problems-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let zip_with = |name: &str, course: &str| {
            let p = dir.join(name);
            let mut w = zip::ZipWriter::new(std::fs::File::create(&p).unwrap());
            let o = zip::write::SimpleFileOptions::default();
            w.start_file("Simeon - BE999/Files/Week 1/course.json", o).unwrap();
            w.write_all(b"not the one").unwrap();
            w.start_file("Simeon - BE999/course.json", o).unwrap();
            w.write_all(course.as_bytes()).unwrap();
            w.finish().unwrap();
            p
        };
        let part = zip_with("part.zip", r#"{"name": "x", "export_problems": {"summary": "Part of the course is missing", "files_failed": 3}}"#);
        assert_eq!(export_problems(&part)["files_failed"], 3);
        let whole = zip_with("whole.zip", r#"{"name": "x"}"#);
        assert!(export_problems(&whole).is_null());
        assert!(export_problems(&dir.join("none.zip")).is_null());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn an_export_replaces_the_old_one_whole() {
        let dir = std::env::temp_dir().join(format!("simeon-canvas-{}", std::process::id()));
        let path = dir.join("Simeon - BE1.zip");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(&path, b"old export").unwrap();
        // a part missing: the old export is left as it was (fs::write would have emptied it first)
        let mut parts = HashMap::new();
        parts.insert(0usize, b"new ".to_vec());
        assert!(save_export(&path, &parts, 2).is_err());
        assert_eq!(std::fs::read(&path).unwrap(), b"old export");
        parts.insert(1usize, b"export".to_vec());
        save_export(&path, &parts, 2).unwrap();
        assert_eq!(std::fs::read(&path).unwrap(), b"new export");
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1, "no temporary file left behind");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn addresses() {
        assert_eq!(host_of("https://canvas.school.edu/courses/12").as_deref(), Some("canvas.school.edu"));
        assert_eq!(host_of("school.instructure.com").as_deref(), Some("school.instructure.com"));
        assert_eq!(host_of("not an address"), None);
    }

    #[test]
    fn names() {
        assert_eq!(safe_name("Simeon - BE302.zip"), "Simeon - BE302.zip");
        assert_eq!(safe_name("../../evil"), "evil.zip");
        assert_eq!(safe_name(""), "Simeon export.zip");
        assert_eq!(safe_name("a:b?.zip"), "ab.zip");
    }
}

/// Where courses got from Canvas are kept: Documents\Simeon, so the student has them for later (to build again, or
/// update), and Downloads doesn't fill up. One per course, under the Chrome extension's name ("Simeon - <course>.zip"):
/// getting a course again replaces its older export (CanvasExporter.folder on a Mac).
pub fn exports_folder() -> std::path::PathBuf {
    dirs::document_dir().unwrap_or_else(|| store::home().join("Documents")).join("Simeon")
}
