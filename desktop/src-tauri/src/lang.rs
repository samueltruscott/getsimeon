//! English, Swedish or Dutch, as Language.swift: the setting, or the computer's own language.

use crate::store;

pub fn code() -> String {
    let chosen = store::get_str("language");
    if ["en", "sv", "nl"].contains(&chosen.as_str()) {
        return chosen;
    }
    let sys = sys_locale().to_lowercase();
    if sys.starts_with("sv") {
        "sv".into()
    } else if sys.starts_with("nl") {
        "nl".into()
    } else {
        "en".into()
    }
}

fn sys_locale() -> String {
    for k in ["LC_ALL", "LC_MESSAGES", "LANG"] {
        if let Ok(v) = std::env::var(k) {
            if !v.is_empty() && v != "C" && v != "POSIX" {
                return v;
            }
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Ok(o) = std::process::Command::new("defaults").args(["read", "-g", "AppleLanguages"]).output() {
            let s = String::from_utf8_lossy(&o.stdout);
            if let Some(first) = s.split('"').nth(1) {
                return first.to_string();
            }
        }
    }
    #[cfg(windows)]
    {
        if let Ok(o) = crate::proc::quiet("powershell")
            .args(["-NoProfile", "-Command", "(Get-UICulture).Name"])
            .output()
        {
            return String::from_utf8_lossy(&o.stdout).trim().to_string();
        }
    }
    String::new()
}

pub fn tr(en: &str, sv: &str, nl: &str) -> String {
    match code().as_str() {
        "sv" => sv.to_string(),
        "nl" => nl.to_string(),
        _ => en.to_string(),
    }
}

/// Added to a build, an update or a deck (Lang.replyLine): the procedure stays English, but what
/// the student reads comes in their language.
pub fn reply_line() -> String {
    let c = code();
    let name = match c.as_str() {
        "sv" => "Swedish",
        "nl" => "Dutch",
        _ => return String::new(),
    };
    format!(
        "The student uses Simeon in {name}. Follow the procedure's Language rule: a new plan is written in {name}, \
         with lang: \"{c}\"; an update or a deck keeps the plan's own language. Either way, write the text after each \
         SIMEON STEP marker, and your final report, in {name}, and keep the markers themselves exactly as the procedure gives them."
    )
}
