//! Simeon's desktop app, for Windows and the Mac: the window (ui/, web pages), and this Rust core
//! for what needs the computer: running Claude Code or Codex, the loopback server the study page
//! talks to, backups, keeping awake. The study page itself (Simeon.html, built by src/build_app.py)
//! is unchanged, and opens in the student's browser as it does from the Mac app.

mod assistant;
mod awake;
mod backups;
mod canvas;
mod checks;
mod counts;
mod desk;
mod engine;
mod imports;
mod install;
mod jobs;
mod lang;
mod library;
mod minisimeon;
mod plans;
mod prefs;
mod season_share;
mod time_share;
mod remind_share;
mod proc;
mod reminders;
mod prompts;
mod server;
mod setup;
mod store;
mod updates;
mod versions;

use assistant::Assistant;
use lang::tr;
use serde_json::{json, Value};
use std::path::PathBuf;
use std::time::Duration;

fn root() -> Result<PathBuf, String> {
    store::simeon_root().ok_or_else(|| tr("Simeon's folder isn't set up.", "Simeons mapp är inte installerad.", "De map van Simeon is niet ingesteld."))
}

/// Everything the window needs to draw itself.
#[tauri::command]
fn app_info() -> Value {
    let root = store::simeon_root();
    let release = root.as_ref().and_then(|r| std::fs::read_to_string(r.join("RELEASE")).ok()).and_then(|t| t.lines().next().map(|l| l.trim().to_string()));
    json!({
        "lang": lang::code(),
        "platform": std::env::consts::OS,
        "root": root.map(|r| r.display().to_string()),
        "release": release,
        "assistant": Assistant::chosen().raw(),
        "serverError": server::error(),
        "answered": server::answered(),
        "name": store::get_str("profileName"),
        "prefs": prefs::current(),
        "settings": store::all(),
        "port": server::port(),
        "counts": {"ask": counts::should_ask(), "on": counts::choice() == Some(true), "can": counts::can_count()},
    })
}

/// Settings → Connection: which assistant, where it is, its version, whether it's signed in.
#[tauri::command]
async fn connection(fresh: bool) -> Value {
    if fresh {
        proc::refresh();
    }
    tauri::async_runtime::spawn_blocking(move || {
        let who = Assistant::chosen();
        let bin = who.find(fresh);
        let version = bin.as_deref().and_then(assistant::version);
        let signed = bin.as_deref().and_then(|b| who.signed_in(b));
        let models: Vec<Value> = who.available_models(bin.as_deref()).into_iter().map(|(id, name, about)| json!({"id": id, "name": name, "about": about})).collect();
        let everyday = match who {
            Assistant::Codex => assistant::codex_everyday(&who.available_models(bin.as_deref())),
            Assistant::Claude => assistant::claude_everyday(&who.available_models(bin.as_deref())),
            _ => String::new(),
        };
        if bin.is_some() && signed == Some(true) {
            counts::once("connected", counts::attrs(&[("a", who.raw())]));
        }
        json!({
            "assistant": who.raw(), "name": who.name(), "account": who.account(), "local": who.local(),
            "roomy": assistant::ollama_roomy(), "chatApp": bin.is_none() && assistant::chat_app(who),
            "path": bin.map(|b| b.display().to_string()), "version": version, "signedIn": signed,
            "installCommand": who.install_command(), "signInHint": who.sign_in_hint(),
            "models": models, "everyday": everyday,
            // Ollama: the honest warning, per model (assistant::ollama_small_warnings)
            "ollamaSmall": if who == Assistant::Ollama { assistant::ollama_small_warnings() } else { Default::default() },
        })
    })
    .await
    // the check itself failed: an answer all the same (no copy found, Recheck there), never "Checking…" for ever
    .unwrap_or_else(|_| {
        let who = Assistant::chosen();
        json!({"assistant": who.raw(), "name": who.name(), "account": who.account(), "local": who.local(), "path": null, "models": [],
               "installCommand": who.install_command(), "signInHint": who.sign_in_hint()})
    })
}

/// Only the settings the window may change, with what each may be.
#[tauri::command]
fn set_setting(app: tauri::AppHandle, key: String, value: Value) -> Result<(), String> {
    let ok = match key.as_str() {
        // miniSimeon, on the side of your screen (minisimeon.rs)
        k if k.starts_with("edge") => minisimeon::valid(k, &value).unwrap_or(false),
        "assistant" => matches!(value.as_str(), Some("claude" | "codex" | "ollama")),
        "language" => matches!(value.as_str(), Some("auto" | "en" | "sv" | "nl")),
        "askEnabled" | "backupsEnabled" | "onboarded" | "remindersEnabled" | "homeChatOn" => value.is_boolean(),
        "profileName" => value.as_str().map(|s| s.chars().count() <= 40).unwrap_or(false),
        "model" | "effort" | "binPath" | "pythonPath" | "simeonRoot" => value.is_string(),
        "lastExport" | "lastExamDate" => value.is_string(),
        // the school picked in Find my school: its name, a tab, its Canvas host
        "canvasSchool" => value.as_str().map(|s| s.chars().count() <= 200 && s.split('\t').count() == 2).unwrap_or(false),
        // the notice before a job (aiTerms in the window): which version of it was understood, and when training was said to be off
        "aiTermsAccepted" | "trainingOffConfirmed.claude" | "trainingOffConfirmed.codex" => value.as_str().map(|s| s.len() == 10 && s.chars().all(|c| c.is_ascii_digit() || c == '-')).unwrap_or(false),
        _ => false,
    };
    if !ok {
        return Err(format!("not a setting: {key}"));
    }
    if key == "simeonRoot" && !value.as_str().map(|p| p.is_empty() || store::is_simeon_root(std::path::Path::new(p))).unwrap_or(false) {
        return Err(tr("That isn't a Simeon folder.", "Det är inte en Simeon-mapp.", "Dat is geen Simeon-map."));
    }
    if key == "onboarded" && value == json!(true) {
        counts::once("onboarded", serde_json::Map::new());
    }
    let mini = key.starts_with("edge");
    store::set(&key, value);
    if mini {
        minisimeon::changed(&app);
    }
    Ok(())
}

/// Yes or no to the anonymous counts (asked once on the home screen; Settings after that).
#[tauri::command]
fn counts_choose(yes: bool) {
    counts::choose(yes)
}

/// Your time a day, as the home screen's sliders show it (time_share): what was moved here, newer than the page's summary or not.
#[tauri::command]
fn time_share() -> serde_json::Value {
    time_share::current()
}

/// This exam season as set up on the home screen (season_share): newer than the page's summary or not.
#[tauri::command]
fn season_share() -> serde_json::Value {
    season_share::current()
}

/// Changed on the home screen (the season sheet, or Build pressed for an exam written down): kept for the page, and the
/// home screen drawn again. `exams`: the whole new list (none: as it is); `dates`: a plan's exam moved; `build`: which exam;
/// `bring`: a past exam brought back ({id, date, clean}); `done`: plans finished here ({id: when});
/// `plans`: plans renamed, hidden or shown again ({names, hide}).
#[tauri::command]
#[allow(clippy::too_many_arguments)]
fn set_season_share(app: tauri::AppHandle, exams: Option<serde_json::Value>, dates: Option<serde_json::Value>, build: Option<serde_json::Value>,
                    bring: Option<serde_json::Value>, done: Option<serde_json::Value>, plans: Option<serde_json::Value>, page_at: Option<f64>) -> bool {
    let ok = season_share::set(exams, &dates.unwrap_or(json!({})), build, bring, &done.unwrap_or(json!({})), &plans.unwrap_or(json!({})), page_at.unwrap_or(0.0));
    let _ = tauri::Emitter::emit(&app, "season", json!({}));
    ok
}

/// The exams to change from: the freshest list there is (this app's, or the page's as last backed up).
#[tauri::command]
fn season_base() -> serde_json::Value {
    season_share::base().1
}

/// Moved on the home screen: kept for the page, and the home screen drawn again.
#[tauri::command]
fn set_time_share(app: tauri::AppHandle, hours: Option<f64>, own: serde_json::Value) -> bool {
    let ok = time_share::set(hours, &own);
    let _ = tauri::Emitter::emit(&app, "time", json!({}));
    ok
}

/// Changed in Settings → Your time: the whole of it, kept for the page, and the home screen drawn again.
#[tauri::command]
fn set_time_all(app: tauri::AppHandle, time: serde_json::Value) -> bool {
    let ok = time_share::set_all(&time);
    let _ = tauri::Emitter::emit(&app, "time", json!({}));
    ok
}

/// Study reminders' settings as last kept (remind_share): {at, remind}, at 0 until a page has said how they're set.
#[tauri::command]
fn remind_share() -> serde_json::Value {
    remind_share::current()
}

/// Changed in Settings → Reminders & backups: kept for the page to take when it next opens.
#[tauri::command]
fn set_remind_share(remind: serde_json::Value) -> bool {
    remind_share::set(&remind)
}

/// Put a day back: the days there's a copy of (newest first), the day asked for (if any), and the last one done.
#[tauri::command]
fn restore_state() -> serde_json::Value {
    json!({"days": backups::days("simeon_v1"), "ask": backups::ask(), "done": store::get("restoreDone")})
}

/// Put a day back: asked for here (a day), or no longer (none). The study page puts it back the next time it's open.
#[tauri::command]
fn restore_ask(day: Option<String>) -> bool {
    match day {
        Some(d) => backups::ask_for(&d),
        None => {
            backups::ask_cancel();
            true
        }
    }
}

#[tauri::command]
fn set_pref(app: tauri::AppHandle, key: String, value: String) -> bool {
    let ok = prefs::set(&key, &value);
    // miniSimeon's Auto colour follows the theme
    let _ = tauri::Emitter::emit_to(&app, minisimeon::LABEL, "mini-settings", json!({}));
    ok
}

/// Settings → General's Open Simeon when you log in (the Mac's LoginItemSetting): Windows' Run key, a Mac's login items.
#[tauri::command]
fn login_item(app: tauri::AppHandle) -> bool {
    use tauri_plugin_autostart::ManagerExt;
    app.autolaunch().is_enabled().unwrap_or(false)
}

#[tauri::command]
fn set_login_item(app: tauri::AppHandle, on: bool) -> Result<(), String> {
    use tauri_plugin_autostart::ManagerExt;
    let a = app.autolaunch();
    if on { a.enable() } else { a.disable() }.map_err(|e| e.to_string())
}

/// Every release's notes, newest first (the Simeon folder's CHANGELOG.md, so it works offline).
#[tauri::command]
fn changelog() -> Result<String, String> {
    Ok(std::fs::read_to_string(root()?.join("CHANGELOG.md")).unwrap_or_default())
}

/// The release just updated to, once, the first time it opens (Updates.whatsNewAfterUpdate); a fresh install just notes its version.
#[tauri::command]
fn whats_new(app: tauri::AppHandle) -> Option<String> {
    let now = updates::shown(&app.package_info().version.to_string());
    let seen = store::get_str("updatesSeen");
    store::set("updatesSeen", json!(now));
    (!seen.is_empty() && seen != now).then_some(now)
}

#[tauri::command]
fn show_folder() -> Result<(), String> {
    open_path(&root()?)
}

/// On battery and under a third left, for the job's card (BackgroundWork.batteryLow). A computer with no battery never is.
#[tauri::command]
fn battery_low() -> bool {
    #[cfg(windows)]
    {
        use windows_sys::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};
        let mut s: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
        if unsafe { GetSystemPowerStatus(&mut s) } != 0 {
            return s.ACLineStatus == 0 && s.BatteryLifePercent <= 30;
        }
    }
    false
}

#[tauri::command]
async fn plan_versions(plan: String) -> Result<Value, String> {
    let root = root()?;
    tauri::async_runtime::spawn_blocking(move || versions::history(&root, &plan)).await.map_err(|e| e.to_string())?
}

/// A saved version of a plan put back, and the study page made again.
#[tauri::command]
async fn plan_restore(plan: String, version: u32) -> Result<String, String> {
    if jobs::state().running {
        return Err(tr("Simeon is already working on something.", "Simeon jobbar redan med något.", "Simeon is al met iets bezig."));
    }
    let root = root()?;
    tauri::async_runtime::spawn_blocking(move || versions::restore(&root, &plan, version)).await.map_err(|e| e.to_string())?
}

/// Delete a plan from This exam season, once the student has said yes there: its folder to the Bin, as the page's Delete
/// (POST /delete), and the page told to forget its progress (season_share's `gone`).
#[tauri::command]
async fn delete_plan(app: tauri::AppHandle, plan: String, page_at: Option<f64>) -> Result<(), String> {
    let root = root()?;
    let id = plan.clone();
    tauri::async_runtime::spawn_blocking(move || engine::delete_plan(&root, &id)).await.map_err(|e| e.to_string())??;
    season_share::set(None, &json!({}), None, None, &json!({}), &json!({"gone": [plan]}), page_at.unwrap_or(0.0));
    let _ = tauri::Emitter::emit(&app, "season", json!({}));
    let _ = tauri::Emitter::emit(&app, "plans", json!({"deleted": plan}));
    Ok(())
}

#[tauri::command]
async fn list_plans() -> Result<Value, String> {
    let root = root()?;
    tauri::async_runtime::spawn_blocking(move || plans::list(&root)).await.map_err(|e| e.to_string())?
}

#[tauri::command]
fn today() -> Value {
    backups::load_today()
}

#[tauri::command]
fn plan_missing(id: String) -> Result<Value, String> {
    Ok(plans::missing(&root()?, &id))
}

#[tauri::command]
fn start_job(req: jobs::Request) -> Result<jobs::State, String> {
    jobs::start(req)
}

/// Your aim's card (a build's or an update's): your time, this course's share of it a study day, and the aim saved
/// for the plan on the page (jobs::goal_for, from what the page last sent).
#[tauri::command]
fn goal_preview(aim: String, plan: String, exam_date: String) -> Value {
    let b = jobs::budget();
    let g = jobs::goal_for(&aim, "", &plan, &exam_date, &b);
    let saved = if plan.is_empty() { None } else { jobs::saved_aim(&b, &plan) };
    serde_json::json!({"time": g.time, "total": g.total, "estimate": g.estimate,
                       "saved": saved.map(|(a, s)| serde_json::json!({"aim": a, "say": s}))})
}

#[tauri::command]
fn job_state() -> jobs::State {
    jobs::state()
}

#[tauri::command]
fn cancel_job() {
    jobs::cancel()
}

#[tauri::command]
fn pause_job() {
    jobs::pause()
}

#[tauri::command]
fn checkpoint() -> Option<jobs::Checkpoint> {
    jobs::checkpoint()
}

/// A build half-done, thrown away (Start over): its work folder, and the half-written plan it made, to the Bin
/// (review X1-3). The window asked first.
#[tauri::command]
async fn forget_build() {
    match store::simeon_root() {
        Some(root) => {
            jobs::throw_away_build(&root, true);
        }
        None => jobs::clear_checkpoint(),
    }
}

/// An update half-done, thrown away: its work folder goes, and the plan is back as it was before it (review X1-4,
/// B-1). The window asked first.
#[tauri::command]
async fn forget_update() -> Result<(), String> {
    match store::simeon_root() {
        Some(root) => jobs::throw_away_update(&root),
        None => {
            jobs::clear_update_checkpoint();
            Ok(())
        }
    }
}

/// Asked in a dialog of the system's own (NSAlert on a Mac): which of two or three buttons was pressed, counted from
/// 0; the last one is Cancel, and closing the dialog is that too.
#[tauri::command]
async fn ask_choice(app: tauri::AppHandle, title: String, message: String, buttons: Vec<String>) -> usize {
    use tauri_plugin_dialog::{DialogExt, MessageDialogButtons, MessageDialogResult};
    let last = buttons.len().saturating_sub(1);
    let b = match buttons.as_slice() {
        [a, b, c] => MessageDialogButtons::YesNoCancelCustom(a.clone(), b.clone(), c.clone()),
        [a, b] => MessageDialogButtons::OkCancelCustom(a.clone(), b.clone()),
        _ => return 0,
    };
    match app.dialog().message(message).title(title).buttons(b).blocking_show_with_result() {
        MessageDialogResult::Ok | MessageDialogResult::Yes => 0,
        MessageDialogResult::No => 1,
        MessageDialogResult::Cancel => last,
        MessageDialogResult::Custom(s) => buttons.iter().position(|x| *x == s).unwrap_or(last),
    }
}

#[tauri::command]
fn job_estimate(kind: String) -> f64 {
    // a build in small steps (Ollama, or Codex with its switch on) takes hours, learned apart
    if kind == "build" && crate::assistant::Assistant::chosen().stepped_build() {
        return jobs::estimate(jobs::STEPS_CLOCK);
    }
    jobs::estimate(&kind)
}

/// The study page in the student's browser, at a plan's page (#/<plan>/<page>). Through a little
/// page of our own that sends the browser on: Windows drops the # from a file link it opens.
#[tauri::command]
fn open_study(plan: Option<String>, page: Option<String>) -> Result<(), String> {
    let index = store::study_page(&root()?);
    if !index.is_file() {
        return Err(tr("Simeon's study page hasn't been built yet.", "Simeons studiesida är inte byggd än.", "De studiepagina van Simeon is nog niet gemaakt."));
    }
    let mut url = file_url(&index);
    if let Some(p) = plan.filter(|p| p.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') && !p.is_empty()) {
        let page = page.filter(|x| x.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_' || c == '/')).unwrap_or_else(|| "dash".into());
        url += &format!("#/{p}/{page}");
    } else if page.as_deref() == Some("settings/time") {
        url += "#/settings/time";   // Your time, in the study page's Settings
    }
    let hop = store::data_dir().join("open.html");
    let html = format!("<!doctype html><meta charset=utf-8><title>Simeon</title><script>location.replace({})</script>", serde_json::to_string(&url).unwrap());
    store::write_atomic(&hop, html.as_bytes()).map_err(|e| e.to_string())?;
    open_path(&hop)
}

fn file_url(p: &std::path::Path) -> String {
    let s = p.display().to_string().replace('\\', "/");
    let s = if s.starts_with('/') { s } else { format!("/{s}") };
    let enc: String = s
        .chars()
        .map(|c| match c {
            ' ' => "%20".to_string(),
            '#' => "%23".to_string(),
            '?' => "%3F".to_string(),
            '%' => "%25".to_string(),
            c => c.to_string(),
        })
        .collect();
    format!("file://{enc}")
}

fn open_path(p: &std::path::Path) -> Result<(), String> {
    #[cfg(windows)]
    let r = proc::quiet("cmd").args(["/C", "start", ""]).arg(p).status();
    #[cfg(target_os = "macos")]
    let r = std::process::Command::new("open").arg(p).status();
    #[cfg(not(any(windows, target_os = "macos")))]
    let r = std::process::Command::new("xdg-open").arg(p).status();
    r.map(|_| ()).map_err(|e| e.to_string())
}

/// Install and sign in, with no terminal: the official installer run quietly, then the sign-in, which
/// finishes in the browser (install.rs; InstallRun.swift in the Mac app). Ollama sets itself up the same way.
#[tauri::command]
fn install_assistant() -> Result<(), String> {
    install::start(Assistant::chosen(), true, None);
    Ok(())
}

/// The walk-through's start (Onboarding.swift's pickFirst): an assistant already installed and signed in (the chosen
/// one first), so step 1 is done already; else, with only ChatGPT's app here, Codex to start with. {ready, pick}.
#[tauri::command]
async fn ready_assistant() -> Value {
    tauri::async_runtime::spawn_blocking(|| {
        proc::refresh();
        let chosen = Assistant::chosen();
        let mut order = vec![chosen];
        order.extend([Assistant::Claude, Assistant::Codex, Assistant::Ollama].into_iter().filter(|a| *a != chosen));
        for a in order {
            if let Some(b) = a.find(true) {
                if a.signed_in(&b) == Some(true) {
                    return json!({"ready": true, "pick": a.raw()});
                }
            }
        }
        let pick = if !assistant::chat_app(Assistant::Claude) && assistant::chat_app(Assistant::Codex) { "codex" } else { "" };
        json!({"ready": false, "pick": pick})
    })
    .await
    .unwrap_or(Value::Null)
}

/// Find my school: Canvas's own public list of schools (what Canvas's phone app searches), by name. Only the
/// name typed goes, with no sign-in. [{name, domain}].
#[tauri::command]
async fn school_search(name: String) -> Value {
    tauri::async_runtime::spawn_blocking(move || {
        let name = name.trim().chars().take(80).collect::<String>();
        if name.chars().count() < 2 {
            return json!([]);
        }
        let Ok(tls) = native_tls::TlsConnector::new() else { return Value::Null };
        let agent = ureq::AgentBuilder::new().tls_connector(std::sync::Arc::new(tls)).timeout(Duration::from_secs(10)).build();
        let r = agent.get("https://canvas.instructure.com/api/v1/accounts/search").query("name", &name).query("per_page", "8").call();
        let Ok(list) = r.and_then(|r| r.into_json::<Value>().map_err(|e| e.into())) else { return Value::Null };
        Value::Array(
            list.as_array()
                .map(|a| a.iter().filter_map(|s| {
                    let d = s.get("domain").and_then(Value::as_str).unwrap_or("");
                    (!d.is_empty()).then(|| json!({"name": s.get("name").and_then(Value::as_str).unwrap_or(d), "domain": d}))
                }).collect())
                .unwrap_or_default(),
        )
    })
    .await
    .unwrap_or(Value::Null)
}

/// How Install and sign in is getting on, for the page to show (install.rs).
#[tauri::command]
fn install_status() -> Value {
    install::status()
}

/// Install and sign in, after it went wrong: again, stopped, a code from the sign-in page, or in a terminal instead.
#[tauri::command]
fn install_do(what: String, code: Option<String>) -> Result<(), String> {
    match what.as_str() {
        "retry" => install::retry(),
        "stop" => install::cancel(),
        "code" => install::code(code.as_deref().unwrap_or("")),
        "terminal" => {
            let Some((who, signing_in, bin)) = install::for_terminal() else { return Ok(()) };
            install::cancel();
            return match (signing_in, bin) {
                (true, Some(b)) => open_terminal(&format!("{} {}", tr("Sign in to", "Logga in i", "Inloggen bij"), who.name()), &sign_in_script(who, &b)),
                _ => open_terminal(&format!("{} {}", tr("Install", "Installera", "Installeren:"), who.name()), &install_script(who)),
            };
        }
        _ => {}
    }
    Ok(())
}

/// Simeon's window to the front, from PowerShell or the browser: signed in, or Python installed.
/// Windows doesn't let an app in the background take the front on its own, so the window is put on
/// top for a moment to get there.
#[tauri::command]
fn come_forward(window: tauri::WebviewWindow) {
    let _ = window.unminimize();
    let _ = window.show();
    let _ = window.set_always_on_top(true);
    let _ = window.set_focus();
    let _ = window.set_always_on_top(false);
}

/// Settings → Connection → Check everything (checks.rs).
#[tauri::command]
async fn connection_checks() -> Value {
    tauri::async_runtime::spawn_blocking(|| json!(checks::run_all())).await.unwrap_or(Value::Null)
}

/// Git for Windows, which Claude Code needs: winget in PowerShell, as Install and sign in does.
#[tauri::command]
fn install_git() -> Result<(), String> {
    open_terminal(&tr("Install Git", "Installera Git", "Git installeren"), "winget install --id Git.Git -e --accept-source-agreements --accept-package-agreements")
}

#[tauri::command]
fn sign_in() -> Result<(), String> {
    let who = Assistant::chosen();
    if who == Assistant::Ollama {
        install::start(who, true, None);
        return Ok(());
    }
    let bin = who.find(true).ok_or_else(|| format!("{} {}", who.name(), tr("isn't installed.", "är inte installerat.", "is niet geïnstalleerd.")))?;
    install::start(who, false, Some(bin));
    Ok(())
}

/// The sign-in in a terminal: the fallback, when signing in inside Simeon didn't work.
fn sign_in_script(who: Assistant, bin: &std::path::Path) -> String {
    let back = tr("Signed in? Go back to Simeon: he sees it by himself.", "Inloggad? Gå tillbaka till Simeon: han ser det själv.", "Ingelogd? Ga terug naar Simeon: hij ziet het vanzelf.");
    let sub = if who == Assistant::Claude { "auth login" } else { "login" };
    if cfg!(windows) {
        format!("& '{}' {sub}\nWrite-Host ''\nWrite-Host '{}'\n", bin.display().to_string().replace('\'', "''"), back.replace('\'', "''"))
    } else {
        format!("#!/bin/zsh\n'{}' {sub}\necho\necho '{}'\n", bin.display().to_string().replace('\'', "'\\''"), back.replace('\'', "'\\''"))
    }
}

/// Ollama, set up in a terminal: Codex (which runs the builds on it; no ChatGPT account), Ollama itself, and a model
/// that fits this computer's memory (assistant::ollama_suggested). InstallGuide.swift's openOllamaSetup.
fn ollama_setup_script() -> String {
    let model = assistant::ollama_suggested();
    let intro = tr("Setting up Ollama, so Simeon runs on this computer with nothing sent anywhere.", "Installerar Ollama, så att Simeon körs på den här datorn utan att något skickas någonstans.", "Ollama instellen, zodat Simeon op deze computer draait zonder dat er iets wordt verstuurd.");
    let codex = tr("1. Codex, which builds your plans on Ollama (no ChatGPT account needed)…", "1. Codex, som bygger dina planer med Ollama (inget ChatGPT-konto behövs)…", "1. Codex, dat je plannen maakt met Ollama (geen ChatGPT-account nodig)…");
    let ollama = tr("2. Ollama…", "2. Ollama…", "2. Ollama…");
    let waiting = tr("Waiting for Ollama to be running…", "Väntar på att Ollama ska vara igång…", "Wachten tot Ollama draait…");
    let pull = if assistant::ollama_roomy() {
        tr(&format!("3. The model, {model}: about 13 GB, once."), &format!("3. Modellen, {model}: ungefär 13 GB, en gång."), &format!("3. Het model, {model}: ongeveer 13 GB, één keer."))
    } else {
        tr(&format!("3. A small model, {model} (2 GB): this computer's memory is too small for a bigger one. Ask Simeon and the chat work well; plans come out rougher; a larger model on 32 GB of memory or more does better."),
           &format!("3. En liten modell, {model} (2 GB): datorns minne räcker inte till en större. Fråga Simeon och chatten fungerar bra; planerna blir grövre; en större modell med 32 GB minne eller mer klarar det bättre."),
           &format!("3. Een klein model, {model} (2 GB): het geheugen van deze computer is te klein voor een groter. Vraag het Simeon en de chat werken goed; plannen worden ruwer; een groter model met 32 GB geheugen of meer doet het beter."))
    };
    let failed = tr("That didn't work. Check your connection and try again.", "Det fungerade inte. Kontrollera anslutningen och försök igen.", "Dat lukte niet. Controleer je verbinding en probeer het opnieuw.");
    let done = tr("All done. Go back to Simeon: he sees it by himself.", "Klart. Gå tillbaka till Simeon: han ser det själv.", "Helemaal klaar. Ga terug naar Simeon: hij ziet het vanzelf.");
    if cfg!(windows) {
        let q = |s: &str| s.replace('\'', "''");
        let path = "$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')";
        format!(
            "$ErrorActionPreference = 'Continue'\nWrite-Host '{}'\nWrite-Host ''\n\
             if (-not (Get-Command codex -ErrorAction SilentlyContinue)) {{\n  Write-Host '{}'\n\
               if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {{ winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-package-agreements --accept-source-agreements }}\n  {path}\n  npm install -g @openai/codex\n}}\n\
             if (-not (Get-Command ollama -ErrorAction SilentlyContinue)) {{\n  Write-Host '{}'\n  winget install --id Ollama.Ollama -e --source winget --accept-package-agreements --accept-source-agreements\n  {path}\n}}\n\
             $app = \"$env:LOCALAPPDATA\\Programs\\Ollama\\ollama app.exe\"\nif (Test-Path $app) {{ Start-Process $app }} else {{ Start-Process ollama -ArgumentList 'serve' -WindowStyle Hidden }}\n\
             Write-Host '{}'\nwhile ($true) {{ try {{ Invoke-WebRequest http://127.0.0.1:11434/api/tags -UseBasicParsing -TimeoutSec 2 | Out-Null; break }} catch {{ Start-Sleep 3 }} }}\n\
             Write-Host ''\nWrite-Host '{}'\nollama pull {model}\nif ($LASTEXITCODE -ne 0) {{ Write-Host '{}'; exit 1 }}\nWrite-Host ''\nWrite-Host '{}'\n",
            q(&intro), q(&codex), q(&ollama), q(&waiting), q(&pull), q(&failed), q(&done)
        )
    } else {
        let q = |s: &str| s.replace('\'', "'\\''");
        format!(
            "#!/bin/zsh\necho '{}'\necho\nif [ ! -x ~/.local/bin/codex ] && ! command -v codex >/dev/null; then\n  echo '{}'\n  curl -fsSL https://chatgpt.com/codex/install.sh | sh || {{ echo '{}'; exit 1; }}\nfi\n\
             if ! command -v ollama >/dev/null && [ ! -d /Applications/Ollama.app ]; then\n  echo '{}'\n  open https://ollama.com/download/mac\nelse\n  open -a Ollama 2>/dev/null\nfi\n\
             echo '{}'\nuntil curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null; do sleep 3; done\nPATH=\"$PATH:/Applications/Ollama.app/Contents/Resources:/usr/local/bin:/opt/homebrew/bin\"\n\
             echo\necho '{}'\nollama pull {model} || {{ echo '{}'; exit 1; }}\necho\necho '{}'\n",
            q(&intro), q(&codex), q(&failed), q(&ollama), q(&waiting), q(&pull), q(&failed), q(&done)
        )
    }
}

fn install_script(who: Assistant) -> String {
    if who == Assistant::Ollama {
        return ollama_setup_script();
    }
    let installing = tr(&format!("Installing {}… (about a minute)", who.name()), &format!("Installerar {}… (ungefär en minut)", who.name()), &format!("{} installeren… (ongeveer een minuut)", who.name()));
    let failed = tr(
        "It didn't install. Check your internet connection and press Install and sign in again.",
        "Det installerades inte. Kontrollera internetanslutningen och tryck på Installera och logga in igen.",
        "Het is niet geïnstalleerd. Controleer je internetverbinding en kies opnieuw Installeren en inloggen.",
    );
    let sign = tr(
        &format!("Installed. Now sign in: your browser opens. {}", who.sign_in_hint()),
        &format!("Installerat. Logga nu in: webbläsaren öppnas. {}", who.sign_in_hint()),
        &format!("Geïnstalleerd. Log nu in: je browser opent. {}", who.sign_in_hint()),
    );
    let done = tr("All done. Go back to Simeon: he sees it by himself.", "Klart. Gå tillbaka till Simeon: han ser det själv.", "Helemaal klaar. Ga terug naar Simeon: hij ziet het vanzelf.");
    if cfg!(windows) {
        let q = |s: &str| s.replace('\'', "''");
        // Claude Code on Windows runs its commands in Git Bash: Git for Windows comes first.
        // Codex comes from npm, which comes with Node.js. (Both to check on a real Windows: desktop/WINDOWS.md.)
        let (pre, install, login) = match who {
            Assistant::Claude => (
                "if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Host 'Git for Windows first…'; winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements }",
                "irm https://claude.ai/install.ps1 | iex",
                "& \"$env:USERPROFILE\\.local\\bin\\claude.exe\" auth login",
            ),
            Assistant::Codex | Assistant::Ollama => (
                "if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Write-Host 'Node.js first…'; winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-package-agreements --accept-source-agreements }",
                "$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User'); npm install -g @openai/codex",
                "codex login",
            ),
        };
        format!(
            "$ErrorActionPreference = 'Continue'\nWrite-Host '{}'\nWrite-Host ''\n{pre}\n{install}\nif ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) {{ Write-Host ''; Write-Host '{}'; exit 1 }}\n$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') + ';' + \"$env:USERPROFILE\\.local\\bin\"\nWrite-Host ''\nWrite-Host '{}'\nWrite-Host ''\n{login}\nWrite-Host ''\nWrite-Host '{}'\n",
            q(&installing),
            q(&failed),
            q(&sign),
            q(&done)
        )
    } else {
        let q = |s: &str| s.replace('\'', "'\\''");
        let (install, login) = match who {
            Assistant::Claude => ("curl -fsSL https://claude.ai/install.sh | bash", "~/.local/bin/claude auth login"),
            Assistant::Codex | Assistant::Ollama => ("curl -fsSL https://chatgpt.com/codex/install.sh | sh", "~/.local/bin/codex login"),
        };
        format!(
            "#!/bin/zsh\necho '{}'\necho\n{install} || {{ echo; echo '{}'; exit 1; }}\necho\necho '{}'\necho\n{login}\necho\necho '{}'\n",
            q(&installing),
            q(&failed),
            q(&sign),
            q(&done)
        )
    }
}

/// A terminal window running a script, for the student to watch (and type in, for the sign-in).
fn open_terminal(title: &str, script: &str) -> Result<(), String> {
    let safe: String = title.chars().filter(|c| c.is_alphanumeric() || *c == ' ').collect();
    if cfg!(windows) {
        let f = std::env::temp_dir().join(format!("{safe}.ps1"));
        // PowerShell 5 reads a script without a BOM as the old Windows code page: é and å need it
        let mut data = vec![0xEF, 0xBB, 0xBF];
        data.extend_from_slice(script.as_bytes());
        std::fs::write(&f, data).map_err(|e| e.to_string())?;
        std::process::Command::new("cmd")
            .args(["/C", "start", "", "powershell", "-NoExit", "-ExecutionPolicy", "Bypass", "-File"])
            .arg(&f)
            .spawn()
            .map(|_| ())
            .map_err(|e| e.to_string())
    } else {
        let f = std::env::temp_dir().join(format!("{safe}.command"));
        std::fs::write(&f, script).map_err(|e| e.to_string())?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = std::fs::set_permissions(&f, std::fs::Permissions::from_mode(0o755));
        }
        open_path(&f)
    }
}

/// The home screen's chat, "What do you want to do today?": answered by the assistant with no
/// tools, told every plan's days, topics and pages (HomeChat.swift; its buttons are links).
#[tauri::command]
async fn home_ask(question: String, plans: Value) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let who = Assistant::chosen();
        let bin = who.find(false).ok_or_else(|| format!("{} {}", who.name(), tr("isn't installed on this computer.", "är inte installerat på den här datorn.", "is niet geïnstalleerd op deze computer.")))?;
        let today = store::today_iso();
        let prompt = format!(
            "You are Simeon, a small pixel-art squirrel, a university student's study partner, on the home screen of the \
Simeon app. Today is {today}. Their plans, as JSON (id, name, title, topics and their tags, days, exam date):\n\n{}\n\n\
They ask: \"{}\"\n\n\
Answer in two or three short sentences, in Simeon's voice: warm, dry, concrete. If it's about their studying, say what to \
do, and where it helps, link into a plan with tags written inline exactly so: [[open:<plan id>/dash]] for a plan's \
Today, [[open:<plan id>/day/N]] for a day, [[open:<plan id>/practice]] to practise. Only ids above, at most three. \
If it isn't about studying, reply with exactly OFF-TOPIC. Answer in the language they asked in. {}",
            prompts::pre(&plans.to_string(), 30_000),
            prompts::pre(&question, 2000),
            "Do not use any tools and do not ask to; answer from what is above."
        );
        let a = server::run(&bin, who, &prompt, &[], Duration::from_secs(120))?;
        Ok(if prompts::off_topic(&a) {
            tr(
                "I only help with studying. For anything else, ask ChatGPT or Claude.",
                "Jag hjälper bara till med plugget. Fråga ChatGPT eller Claude om annat.",
                "Ik help alleen met studeren. Vraag ChatGPT of Claude om de rest.",
            )
        } else {
            a
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

/// A file to open: an export (.zip), or anything else (notes of any kind: the build reads what the
/// engine can't). None if the student cancelled.
#[tauri::command]
async fn pick_file(app: tauri::AppHandle, kind: String) -> Option<String> {
    use tauri_plugin_dialog::DialogExt;
    let mut d = app.dialog().file();
    if kind == "export" {
        d = d.add_filter(tr("Canvas export", "Canvas-export", "Canvas-export"), &["zip"]);
    }
    if let Some(dir) = dirs::download_dir() {
        d = d.set_directory(dir);
    }
    tauri::async_runtime::spawn_blocking(move || d.blocking_pick_file()).await.ok().flatten().and_then(|f| f.into_path().ok()).map(|p| p.display().to_string())
}

/// Your own files: as many as they like, of any kind.
#[tauri::command]
async fn pick_files(app: tauri::AppHandle) -> Vec<String> {
    use tauri_plugin_dialog::DialogExt;
    let mut d = app.dialog().file();
    if let Some(dir) = dirs::download_dir() {
        d = d.set_directory(dir);
    }
    tauri::async_runtime::spawn_blocking(move || d.blocking_pick_files()).await.ok().flatten().unwrap_or_default()
        .into_iter().filter_map(|f| f.into_path().ok()).map(|p| p.display().to_string()).collect()
}

/// Which of these are folders: for what's dropped on the window, which says only where it is.
#[tauri::command]
fn folders_of(paths: Vec<String>) -> Vec<bool> {
    paths.iter().map(|p| std::path::Path::new(p).is_dir()).collect()
}

#[tauri::command]
async fn pick_folder(app: tauri::AppHandle) -> Option<String> {
    use tauri_plugin_dialog::DialogExt;
    let d = app.dialog().file();
    tauri::async_runtime::spawn_blocking(move || d.blocking_pick_folder()).await.ok().flatten().and_then(|f| f.into_path().ok()).map(|p| p.display().to_string())
}

/// getsimeon.com and the like, in the student's browser: https only.
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    if !url.starts_with("https://") {
        return Err("not a web link".into());
    }
    #[cfg(windows)]
    let r = proc::quiet("rundll32").args(["url.dll,FileProtocolHandler", &url]).status();
    #[cfg(target_os = "macos")]
    let r = std::process::Command::new("open").arg(&url).status();
    #[cfg(not(any(windows, target_os = "macos")))]
    let r = std::process::Command::new("xdg-open").arg(&url).status();
    r.map(|_| ()).map_err(|e| e.to_string())
}

/// The newest .zip in Downloads that looks like an export ("Simeon - <course>.zip"), to offer first.
#[tauri::command]
fn newest_export() -> Option<String> {
    // Documents\Simeon, where Simeon keeps them; Downloads, where the extension (and older copies) put them
    [Some(canvas::exports_folder()), dirs::download_dir()]
        .into_iter()
        .flatten()
        .filter_map(|d| std::fs::read_dir(d).ok())
        .flatten()
        .flatten()
        .filter(|e| {
            let n = e.file_name().to_string_lossy().to_string();
            n.starts_with("Simeon - ") && n.to_lowercase().ends_with(".zip")
        })
        .max_by_key(|e| e.metadata().and_then(|m| m.modified()).ok())
        .map(|e| e.path().display().to_string())
}

/// The student's photo, for Simeon's hello: a square PNG the window made (320 px), kept beside the
/// backups and only ever given to Simeon's own pages (/profile). An empty one takes it away.
#[tauri::command]
fn set_photo(png_base64: String) -> Result<(), String> {
    use base64::Engine as _;
    let f = store::data_dir().join("profile.png");
    if png_base64.is_empty() {
        let _ = std::fs::remove_file(f);
        return Ok(());
    }
    let png = base64::engine::general_purpose::STANDARD.decode(png_base64.trim_start_matches("data:image/png;base64,")).map_err(|e| e.to_string())?;
    if !png.starts_with(&[0x89, 0x50, 0x4E, 0x47]) || png.len() > 600_000 {
        return Err("not a small PNG".into());
    }
    store::write_atomic(&f, &png).map_err(|e| e.to_string())
}

#[tauri::command]
fn photo() -> Option<String> {
    use base64::Engine as _;
    std::fs::read(store::data_dir().join("profile.png")).ok().map(|b| format!("data:image/png;base64,{}", base64::engine::general_purpose::STANDARD.encode(b)))
}

/// The plans a recovery code kept, put back. How many.
#[tauri::command]
async fn import_restore(file: String) -> Result<usize, String> {
    let root = root()?;
    let n = tauri::async_runtime::spawn_blocking(move || imports::restore(&root, std::path::Path::new(&file))).await.map_err(|e| e.to_string())??;
    counts::daily("f_restore");
    Ok(n)
}

/// Not added after all: the file the page's request was kept in goes.
#[tauri::command]
fn import_dismiss(file: String) {
    imports::done_with(std::path::Path::new(&file));
}

/// Canvas in its own window, on the school's address, to sign in to. Async on purpose: on
/// Windows, a window built in a synchronous command deadlocks WebView2 and stays white.
#[tauri::command]
async fn canvas_open(app: tauri::AppHandle, host: String) -> Result<String, String> {
    canvas::open(&app, &host)
}

/// Every plan's versions and its Canvas record at once, for Update a plan's rows.
#[tauri::command]
async fn plan_histories() -> Result<Value, String> {
    let root = root()?;
    tauri::async_runtime::spawn_blocking(move || versions::all(&root)).await.map_err(|e| e.to_string())?
}

/// A question for mapper.js in the Canvas window: the courses, or export one.
#[tauri::command]
async fn canvas_ask(app: tauri::AppHandle, msg: Value) -> Result<Value, String> {
    let ty = msg.get("type").and_then(|t| t.as_str()).unwrap_or("");
    if !["SIMEON_COURSES", "SIMEON_EXPORT"].contains(&ty) {
        return Err("not a Canvas question".into());
    }
    let wait = Duration::from_secs(if ty == "SIMEON_EXPORT" { 60 * 60 } else { 60 });
    let courses = ty == "SIMEON_COURSES";
    if ty == "SIMEON_EXPORT" {
        canvas::exporting(true);
    }
    let a = app.clone();
    let r = tauri::async_runtime::spawn_blocking(move || canvas::ask(&a, msg, wait)).await.map_err(|e| e.to_string())?;
    // no answer about the courses: the Canvas window back on screen, which may have gone out of sight after sign-in
    let r = r.inspect_err(|_| if courses { canvas::sign_in_again(&app) })?;
    if courses && r.get("ok").and_then(|o| o.as_bool()) == Some(true) {
        canvas::signed_in(&app);
    } else if courses && r.get("login").and_then(|o| o.as_bool()) == Some(true) {
        canvas::sign_in_again(&app);
    }
    Ok(r)
}

/// What the Canvas page says: the only thing it may send (capabilities/canvas.json).
#[tauri::command]
fn canvas_message(app: tauri::AppHandle, window: tauri::WebviewWindow, body: Value) -> Result<(), String> {
    // only while the window is on the school's Canvas: a site a course links to, opened in the same window, could
    // otherwise ask for the student's Canvas files with their sign-in (the Mac's bridge lives in a world of its own)
    let here = window.url().ok().and_then(|u| u.host_str().map(|h| h.to_lowercase()));
    if here.is_none() || here.as_deref() != Some(store::get_str("canvasHost").to_lowercase().as_str()) {
        return Err("not the Canvas this window was opened on".into());
    }
    canvas::message(&app, window.label(), body)
}

/// Is Simeon's folder here, and could its Python be made? For the window's first-run setup.
#[tauri::command]
fn setup_state() -> Value {
    proc::refresh();
    let root = store::simeon_root();
    json!({
        "root": root.as_ref().map(|r| r.display().to_string()),
        "canSetUp": cfg!(windows) || std::env::var("SIMEON_SETUP_TEST").is_ok(),
        "python": root.as_deref().map(setup::has_python).unwrap_or_else(|| engine::system_python().is_some()),
        "ready": root.as_deref().map(|r| engine::venv_python(r).is_file() && store::study_page(r).is_file()).unwrap_or(false),
    })
}

/// Set Simeon up: his folder from the latest release, his Python, the study page.
#[tauri::command]
async fn setup_first(app: tauri::AppHandle) -> Result<String, String> {
    // Python (or Git) may have been installed since Simeon opened: look again
    proc::refresh();
    tauri::async_runtime::spawn_blocking(move || {
        let r = match store::simeon_root() {
            Some(root) => setup::python_and_page(&app, &root).map(|_| root.display().to_string()),
            None => setup::first_time(&app).map(|r| r.display().to_string()),
        };
        if let Err(e) = &r {
            // kept, for a student to send when it won't set up
            let line = format!("{} {}\n", chrono::Local::now().format("%Y-%m-%d %H:%M"), e);
            let f = store::data_dir().join("setup.log");
            let mut all = std::fs::read_to_string(&f).unwrap_or_default();
            all.push_str(&line);
            let _ = store::write_atomic(&f, all.as_bytes());
        }
        r
    })
    .await
    .map_err(|e| e.to_string())?
}

/// No Python on this computer: Microsoft's package manager installs it, in a window to watch.
#[tauri::command]
fn setup_install_python() -> Result<(), String> {
    open_terminal(&tr("Install Python", "Installera Python", "Python installeren"), &setup::install_python_script())
}

/// Settings: this version, and whether a newer one is waiting.
#[tauri::command]
fn update_status(app: tauri::AppHandle) -> Value {
    let st = updates::status();
    json!({"version": updates::shown(&app.package_info().version.to_string()), "enabled": updates::enabled(), "checked": st.checked,
           "newest": st.newest.as_deref().map(updates::shown), "error": st.error})
}

/// Check for Updates…: look now. A newer version is downloaded, and goes in when Simeon quits.
#[tauri::command]
async fn update_check(app: tauri::AppHandle) -> Result<Option<String>, String> {
    if !updates::enabled() {
        return Err(tr("A copy built from the repo doesn't update itself.", "En kopia byggd från repot uppdaterar sig inte själv.", "Een kopie uit de repo werkt zichzelf niet bij."));
    }
    updates::check(&app).await
}

/// Restart now with the newer version.
#[tauri::command]
fn update_install() -> bool {
    !jobs::state().running && updates::install_now()
}

/// Makes Simeon's own Python ready (the engine's packages), the first time.
#[tauri::command]
async fn prepare_engine() -> Result<(), String> {
    let root = root()?;
    tauri::async_runtime::spawn_blocking(move || engine::ensure_venv(&root)).await.map_err(|e| e.to_string())?
}

/// Simeon's window in front, wherever it was: hidden in the tray, minimised or behind (EdgeTab.showMain).
pub(crate) fn show_main(app: &tauri::AppHandle) {
    use tauri::Manager;
    #[cfg(target_os = "macos")]
    let _ = app.set_activation_policy(tauri::ActivationPolicy::Regular);
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
    }
}

/// Quit Simeon, from the tray or miniSimeon: a job stops, a downloaded update goes in.
/// Quit, from the tray. Mid-job, asked first, and then paused, not stopped: its checkpoint kept, to continue
/// (applicationShouldTerminate on a Mac, review X1-9).
pub(crate) fn quit(app: &tauri::AppHandle) {
    if !jobs::state().running {
        updates::install_now();
        app.exit(0);
        return;
    }
    use tauri_plugin_dialog::{DialogExt, MessageDialogButtons};
    let a = app.clone();
    app.dialog()
        .message(tr(
            "Quit now and it's paused: everything so far is kept, and it carries on from the last step it finished when you continue it.",
            "Avsluta nu så pausas den: allt hittills sparas, och den fortsätter från det senaste steget den blev klar med när du fortsätter.",
            "Stop je nu, dan wordt het gepauzeerd: alles tot nu toe blijft bewaard, en het gaat verder vanaf de laatste stap die klaar was als je verdergaat.",
        ))
        .title(tr("Simeon is still working", "Simeon jobbar fortfarande", "Simeon is nog bezig"))
        .buttons(MessageDialogButtons::OkCancelCustom(
            tr("Pause and quit", "Pausa och avsluta", "Pauzeren en stoppen"),
            tr("Keep working", "Fortsätt jobba", "Doorwerken"),
        ))
        .show(move |go| {
            if !go {
                return;
            }
            std::thread::spawn(move || {
                jobs::pause();
                // its checkpoint written as it ends: a few seconds at most
                let t = std::time::Instant::now();
                while jobs::state().running && t.elapsed() < std::time::Duration::from_secs(6) {
                    std::thread::sleep(std::time::Duration::from_millis(100));
                }
                updates::install_now();
                a.exit(0);
            });
        });
}

/// Simeon in the tray (Windows) or the menu bar (Mac), for when his window is closed mid-job:
/// press him to bring it back.
#[derive(serde::Deserialize)]
struct TrayPlan {
    title: String,
    done: bool,
    plan: String,
    day: u32,
}

/// The tray's menu (StatusMenu.swift): today, then the things he does. Made again whenever today changes.
fn tray_menu<R: tauri::Runtime, M: tauri::Manager<R>>(app: &M, heading: Option<&str>, plans: &[TrayPlan]) -> tauri::Result<tauri::menu::Menu<R>> {
    use tauri::menu::{MenuBuilder, MenuItem};
    let mut b = MenuBuilder::new(app);
    if let Some(h) = heading {
        b = b.item(&MenuItem::with_id(app, "heading", h, false, None::<&str>)?);
        for p in plans {
            b = b.text(format!("plan:{}:{}", p.plan, p.day), format!("{} {}", if p.done { "✓" } else { "○" }, p.title));
        }
        b = b.separator();
    }
    b.text("open", tr("Open Simeon", "Öppna Simeon", "Simeon openen"))
        .text("ask", tr("Ask Simeon…", "Fråga Simeon…", "Vraag het Simeon…"))
        .text("window", tr("Simeon's window", "Simeons fönster", "Het venster van Simeon"))
        .separator()
        .text("build", tr("Build a study plan…", "Bygg en studieplan…", "Maak een studieplan…"))
        .text("update", tr("Update a plan…", "Uppdatera en plan…", "Een plan bijwerken…"))
        .text("cards", tr("Make flashcards…", "Gör flashcards…", "Flashcards maken…"))
        .separator()
        .text("mini", if store::get_bool("edgeOn") { tr("Hide miniSimeon", "Göm miniSimeon", "Verberg miniSimeon") } else { tr("Show miniSimeon", "Visa miniSimeon", "Toon miniSimeon") })
        .text("settings", tr("Settings…", "Inställningar…", "Instellingen…"))
        .text("bug", tr("Report a bug…", "Rapportera ett fel…", "Een bug melden…"))
        .separator()
        .text("quit", tr("Quit Simeon", "Avsluta Simeon", "Simeon afsluiten"))
        .build()
}

/// Today's list in the tray, from the window (it has the logic: minisimeon-logic.js).
#[tauri::command]
fn tray_today(app: tauri::AppHandle, heading: Option<String>, plans: Vec<TrayPlan>) -> Result<(), String> {
    let menu = tray_menu(&app, heading.as_deref(), &plans).map_err(|e| e.to_string())?;
    if let Some(t) = app.tray_by_id("main") {
        t.set_menu(Some(menu)).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn tray(app: &tauri::App) -> tauri::Result<()> {
    use tauri::Emitter;
    use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
    let menu = tray_menu(app, None, &[])?;
    let mut b = TrayIconBuilder::with_id("main").tooltip("Simeon").menu(&menu).show_menu_on_left_click(false);
    if let Some(icon) = app.default_window_icon() {
        b = b.icon(icon.clone());
    }
    b.on_menu_event(move |app, e| match e.id.as_ref() {
        "open" => drop(open_study(None, None)),
        "window" => show_main(app),
        "quit" => crate::quit(app),
        "mini" => {
            store::set("edgeOn", json!(!store::get_bool("edgeOn")));
            minisimeon::changed(app);
            let _ = app.emit_to("main", "mini-settings", json!({}));
        }
        id if id.starts_with("plan:") => {
            let mut p = id.splitn(3, ':').skip(1);
            let (plan, day) = (p.next().unwrap_or("").to_string(), p.next().unwrap_or("1"));
            let _ = open_study(Some(plan), Some(format!("day/{day}")));
        }
        "ask" | "build" | "update" | "cards" | "settings" | "bug" => {
            show_main(app);
            let _ = app.emit_to("main", "tray", e.id.as_ref());
        }
        _ => {}
    })
    .on_tray_icon_event(move |t, e| {
        if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = e {
            show_main(t.app_handle());
        }
    })
    .build(app)?;
    Ok(())
}

pub fn run() {
    let builder = tauri::Builder::default();
    // one Simeon at a time on Windows: opening it again, or a simeon:// link, goes to the one that's open
    #[cfg(any(windows, target_os = "linux"))]
    let builder = builder.plugin(tauri_plugin_single_instance::init(|app, _argv, _cwd| show_main(app)));
    builder
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_autostart::init(tauri_plugin_autostart::MacosLauncher::LaunchAgent, None))
        .setup(|app| {
            use tauri::Manager;
            if let Ok(r) = app.path().resource_dir() {
                let _ = store::RESOURCES.set(store::strip_unc(r.join("resources")));
            }
            // the assistant kept up to date, once a day, in the background (assistant::keep_current)
            std::thread::spawn(|| assistant::keep_current(assistant::Assistant::chosen()));
            // simeon://share?plan=<id>, from a plan's Today (dashShare): the Share screen with that plan picked
            {
                use tauri::Emitter;
                use tauri_plugin_deep_link::DeepLinkExt;
                #[cfg(any(windows, target_os = "linux"))]
                let _ = app.deep_link().register_all();
                let h = app.handle().clone();
                app.deep_link().on_open_url(move |e| {
                    for u in e.urls() {
                        let _ = h.emit("link", u.to_string());
                    }
                });
                if let Ok(Some(urls)) = app.deep_link().get_current() {
                    let h = app.handle().clone();
                    let first: Vec<String> = urls.iter().map(|u| u.to_string()).collect();
                    std::thread::spawn(move || {
                        std::thread::sleep(Duration::from_secs(2)); // once the window is listening
                        for u in first {
                            let _ = h.emit("link", u);
                        }
                    });
                }
            }
            tray(app)?;
            // a test copy beside the real Simeon (try-on-mac.sh) says so in its title
            if std::env::var("SIMEON_TEST_COPY").is_ok() {
                use tauri::Manager;
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.set_title("Simeon (test copy)");
                }
            }
            server::start(app.handle().clone());
            // a study page built before it had a key (server::page_key) can't use the helper: built again, once
            std::thread::spawn(|| {
                if let Some(root) = store::simeon_root() {
                    if !server::page_key().is_empty() && !server::page_has_key(&root) {
                        let _ = engine::rebuild(&root);
                    }
                }
            });
            reminders::start(app.handle().clone());
            updates::start(app.handle().clone());
            // Simeon's folder kept up to date, where the app set it up (Windows): at start and every hour
            if cfg!(windows) && std::env::var("SIMEON_TEST_COPY").is_err() {
                let h = app.handle().clone();
                std::thread::spawn(move || loop {
                    std::thread::sleep(Duration::from_secs(60));
                    let _ = setup::refresh(&h);
                    std::thread::sleep(Duration::from_secs(3600));
                });
            }
            jobs::init(app.handle().clone());
            minisimeon::start(app.handle().clone());
            // a check of the Canvas window on any https site (desktop/README.md): it should say "ready"
            if let Ok(host) = std::env::var("SIMEON_TEST_CANVAS") {
                let h = app.handle().clone();
                std::thread::spawn(move || {
                    std::thread::sleep(Duration::from_secs(2));
                    let h2 = h.clone();
                    let _ = h.run_on_main_thread(move || {
                        if let Err(e) = canvas::open(&h2, &host) {
                            eprintln!("canvas: {e}");
                        }
                    });
                    std::thread::sleep(Duration::from_secs(8));
                    eprintln!("canvas asked: {:?}", canvas::ask(&h, json!({"type": "SIMEON_COURSES"}), Duration::from_secs(20)));
                });
            }
            Ok(())
        })
        .on_window_event(|w, e| {
            canvas::window_event(tauri::Manager::app_handle(w), w, e);
            // the counts' "opened today": whenever Simeon comes to the front, as the Mac app does
            if w.label() == "main" && matches!(e, tauri::WindowEvent::Focused(true)) {
                std::thread::spawn(counts::opened);
            }
            if w.label() == "main" {
                if let tauri::WindowEvent::Focused(f) = e {
                    updates::went_away(!f);
                }
            }
            // closing the window mid-build would stop the build: while Simeon is working, has
            // reminders to send, or is miniSimeon on the side of the screen, the window goes and he
            // stays, in the tray (the menu bar on a Mac), the server and miniSimeon with him
            if let tauri::WindowEvent::CloseRequested { api, .. } = e {
                let reminding = reminders::waiting();
                if w.label() == "main" && (jobs::state().running || reminding || minisimeon::on()) {
                    api.prevent_close();
                    let _ = w.hide();
                    #[cfg(target_os = "macos")]
                    if minisimeon::on() {
                        let _ = tauri::Manager::app_handle(w).set_activation_policy(tauri::ActivationPolicy::Accessory);
                    }
                }
                // miniSimeon goes only when it's turned off (Alt+F4 on it does nothing)
                if w.label() == minisimeon::LABEL {
                    api.prevent_close();
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            app_info,
            connection,
            connection_checks,
            install_git,
            set_setting,
            set_pref,
            time_share,
            set_time_share,
            season_share,
            set_season_share,
            delete_plan,
            season_base,
            set_time_all,
            remind_share,
            set_remind_share,
            restore_state,
            restore_ask,
            list_plans,
            today,
            plan_missing,
            plan_versions,
            changelog,
            whats_new,
            show_folder,
            battery_low,
            tray_today,
            plan_restore,
            start_job,
            goal_preview,
            job_state,
            cancel_job,
            pause_job,
            checkpoint,
            forget_build,
            forget_update,
            ask_choice,
            job_estimate,
            open_study,
            install_assistant,
            install_status,
            ready_assistant,
            school_search,
            install_do,
            sign_in,
            home_ask,
            prepare_engine,
            update_status,
            setup_state,
            setup_first,
            setup_install_python,
            update_check,
            update_install,
            pick_file,
            pick_folder,
            pick_files,
            folders_of,
            open_url,
            newest_export,
            counts_choose,
            set_photo,
            photo,
            import_restore,
            import_dismiss,
            canvas_open,
            canvas_ask,
            plan_histories,
            canvas_message,
            come_forward,
            login_item,
            set_login_item,
            minisimeon::mini_state,
            minisimeon::mini_screen,
            minisimeon::mini_frame,
            minisimeon::mini_drag,
            minisimeon::mini_drop,
            minisimeon::mini_set,
            minisimeon::mini_focus,
            minisimeon::mini_main,
            minisimeon::mini_quit,
            minisimeon::mini_peek,
            minisimeon::mini_reset,
        ])
        .build(tauri::generate_context!())
        .expect("Simeon couldn't start")
        .run(|_app, _e| {
            // quitting: a downloaded update goes in now, as the Mac app's does
            if let tauri::RunEvent::Exit = _e {
                if !jobs::state().running {
                    updates::install_now();
                }
            }
            // on a Mac, pressing him in the Dock brings a hidden window back
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Reopen { .. } = _e {
                show_main(_app);
            }
        });
}

#[cfg(test)]
mod game_tests {
    /// The window's copy of Simeon runs is the game as it is (python3 desktop/make_ui_assets.py makes it).
    #[test]
    fn the_game_is_the_games() {
        assert_eq!(include_str!("../../ui/run-game.html"), include_str!("../../../game/run.html"));
    }
}

#[cfg(test)]
mod command_list_tests {
    use std::collections::BTreeSet;

    // Tauri refuses, when run, any app command that build.rs's AppManifest doesn't list or that no
    // window's capability allows: it still compiles. So the three lists are kept in step here.
    const LIB: &str = include_str!("lib.rs");
    const BUILD: &str = include_str!("../build.rs");
    const CAPS: [(&str, &str); 3] = [
        ("default", include_str!("../capabilities/default.json")),
        ("canvas", include_str!("../capabilities/canvas.json")),
        ("minisimeon", include_str!("../capabilities/minisimeon.json")),
    ];
    // commands only another window calls, so not in the main window's default.json
    const NOT_MAIN: [&str; 10] = [
        "canvas_message",
        "mini_state",
        "mini_screen",
        "mini_frame",
        "mini_drag",
        "mini_drop",
        "mini_set",
        "mini_focus",
        "mini_main",
        "mini_quit",
    ];

    fn handlers() -> BTreeSet<String> {
        let start = LIB.find("generate_handler![").expect("generate_handler! in lib.rs") + "generate_handler![".len();
        let body = &LIB[start..start + LIB[start..].find(']').unwrap()];
        body.split(',')
            .map(|s| s.trim().rsplit("::").next().unwrap().to_string())
            .filter(|s| !s.is_empty())
            .collect()
    }

    fn manifest() -> BTreeSet<String> {
        let start = BUILD.find(".commands(&[").expect("AppManifest commands in build.rs");
        let body = &BUILD[start..start + BUILD[start..].find("])").unwrap()];
        body.split('"').skip(1).step_by(2).map(String::from).collect()
    }

    // the app's own permissions a capability grants (allow-<command>), as command names
    fn granted(caps: &str) -> BTreeSet<String> {
        let v: serde_json::Value = serde_json::from_str(caps).unwrap();
        v["permissions"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|p| p.as_str())
            .filter(|p| !p.contains(':'))
            .map(|p| p.strip_prefix("allow-").unwrap_or(p).replace('-', "_"))
            .collect()
    }

    #[test]
    fn every_handler_is_in_build_rs_and_back() {
        let (h, m) = (handlers(), manifest());
        assert!(h.len() > 50, "couldn't read generate_handler!: {h:?}");
        let missing: Vec<_> = h.difference(&m).collect();
        let dead: Vec<_> = m.difference(&h).collect();
        assert!(missing.is_empty(), "handlers missing from build.rs (Tauri would refuse them): {missing:?}");
        assert!(dead.is_empty(), "build.rs names with no handler in generate_handler!: {dead:?}");
    }

    #[test]
    fn every_command_is_allowed_where_it_is_called() {
        let m = manifest();
        let mut all = BTreeSet::new();
        for (name, caps) in CAPS {
            let g = granted(caps);
            let unknown: Vec<_> = g.difference(&m).collect();
            assert!(unknown.is_empty(), "capabilities/{name}.json allows commands build.rs doesn't list: {unknown:?}");
            all.extend(g);
        }
        let ungranted: Vec<_> = m.difference(&all).collect();
        assert!(ungranted.is_empty(), "commands no capability allows (Tauri would refuse them): {ungranted:?}");
        let main = granted(CAPS[0].1);
        let not_main: Vec<_> = m.iter().filter(|c| !NOT_MAIN.contains(&c.as_str()) && !main.contains(*c)).collect();
        assert!(not_main.is_empty(), "commands the main window may not call (add allow-… to default.json): {not_main:?}");
        let canvas = granted(CAPS[1].1);
        assert_eq!(canvas.into_iter().collect::<Vec<_>>(), ["canvas_message"], "the Canvas window may only call canvas_message");
    }
}
