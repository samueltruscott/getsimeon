//! Simeon's own Python: the engine (course_context), build_app.py, import_plan.py, versions.py.
//!
//! The build procedures name it `local/.venv/bin/python` (and allow exactly that command: no other Python, review S4-2), so on
//! Windows, where a venv keeps it in `Scripts\python.exe`, the app makes `local\.venv\bin` too: a
//! junction to `Scripts`. Git Bash and PowerShell both run `local/.venv/bin/python` from it, and
//! the skills stay one text for both. (desktop/WINDOWS.md)

use crate::lang::tr;
use crate::proc;
use std::path::{Path, PathBuf};
use std::time::Duration;

/// The venv's Python, where the procedures expect it.
pub fn venv_python(root: &Path) -> PathBuf {
    let bin = root.join("local").join(".venv").join("bin");
    if cfg!(windows) {
        let scripts = root.join("local").join(".venv").join("Scripts").join("python.exe");
        if scripts.is_file() {
            return scripts;
        }
        bin.join("python.exe")
    } else {
        bin.join("python")
    }
}

/// The Python to run Simeon's scripts with: the one in Settings, the venv's, else whatever's on
/// the PATH (python3, then python, then Windows' py launcher).
pub fn python(root: &Path) -> Option<PathBuf> {
    let chosen = crate::store::get_str("pythonPath");
    if !chosen.is_empty() && Path::new(&chosen).is_file() {
        return Some(PathBuf::from(chosen));
    }
    let v = venv_python(root);
    if v.is_file() {
        return Some(v);
    }
    system_python()
}

/// A Python that isn't Simeon's own: to make the venv with.
pub fn system_python() -> Option<PathBuf> {
    let runs = |p: &PathBuf| proc::capture(p, &["--version"], Duration::from_secs(10)).map(|c| c.status == 0).unwrap_or(false);
    // where Python's own installers put it on Windows (winget --scope user among them), newest first:
    // found there whatever the PATH says, and never the Store's stand-in in WindowsApps
    #[cfg(windows)]
    for p in windows_pythons() {
        if runs(&p) {
            return Some(p);
        }
    }
    ["python3", "python", "py"]
        .iter()
        .filter_map(|n| proc::which(n))
        .filter(|p| !p.to_string_lossy().to_lowercase().contains("windowsapps"))
        .find(|p| runs(p))
}

#[cfg(windows)]
fn windows_pythons() -> Vec<PathBuf> {
    let mut dirs: Vec<PathBuf> = vec![];
    for base in [std::env::var("LOCALAPPDATA").ok().map(|l| PathBuf::from(l).join("Programs").join("Python")),
                 std::env::var("ProgramFiles").ok().map(PathBuf::from)] .into_iter().flatten() {
        if let Ok(rd) = std::fs::read_dir(&base) {
            let mut found: Vec<PathBuf> = rd.flatten().map(|e| e.path())
                .filter(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase().starts_with("python3")).unwrap_or(false))
                .collect();
            // Python312 before Python39: by the number after "Python3"
            found.sort_by_key(|p| std::cmp::Reverse(p.file_name().map(|n| n.to_string_lossy()[7..].parse::<u32>().unwrap_or(0)).unwrap_or(0)));
            dirs.extend(found.into_iter().map(|d| d.join("python.exe")));
        }
    }
    if let Ok(l) = std::env::var("LOCALAPPDATA") {
        dirs.push(PathBuf::from(l).join("Programs").join("Python").join("Launcher").join("py.exe"));
    }
    dirs.push(PathBuf::from(r"C:\Windows\py.exe"));
    dirs.into_iter().filter(|p| p.is_file()).collect()
}

/// Makes `local/.venv` with the engine's packages if it isn't there, and on Windows the `bin`
/// junction the procedures use. Returns why not, when it can't.
pub fn ensure_venv(root: &Path) -> Result<(), String> {
    let venv = root.join("local").join(".venv");
    if !venv_python(root).is_file() {
        let py = system_python().ok_or_else(|| tr("No Python found. Install Python 3 first.", "Ingen Python hittades. Installera Python 3 först.", "Geen Python gevonden. Installeer eerst Python 3."))?;
        let r = proc::capture(&py, &["-m", "venv", &venv.to_string_lossy()], Duration::from_secs(300)).ok_or_else(|| tr("Python wouldn't run.", "Python startade inte.", "Python wilde niet starten."))?;
        if r.status != 0 {
            return Err(last_line(&r.err));
        }
    }
    // the engine, from any folder: `local/.venv/bin/python -m course_context` is run from the Simeon folder,
    // where `course_context` (in local/) isn't on the path without this (BundledPython.linkEngine)
    link_engine(root);
    // the packages, whenever requirements.txt has changed since they were installed (a new one, like sympy, reaches
    // a venv made by an older version too): what was installed is kept beside the venv to compare with
    let req = root.join("local").join("requirements.txt");
    let stamp = venv.join("requirements.installed");
    let want = std::fs::read_to_string(&req).unwrap_or_default();
    if !want.is_empty() && std::fs::read_to_string(&stamp).unwrap_or_default() != want {
        let r = proc::capture(&venv_python(root), &["-m", "pip", "install", "-q", "-r", &req.to_string_lossy()], Duration::from_secs(1200))
            .ok_or_else(|| tr("pip wouldn't run.", "pip startade inte.", "pip wilde niet starten."))?;
        if r.status != 0 {
            return Err(last_line(&r.err));
        }
        let _ = std::fs::write(&stamp, &want);
    }
    #[cfg(windows)]
    {
        let bin = venv.join("bin");
        let scripts = venv.join("Scripts");
        if !bin.exists() && scripts.is_dir() {
            // a junction needs no special rights, unlike a symlink
            let r = proc::quiet("cmd")
                .args(["/C", "mklink", "/J"])
                .arg(&bin)
                .arg(&scripts)
                .output()
                .map_err(|e| e.to_string())?;
            if !r.status.success() {
                return Err(String::from_utf8_lossy(&r.stderr).to_string());
            }
        }
    }
    Ok(())
}

/// A .pth in the venv's site-packages naming `local`, so the engine imports from anywhere. Changes nothing
/// when it's there already; false when there's no venv or no engine to link.
pub fn link_engine(root: &Path) -> bool {
    let local = root.join("local");
    let venv = local.join(".venv");
    if !local.join("course_context").is_dir() {
        return false;
    }
    // Windows keeps it in Lib\site-packages, a Mac or Linux in lib/pythonX.Y/site-packages
    let site = if venv.join("Lib").join("site-packages").is_dir() {
        Some(venv.join("Lib").join("site-packages"))
    } else {
        std::fs::read_dir(venv.join("lib"))
            .into_iter()
            .flatten()
            .flatten()
            .find(|e| e.file_name().to_string_lossy().starts_with("python"))
            .map(|e| e.path().join("site-packages"))
            .filter(|p| p.is_dir())
    };
    let Some(site) = site else { return false };
    let pth = site.join("simeon-engine.pth");
    let want = format!("{}\n", local.to_string_lossy());
    if std::fs::read_to_string(&pth).map(|t| t.trim() == want.trim()).unwrap_or(false) {
        return true;
    }
    std::fs::write(&pth, want).is_ok()
}

pub struct Ran {
    pub ok: bool,
    pub out: String,
    pub err: String,
}

/// One of Simeon's scripts, in the Simeon folder.
pub fn run(root: &Path, script: &str, args: &[&str], timeout: Duration) -> Ran {
    let Some(py) = python(root) else {
        return Ran { ok: false, out: String::new(), err: tr("No Python found.", "Ingen Python hittades.", "Geen Python gevonden.") };
    };
    let mut c = proc::command_for(&py);
    c.current_dir(root).arg(script).args(args).env("PATH", proc::path()).env("PYTHONIOENCODING", "utf-8").env("PYTHONUTF8", "1");
    c.stdin(std::process::Stdio::null());
    match spawn_wait(c, timeout) {
        Some((code, out, err)) => Ran { ok: code == 0, out, err },
        None => Ran { ok: false, out: String::new(), err: tr("Couldn't run Python.", "Kunde inte köra Python.", "Kon Python niet uitvoeren.") },
    }
}

pub(crate) fn spawn_wait(mut c: std::process::Command, timeout: Duration) -> Option<(i32, String, String)> {
    c.stdout(std::process::Stdio::piped()).stderr(std::process::Stdio::piped());
    let child = c.spawn().ok()?;
    let start = std::time::Instant::now();
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let _ = tx.send(child.wait_with_output());
    });
    loop {
        if let Ok(r) = rx.try_recv() {
            let o = r.ok()?;
            return Some((o.status.code().unwrap_or(-1), String::from_utf8_lossy(&o.stdout).into(), String::from_utf8_lossy(&o.stderr).into()));
        }
        if start.elapsed() > timeout {
            return Some((-9, String::new(), tr("took too long", "tog för lång tid", "duurde te lang")));
        }
        std::thread::sleep(Duration::from_millis(50));
    }
}

/// The study page (Simeon.html) again, with every plan: after a plan is added, deleted or restored.
pub fn rebuild(root: &Path) -> Result<(), String> {
    let r = run(root, "src/build_app.py", &[], Duration::from_secs(600));
    if r.ok {
        Ok(())
    } else {
        Err(last_line(&r.err))
    }
}

pub fn last_line(s: &str) -> String {
    s.lines().rev().find(|l| !l.trim().is_empty()).unwrap_or("").trim().to_string()
}

/// Deletes a plan: its folder to the Bin, then Simeon rebuilt without it; put back if that fails.
pub fn delete_plan(root: &Path, id: &str) -> Result<(), String> {
    let r = run(root, "src/import_plan.py", &["where", id], Duration::from_secs(60));
    let line = r.out.lines().last().unwrap_or("").to_string();
    let v: serde_json::Value = serde_json::from_str(&line).unwrap_or_default();
    let folder = v.get("folder").and_then(|f| f.as_str()).map(PathBuf::from);
    let subjects = root.join("src").join("subjects");
    let inside = folder
        .as_ref()
        .and_then(|f| f.canonicalize().ok())
        .zip(subjects.canonicalize().ok())
        .map(|(f, s)| f.starts_with(&s) && f != s)
        .unwrap_or(false);
    if v.get("ok").and_then(|o| o.as_bool()) != Some(true) || !inside {
        return Err(tr("That plan isn't in this Simeon.", "Den planen finns inte i den här Simeon.", "Dat plan staat niet in deze Simeon."));
    }
    let folder = folder.unwrap();
    // to the app's own bin first, so it can come back if the rebuild fails, then to the Bin
    let held = crate::store::data_dir().join("Deleted").join(format!("{}-{}", id, chrono::Local::now().format("%Y%m%d-%H%M%S")));
    let _ = std::fs::create_dir_all(held.parent().unwrap());
    if std::fs::rename(&folder, &held).is_err() {
        return Err(tr("Simeon couldn't move it to the Bin.", "Simeon kunde inte flytta den till papperskorgen.", "Simeon kon het niet naar de Prullenmand verplaatsen."));
    }
    if rebuild(root).is_err() {
        let _ = std::fs::rename(&held, &folder);
        return Err(tr(
            "Simeon couldn't be rebuilt without it, so nothing was deleted.",
            "Simeon gick inte att bygga om utan den, så inget raderades.",
            "Simeon kon niet zonder het opnieuw worden gemaakt, dus er is niets verwijderd.",
        ));
    }
    let _ = trash(&held);
    Ok(())
}

/// To the Bin (Recycle Bin on Windows), where the student can still get it back.
pub fn trash(p: &Path) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        let script = format!("tell application \"Finder\" to delete POSIX file \"{}\"", p.display().to_string().replace('"', "\\\""));
        let ok = std::process::Command::new("osascript").args(["-e", &script]).output().map(|o| o.status.success()).unwrap_or(false);
        return if ok { Ok(()) } else { Err("not binned".into()) };
    }
    #[cfg(windows)]
    {
        let ps = format!(
            "Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory('{}','OnlyErrorDialogs','SendToRecycleBin')",
            p.display().to_string().replace('\'', "''")
        );
        let ok = proc::quiet("powershell").args(["-NoProfile", "-Command", &ps]).output().map(|o| o.status.success()).unwrap_or(false);
        return if ok { Ok(()) } else { Err("not binned".into()) };
    }
    #[allow(unreachable_code)]
    Err("no bin here".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_engine_is_linked_into_the_venv() {
        let root = std::env::temp_dir().join(format!("simeon-link-{}", std::process::id()));
        let local = root.join("local");
        std::fs::create_dir_all(local.join("course_context")).unwrap();
        // the Windows layout, and a Mac's
        let win = local.join(".venv/Lib/site-packages");
        std::fs::create_dir_all(&win).unwrap();
        let linked = link_engine(&root);
        let text = std::fs::read_to_string(win.join("simeon-engine.pth")).unwrap_or_default();
        let again = link_engine(&root);
        std::fs::remove_dir_all(local.join(".venv")).unwrap();
        let mac = local.join(".venv/lib/python3.13/site-packages");
        std::fs::create_dir_all(&mac).unwrap();
        let mac_linked = link_engine(&root) && mac.join("simeon-engine.pth").is_file();
        std::fs::remove_dir_all(local.join("course_context")).unwrap();
        let no_engine = !link_engine(&root);
        let _ = std::fs::remove_dir_all(&root);
        assert!(linked && text.trim() == local.to_string_lossy(), "{text}");
        assert!(again, "asking again changes nothing");
        assert!(mac_linked, "a Mac's lib/pythonX.Y too");
        assert!(no_engine, "no engine, nothing linked");
    }
}
