//! English, Swedish or Dutch, as Language.swift: the setting, or the computer's own language.

use crate::store;
use std::sync::OnceLock;

/// The computer's own language, asked once: on Windows that's a PowerShell, too slow for every tr().
static SYSTEM: OnceLock<&'static str> = OnceLock::new();

pub fn code() -> String {
    // the setting, read every time, so changing it in Settings takes effect at once
    let chosen = store::get_str("language");
    if ["en", "sv", "nl"].contains(&chosen.as_str()) {
        return chosen;
    }
    SYSTEM
        .get_or_init(|| {
            let sys = sys_locale().to_lowercase();
            if sys.starts_with("sv") {
                "sv"
            } else if sys.starts_with("nl") {
                "nl"
            } else {
                "en"
            }
        })
        .to_string()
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

#[cfg(test)]
mod tests {
    /// Every message the app hands back for the student to read goes through tr(): an error that starts with an English
    /// word, written straight into `Err(…)`, `ok_or(…)` or a reply's `"error"`, is one the Swedish and Dutch never see.
    /// Lowercase ones ("not a setting: x", "no window") are the app's own, never shown, and pass. Tests are skipped.
    #[test]
    fn errors_go_through_tr() {
        // [file, the line's text]: real exceptions, each with its reason
        const ALLOWED: &[(&str, &str)] = &[
        ];
        let openers = [
            concat!("json!({\"error\": ", "\""),
            concat!("json!({\"error\": format!(", "\""),
            concat!("Err(", "\""),
            concat!("Err(format!(", "\""),
            concat!("ok_or(", "\""),
            concat!("ok_or_else(|| ", "\""),
            concat!("ok_or_else(|| format!(", "\""),
        ];
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        let mut bad = vec![];
        for entry in std::fs::read_dir(&dir).unwrap().flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) != Some("rs") {
                continue;
            }
            let name = path.file_name().unwrap().to_string_lossy().to_string();
            let text = std::fs::read_to_string(&path).unwrap();
            for (n, line) in text.lines().enumerate() {
                if line.trim_start().starts_with("#[cfg(test)]") {
                    break;
                }
                if line.trim_start().starts_with("//") {
                    continue;
                }
                for opener in openers {
                    let mut rest = line;
                    while let Some(at) = rest.find(opener) {
                        let after = &rest[at + opener.len()..];
                        if after.chars().next().map_or(false, |c| c.is_ascii_uppercase())
                            && !ALLOWED.iter().any(|(f, l)| *f == name && line.contains(l))
                        {
                            bad.push(format!("{name}:{}: {}", n + 1, line.trim()));
                        }
                        rest = after;
                    }
                }
            }
        }
        assert!(bad.is_empty(), "English the student would read, not in tr():\n{}", bad.join("\n"));
    }
}
