//! Simeon's folder on a computer without the Mac installer (Windows): the app sets it up itself.
//!
//! The Mac has `curl … | bash` (site/install.sh), which puts the release's Simeon.zip in ~/Simeon and
//! keeps it up to date. Here the app does the same: the first time, it downloads the latest Simeon.zip
//! from github.com/samueltruscott/getsimeon and unpacks it to %USERPROFILE%\Simeon; after that, when a
//! newer release is out, it puts the new one in, keeping what's the student's exactly as install.sh
//! does (each plan's folder, the study page, the engine's Python, .simeon-tmp). The zip is the Mac's (its
//! Mac app inside goes unused here): one release for both.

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
/// is set up or put in (ReleaseSignature.swift on a Mac), so someone who got into the GitHub account still
/// couldn't put their own code on students' computers. SIMEON_RELEASE_PUB stands in, in a test.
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
        if f.is_dir() {
            let _ = std::fs::create_dir_all(&out);
            continue;
        }
        if let Some(p) = out.parent() {
            let _ = std::fs::create_dir_all(p);
        }
        let mut data = Vec::new();
        f.read_to_end(&mut data).map_err(|e| e.to_string())?;
        if f.unix_mode().map(|m| m & 0o170000 == 0o120000).unwrap_or(false) {
            continue; // a symlink (inside the Mac app): not needed here
        }
        let _ = std::fs::write(&out, data);
    }
    let new = tmp.join("Simeon");
    if !new.join("src").join("build_app.py").is_file() {
        return Err(tr("The download doesn't look like Simeon.", "Nedladdningen ser inte ut som Simeon.", "De download lijkt niet op Simeon."));
    }
    Ok(new)
}

/// Copies `from` over `to`, leaving out what's the student's (install.sh's rsync --exclude list).
fn put_in(from: &Path, to: &Path, top: bool) -> std::io::Result<()> {
    std::fs::create_dir_all(to)?;
    for e in std::fs::read_dir(from)?.flatten() {
        let name = e.file_name().to_string_lossy().to_string();
        if top && ["Simeon.html", "index.html", ".git", ".simeon-tmp"].contains(&name.as_str()) {
            continue;
        }
        let (src, dst) = (e.path(), to.join(&name));
        if src.is_dir() {
            // plans are the student's: only the template, the shared helpers and the loader update
            if src.ends_with(Path::new("src").join("subjects")) {
                std::fs::create_dir_all(&dst)?;
                for k in ["_template", "_lib"] {
                    if !src.join(k).is_dir() {
                        continue;
                    }
                    let _ = std::fs::remove_dir_all(dst.join(k));
                    put_in(&src.join(k), &dst.join(k), false)?;
                }
                for f in ["__init__.py", "README.md"] {
                    let _ = std::fs::copy(src.join(f), dst.join(f));
                }
                continue;
            }
            if src.ends_with(Path::new("local").join(".venv")) || src.ends_with(Path::new("local").join(".cache")) || src.ends_with(Path::new("local").join("out")) {
                continue;
            }
            put_in(&src, &dst, false)?;
        } else {
            std::fs::copy(&src, &dst)?;
        }
    }
    Ok(())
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
        put_in(&new, &root, true).map_err(|e| e.to_string())?;
        let _ = std::fs::remove_dir_all(new.parent().unwrap());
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
    if have.as_deref() == Some(latest.as_str()) {
        return Ok(None);
    }
    let mut busy = BUSY.lock().unwrap();
    if *busy {
        return Ok(None);
    }
    *busy = true;
    let r = (|| {
        let new = download(Some(app))?;
        put_in(&new, &root, true).map_err(|e| e.to_string())?;
        let _ = std::fs::remove_dir_all(new.parent().unwrap());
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

    #[test]
    fn keeps_what_is_the_students() {
        let t = std::env::temp_dir().join(format!("simeon-setup-{}", std::process::id()));
        let (new, old) = (t.join("new"), t.join("old"));
        for (p, s) in [
            ("src/build_app.py", "new"),
            ("src/subjects/_template/x.py", "new"),
            ("src/subjects/__init__.py", "new"),
            ("src/subjects/fin/x.py", "THEIRS?"),
            ("Simeon.html", "new"),
            ("index.html", "new"),
        ] {
            std::fs::create_dir_all(new.join(p).parent().unwrap()).unwrap();
            std::fs::write(new.join(p), s).unwrap();
        }
        for (p, s) in [("src/build_app.py", "old"), ("src/subjects/fin/x.py", "mine"), ("Simeon.html", "mine"), ("index.html", "mine"), ("local/.venv/x", "mine")] {
            std::fs::create_dir_all(old.join(p).parent().unwrap()).unwrap();
            std::fs::write(old.join(p), s).unwrap();
        }
        put_in(&new, &old, true).unwrap();
        let r = |p: &str| std::fs::read_to_string(old.join(p)).unwrap();
        assert_eq!(r("src/build_app.py"), "new");
        assert_eq!(r("src/subjects/_template/x.py"), "new");
        assert_eq!(r("src/subjects/fin/x.py"), "mine");
        assert_eq!(r("Simeon.html"), "mine");
        assert_eq!(r("index.html"), "mine");
        assert_eq!(r("local/.venv/x"), "mine");
        let _ = std::fs::remove_dir_all(t);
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
