//! Where the app keeps what it knows: its settings (what UserDefaults holds for the Mac app) in
//! `settings.json`, and the Simeon folder it works in. Beside the backups, in the user's own app
//! data: %APPDATA%\Simeon on Windows, ~/Library/Application Support/Simeon on a Mac (the same
//! place the Swift app keeps its backups and today.json, so the two read each other's).

use serde_json::{Map, Value};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// The app's own folder. SIMEON_DATA_DIR moves it, for tests.
pub fn data_dir() -> PathBuf {
    if let Ok(d) = std::env::var("SIMEON_DATA_DIR") {
        return PathBuf::from(d);
    }
    dirs::data_dir().unwrap_or_else(|| home().join(".simeon")).join("Simeon")
}

pub fn home() -> PathBuf {
    dirs::home_dir().unwrap_or_else(|| PathBuf::from("."))
}

static SETTINGS: Mutex<Option<Map<String, Value>>> = Mutex::new(None);

fn settings_file() -> PathBuf {
    data_dir().join("settings.json")
}

fn with<R>(f: impl FnOnce(&mut Map<String, Value>) -> R) -> R {
    let mut guard = SETTINGS.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_none() {
        let m = std::fs::read(settings_file())
            .ok()
            .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default();
        *guard = Some(m);
    }
    f(guard.as_mut().unwrap())
}

pub fn get(key: &str) -> Option<Value> {
    with(|m| m.get(key).cloned())
}

pub fn get_str(key: &str) -> String {
    get(key).and_then(|v| v.as_str().map(String::from)).unwrap_or_default()
}

pub fn get_bool(key: &str) -> bool {
    get(key).and_then(|v| v.as_bool()).unwrap_or(false)
}

pub fn all() -> Map<String, Value> {
    with(|m| m.clone())
}

/// Kept at once (written atomically), so a crash never loses a setting.
pub fn set(key: &str, value: Value) {
    let snapshot = with(|m| {
        if value.is_null() {
            m.remove(key);
        } else {
            m.insert(key.to_string(), value);
        }
        m.clone()
    });
    let _ = write_atomic(&settings_file(), &serde_json::to_vec_pretty(&Value::Object(snapshot)).unwrap_or_default());
}

pub fn write_atomic(path: &Path, data: &[u8]) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("tmp-simeon");
    std::fs::write(&tmp, data)?;
    std::fs::rename(&tmp, path)
}

/// Simeon's study page in its folder: Simeon.html, or index.html (its name until Oct 2026) in a copy not yet built
/// again since it was renamed.
pub fn study_page(root: &Path) -> PathBuf {
    let page = root.join("Simeon.html");
    if page.is_file() { page } else { root.join("index.html") }
}

/// Does this look like a Simeon folder (the copy handed out, or the repo)?
pub fn is_simeon_root(p: &Path) -> bool {
    p.join("src").join("build_app.py").is_file()
}

/// The Simeon folder: the one chosen in Settings, SIMEON_ROOT, ~/Simeon (where the installer puts
/// it), or, running from the repo, the repo itself.
pub fn simeon_root() -> Option<PathBuf> {
    let mut tries: Vec<PathBuf> = vec![];
    let chosen = get_str("simeonRoot");
    if !chosen.is_empty() {
        tries.push(PathBuf::from(chosen));
    }
    if let Ok(r) = std::env::var("SIMEON_ROOT") {
        tries.push(PathBuf::from(r));
    }
    tries.push(setup_dir());
    // desktop/src-tauri, two up: the repo, when run with `cargo tauri dev` (not while trying the setup)
    if std::env::var("SIMEON_SETUP_DIR").is_err() {
        tries.push(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join(".."));
    }
    tries.into_iter().find(|p| is_simeon_root(p)).map(|p| p.canonicalize().unwrap_or(p)).map(strip_unc)
}

/// Where the app sets Simeon up, when it does (setup.rs): ~/Simeon, as on a Mac; SIMEON_SETUP_DIR to try
/// it somewhere else.
pub fn setup_dir() -> PathBuf {
    std::env::var("SIMEON_SETUP_DIR").map(PathBuf::from).unwrap_or_else(|_| home().join("Simeon"))
}

/// Windows' canonical paths start \\?\, which Python and the assistants don't all take.
pub fn strip_unc(p: PathBuf) -> PathBuf {
    let s = p.to_string_lossy().to_string();
    match s.strip_prefix(r"\\?\") {
        Some(rest) => PathBuf::from(rest),
        None => p,
    }
}

pub fn today_iso() -> String {
    chrono::Local::now().format("%Y-%m-%d").to_string()
}

/// A short name no other file here has: the time, and a count.
pub fn uid() -> String {
    use std::sync::atomic::{AtomicU64, Ordering};
    static N: AtomicU64 = AtomicU64::new(0);
    let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_micros()).unwrap_or(0);
    format!("{:x}{:x}", t, N.fetch_add(1, Ordering::Relaxed))
}

/// What the installer brings besides the app, when it does (a Windows install: Node.js and Python
/// in resources/, for a computer without them). Set once the app starts.
pub static RESOURCES: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();

pub fn bundled(name: &str) -> Option<PathBuf> {
    RESOURCES.get().map(|r| r.join(name)).filter(|p| p.exists())
}
