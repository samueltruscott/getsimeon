//! The bridge between Simeon in the browser and the assistant on this computer (AskServer.swift).
//!
//! The study page is a static file with no server of its own. This listens on 127.0.0.1:8765 only
//! (the page has the port written in), answers only Simeon's own pages (the origins below; the
//! page's custom header forces a CORS preflight, so another site's script can't get past it), and
//! runs the chosen assistant with nothing allowed to touch the machine. Only when asked for by its own
//! address (`ours`: a website whose name is pointed at 127.0.0.1 still sends its own name as Host). Beyond
//! /health (and /import's 410), only for a request with the key the app gave the student's own page
//! (page_key, PageKey.swift), whatever the origin, or none: any website can send the "null" origin a page
//! from disk has, and a browser sends no Origin at all with a plain GET.

use crate::assistant::{self, Assistant};
use crate::lang::tr;
use crate::{backups, desk, engine, imports, prompts, store};
use base64::Engine as _;
use serde_json::{json, Map, Value};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::OnceLock;
use std::time::Duration;
use tauri::{Emitter, Manager};
use tiny_http::{Header, Method, Request, Response, Server};

pub fn port() -> u16 {
    std::env::var("SIMEON_ASK_PORT").ok().and_then(|p| p.parse().ok()).unwrap_or(8765)
}
const ORIGINS: [&str; 3] = ["null", "http://localhost:8731", "http://127.0.0.1:8731"];
/// Asked for by its own address: the Host a request carries is this server's, or there is none (not a
/// browser). A website whose name has been pointed at 127.0.0.1 (DNS rebinding) is the same origin as this
/// server to a browser, so it sends no Origin; but the Host is still its own name. (AskServer.ours)
fn ours(host: Option<&str>, port: u16) -> bool {
    let Some(host) = host else { return true };
    let host = host.to_ascii_lowercase();
    host == format!("127.0.0.1:{port}") || host == format!("localhost:{port}")
}
const MAX_BODY: usize = 16 * 1024 * 1024;
const MAX_DESK: usize = 96 * 1024 * 1024; // a Desk file to keep, as base64: a big set of slides
const TIMEOUT: Duration = Duration::from_secs(120);

static ANSWERED: AtomicU64 = AtomicU64::new(0);
static APP: OnceLock<tauri::AppHandle> = OnceLock::new();
static ERROR: OnceLock<String> = OnceLock::new();

pub fn answered() -> u64 {
    ANSWERED.load(Ordering::Relaxed)
}
/// Why it isn't listening (the port taken, say), or None while it is.
pub fn error() -> Option<String> {
    ERROR.get().cloned()
}

/// The app's old switch for study reminders was off: the page's Remind me to study, now the only one, is told once.
fn take_turn_off_reminders() -> bool {
    let off = store::get("remindersEnabled").and_then(|v| v.as_bool()) == Some(false);
    if off { store::set("remindersEnabled", Value::Null); }
    off
}

fn on(key: &str) -> bool {
    store::get(key).and_then(|v| v.as_bool()).unwrap_or(true)
}

/// An empty folder to ask in, made once: Codex's tightest sandbox still reads, so there's
/// nothing here to read.
pub fn ask_dir() -> PathBuf {
    let d = std::env::temp_dir().join("simeon-ask");
    let _ = std::fs::create_dir_all(&d);
    d
}

pub fn start(app: tauri::AppHandle) {
    let _ = APP.set(app);
    std::thread::spawn(|| {
        let server = match Server::http(("127.0.0.1", port())) {
            Ok(s) => s,
            Err(e) => {
                let _ = ERROR.set(crate::lang::tr(&format!("Could not open port {}: {e}", port()), &format!("Kunde inte öppna port {}: {e}", port()), &format!("Kon poort {} niet openen: {e}", port())));
                return;
            }
        };
        for req in server.incoming_requests() {
            std::thread::spawn(move || handle(req));
        }
    });
}

fn header(req: &Request, name: &'static str) -> Option<String> {
    req.headers().iter().find(|h| h.field.equiv(name)).map(|h| h.value.as_str().to_string())
}

fn reply(req: Request, status: u16, body: Option<Value>, origin: Option<&str>) {
    let data = body.map(|b| serde_json::to_vec(&b).unwrap_or_default()).unwrap_or_default();
    let mut r = Response::from_data(data).with_status_code(status);
    let mut add = |k: &str, v: &str| {
        if let Ok(h) = Header::from_bytes(k.as_bytes(), v.as_bytes()) {
            r.add_header(h);
        }
    };
    add("Content-Type", "application/json; charset=utf-8");
    add("Cache-Control", "no-store");
    if let Some(o) = origin {
        add("Access-Control-Allow-Origin", o);
        add("Access-Control-Allow-Headers", "Content-Type, X-Simeon");
        add("Access-Control-Allow-Methods", "POST, GET, OPTIONS");
        add("Vary", "Origin");
    }
    let _ = req.respond(r);
}

fn handle(mut req: Request) {
    let method = req.method().clone();
    let path = req.url().to_string();
    let origin = header(&req, "Origin");
    // no Origin: not a browser, or a browser's plain GET, which the key below still has to pass
    let allowed = ours(header(&req, "Host").as_deref(), port()) && origin.as_deref().map(|o| ORIGINS.contains(&o)).unwrap_or(true);
    let o = if allowed { origin.clone() } else { None };
    let o = o.as_deref();

    if method == Method::Options {
        return reply(req, if allowed { 204 } else { 403 }, None, o);
    }
    if !allowed {
        return reply(req, 403, Some(json!({"error": tr("Not a Simeon page.", "Inte en Simeon-sida.", "Geen Simeon-pagina.")})), None);
    }
    // Beyond saying it's here and offering a shared plan (which the app asks about first), only the
    // student's own page, with the key the app gave it (page_key): any website can send the "null" origin,
    // and one with no Origin gets no further either.
    let open = (method == Method::Get && path.starts_with("/health")) || (method == Method::Post && path.starts_with("/import"));
    if !open && !page_key_matches(header(&req, "X-Simeon").as_deref()) {
        return reply(req, 403, Some(json!({"error": tr("Not this computer's Simeon page. Open it from the Simeon app.", "Inte den här datorns Simeon-sida. Öppna den från Simeon-appen.", "Niet de Simeon-pagina van deze computer. Open hem vanuit de Simeon-app.")})), o);
    }
    // a Desk file may be bigger than anything else the page sends
    let limit = if method == Method::Post && path.starts_with("/desk/") { MAX_DESK } else { MAX_BODY };
    if req.body_length().unwrap_or(0) > limit {
        return reply(req, 413, Some(json!({"error": tr("That is too much.", "Det är för mycket.", "Dat is te veel.")})), o);
    }
    let mut raw = Vec::new();
    let _ = req.as_reader().take(limit as u64 + 1).read_to_end(&mut raw);
    if raw.len() > limit {
        return reply(req, 413, Some(json!({"error": tr("That is too much.", "Det är för mycket.", "Dat is te veel.")})), o);
    }
    let body: Value = serde_json::from_slice(&raw).unwrap_or(Value::Object(Map::new()));
    let root = store::simeon_root();
    let get = method == Method::Get;
    let post = method == Method::Post;

    if get && path.starts_with("/health") {
        let mine = page_key_matches(header(&req, "X-Simeon").as_deref());
        return reply(req, 200, Some(health(mine, root.as_deref())), o);
    }
    // this exam season, kept here too (season_share): set up on the home screen or on the page, the newer side's wins
    if path.starts_with("/season") {
        if post {
            let taken = crate::season_share::take(&body);
            if taken {
                emit("season", json!({}));
            }
            return reply(req, 200, Some(json!({"ok": true, "taken": taken})), o);
        }
        return reply(req, 200, Some(crate::season_share::current()), o);
    }
    // study reminders' settings, kept here too (remind_share): set in the app's Settings or on the page, the newer winning
    if path.starts_with("/remind") && !path.starts_with("/reminders") {
        if post {
            let taken = crate::remind_share::take(&body);
            if taken {
                emit("remind", json!({}));
            }
            return reply(req, 200, Some(json!({"ok": true, "taken": taken})), o);
        }
        return reply(req, 200, Some(crate::remind_share::current()), o);
    }
    // Put a day back, in Settings: which day the page should put back, and its word that it has
    if path.starts_with("/backup/ask") {
        if post && path.starts_with("/backup/asked") {
            let done = backups::asked(&body);
            if done {
                // its own name: "restore" is a recovery code's plans coming back (the Restore screen)
                emit("restore-asked", json!({}));
            }
            return reply(req, 200, Some(json!({"ok": true, "done": done})), o);
        }
        return reply(req, 200, Some(backups::ask().unwrap_or_else(|| json!({}))), o);
    }
    // your time a day, shared with the page (time_share): the home screen's sliders and the page's, the newer side's wins
    if path.starts_with("/time") {
        if post {
            let taken = crate::time_share::take(&body);
            if taken {
                emit("time", json!({}));
            }
            return reply(req, 200, Some(json!({"ok": true, "taken": taken})), o);
        }
        return reply(req, 200, Some(crate::time_share::current()), o);
    }
    if path.starts_with("/prefs") {
        if post {
            let taken = crate::prefs::take(&body);
            if taken {
                emit("prefs", json!({}));
            }
            return reply(req, 200, Some(json!({"ok": true, "taken": taken})), o);
        }
        return reply(req, 200, Some(crate::prefs::current()), o);
    }
    if get && path.starts_with("/profile") {
        let mut out = json!({"name": store::get_str("profileName").trim()});
        if let Ok(png) = std::fs::read(store::data_dir().join("profile.png")) {
            if png.len() < 600_000 {
                out["photo"] = json!(format!("data:image/png;base64,{}", base64::engine::general_purpose::STANDARD.encode(png)));
            }
        }
        return reply(req, 200, Some(out), o);
    }
    if post && path.starts_with("/delete") {
        let id = body.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
        let ok_id = !id.is_empty() && id.len() <= 60 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-');
        let Some(root) = root.filter(|_| ok_id) else {
            return reply(req, 400, Some(json!({"error": tr("No such plan.", "Den planen finns inte.", "Dat plan bestaat niet.")})), o);
        };
        return match engine::delete_plan(&root, &id) {
            Ok(()) => {
                emit("plans", json!({"deleted": id}));
                reply(req, 200, Some(json!({"ok": true})), o)
            }
            Err(why) => reply(req, 409, Some(json!({"error": why})), o),
        };
    }
    // a shared plan's page (from before October 2026) asking to be added: plans aren't shared any more (Imports.swift)
    if post && path.starts_with("/import") {
        return reply(req, 410, Some(json!({"error": tr("Simeon doesn't add shared plans any more.", "Simeon lägger inte till delade planer längre.", "Simeon voegt geen gedeelde plannen meer toe.")})), o);
    }
    // the student's own plans, kept by their recovery code, on a new computer: nothing is added until the student says yes
    if post && path.starts_with("/restore") {
        return match imports::receive_restore(&body) {
            Some((f, names)) => {
                emit("restore", json!({"file": f.display().to_string(), "names": names}));
                reply(req, 200, Some(json!({"ok": true})), o)
            }
            None => reply(req, 400, Some(json!({"error": tr("No plans came with it.", "Inga planer följde med.", "Er kwamen geen plannen mee.")})), o),
        };
    }
    if path.starts_with("/backup") {
        // always on since November 2026: an old "off" no longer stops them
        if post {
            let key = body.get("key").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let Some(state) = body.get("state").and_then(|v| v.as_object()) else {
                return reply(req, 400, Some(json!({"error": tr("No progress was sent.", "Inga framsteg skickades.", "Er is geen voortgang verstuurd.")})), o);
            };
            return match backups::save(&key, state) {
                Ok(()) => {
                    if backups::canonical(&key) == "simeon_v1" {
                        if let Some(t) = body.get("today") {
                            backups::save_today(t);
                            emit("today", json!({}));
                        }
                    }
                    let at = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
                    store::set("lastBackup", json!(at));
                    reply(req, 200, Some(json!({"ok": true, "at": at})), o)
                }
                Err(e) => reply(req, 400, Some(json!({"error": tr(&format!("That backup couldn't be kept ({e})."), &format!("Den säkerhetskopian kunde inte sparas ({e})."), &format!("Die back-up kon niet worden bewaard ({e})."))})), o),
            };
        }
        if get {
            let q = |k: &str| path.split_once('?').map(|(_, q)| q).unwrap_or("").split('&').find_map(|p| p.split_once('=').filter(|(n, _)| *n == k).map(|(_, v)| v.to_string())).unwrap_or_default();
            let (key, day) = (q("key"), q("day"));
            // a day's copy (Put a day back, in the app's Settings), or the latest
            let got = if day.is_empty() { backups::load(&key) } else { backups::load_day(&key, &day) };
            return match got {
                Some(v) => reply(req, 200, Some(v), o),
                None => reply(req, 404, Some(json!({"none": true})), o),
            };
        }
    }
    // the Desk's files, kept in the plan's folder too (desk.rs); and documents turned into PDFs for it
    if path.starts_with("/desk/") {
        let Some(root) = root.as_deref() else {
            return reply(req, 404, Some(json!({"error": tr("Simeon's folder isn't set.", "Simeons mapp är inte vald.", "De map van Simeon is niet ingesteld.")})), o);
        };
        let b64 = |d: Vec<u8>| base64::engine::general_purpose::STANDARD.encode(d);
        let text = |k: &str| body.get(k).and_then(|v| v.as_str()).unwrap_or("").to_string();
        let query = |k: &str| path.split_once('?').map(|(_, q)| q).unwrap_or("").split('&').find_map(|p| p.split_once('=').filter(|(n, _)| *n == k).map(|(_, v)| v.to_string())).unwrap_or_default();
        if post && path.starts_with("/desk/convert") {
            let Some(data) = desk::bytes(&body, "data") else {
                return reply(req, 400, Some(json!({"error": tr("No document was sent.", "Inget dokument skickades.", "Er is geen document verstuurd.")})), o);
            };
            return match desk::convert(root, &data, &text("ext")) {
                Ok(pdf) => reply(req, 200, Some(json!({"ok": true, "pdf": b64(pdf)})), o),
                Err(e) => reply(req, 400, Some(json!({"error": e})), o),
            };
        }
        if post && path.starts_with("/desk/keep") {
            let Some(pdf) = desk::bytes(&body, "pdf") else {
                return reply(req, 400, Some(json!({"error": tr("No file was sent.", "Ingen fil skickades.", "Er is geen bestand verstuurd.")})), o);
            };
            let original = desk::bytes(&body, "original");
            let original_name = text("originalName");
            let with = original.as_deref().map(|b| (b, original_name.as_str())).filter(|(_, n)| !n.is_empty());
            return match desk::keep(root, &text("plan"), &text("file"), &text("name"), &pdf, with) {
                Ok(()) => reply(req, 200, Some(json!({"ok": true})), o),
                Err(e) => reply(req, 400, Some(json!({"error": e})), o),
            };
        }
        if get && path.starts_with("/desk/file") {
            return match desk::file(root, &query("plan"), &query("file")) {
                Some(pdf) => reply(req, 200, Some(json!({"ok": true, "pdf": b64(pdf)})), o),
                None => reply(req, 404, Some(json!({"none": true})), o),
            };
        }
        if post && path.starts_with("/desk/drop") {
            desk::drop_file(root, &text("plan"), &text("file"));
            return reply(req, 200, Some(json!({"ok": true})), o);
        }
    }
    // study reminders: the page's finished list, to show when each is due (or /test, to show now)
    if post && path.starts_with("/reminders") {
        let Some(app) = APP.get() else { return reply(req, 503, None, o) };
        return match crate::reminders::schedule(app, &body, path.starts_with("/reminders/test")) {
            Ok(()) => reply(req, 200, Some(json!({"ok": true})), o),
            Err(e) => reply(req, 500, Some(json!({"error": e})), o),
        };
    }
    // Fix, beside a question that failed: Settings → Connection's Check everything, run from the page.
    // /fix/act does one check's fix in the app, brought forward at Settings → Connection to watch it.
    if post && path.starts_with("/fix") {
        if path.starts_with("/fix/act") {
            let action = body.get("action").and_then(|v| v.as_str()).unwrap_or("");
            if !["install", "signin", "python", "git", "help"].contains(&action) {
                return reply(req, 400, Some(json!({"error": tr("No such fix.", "Den lösningen finns inte.", "Die oplossing bestaat niet.")})), o);
            }
            if let Some(app) = APP.get() {
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.unminimize();
                    let _ = w.show();
                    let _ = w.set_focus();
                }
            }
            emit("fix-act", json!(action));
            return reply(req, 200, Some(json!({"ok": true})), o);
        }
        let mut list = crate::checks::run_all();
        let who = Assistant::chosen();
        for c in list.iter_mut() {
            let label = match c.get("action").and_then(|a| a.as_str()) {
                Some("install") if who.local() => crate::lang::tr("Set up Ollama", "Installera Ollama", "Ollama instellen"),
                Some("install") => crate::lang::tr("Install and sign in", "Installera och logga in", "Installeren en inloggen"),
                Some("signin") => crate::lang::tr("Sign in", "Logga in", "Inloggen"),
                Some("python") => crate::lang::tr("Set up Python", "Installera Python", "Python instellen"),
                Some("git") => crate::lang::tr("Install Git", "Installera Git", "Git installeren"),
                Some("help") => crate::lang::tr("Help", "Hjälp", "Help"),
                _ => continue,
            };
            c["label"] = json!(label);
        }
        let ok = !list.iter().any(|c| c.get("ok") == Some(&json!(false)));
        return reply(req, 200, Some(json!({"ok": ok, "checks": list})), o);
    }
    let chat = path.starts_with("/chat");
    if !(post && (path.starts_with("/ask") || chat)) {
        return reply(req, 404, Some(json!({"error": tr("No such thing here.", "Det finns inget sådant här.", "Zoiets is hier niet.")})), o);
    }
    if !on("askEnabled") {
        return reply(req, 403, Some(json!({"error": tr("Answering questions is off in the Simeon app's Settings.", "Att svara på frågor är avstängt i Simeon-appens Inställningar.", "Vragen beantwoorden staat uit in de Instellingen van de Simeon-app.")})), o);
    }
    let question = body.get("question").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
    if question.is_empty() {
        let e = if chat { tr("Nothing was asked.", "Ingenting frågades.", "Er is niets gevraagd.") } else { tr("Nothing was highlighted.", "Ingenting markerades.", "Er is niets gemarkeerd.") };
        return reply(req, 400, Some(json!({"error": e})), o);
    }
    // the anonymous counts: which kind of question, at most once a day each
    let kind = body.get("kind").and_then(|k| k.as_str()).unwrap_or("");
    crate::counts::daily(if chat {
        if body.get("learn").is_some() { "f_learn" } else { "f_chat" }
    } else if kind == "grade" {
        if body.get("typed").is_some() { "f_typed" } else { "f_grade" }
    } else if kind == "cheatsheet" {
        "f_cheat"
    } else {
        "f_ask"
    });
    let (status, out) = ask(&body, chat);
    reply(req, status, Some(out), o)
}

/// A picture the page sent, saved in the ask folder for this one question.
fn picture(b64: &str, stem: &str) -> Option<PathBuf> {
    if b64.len() >= 12_000_000 {
        return None;
    }
    let pic = base64::engine::general_purpose::STANDARD.decode(b64).ok()?;
    let ext = if pic.starts_with(&[0x89, 0x50, 0x4E, 0x47]) {
        "png"
    } else if pic.starts_with(&[0xFF, 0xD8, 0xFF]) {
        "jpg"
    } else {
        return None;
    };
    let p = ask_dir().join(format!("{stem}-{}.{ext}", store::uid()));
    std::fs::write(&p, pic).ok()?;
    Some(p)
}

fn ask(body: &Value, chat: bool) -> (u16, Value) {
    let who = Assistant::chosen();
    let kind = body.get("kind").and_then(|v| v.as_str()).unwrap_or("");
    let image = if chat { None } else { body.get("image").and_then(|v| v.as_str()).and_then(|b| picture(b, "page")) };
    let mut pictures: Vec<(String, PathBuf)> = vec![];
    if chat {
        for f in prompts::attachments(body).into_iter().filter(|a| a.kind == "image") {
            if let Some(p) = picture(&f.data, "file") {
                pictures.push((f.name, p));
            }
        }
    }
    let file_name = |p: &Path| p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
    // Reference the course: the passages of the plan's course library that best match, looked up here (no tools, one call)
    let reference = chat && body.get("reference").and_then(|v| v.as_bool()) == Some(true);
    let looked = if reference { store::simeon_root().and_then(|r| crate::library::lookup(body, &r)) } else { None };
    let prompt = if chat {
        let named: Vec<(String, String)> = pictures.iter().map(|(n, p)| (n.clone(), file_name(p))).collect();
        prompts::chat_prompt(body, &named, looked.as_ref().map(|l| l.0.as_str()).unwrap_or(""))
    } else {
        prompts::prompt(body, image.as_deref().map(file_name).as_deref())
    };
    let mut files: Vec<PathBuf> = pictures.iter().map(|(_, p)| p.clone()).collect();
    files.extend(image.clone());
    let forget = |files: &[PathBuf]| files.iter().for_each(|f| drop(std::fs::remove_file(f)));
    let Some(bin) = who.find(false) else {
        forget(&files);
        return (503, json!({"error": format!("{} {}", who.name(), tr("isn't installed on this computer.", "är inte installerat på den här datorn.", "is niet geïnstalleerd op deze computer."))}));
    };
    // a cheat sheet is pages of writing, not a reply: it may take a few minutes
    let limit = if kind == "cheatsheet" { Duration::from_secs(600) } else { TIMEOUT };
    let names: Vec<String> = files.iter().map(|p| file_name(p)).collect();
    let mut answer = run(&bin, who, &prompt, &names, limit);
    // Nothing back, or it wouldn't start: often a copy that was updated or moved since it was found. Found
    // afresh (what Check everything does) and, if that's another copy or it gave nothing, asked once more.
    if let Err(why) = &answer {
        let empty = *why == gave_nothing(who);
        if empty || why.starts_with(&couldnt_start(who, "")) {
            crate::proc::refresh();
            if let Some(again) = who.find(true).filter(|b| empty || *b != bin) {
                answer = run(&again, who, &prompt, &names, limit);
            }
        }
    }
    forget(&files);
    match answer {
        Ok(text) => {
            ANSWERED.fetch_add(1, Ordering::Relaxed);
            if prompts::off_topic(&text) {
                (200, json!({"offTopic": true}))
            } else if let Some((_, sources)) = looked {
                (200, json!({"answer": text, "sources": sources}))
            } else {
                (200, json!({"answer": text}))
            }
        }
        Err(why) => (502, json!({"error": why})),
    }
}

/// One prompt in, the answer out, with no tools and nothing to read (the home chat asks this way too).
pub fn run(bin: &Path, who: Assistant, prompt: &str, pictures: &[String], limit: Duration) -> Result<String, String> {
    let mut c = crate::proc::command_for(bin);
    c.args(who.ask_arguments(pictures))
        .current_dir(ask_dir())
        .env("PATH", crate::proc::path_for(bin))
        // on Ollama, a Codex never signed in: nothing goes to chatgpt.com
        .envs(if who == Assistant::Ollama { vec![("CODEX_HOME", assistant::ollama_codex_home())] } else { vec![] })
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    let mut child = c.spawn().map_err(|e| couldnt_start(who, &e.to_string()))?;
    crate::proc::give(&mut child, prompt);
    let (tx, rx) = std::sync::mpsc::channel();
    let pid = child.id();
    std::thread::spawn(move || {
        let _ = tx.send(child.wait_with_output());
    });
    let out = match rx.recv_timeout(limit) {
        Ok(Ok(o)) => o,
        Ok(Err(e)) => return Err(e.to_string()),
        Err(_) => {
            kill(pid);
            let n = who.name();
            return Err(tr(&format!("{n} took too long."), &format!("{n} tog för lång tid."), &format!("{n} deed er te lang over.")));
        }
    };
    let text = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if !out.status.success() || text.is_empty() {
        let e = String::from_utf8_lossy(&out.stderr).to_string();
        if assistant::signed_out(&format!("{e} {text}")) {
            let n = who.name();
            return Err(tr(
                &format!("{n} isn't signed in. Open the Simeon app and sign in."),
                &format!("{n} är inte inloggat. Öppna Simeon-appen och logga in."),
                &format!("{n} is niet ingelogd. Open de Simeon-app en log in."),
            ));
        }
        return Err(if e.trim().is_empty() { gave_nothing(who) } else { prompts::last_words(&e, 300) });
    }
    Ok(text)
}

/// Nothing back from the assistant: also how ask() knows to find it afresh and ask once more.
fn gave_nothing(who: Assistant) -> String {
    let n = who.name();
    tr(&format!("{n} gave nothing back."), &format!("{n} gav inget svar."), &format!("{n} gaf geen antwoord."))
}

/// It wouldn't start; with no reason, the start of every such message (ask() tries again on one).
fn couldnt_start(who: Assistant, why: &str) -> String {
    let n = who.name();
    tr(&format!("Couldn't start {n}: {why}"), &format!("Kunde inte starta {n}: {why}"), &format!("Kon {n} niet starten: {why}"))
}

pub fn kill(pid: u32) {
    #[cfg(windows)]
    {
        let _ = crate::proc::quiet("taskkill").args(["/PID", &pid.to_string(), "/T", "/F"]).output();
    }
    // and what it started (Python, node), which a signal to the assistant alone can leave running, still writing into
    // the work folder (review F-3; BuildRunner.cancel): every descendant told to stop, then made to, 5 s later
    #[cfg(not(windows))]
    {
        let mut all = descendants(pid);
        all.insert(0, pid);
        let ids: Vec<String> = all.iter().map(|p| p.to_string()).collect();
        let _ = std::process::Command::new("kill").args(&ids).output();
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_secs(5));
            let _ = std::process::Command::new("kill").arg("-9").args(&ids).stderr(std::process::Stdio::null()).output();
        });
    }
}

/// Every process started by this one, and by those, from `ps` (none if it can't say).
#[cfg(not(windows))]
pub fn descendants(pid: u32) -> Vec<u32> {
    let Ok(o) = std::process::Command::new("ps").args(["-A", "-o", "pid=,ppid="]).output() else { return vec![] };
    let pairs: Vec<(u32, u32)> = String::from_utf8_lossy(&o.stdout)
        .lines()
        .filter_map(|l| {
            let mut w = l.split_whitespace();
            Some((w.next()?.parse().ok()?, w.next()?.parse().ok()?))
        })
        .collect();
    let mut out = vec![];
    let mut todo = vec![pid];
    while let Some(p) = todo.pop() {
        for (c, parent) in &pairs {
            if *parent == p && !out.contains(c) {
                out.push(*c);
                todo.push(*c);
            }
        }
    }
    out
}

fn emit(what: &str, v: Value) {
    if let Some(app) = APP.get() {
        let _ = app.emit(what, v);
    }
}

/// The key the app and the student's own study page share (`page-key` in the data folder, which
/// build_app.py writes into the page): made if there isn't one yet.
pub fn page_key() -> String {
    let f = store::data_dir().join("page-key");
    if let Ok(k) = std::fs::read_to_string(&f) {
        let k = k.trim().to_string();
        if k.len() >= 32 && k.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
            return k;
        }
    }
    let mut bytes = [0u8; 32];
    if getrandom::fill(&mut bytes).is_err() {
        return String::new();
    }
    let k = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes);
    let _ = std::fs::create_dir_all(store::data_dir());
    if std::fs::write(&f, &k).is_err() {
        return String::new();
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&f, std::fs::Permissions::from_mode(0o600));
    }
    k
}

/// The one a request carries is the page's own (compared in constant time).
/// What /health says. What only the student's own page may know (where the page is, so the account name, and a one-time
/// flag) only when it sent its key (`mine`): /health answers without one, to any page that sends the "null" origin.
fn health(mine: bool, root: Option<&std::path::Path>) -> Value {
    let ask = on("askEnabled");
    let mut health = json!({
        "ok": true, "answered": answered(), "ask": ask, "chat": ask, "files": ask, "about": ask, "think": ask, "testMe": ask, "cheatsheet": ask, "calendar": ask, "recap": ask, "season": ask,
        // only with a library to look in: this app can't make one (library::any)
        "reference": ask && root.map(crate::library::any).unwrap_or(false),
        // not in this app yet: the page doesn't offer what isn't here (desktop/README.md, Phase 4)
        "reminders": true, "backup": true, "turnOnReminders": false,
        "restore": true, "delete": root.is_some(),
        "profile": true, "prefs": true, "time": true, "seasonShare": true, "remindShare": true, "restoreAsk": backups::ask().is_some(), "app": "desktop", "fix": true,
        "desk": root.is_some(), "deskDocs": desk::DOCUMENTS,
    });
    if mine {
        health["turnOffReminders"] = json!(take_turn_off_reminders());
        // the study page on disk, for a tab opened before it was last written to reload
        health["page"] = json!(page_at(root));
        health["pagePath"] = json!(root.map(|r| r.join("Simeon.html").display().to_string()));
    }
    health
}

fn page_key_matches(sent: Option<&str>) -> bool {
    let k = page_key();
    let Some(sent) = sent else { return false };
    if k.is_empty() || sent.len() != k.len() {
        return false;
    }
    sent.bytes().zip(k.bytes()).fold(0u8, |d, (a, b)| d | (a ^ b)) == 0
}

/// A study page built before it had a key doesn't send it: built again, once.
pub fn page_has_key(root: &std::path::Path) -> bool {
    match std::fs::read_to_string(crate::store::study_page(root)) {
        Ok(html) => html.contains(&page_key()),
        Err(_) => true,
    }
}

#[cfg(test)]
mod key_tests {
    use super::*;

    /// Only the key the app made opens the helper: not none, not "1" (what pages sent before), not a near miss.
    #[test]
    fn only_the_pages_own_key() {
        std::env::set_var("SIMEON_DATA_DIR", std::env::temp_dir().join(format!("simeon-key-{}", std::process::id())));
        let k = page_key();
        assert!(k.len() >= 32, "{k}");
        assert_eq!(page_key(), k, "kept, not made again");
        assert!(page_key_matches(Some(&k)));
        assert!(!page_key_matches(None));
        assert!(!page_key_matches(Some("1")));
        let mut near = k.clone();
        near.pop();
        near.push(if k.ends_with('A') { 'B' } else { 'A' });
        assert!(!page_key_matches(Some(&near)));
    }

    /// /health without the page's key (any website, through the "null" origin) says Simeon is here and what it can do,
    /// never where the page is (the account name) or the one-time reminders flag.
    #[test]
    fn health_keeps_the_path_for_the_page() {
        let root = std::path::Path::new("/Users/someone/Simeon");
        let open = health(false, Some(root));
        assert_eq!(open["ok"], true);
        for k in ["page", "pagePath", "turnOffReminders"] {
            assert!(open.get(k).is_none(), "{k} without the key: {open}");
        }
        let mine = health(true, Some(root));
        assert!(mine["pagePath"].as_str().unwrap().contains("someone"), "{mine}");
        assert!(mine.get("turnOffReminders").is_some());
    }

    /// A website whose name is pointed at 127.0.0.1 still asks for its own name: only this server's address passes.
    #[test]
    fn only_its_own_address() {
        assert!(ours(Some("127.0.0.1:8765"), 8765));
        assert!(ours(Some("LOCALHOST:8765"), 8765));
        assert!(ours(None, 8765), "no Host: not a browser");
        assert!(!ours(Some("evil.example:8765"), 8765));
        assert!(!ours(Some("127.0.0.1.evil.example:8765"), 8765));
        assert!(!ours(Some("127.0.0.1:8775"), 8765));
        assert!(!ours(Some("evil.example"), 8765));
    }
}

/// When the study page on disk was last written, in seconds (None without a Simeon folder or page).
fn page_at(root: Option<&std::path::Path>) -> Option<u64> {
    let m = std::fs::metadata(root?.join("Simeon.html")).ok()?.modified().ok()?;
    m.duration_since(std::time::UNIX_EPOCH).ok().map(|d| d.as_secs())
}
