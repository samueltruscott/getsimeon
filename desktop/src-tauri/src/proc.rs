//! Running other programs the same way on Windows and a Mac: with a PATH that finds what the
//! student installed, and on Windows without a console window flashing up.

use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

pub const SEP: &str = if cfg!(windows) { ";" } else { ":" };

/// A command that never opens a window of its own on Windows.
pub fn quiet(program: impl AsRef<std::ffi::OsStr>) -> Command {
    #[allow(unused_mut)]
    let mut c = Command::new(program);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        c.creation_flags(CREATE_NO_WINDOW);
    }
    c
}

/// The PATH to run things with. An app opened from the Dock or the Start menu can get a bare one,
/// and the assistants' own tools need python and node from wherever they're installed. Worked out
/// once, and again after `refresh` (something was just installed while Simeon was open: on Windows the
/// new PATH is in the registry, not in this process's own).
pub fn path() -> String {
    static P: std::sync::Mutex<Option<String>> = std::sync::Mutex::new(None);
    let mut g = P.lock().unwrap_or_else(|e| e.into_inner());
    if STALE_FLAG.swap(false, std::sync::atomic::Ordering::Relaxed) {
        *g = None;
    }
    g.get_or_insert_with(work_out_path).clone()
}

static STALE_FLAG: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Look again: Python, Git or Node may have been installed since Simeon opened.
pub fn refresh() {
    STALE_FLAG.store(true, std::sync::atomic::Ordering::Relaxed);
}

fn work_out_path() -> String {
    let home = crate::store::home();
    let mut parts: Vec<String> = vec![];
    #[cfg(not(windows))]
    {
        // the login shell's, as Shell.path in the Mac app
        if let Ok(o) = Command::new("/bin/zsh").args(["-lc", "echo $PATH"]).stdin(Stdio::null()).output() {
            parts.extend(String::from_utf8_lossy(&o.stdout).trim().split(':').map(String::from));
        }
        for p in ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] {
            parts.push(p.into());
        }
        parts.push(home.join(".local/bin").to_string_lossy().into());
    }
    #[cfg(windows)]
    {
        // the user's and the computer's PATH as they are now, from the registry, then this process's
        for key in [r"HKCU\Environment", r"HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment"] {
            parts.extend(registry_path(key));
        }
        if let Ok(p) = std::env::var("PATH") {
            parts.extend(p.split(';').map(String::from));
        }
        parts.push(home.join(".local").join("bin").to_string_lossy().into());
        if let Ok(a) = std::env::var("APPDATA") {
            parts.push(format!("{a}\\npm"));
        }
        // Git for Windows: Claude Code needs its bash
        for p in [r"C:\Program Files\Git\cmd", r"C:\Program Files\Git\bin"] {
            parts.push(p.into());
        }
    }
    // last: the Node.js and Python the installer brought, for a computer with neither
    for b in ["node", "python"] {
        if let Some(d) = crate::store::bundled(b) {
            parts.push(d.to_string_lossy().into());
        }
    }
    let mut seen = std::collections::HashSet::new();
    parts.retain(|p| !p.is_empty() && seen.insert(p.to_lowercase()));
    parts.join(SEP)
}

/// A PATH as the registry keeps it (`reg query`), its %VARIABLES% filled in.
#[cfg(windows)]
fn registry_path(key: &str) -> Vec<String> {
    let Ok(o) = quiet("reg").args(["query", key, "/v", "Path"]).output() else { return vec![] };
    let text = String::from_utf8_lossy(&o.stdout).to_string();
    let Some(line) = text.lines().find(|l| l.trim_start().starts_with("Path")) else { return vec![] };
    let value = line.splitn(2, "REG_").nth(1).and_then(|r| r.split_once("    ").map(|(_, v)| v.trim().to_string())).unwrap_or_default();
    value.split(';').map(expand).filter(|p| !p.is_empty()).collect()
}

#[cfg(windows)]
fn expand(p: &str) -> String {
    let mut out = String::new();
    let mut rest = p;
    while let Some(i) = rest.find('%') {
        out.push_str(&rest[..i]);
        let after = &rest[i + 1..];
        match after.find('%') {
            Some(j) => {
                let name = &after[..j];
                out.push_str(&std::env::var(name).unwrap_or_else(|_| format!("%{name}%")));
                rest = &after[j + 1..];
            }
            None => {
                out.push_str(&rest[i..]);
                rest = "";
            }
        }
    }
    out.push_str(rest);
    out
}

/// The PATH with a program's own folder first: a version manager keeps node beside claude.
pub fn path_for(bin: &Path) -> String {
    match bin.parent() {
        Some(dir) => format!("{}{}{}", dir.display(), SEP, path()),
        None => path(),
    }
}

/// A program on the PATH, as `which` finds it (on Windows, with .exe, .cmd and .bat).
pub fn which(name: &str) -> Option<PathBuf> {
    let exts: &[&str] = if cfg!(windows) { &[".exe", ".cmd", ".bat", ""] } else { &[""] };
    for dir in path().split(SEP) {
        for e in exts {
            let p = Path::new(dir).join(format!("{name}{e}"));
            if is_program(&p) {
                return Some(p);
            }
        }
    }
    None
}

pub fn is_program(p: &Path) -> bool {
    match std::fs::metadata(p) {
        Ok(m) if m.is_file() => {
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                m.permissions().mode() & 0o111 != 0
            }
            #[cfg(not(unix))]
            {
                true
            }
        }
        _ => false,
    }
}

/// The prompt, written to the program's stdin and closed, on a thread of its own (a long one
/// would otherwise fill the pipe before the program reads it).
pub fn give(child: &mut std::process::Child, text: &str) {
    if let Some(mut stdin) = child.stdin.take() {
        let text = text.to_string();
        std::thread::spawn(move || {
            let _ = std::io::Write::write_all(&mut stdin, text.as_bytes());
        });
    }
}

/// npm's shim for a program (codex.cmd: `"%dp0%\node_modules\@openai\codex\bin\codex.js" %*`),
/// as the node and script it runs, so neither cmd nor its quoting comes in between.
pub fn npm_script(shim: &Path) -> Option<(PathBuf, PathBuf)> {
    let text = std::fs::read_to_string(shim).ok()?;
    let dir = shim.parent()?;
    let re = regex::Regex::new(r#"(?i)"%~?dp0%?\\([^"]+\.(?:c|m)?js)""#).ok()?;
    let rel = re.captures(&text)?.get(1)?.as_str().replace('\\', std::path::MAIN_SEPARATOR_STR);
    let script = dir.join(rel);
    if !script.is_file() {
        return None;
    }
    let local = dir.join(if cfg!(windows) { "node.exe" } else { "node" });
    let node = if is_program(&local) { local } else { which("node")? };
    Some((node, script))
}

/// A Windows .cmd or .bat (npm's shims) can't be started directly: npm's runs its script with
/// node (npm_script); any other goes through cmd.
pub fn command_for(bin: &Path) -> Command {
    let ext = bin.extension().map(|e| e.to_string_lossy().to_lowercase()).unwrap_or_default();
    if cfg!(windows) && (ext == "cmd" || ext == "bat") {
        if let Some((node, script)) = npm_script(bin) {
            let mut c = quiet(node);
            c.arg(script);
            return c;
        }
        let mut c = quiet("cmd");
        c.arg("/C").arg(bin);
        c
    } else {
        quiet(bin)
    }
}

pub struct Capture {
    pub status: i32,
    pub out: String,
    pub err: String,
}

/// Run it and wait, on a short leash. None: it wouldn't start at all.
pub fn capture(bin: &Path, args: &[&str], timeout: Duration) -> Option<Capture> {
    let mut c = command_for(bin);
    c.args(args)
        .env("PATH", path_for(bin))
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let mut child = c.spawn().ok()?;
    // read on threads: a full pipe would otherwise stall the child
    let mut so = child.stdout.take()?;
    let mut se = child.stderr.take()?;
    let t1 = std::thread::spawn(move || {
        let mut s = String::new();
        let _ = std::io::Read::read_to_string(&mut so, &mut s);
        s
    });
    let t2 = std::thread::spawn(move || {
        let mut s = String::new();
        let _ = std::io::Read::read_to_string(&mut se, &mut s);
        s
    });
    let start = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(s)) => break s.code().unwrap_or(-1),
            Ok(None) if start.elapsed() > timeout => {
                let _ = child.kill();
                let _ = child.wait();
                break -9;
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(40)),
            Err(_) => break -1,
        }
    };
    // a grandchild can keep the pipes open after a kill: the output is waited for only a moment then
    let wait = |t: std::thread::JoinHandle<String>| {
        let end = Instant::now() + Duration::from_secs(if status == -9 { 1 } else { 10 });
        while !t.is_finished() && Instant::now() < end {
            std::thread::sleep(Duration::from_millis(20));
        }
        if t.is_finished() { t.join().unwrap_or_default() } else { String::new() }
    };
    Some(Capture { status, out: wait(t1), err: wait(t2) })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// npm's shim, as npm 10 writes it, read as node and its script.
    #[test]
    fn reads_npm_shims() {
        let t = std::env::temp_dir().join(format!("simeon-shim-{}", std::process::id()));
        let script = t.join("node_modules").join("@openai").join("codex").join("bin").join("codex.js");
        std::fs::create_dir_all(script.parent().unwrap()).unwrap();
        std::fs::write(&script, "").unwrap();
        let node = t.join(if cfg!(windows) { "node.exe" } else { "node" });
        std::fs::write(&node, "").unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&node, std::fs::Permissions::from_mode(0o755)).unwrap();
        }
        let shim = t.join("codex.cmd");
        std::fs::write(&shim, "@ECHO off\r\nGOTO start\r\n:find_dp0\r\nSET dp0=%~dp0\r\nEXIT /b\r\n:start\r\nSETLOCAL\r\nCALL :find_dp0\r\n\r\nIF EXIST \"%dp0%\\node.exe\" (\r\n  SET \"_prog=%dp0%\\node.exe\"\r\n) ELSE (\r\n  SET \"_prog=node\"\r\n  SET PATHEXT=%PATHEXT:;.JS;=;%\r\n)\r\n\r\nendLocal & goto #_undefined_# 2>NUL || title %COMSPEC% & \"%_prog%\"  \"%dp0%\\node_modules\\@openai\\codex\\bin\\codex.js\" %*\r\n").unwrap();
        let (n, s) = npm_script(&shim).unwrap();
        assert_eq!(n, node);
        assert_eq!(s, script);
        let _ = std::fs::remove_dir_all(t);
    }
}
