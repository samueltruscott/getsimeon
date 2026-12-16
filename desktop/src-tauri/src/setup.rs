//! Simeon's folder on a computer without the Mac installer (Windows): the app sets it up itself.
//!
//! The Mac has `curl … | bash` (site/install.sh), which puts the release's Simeon.zip in ~/Simeon and
//! keeps it up to date. Here the app does the same: the first time, it downloads the latest Simeon.zip
//! from github.com/samueltruscott/getsimeon and unpacks it to %USERPROFILE%\Simeon; after that, when a
//! newer release is out, it puts the new one in, exactly as install.sh does: nothing of the student's is
//! touched (each plan's folder, the study page, the engine's Python, .simeon-tmp, a file they put there
//! themselves), and a file is taken away only when the last release had it (`.simeon-files`, the list of what
//! a release put in) and this one doesn't. The zip is the Mac's (its Mac app inside goes unused here): one
//! release for both.

use crate::store;
use serde_json::{json, Value};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;
use tauri::Emitter;

/// A release's own files, by its tag: the zip and its signature, from the same release.
const DOWNLOAD: &str = "https://github.com/samueltruscott/getsimeon/releases/download/";

/// The public half of the release key (tools/release/simeon-release.pub): only a Simeon.zip the owner signed
/// is set up or put in (ReleaseSignature.swift on a Mac), so someone who got into the GitHub account couldn't put
/// their own code in the Simeon folder this way. (The installer itself is built on GitHub, and trusted as it comes.)
/// SIMEON_RELEASE_PUB stands in, in a test.
const RELEASE_PUB: &str = "W4fnoh0WohEyiDy3rQ72On+jBqT1h0XILwOmSLR1Smk=";

/// "Simeon.zip|<tag>|<SHA-256 of the zip, hex>", signed with Ed25519 (tools/release/release_key.mjs).
pub fn signed(zip: &[u8], tag: &str, sig_b64: &str) -> bool {
    use base64::Engine as _;
    use ed25519_dalek::{Signature, Verifier, VerifyingKey};
    use sha2::{Digest, Sha256};
    let pub_b64 = std::env::var("SIMEON_RELEASE_PUB").unwrap_or_else(|_| RELEASE_PUB.to_string());
    let b64 = base64::engine::general_purpose::STANDARD;
    let Ok(pk) = b64.decode(pub_b64.trim()) else { return false };
    let Ok(pk): Result<[u8; 32], _> = pk.try_into() else { return false };
    let Ok(key) = VerifyingKey::from_bytes(&pk) else { return false };
    let Ok(sig) = b64.decode(sig_b64.trim()) else { return false };
    let Ok(sig): Result<[u8; 64], _> = sig.try_into() else { return false };
    let hex: String = Sha256::digest(zip).iter().map(|b| format!("{b:02x}")).collect();
    key.verify(format!("Simeon.zip|{tag}|{hex}").as_bytes(), &Signature::from_bytes(&sig)).is_ok()
}
const LATEST_API: &str = "https://api.github.com/repos/samueltruscott/getsimeon/releases/latest";

static BUSY: Mutex<bool> = Mutex::new(false);

/// Where it goes: ~/Simeon, as on a Mac.
pub fn home_root() -> PathBuf {
    store::setup_dir()
}

fn agent() -> Result<ureq::Agent, String> {
    let tls = native_tls::TlsConnector::new().map_err(|e| e.to_string())?;
    Ok(ureq::AgentBuilder::new().tls_connector(std::sync::Arc::new(tls)).timeout(Duration::from_secs(600)).build())
}

/// The newest release's tag (v2026.10.15.2).
pub fn latest_tag() -> Result<String, String> {
    let r = agent()?.get(LATEST_API).set("User-Agent", "Simeon").call().map_err(|e| e.to_string())?;
    let v: Value = r.into_json().map_err(|e| e.to_string())?;
    v.get("tag_name").and_then(|t| t.as_str()).map(String::from).ok_or("no release".into())
}

fn release_of(root: &Path) -> Option<String> {
    std::fs::read_to_string(root.join("RELEASE")).ok().and_then(|t| t.lines().next().map(|l| l.trim().to_string()))
}

fn say(app: Option<&tauri::AppHandle>, phase: &str, text: String) {
    if let Some(a) = app {
        let _ = a.emit("setup", json!({"phase": phase, "text": text}));
    }
}

/// The newest release's zip, its signature checked, unpacked into a fresh folder: its Simeon folder.
fn download(app: Option<&tauri::AppHandle>) -> Result<PathBuf, String> {
    use crate::lang::tr;
    say(app, "downloading", tr("Downloading Simeon…", "Laddar ner Simeon…", "Simeon downloaden…"));
    let tag = latest_tag()?;
    let get = |name: &str| -> Result<Vec<u8>, String> {
        let resp = agent()?.get(&format!("{DOWNLOAD}{tag}/{name}")).set("User-Agent", "Simeon").call().map_err(|e| e.to_string())?;
        let mut b = Vec::new();
        resp.into_reader().take(1 << 30).read_to_end(&mut b).map_err(|e| e.to_string())?;
        Ok(b)
    };
    let sig = String::from_utf8(get("Simeon.zip.sig")?).unwrap_or_default();
    let bytes = get("Simeon.zip")?;
    if !signed(&bytes, &tag, &sig) {
        return Err(tr(
            "This version of Simeon isn't signed by Simeon, so it wasn't set up.",
            "Den här versionen av Simeon är inte signerad av Simeon, så den installerades inte.",
            "Deze versie van Simeon is niet ondertekend door Simeon, dus hij is niet ingesteld.",
        ));
    }
    say(app, "unpacking", tr("Unpacking…", "Packar upp…", "Uitpakken…"));
    let tmp = store::data_dir().join(format!("setup-{}", store::uid()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).map_err(|e| e.to_string())?;
    let mut zip = zip::ZipArchive::new(std::io::Cursor::new(bytes)).map_err(|e| e.to_string())?;
    for i in 0..zip.len() {
        let mut f = zip.by_index(i).map_err(|e| e.to_string())?;
        // only paths that stay inside the folder, and nothing Mac-only that Windows can't hold
        let Some(rel) = f.enclosed_name() else { continue };
        let out = tmp.join(rel);
        // a full disk or a file that won't write stops here, rather than leaving a folder with pieces missing (L-7)
        if f.is_dir() {
            std::fs::create_dir_all(&out).map_err(|e| e.to_string())?;
            continue;
        }
        if let Some(p) = out.parent() {
            std::fs::create_dir_all(p).map_err(|e| e.to_string())?;
        }
        let mut data = Vec::new();
        f.read_to_end(&mut data).map_err(|e| e.to_string())?;
        if f.unix_mode().map(|m| m & 0o170000 == 0o120000).unwrap_or(false) {
            continue; // a symlink (inside the Mac app): not needed here
        }
        std::fs::write(&out, data).map_err(|e| e.to_string())?;
    }
    let new = tmp.join("Simeon");
    if !new.join("src").join("build_app.py").is_file() {
        return Err(tr("The download doesn't look like Simeon.", "Nedladdningen ser inte ut som Simeon.", "De download lijkt niet op Simeon."));
    }
    Ok(new)
}

/// What a release put in: every file, as it was unpacked, kept in the Simeon folder (install.sh's own).
pub const MANIFEST: &str = ".simeon-files";

/// Never Simeon's to touch in an update, as install.sh leaves them: the page with the plans in it, the list itself,
/// the engine's Python and caches, a git checkout, what Python and Explorer or Finder make, and each plan's folder
/// (only the template and the shared helpers in src/subjects are Simeon's).
fn kept_out(rel: &str) -> bool {
    if ["Simeon.html", "index.html", ".simeon-open.html", MANIFEST].contains(&rel) {
        return true;
    }
    if ["local/.venv/", "local/.cache/", "local/out/", ".git/", ".simeon-tmp/", ".cache/"].iter().any(|p| rel.starts_with(p)) {
        return true;
    }
    let parts: Vec<&str> = rel.split('/').collect();
    let name = parts.last().copied().unwrap_or("");
    if parts.contains(&"__pycache__") || name.ends_with(".pyc") || name.ends_with(".pyo") || name == ".DS_Store" || name == "Thumbs.db" {
        return true;
    }
    parts.len() > 3 && parts[0] == "src" && parts[1] == "subjects" && !["_template", "_lib"].contains(&parts[2])
}

/// Every file under `dir`, by its path inside it with / between folders, on Windows too.
fn listing(dir: &Path) -> std::collections::BTreeSet<String> {
    fn walk(d: &Path, pre: &str, out: &mut std::collections::BTreeSet<String>) {
        let Ok(rd) = std::fs::read_dir(d) else { return };
        for e in rd.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            let rel = if pre.is_empty() { name.clone() } else { format!("{pre}/{name}") };
            match e.file_type() {
                Ok(t) if t.is_dir() => walk(&e.path(), &rel, out),
                Ok(_) => {
                    out.insert(rel);
                }
                Err(_) => {}
            }
        }
    }
    let mut out = std::collections::BTreeSet::new();
    walk(dir, "", &mut out);
    out
}

/// What an update did beyond copying the new files in.
#[derive(Debug, Default, PartialEq)]
pub struct PutIn {
    /// Simeon's own, gone from this release: taken away
    pub dropped: Vec<String>,
    /// here before Simeon kept a list, and not in this release: can't tell whose, so to the Bin, never deleted
    pub binned: Vec<String>,
    /// never part of Simeon: someone's, left just where they were
    pub theirs: Vec<String>,
}

/// The release unpacked at `from` put into the Simeon folder `to`, as install.sh does it: every file of the release
/// copied in (the study page aside), a file of the last release that this one no longer has taken away, anything else
/// left alone, and the list of what this release put in kept as `.simeon-files`. Errors stop it, and RELEASE is the
/// last thing written: a copy that stops partway (a locked file, a full disk) leaves the old release's tag, so the
/// next check puts it in again rather than taking a mixed folder for up to date (L-7, I-6).
fn put_in(from: &Path, to: &Path, hold: &Path, to_bin: bool) -> Result<PutIn, String> {
    let e = |x: std::io::Error| x.to_string();
    let new_files: std::collections::BTreeSet<String> =
        listing(from).into_iter().filter(|f| !["Simeon.html", "index.html", MANIFEST].contains(&f.as_str())).collect();
    let mut done = PutIn::default();
    // only a Simeon folder a release was put in before has anything of Simeon's to take away; a first setup over a
    // folder already called Simeon leaves what's in it
    if to.join("RELEASE").is_file() || to.join(MANIFEST).is_file() {
        let gone: Vec<String> = listing(to).into_iter().filter(|f| !kept_out(f) && !new_files.contains(f)).collect();
        match std::fs::read_to_string(to.join(MANIFEST)) {
            Ok(list) => {
                let old: std::collections::BTreeSet<&str> = list.lines().map(str::trim).filter(|l| !l.is_empty()).collect();
                for f in gone {
                    if old.contains(f.as_str()) { done.dropped.push(f) } else { done.theirs.push(f) }
                }
            }
            Err(_) => done.binned = gone,
        }
    }
    std::fs::create_dir_all(to).map_err(e)?;
    for f in new_files.iter().filter(|f| f.as_str() != "RELEASE") {
        let dst = to.join(f);
        if let Some(p) = dst.parent() {
            std::fs::create_dir_all(p).map_err(e)?;
        }
        std::fs::copy(from.join(f), &dst).map_err(|x| format!("{f}: {x}"))?;
    }
    // what went, only once the new is in
    let tidy = |f: &str| {
        let mut d = to.join(f).parent().map(Path::to_path_buf);
        while let Some(p) = d {
            if p == to || std::fs::remove_dir(&p).is_err() {
                break;
            }
            d = p.parent().map(Path::to_path_buf);
        }
    };
    for f in &done.dropped {
        let _ = std::fs::remove_file(to.join(f));
        tidy(f);
    }
    if !done.binned.is_empty() {
        let put = hold.join(format!("Simeon update {}", chrono::Local::now().format("%Y-%m-%d %H.%M.%S")));
        let mut moved = vec![];
        for f in &done.binned {
            let dst = put.join(f);
            if dst.parent().is_some_and(|p| std::fs::create_dir_all(p).is_ok()) && std::fs::rename(to.join(f), &dst).is_ok() {
                tidy(f);
                moved.push(f.clone());
            }
        }
        done.binned = moved;
        // to the Bin, where the student can get them back; if that can't be done they stay in the app's own folder
        if !done.binned.is_empty() && to_bin {
            let _ = crate::engine::trash(&put);
        }
    }
    std::fs::write(to.join(MANIFEST), new_files.iter().map(|f| format!("{f}\n")).collect::<String>()).map_err(e)?;
    if new_files.contains("RELEASE") {
        std::fs::copy(from.join("RELEASE"), to.join("RELEASE")).map_err(e)?;
    }
    Ok(done)
}

/// Held while a release is put into the folder, and by a job while it starts: an update never puts files in under a
/// job that's running (I-6).
pub static PUTTING_IN: Mutex<()> = Mutex::new(());

/// A release's tag as numbers, v2026.10.15 as 2026.10.15.1 (Updates.parts).
fn parts(tag: &str) -> Option<Vec<u32>> {
    let s = tag.trim().strip_prefix('v')?;
    let p: Option<Vec<u32>> = s.split('.').map(|x| x.parse().ok()).collect();
    let mut p = p?;
    match p.len() {
        3 => p.push(1),
        4 => {}
        _ => return None,
    }
    Some(p)
}

/// Is `latest` a newer release than the folder's (Updates.newer)? A folder with no RELEASE (a setup that stopped
/// partway) takes any; an older release is never put in over a newer one.
pub fn newer(latest: &str, have: Option<&str>) -> bool {
    match (parts(latest), have) {
        (None, _) => false,
        (Some(_), None) => true,
        (Some(a), Some(h)) => parts(h).map_or(true, |b| a > b),
    }
}

/// The first time: Simeon's folder from the latest release, then its Python and the study page.
pub fn first_time(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    use crate::lang::tr;
    let mut busy = BUSY.lock().unwrap();
    if *busy {
        return Err(tr("Already setting up.", "Installerar redan.", "Is al bezig met instellen."));
    }
    *busy = true;
    let r = (|| {
        let root = home_root();
        let fresh = !root.join("RELEASE").exists();
        let new = download(Some(app))?;
        let put = put_in(&new, &root, &store::data_dir(), true);
        let _ = std::fs::remove_dir_all(new.parent().unwrap());
        put?;
        store::set("simeonRoot", json!(root.display().to_string()));
        python_and_page(app, &root)?;
        if fresh {
            crate::counts::installed();
        }
        Ok(root)
    })();
    *busy = false;
    r
}

/// Simeon's own Python (the engine's packages) and the study page with the plans in it.
pub fn python_and_page(app: &tauri::AppHandle, root: &Path) -> Result<(), String> {
    use crate::lang::tr;
    say(Some(app), "python", tr("Setting up Simeon's Python (a few minutes, once)…", "Installerar Simeons Python (några minuter, en gång)…", "De Python van Simeon instellen (een paar minuten, één keer)…"));
    crate::engine::ensure_venv(root)?;
    say(Some(app), "page", tr("Making your study page…", "Gör din studiesida…", "Je studiepagina maken…"));
    crate::engine::rebuild(root)?;
    say(Some(app), "done", String::new());
    Ok(())
}

/// A newer release than the folder has: put in, the plans kept, the page made again. Quietly, and
/// only while nothing runs. Returns the release it's on now, when it changed.
pub fn refresh(app: &tauri::AppHandle) -> Result<Option<String>, String> {
    let root = home_root();
    if !store::is_simeon_root(&root) || crate::jobs::state().running {
        return Ok(None);
    }
    let have = release_of(&root);
    let latest = latest_tag()?;
    if !newer(&latest, have.as_deref()) {
        return Ok(None);
    }
    let mut busy = BUSY.lock().unwrap();
    if *busy {
        return Ok(None);
    }
    *busy = true;
    let r = (|| {
        let new = download(Some(app))?;
        // the download takes minutes: a job may have started meanwhile, and none starts while the files go in
        let put = {
            let _hold = PUTTING_IN.lock().unwrap_or_else(|p| p.into_inner());
            if crate::jobs::state().running {
                let _ = std::fs::remove_dir_all(new.parent().unwrap());
                return Ok(None);
            }
            put_in(&new, &root, &store::data_dir(), true)
        };
        let _ = std::fs::remove_dir_all(new.parent().unwrap());
        put?;
        // the page again; the old one stays if this fails
        let _ = crate::engine::rebuild(&root);
        say(Some(app), "done", String::new());
        Ok(Some(latest))
    })();
    *busy = false;
    r
}

/// Is there a Python to make Simeon's own from? On Windows, often not: then the window offers to
/// install it (winget, in a window the student can watch).
pub fn has_python(root: &Path) -> bool {
    crate::engine::venv_python(root).is_file() || crate::engine::system_python().is_some()
}

/// Python, from Microsoft's own package manager, in a PowerShell window the student can watch.
pub fn install_python_script() -> String {
    "winget install --id Python.Python.3.12 -e --source winget --scope user --accept-package-agreements --accept-source-agreements\n\
     Write-Host ''\nWrite-Host 'Done. Simeon carries on by himself: you can close this window.'\n"
        .to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The real thing: the latest Simeon.zip, downloaded and unpacked (needs the internet; run with --ignored).
    #[test]
    #[ignore]
    fn downloads_the_latest() {
        std::env::set_var("SIMEON_DATA_DIR", std::env::temp_dir().join(format!("simeon-dl-{}", std::process::id())));
        let tag = latest_tag().unwrap();
        assert!(tag.starts_with("v20"), "{tag}");
        let new = download(None).unwrap();
        assert!(new.join("src/build_app.py").is_file());
        assert!(new.join("local/course_context").is_dir());
        assert!(new.join(".claude/skills/build-subject/SKILL.md").is_file());
        assert_eq!(release_of(&new).as_deref(), Some(tag.as_str()));
        let _ = std::fs::remove_dir_all(new.parent().unwrap());
    }

    /// Only the zip the release key signed, for that release: not altered, not under another tag, not unsigned.
    #[test]
    fn only_a_signed_zip() {
        use base64::Engine as _;
        use ed25519_dalek::{Signer, SigningKey};
        use sha2::{Digest, Sha256};
        let key = SigningKey::from_bytes(&[7u8; 32]);
        let b64 = base64::engine::general_purpose::STANDARD;
        std::env::set_var("SIMEON_RELEASE_PUB", b64.encode(key.verifying_key().to_bytes()));
        let zip = b"PK pretend zip".to_vec();
        let hex: String = Sha256::digest(&zip).iter().map(|b| format!("{b:02x}")).collect();
        let sig = b64.encode(key.sign(format!("Simeon.zip|v2026.10.16|{hex}").as_bytes()).to_bytes());
        assert!(signed(&zip, "v2026.10.16", &sig));
        assert!(!signed(&zip, "v2026.10.17", &sig), "another release's name");
        let mut altered = zip.clone();
        altered.push(b'!');
        assert!(!signed(&altered, "v2026.10.16", &sig), "an altered zip");
        assert!(!signed(&zip, "v2026.10.16", ""), "no signature");
        assert!(!signed(&zip, "v2026.10.16", "bm90IGEgc2lnbmF0dXJl"), "not a signature");
    }

    fn tree(dir: &Path, files: &[(&str, &str)]) {
        for (p, s) in files {
            std::fs::create_dir_all(dir.join(p).parent().unwrap()).unwrap();
            std::fs::write(dir.join(p), s).unwrap();
        }
    }

    fn fresh(name: &str) -> PathBuf {
        let t = std::env::temp_dir().join(format!("simeon-setup-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&t);
        t
    }

    #[test]
    fn keeps_what_is_the_students() {
        let t = fresh("keep");
        let (new, old) = (t.join("new"), t.join("old"));
        tree(&new, &[("src/build_app.py", "new"), ("src/subjects/_template/x.py", "new"), ("src/subjects/__init__.py", "new"), ("Simeon.html", "new"), ("index.html", "new"), ("RELEASE", "v2026.12.9")]);
        tree(&old, &[("src/build_app.py", "old"), ("src/subjects/fin/x.py", "mine"), ("Simeon.html", "mine"), ("index.html", "mine"), ("local/.venv/x", "mine"), (".simeon-tmp/w", "mine"), ("RELEASE", "v2026.12.1")]);
        std::fs::write(old.join(MANIFEST), "src/build_app.py\nRELEASE\n").unwrap();
        let done = put_in(&new, &old, &t.join("data"), false).unwrap();
        let r = |p: &str| std::fs::read_to_string(old.join(p)).unwrap();
        assert_eq!(r("src/build_app.py"), "new");
        assert_eq!(r("src/subjects/_template/x.py"), "new");
        assert_eq!(r("src/subjects/fin/x.py"), "mine");
        assert_eq!(r("Simeon.html"), "mine");
        assert_eq!(r("index.html"), "mine");
        assert_eq!(r("local/.venv/x"), "mine");
        assert_eq!(r(".simeon-tmp/w"), "mine");
        assert_eq!(r("RELEASE"), "v2026.12.9");
        assert_eq!(done, PutIn::default());
        // the list of what this release put in, the page left out
        assert_eq!(r(MANIFEST), "RELEASE\nsrc/build_app.py\nsrc/subjects/__init__.py\nsrc/subjects/_template/x.py\n");
        let _ = std::fs::remove_dir_all(t);
    }

    /// As install.sh: a file the last release had and this one doesn't goes; one that was never Simeon's stays; with no
    /// list (updated before there was one) the ones it can't tell about go to the Bin, never deleted.
    #[test]
    fn takes_away_only_what_was_simeons() {
        let t = fresh("gone");
        let (new, old) = (t.join("new"), t.join("old"));
        tree(&new, &[("src/build_app.py", "new"), ("RELEASE", "v2026.12.9")]);
        tree(&old, &[("src/build_app.py", "old"), ("tools/gone.py", "old"), ("tools/mine.txt", "mine"), ("src/subjects/fin/x.py", "plan"),
                     ("src/subjects/_lib/old.py", "old"), ("local/course_context/__pycache__/a.pyc", "cache"), ("RELEASE", "v2026.12.1")]);
        std::fs::write(old.join(MANIFEST), "src/build_app.py\ntools/gone.py\nsrc/subjects/_lib/old.py\nRELEASE\n").unwrap();
        let done = put_in(&new, &old, &t.join("data"), false).unwrap();
        assert_eq!(done.dropped, vec!["src/subjects/_lib/old.py", "tools/gone.py"]);
        assert_eq!(done.theirs, vec!["tools/mine.txt"]);
        assert!(done.binned.is_empty());
        assert!(!old.join("tools/gone.py").exists() && !old.join("src/subjects/_lib").exists(), "gone, and its empty folder too");
        assert!(old.join("tools/mine.txt").is_file() && old.join("src/subjects/fin/x.py").is_file());
        assert!(old.join("local/course_context/__pycache__/a.pyc").is_file());

        // no list yet: to the Bin (here, the app's own folder), nothing deleted
        let old2 = t.join("old2");
        tree(&old2, &[("src/build_app.py", "old"), ("tools/gone.py", "old"), ("RELEASE", "v2026.12.1")]);
        let done = put_in(&new, &old2, &t.join("data"), false).unwrap();
        assert_eq!(done.binned, vec!["tools/gone.py"]);
        assert!(!old2.join("tools/gone.py").exists());
        let held: Vec<_> = std::fs::read_dir(t.join("data")).unwrap().flatten().filter(|e| e.file_name().to_string_lossy().starts_with("Simeon update ")).collect();
        assert_eq!(held.len(), 1);
        assert_eq!(std::fs::read_to_string(held[0].path().join("tools/gone.py")).unwrap(), "old");
        assert!(old2.join(MANIFEST).is_file(), "and from now on there's a list");

        // a first setup over a folder already called Simeon leaves what's in it
        let old3 = t.join("old3");
        tree(&old3, &[("notes.txt", "mine")]);
        let done = put_in(&new, &old3, &t.join("data"), false).unwrap();
        assert_eq!(done, PutIn::default());
        assert!(old3.join("notes.txt").is_file() && old3.join("RELEASE").is_file());
        let _ = std::fs::remove_dir_all(t);
    }

    /// A copy that stops partway leaves the old release's tag, so the next check puts the release in again.
    #[test]
    fn a_copy_that_stops_keeps_the_old_tag() {
        let t = fresh("stop");
        let (new, old) = (t.join("new"), t.join("old"));
        tree(&new, &[("RELEASE", "v2026.12.9"), ("a.py", "new"), ("zz/b.py", "new")]);
        tree(&old, &[("RELEASE", "v2026.12.1"), ("zz", "a file where the release has a folder")]);
        assert!(put_in(&new, &old, &t.join("data"), false).is_err());
        assert_eq!(std::fs::read_to_string(old.join("RELEASE")).unwrap(), "v2026.12.1");
        let _ = std::fs::remove_dir_all(t);
    }

    #[test]
    fn only_a_newer_release() {
        assert!(newer("v2026.12.9", Some("v2026.12.1")));
        assert!(newer("v2026.12.9.2", Some("v2026.12.9")));
        assert!(!newer("v2026.12.9", Some("v2026.12.9.1")), "the same release");
        assert!(!newer("v2026.12.1", Some("v2026.12.9")), "never back to an older one");
        assert!(newer("v2026.12.1", None), "a setup that stopped before its tag");
        assert!(!newer("latest", Some("v2026.12.1")));
    }
}

#[cfg(test)]
mod cross {
    /// A zip signed by tools/release/release_key.mjs is good here too (SIMEON_CROSS_ZIP, _TAG; run with --ignored).
    #[test]
    #[ignore]
    fn signed_by_the_release_tool() {
        let zip = std::fs::read(std::env::var("SIMEON_CROSS_ZIP").unwrap()).unwrap();
        let sig = std::fs::read_to_string(std::env::var("SIMEON_CROSS_ZIP").unwrap() + ".sig").unwrap();
        assert!(super::signed(&zip, &std::env::var("SIMEON_CROSS_TAG").unwrap(), &sig));
    }
}
