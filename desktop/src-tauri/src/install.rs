//! Install and sign in, with no PowerShell or Terminal window: the official installer run quietly
//! (InstallRun.swift in the Mac app), then the sign-in, which opens the browser and waits on a port
//! of its own. The page asks `status` every second while it runs and shows the installer's latest
//! line, the sign-in page to open again, a box for Claude's code, or what went wrong. The terminal
//! (lib.rs's install_script, open_terminal) stays as the fallback. Ollama is set up the same way (ollama_command).

use crate::assistant::Assistant;
use crate::lang::tr;
use crate::proc;
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Stdio};
use std::sync::Mutex;
use std::time::Duration;

#[derive(Default)]
struct State {
    who: Option<Assistant>,
    stage: &'static str, // "", "installing", "signingIn", "failed"
    line: String,
    url: String,
    problem: String,
    log: String,
    failed_signing_in: bool,
    run: u64, // a run that was stopped: its threads see a new number and drop what they have
    child: Option<Child>,
    input: Option<ChildStdin>,
    last_install: bool,
    last_bin: Option<PathBuf>,
}

static STATE: Mutex<Option<State>> = Mutex::new(None);

fn with<R>(f: impl FnOnce(&mut State) -> R) -> R {
    let mut g = STATE.lock().unwrap_or_else(|e| e.into_inner());
    f(g.get_or_insert_with(State::default))
}

/// What the page shows.
pub fn status() -> Value {
    with(|s| {
        json!({
            "who": s.who.map(|w| w.raw()).unwrap_or(""),
            "stage": s.stage,
            "line": s.line,
            "url": s.url,
            "problem": s.problem,
            "log": s.log,
        })
    })
}

/// install: the installer first, then the sign-in; else only the sign-in, with `bin`.
pub fn start(who: Assistant, install: bool, bin: Option<PathBuf>) {
    let run = with(|s| {
        stop_locked(s);
        s.who = Some(who);
        s.stage = if install { "installing" } else { "signingIn" };
        s.line.clear();
        s.url.clear();
        s.problem.clear();
        s.log.clear();
        s.failed_signing_in = false;
        s.last_install = install;
        s.last_bin = bin.clone();
        s.run
    });
    std::thread::spawn(move || {
        if install && who == Assistant::Ollama {
            // no sign-in: SignInWatch's twin (watchSignIn) sees Ollama running with a model
            if run_installer(who, run) {
                with(|s| {
                    if s.run == run {
                        s.line = tr("Ready. One moment…", "Klart. Ett ögonblick…", "Klaar. Een ogenblik…");
                    }
                });
            }
        } else if install {
            if !run_installer(who, run) {
                return;
            }
            proc::refresh();
            let fresh = crate::store::home().join(".local").join("bin").join(if cfg!(windows) && who == Assistant::Claude { "claude.exe" } else { who.binary() });
            let bin = if who == Assistant::Claude && proc::is_program(&fresh) { Some(fresh) } else { who.find(true) };
            match bin {
                Some(b) => sign_in(who, b, run),
                None => fail(run, false, &tr(
                    "It installed, but Simeon can't find it. Try again, or do it in the terminal.",
                    "Det installerades, men Simeon hittar det inte. Försök igen, eller gör det i terminalen.",
                    "Het is geïnstalleerd, maar Simeon kan het niet vinden. Probeer het opnieuw, of doe het in de terminal.",
                )),
            }
        } else if let Some(b) = bin {
            sign_in(who, b, run);
        }
    });
}

pub fn retry() {
    let (who, install, bin) = with(|s| (s.who, s.last_install, s.last_bin.clone()));
    if let Some(w) = who {
        start(w, install, bin);
    }
}

/// Claude's sign-in, when the page shows a code to paste back.
pub fn code(c: &str) {
    let c = c.trim();
    if c.is_empty() {
        return;
    }
    with(|s| {
        if let Some(i) = s.input.as_mut() {
            let _ = i.write_all(format!("{c}\n").as_bytes());
            let _ = i.flush();
            s.line = tr("Checking the code…", "Kontrollerar koden…", "De code controleren…");
        }
    });
}

/// Stopped, or done: signed in.
pub fn cancel() {
    with(|s| {
        stop_locked(s);
        s.stage = "";
        s.who = None;
    });
}

/// Where it got to, for the terminal instead: (who, signing in only, the program).
pub fn for_terminal() -> Option<(Assistant, bool, Option<PathBuf>)> {
    with(|s| s.who.map(|w| (w, s.failed_signing_in, s.last_bin.clone())))
}

fn stop_locked(s: &mut State) {
    s.run += 1;
    s.input = None;
    if let Some(mut c) = s.child.take() {
        let _ = c.kill();
        let _ = c.wait();
    }
}

fn fail(run: u64, signing_in: bool, why: &str) {
    with(|s| {
        if s.run != run {
            return;
        }
        stop_locked(s);
        s.failed_signing_in = signing_in;
        s.problem = why.into();
        s.stage = "failed";
    });
}

fn run_installer(who: Assistant, run: u64) -> bool {
    let c = if who == Assistant::Ollama {
        ollama_command(run)
    } else if cfg!(windows) {
        // Claude Code runs its commands in Git Bash: Git for Windows first. Codex comes from npm, with Node.js.
        let refresh = "$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')";
        let winget = "-e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity";
        let script = match who {
            Assistant::Claude => format!(
                "$ErrorActionPreference = 'Continue'\nif (-not (Get-Command git -ErrorAction SilentlyContinue)) {{ Write-Host 'Git for Windows first…'; winget install --id Git.Git {winget} }}\n\
                 irm https://claude.ai/install.ps1 | iex\nexit $LASTEXITCODE\n"
            ),
            _ => format!(
                "$ErrorActionPreference = 'Continue'\nif (-not (Get-Command npm -ErrorAction SilentlyContinue)) {{ Write-Host 'Node.js first…'; winget install --id OpenJS.NodeJS.LTS {winget} }}\n\
                 {refresh}\nnpm install -g @openai/codex\nexit $LASTEXITCODE\n"
            ),
        };
        let f = write_ps1(who, &script, run);
        powershell(&f)
    } else {
        let script = if who == Assistant::Claude { "curl -fsSL https://claude.ai/install.sh | bash" } else { "curl -fsSL https://chatgpt.com/codex/install.sh | sh" };
        let mut c = proc::quiet("/bin/bash");
        c.args(["-c", &format!("set -o pipefail; {script}")]);
        Some(c)
    };
    let Some(mut c) = c else { return false };
    let ok = launch(&mut c, run, false);
    if !ok && who == Assistant::Ollama {
        fail(run, false, &tr(
            "Ollama didn't finish setting up. Check your connection and try again.",
            "Ollama blev inte klart. Kontrollera anslutningen och försök igen.",
            "Ollama is niet klaar met instellen. Controleer je verbinding en probeer het opnieuw.",
        ));
    } else if !ok {
        fail(run, false, &tr(
            "It didn't install. Check your internet connection and try again.",
            "Det installerades inte. Kontrollera internetanslutningen och försök igen.",
            "Het is niet geïnstalleerd. Controleer je internetverbinding en probeer het opnieuw.",
        ));
    }
    ok && with(|s| s.run == run)
}

/// A PowerShell script in a temporary file, with the BOM PowerShell 5 needs for é and å.
fn write_ps1(who: Assistant, script: &str, run: u64) -> Option<PathBuf> {
    let f = std::env::temp_dir().join(format!("simeon-install-{}.ps1", who.raw()));
    let mut data = vec![0xEF, 0xBB, 0xBF];
    data.extend_from_slice(script.as_bytes());
    if std::fs::write(&f, data).is_err() {
        fail(run, false, &tr(
            "Simeon couldn't write the installer to a temporary file.",
            "Simeon kunde inte skriva installationsprogrammet till en tillfällig fil.",
            "Simeon kon het installatieprogramma niet naar een tijdelijk bestand schrijven.",
        ));
        return None;
    }
    Some(f)
}

fn powershell(f: &Option<PathBuf>) -> Option<std::process::Command> {
    let f = f.as_ref()?;
    let mut c = proc::quiet("powershell");
    c.args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"]).arg(f);
    Some(c)
}

/// Ollama, all of it, with nothing to press (InstallRun.ollamaScript on a Mac): Codex (which builds the plans on it)
/// if it isn't here, Ollama itself, started, and the model that fits this computer's memory. On Windows Ollama
/// comes through winget, Codex through npm (Node.js first, through winget, if it isn't here).
fn ollama_command(run: u64) -> Option<std::process::Command> {
    let model = crate::assistant::ollama_suggested();
    let codex = tr("Installing Codex, which builds your plans on Ollama…", "Installerar Codex, som bygger dina planer med Ollama…", "Codex installeren, dat je plannen maakt met Ollama…");
    let get = tr("Downloading Ollama…", "Laddar ner Ollama…", "Ollama downloaden…");
    let start = tr("Starting Ollama…", "Startar Ollama…", "Ollama starten…");
    let pull = if crate::assistant::ollama_roomy() {
        tr(&format!("Downloading the model, {model}: about 13 GB, once…"), &format!("Laddar ner modellen, {model}: ungefär 13 GB, en gång…"), &format!("Het model downloaden, {model}: ongeveer 13 GB, één keer…"))
    } else {
        tr(&format!("Downloading a small model, {model}: 2 GB, once…"), &format!("Laddar ner en liten modell, {model}: 2 GB, en gång…"), &format!("Een klein model downloaden, {model}: 2 GB, één keer…"))
    };
    if cfg!(windows) {
        let q = |s: &str| s.replace('\'', "''");
        let path = "$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')";
        let winget = "-e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity";
        let script = format!(
            "$ErrorActionPreference = 'Continue'\n\
             if (-not (Get-Command codex -ErrorAction SilentlyContinue)) {{\n  Write-Host '{}'\n\
               if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {{ winget install --id OpenJS.NodeJS.LTS {winget} }}\n  {path}\n  npm install -g @openai/codex\n}}\n\
             if (-not (Get-Command ollama -ErrorAction SilentlyContinue)) {{\n  Write-Host '{}'\n  winget install --id Ollama.Ollama {winget}\n  {path}\n}}\n\
             Write-Host '{}'\n$app = \"$env:LOCALAPPDATA\\Programs\\Ollama\\ollama app.exe\"\nif (Test-Path $app) {{ Start-Process $app }} else {{ Start-Process ollama -ArgumentList 'serve' -WindowStyle Hidden }}\n\
             $up = $false; for ($i = 0; $i -lt 90; $i++) {{ try {{ Invoke-WebRequest http://127.0.0.1:11434/api/tags -UseBasicParsing -TimeoutSec 2 | Out-Null; $up = $true; break }} catch {{ Start-Sleep 2 }} }}\n\
             if (-not $up) {{ exit 1 }}\nWrite-Host '{}'\nollama pull {model}\nexit $LASTEXITCODE\n",
            q(&codex), q(&get), q(&start), q(&pull)
        );
        powershell(&write_ps1(Assistant::Ollama, &script, run))
    } else {
        // the test copy on a Mac: Ollama's own app, as the Mac app's script gets it
        let q = |s: &str| s.replace('\'', "'\\''");
        let script = format!(
            "set -o pipefail\nif [ ! -x \"$HOME/.local/bin/codex\" ] && ! command -v codex >/dev/null; then echo '{}'; curl -fsSL https://chatgpt.com/codex/install.sh | sh || exit 1; fi\n\
             APP=\"\"; for a in /Applications/Ollama.app \"$HOME/Applications/Ollama.app\"; do [ -d \"$a\" ] && APP=\"$a\" && break; done\n\
             if [ -z \"$APP\" ] && ! command -v ollama >/dev/null; then echo '{}'; T=\"$(mktemp -d)\"; curl -fL -# https://ollama.com/download/Ollama-darwin.zip -o \"$T/Ollama.zip\" || exit 1; ditto -x -k \"$T/Ollama.zip\" \"$T\" || exit 1;\n\
               DEST=/Applications; [ -w /Applications ] || {{ DEST=\"$HOME/Applications\"; mkdir -p \"$DEST\"; }}; ditto \"$T/Ollama.app\" \"$DEST/Ollama.app\" || exit 1; rm -rf \"$T\"; APP=\"$DEST/Ollama.app\"; fi\n\
             echo '{}'; if [ -n \"$APP\" ]; then open -g -a \"$APP\"; else (nohup ollama serve >/dev/null 2>&1 &); fi\n\
             for i in $(seq 1 90); do curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null && break; sleep 2; done\n\
             curl -s -m 2 http://127.0.0.1:11434/api/tags >/dev/null || exit 1\n\
             O=\"$APP/Contents/Resources/ollama\"; [ -x \"$O\" ] || O=\"$(command -v ollama)\"\necho '{}'\n\"$O\" pull {model}\n",
            q(&codex), q(&get), q(&start), q(&pull)
        );
        let mut c = proc::quiet("/bin/bash");
        c.args(["-c", &script]);
        Some(c)
    }
}

fn sign_in(who: Assistant, bin: PathBuf, run: u64) {
    let go_on = with(|s| {
        if s.run != run {
            return false;
        }
        s.stage = "signingIn";
        s.line.clear();
        s.last_bin = Some(bin.clone());
        true
    });
    if !go_on {
        return;
    }
    let mut c = proc::quiet(&bin);
    c.args(if who == Assistant::Claude { &["auth", "login"][..] } else { &["login"][..] });
    if launch(&mut c, run, true) {
        with(|s| {
            if s.run == run {
                s.line = tr("Signed in. One moment…", "Inloggad. Ett ögonblick…", "Ingelogd. Een ogenblik…");
            }
        });
    } else {
        fail(run, true, &tr(
            "The sign-in didn't finish. Try again: your browser opens once more.",
            "Inloggningen blev inte klar. Försök igen: webbläsaren öppnas en gång till.",
            "Het inloggen is niet afgerond. Probeer het opnieuw: je browser opent nog een keer.",
        ));
    }
}

/// Runs it to the end (or until stopped), its output into the state. true: it finished well.
fn launch(c: &mut std::process::Command, run: u64, stdin: bool) -> bool {
    c.env("PATH", proc::path())
        .env("CODEX_NON_INTERACTIVE", "1")
        .env("NO_COLOR", "1")
        .env("TERM", "dumb")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .stdin(if stdin { Stdio::piped() } else { Stdio::null() });
    let mut child = match c.spawn() {
        Ok(ch) => ch,
        Err(e) => {
            with(|s| {
                if s.run == run {
                    s.log.push_str(&e.to_string());
                }
            });
            return false;
        }
    };
    let readers: Vec<_> = [child.stdout.take().map(|o| Box::new(o) as Box<dyn Read + Send>), child.stderr.take().map(|e| Box::new(e) as Box<dyn Read + Send>)]
        .into_iter()
        .flatten()
        .map(|mut r| {
            std::thread::spawn(move || {
                let mut buf = [0u8; 4096];
                while let Ok(n) = r.read(&mut buf) {
                    if n == 0 {
                        break;
                    }
                    took(run, &String::from_utf8_lossy(&buf[..n]));
                }
            })
        })
        .collect();
    let input = child.stdin.take();
    let stopped = with(|s| {
        if s.run != run {
            return Some(child);
        }
        s.input = input;
        s.child = Some(child);
        None
    });
    if let Some(mut ch) = stopped {
        let _ = ch.kill();
        let _ = ch.wait();
        return false;
    }
    let ok = loop {
        std::thread::sleep(Duration::from_millis(200));
        let r = with(|s| {
            if s.run != run {
                return Some(false);
            }
            match s.child.as_mut().map(|c| c.try_wait()) {
                Some(Ok(Some(st))) => Some(st.success()),
                Some(Ok(None)) => None,
                _ => Some(false),
            }
        });
        if let Some(ok) = r {
            break ok;
        }
    };
    for r in readers {
        let _ = r.join();
    }
    with(|s| {
        if s.run == run {
            s.child = None;
            s.input = None;
        }
    });
    ok
}

fn took(run: u64, s: &str) {
    let clean = plain(s);
    with(|st| {
        if st.run != run {
            return;
        }
        st.log.push_str(&clean);
        if st.log.len() > 20_000 {
            let cut = st.log.len() - 20_000;
            let cut = (cut..st.log.len()).find(|i| st.log.is_char_boundary(*i)).unwrap_or(0);
            st.log.drain(..cut);
        }
        if st.stage == "signingIn" && st.url.is_empty() {
            if let Some(i) = clean.find("https://") {
                st.url = clean[i..].split_whitespace().next().unwrap_or("").to_string();
            }
        }
        if st.stage == "installing" {
            if let Some(last) = clean.split(['\r', '\n']).map(str::trim).filter(|l| !l.is_empty()).last() {
                st.line = last.chars().take(140).collect();
            }
        }
    });
}

/// Without the colours and cursor moves a terminal would read.
pub fn plain(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        if c != '\u{1b}' {
            out.push(c);
            continue;
        }
        match it.peek() {
            Some('[') => {
                it.next();
                while let Some(&n) = it.peek() {
                    it.next();
                    if ('@'..='~').contains(&n) {
                        break;
                    }
                }
            }
            Some(']') => {
                while let Some(n) = it.next() {
                    if n == '\u{7}' {
                        break;
                    }
                }
            }
            _ => {}
        }
    }
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn plain_drops_colours_and_titles() {
        assert_eq!(super::plain("\u{1b}[1;32m✔ Installed\u{1b}[0m"), "✔ Installed");
        assert_eq!(super::plain("\u{1b}]0;title\u{7}done"), "done");
        assert_eq!(super::plain("\u{1b}[?25lhidden"), "hidden");
    }
}
