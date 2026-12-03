//! Which assistant Simeon talks to (Assistant.swift): Claude Code on a Claude account, or ChatGPT
//! Codex on a ChatGPT one. Both are local programs that take a prompt and hand back text; this is
//! the one file that knows how they differ. The flags are the part most likely to age: if one
//! starts refusing to run, check `claude --help` / `codex exec --help` and fix it here, and in
//! Assistant.swift.

use crate::lang::tr;
use crate::proc;
use crate::store;
use regex::Regex;
use serde::Serialize;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Assistant {
    Claude,
    Codex,
    /// Ollama, on this computer: Codex run on a local model (`--oss --local-provider ollama`), so it reads and
    /// builds as Codex does and nothing leaves the computer (Assistant.swift's .ollama).
    Ollama,
}

impl Assistant {
    pub fn from(raw: &str) -> Assistant {
        match raw {
            "codex" => Assistant::Codex,
            "ollama" => Assistant::Ollama,
            _ => Assistant::Claude,
        }
    }
    /// The one chosen in Settings → Connection.
    pub fn chosen() -> Assistant {
        Assistant::from(&store::get_str("assistant"))
    }
    pub fn raw(self) -> &'static str {
        match self {
            Assistant::Claude => "claude",
            Assistant::Codex => "codex",
            Assistant::Ollama => "ollama",
        }
    }
    /// The program it runs: Ollama runs Codex.
    pub fn binary(self) -> &'static str {
        if self == Assistant::Claude {
            "claude"
        } else {
            "codex"
        }
    }
    /// Runs on this computer, nothing sent to an AI company.
    pub fn local(self) -> bool {
        self == Assistant::Ollama
    }
    pub fn name(self) -> &'static str {
        match self {
            Assistant::Claude => "Claude Code",
            Assistant::Codex => "ChatGPT Codex",
            Assistant::Ollama => "Ollama",
        }
    }
    pub fn account(self) -> &'static str {
        match self {
            Assistant::Claude => "Claude",
            Assistant::Codex => "ChatGPT",
            Assistant::Ollama => "Ollama",
        }
    }

    // ----- finding it

    fn installs(self) -> Vec<PathBuf> {
        let home = store::home();
        let b = self.binary();
        let mut v: Vec<PathBuf> = vec![];
        if cfg!(windows) {
            v.push(home.join(".local").join("bin").join(format!("{b}.exe")));
            if let Ok(a) = std::env::var("APPDATA") {
                v.push(PathBuf::from(&a).join("npm").join(format!("{b}.cmd")));
            }
            if let Ok(l) = std::env::var("LOCALAPPDATA") {
                v.push(PathBuf::from(&l).join("Programs").join(b).join(format!("{b}.exe")));
            }
        } else {
            v.push(home.join(".local/bin").join(b));
            if self == Assistant::Claude {
                v.push(home.join(".claude/local/claude"));
            } else {
                v.push(home.join(".codex/bin/codex"));
                v.push(home.join(".bun/bin/codex"));
                v.push(home.join(".cargo/bin/codex"));
            }
            v.push(PathBuf::from("/opt/homebrew/bin").join(b));
            v.push(PathBuf::from("/usr/local/bin").join(b));
            v.push(home.join(".npm-global/bin").join(b));
        }
        v
    }

    /// The one set in Settings, else every copy found, asked its version, and the newest used
    /// (remembered for the session; `fresh` looks again).
    pub fn find(self, fresh: bool) -> Option<PathBuf> {
        let custom = store::get_str("binPath");
        if !custom.is_empty() {
            let p = PathBuf::from(custom);
            return proc::is_program(&p).then_some(p);
        }
        static CHOSEN: Mutex<Option<HashMap<Assistant, PathBuf>>> = Mutex::new(None);
        if !fresh {
            if let Some(p) = CHOSEN.lock().unwrap().as_ref().and_then(|m| m.get(&self).cloned()) {
                if proc::is_program(&p) {
                    return Some(p);
                }
            }
        }
        let mut all: Vec<PathBuf> = self.installs().into_iter().filter(|p| proc::is_program(p)).collect();
        // the Claude desktop app's own copy, on a Mac (on Windows it's only for that app: the
        // one Install and sign in puts in ~/.local/bin is used)
        if self == Assistant::Claude && !cfg!(windows) {
            if let Some(p) = desktop_copy() {
                all.push(p);
            }
        }
        if let Some(p) = proc::which(self.binary()) {
            all.push(p);
        }
        let mut seen = std::collections::HashSet::new();
        all.retain(|p| seen.insert(p.canonicalize().unwrap_or(p.clone())));
        let best = newest(&all, version)?;
        CHOSEN.lock().unwrap().get_or_insert_with(HashMap::new).insert(self, best.clone());
        Some(best)
    }

    // ----- signing in

    /// true signed in, false signed out, None when it can't be told.
    pub fn signed_in(self, bin: &Path) -> Option<bool> {
        match self {
            Assistant::Claude => {
                let r = proc::capture(bin, &["auth", "status", "--json"], Duration::from_secs(20))?;
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(&r.out) {
                    if let Some(b) = v.get("loggedIn").and_then(|b| b.as_bool()) {
                        return Some(b);
                    }
                }
                reads_signed_out(&r).then_some(false)
            }
            Assistant::Codex => {
                let r = proc::capture(bin, &["login", "status"], Duration::from_secs(20))?;
                if reads_signed_out(&r) {
                    return Some(false);
                }
                if reads_unsupported(&r) {
                    return None;
                }
                Some(r.status == 0)
            }
            // "signed in": Ollama running, with a model that fits this computer
            Assistant::Ollama => Some(!ollama_models().unwrap_or_default().is_empty()),
        }
    }

    // ----- asking it something

    /// Ask Simeon: a prompt in, plain text out, nothing allowed to touch the machine. Claude Code
    /// denies tools by name; Codex's lever is the sandbox, so the ask runs in an empty folder.
    /// The prompt itself goes in on stdin (`-p` with none given, Codex's `-`), never as an argument:
    /// on Windows an argument goes through cmd for an npm install, which cuts it at the first line
    /// and runs what follows a `>` or `&`, and a command line holds at most 32,767 characters.
    pub fn ask_arguments(self, pictures: &[String]) -> Vec<String> {
        let s = |x: &str| x.to_string();
        match self {
            Assistant::Claude => {
                let mut a = vec![s("-p"), s("--output-format"), s("text"), s("--no-session-persistence"), s("--disallowedTools")];
                if pictures.is_empty() {
                    a.push(s("Read"));
                }
                for t in ["Bash", "Edit", "Write", "Glob", "Grep", "Task", "WebFetch", "WebSearch", "NotebookEdit"] {
                    a.push(s(t));
                }
                if !pictures.is_empty() {
                    a.extend([s("--allowedTools"), s("Read")]);
                }
                a
            }
            Assistant::Codex | Assistant::Ollama => {
                let mut a = vec![
                    s("exec"),
                    s("-"),
                    s("--sandbox"),
                    s("read-only"),
                    s("-c"),
                    s("approval_policy=\"never\""),
                    s("--skip-git-repo-check"),
                ];
                a.extend(windows_sandbox());
                for p in pictures {
                    a.extend([s("-i"), p.clone()]);
                }
                if self == Assistant::Ollama {
                    a.extend(ollama_flags(&store::get_str("model")));
                }
                a
            }
        }
    }

    // ----- building a subject

    /// Codex has no skills: its prompt carries the procedure itself.
    pub fn needs_skill_inlined(self) -> bool {
        self != Assistant::Claude
    }
    /// Codex prints what it's doing as plain text; Claude Code streams JSON.
    pub fn streams_json(self) -> bool {
        self == Assistant::Claude
    }

    /// The prompt goes in on stdin, as for ask_arguments.
    pub fn build_arguments(self, root: &Path, source_dir: &str, also_read: &[String], model: &str, effort: &str) -> Vec<String> {
        let s = |x: &str| x.to_string();
        let mut a: Vec<String>;
        match self {
            Assistant::Claude => {
                a = vec![s("-p"), s("--output-format"), s("stream-json"), s("--verbose"), s("--permission-mode"), s("acceptEdits")];
                for d in std::iter::once(source_dir).chain(also_read.iter().map(|x| x.as_str())) {
                    if !d.is_empty() {
                        a.extend([s("--add-dir"), s(d)]);
                    }
                }
                a.push(s("--allowedTools"));
                for t in [
                    "Read", "Write", "Edit", "Glob", "Grep", "Skill", "Task", "Agent",
                    "Bash(python3:*)", "Bash(python:*)", "Bash(node:*)",
                    "Bash(ls:*)", "Bash(mkdir:*)", "Bash(unzip:*)", "Bash(tail:*)", "Bash(head:*)", "Bash(wc:*)", "Bash(cat:*)",
                ] {
                    a.push(s(t));
                }
                // Simeon's Python every way a build writes it: from the Simeon folder, from inside
                // local/ after a `cd local`, or by its whole path (and on Windows in Git Bash or
                // PowerShell): a rule matches only the command as written, and a build stops on the
                // first one it isn't allowed (job.log)
                a.extend(if cfg!(windows) { windows_python_rules(root) } else { python_rules(root) });
                if !model.is_empty() {
                    a.extend([s("--model"), s(model)]);
                }
                if !effort.is_empty() {
                    a.extend([s("--effort"), s(effort)]);
                }
            }
            Assistant::Codex | Assistant::Ollama => {
                // On Windows a build runs without Codex's sandbox, as Claude Code runs there: its Windows
                // sandbox, even "unelevated", came out read-only on new PCs, refused every command, and the
                // first plan failed until Continue building ran it again without one
                let full = cfg!(windows);
                a = vec![
                    s("exec"),
                    s("-"),
                    s("--sandbox"),
                    s(if full { "danger-full-access" } else { "workspace-write" }),
                    s("-c"),
                    s("approval_policy=\"never\""),
                    s("--skip-git-repo-check"),
                    // lighter on a ChatGPT plan's limits (Assistant.swift, codexCompactAt)
                    s("-c"),
                    format!("model_auto_compact_token_limit={CODEX_COMPACT_AT}"),
                    s("-c"),
                    format!("tool_output_token_limit={CODEX_OUTPUT_CAP}"),
                ];
                for d in std::iter::once(source_dir).chain(also_read.iter().map(|x| x.as_str())) {
                    if !d.is_empty() {
                        a.extend([s("--add-dir"), s(d)]);
                    }
                }
                if !full {
                    a.extend(windows_sandbox());
                }
                if self == Assistant::Ollama {
                    a.extend(ollama_flags(model));
                    return a;
                }
                if !model.is_empty() {
                    a.extend([s("--model"), s(model)]);
                }
                if !effort.is_empty() {
                    a.extend([s("-c"), format!("model_reasoning_effort=\"{effort}\"")]);
                }
            }
        }
        a
    }

    // ----- models

    /// The models this copy can use, as (id, name, what it's good for).
    pub fn available_models(self, bin: Option<&Path>) -> Vec<(String, String, String)> {
        match self {
            Assistant::Claude => {
                let ids = bin.map(model_ids_in).unwrap_or_default();
                let found = claude_models(&ids);
                if found.is_empty() {
                    vec![
                        ("claude-opus-5-5".into(), "Opus 5.5".into(), tr("the most careful reader", "den noggrannaste läsaren", "de zorgvuldigste lezer")),
                        ("claude-sonnet-5-5".into(), "Sonnet 5.5".into(), tr("faster, usually enough", "snabbare, räcker oftast", "sneller, meestal genoeg")),
                    ]
                } else {
                    found
                }
            }
            Assistant::Ollama => ollama_models()
                .unwrap_or_default()
                .into_iter()
                .map(|m| (m.clone(), m, tr("on this computer", "på den här datorn", "op deze computer")))
                .collect(),
            Assistant::Codex => {
                // the list Codex keeps once it has run; before that (just installed), Codex's own
                // catalog, which it prints without asking any model
                let cache = store::home().join(".codex").join("models_cache.json");
                // shared by every Codex on the computer: the Codex app's newer copy writes models this one may be too old
                // for, so it's read only when this copy wrote it (Assistant.codexCacheIsFor)
                let kept = std::fs::read(cache)
                    .ok()
                    .filter(|b| codex_cache_is_for(b, bin.and_then(version).as_deref()))
                    .map(|b| codex_models(&b))
                    .unwrap_or_default();
                if !kept.is_empty() {
                    return kept;
                }
                bin.and_then(|b| proc::capture(b, &["debug", "models"], Duration::from_secs(20)))
                    .map(|r| codex_models(r.out.as_bytes()))
                    .unwrap_or_default()
            }
        }
    }

    // ----- installing it

    /// The official installer, then the sign-in, as the student would type it.
    pub fn install_command(self) -> String {
        if cfg!(windows) {
            match self {
                Assistant::Claude => "irm https://claude.ai/install.ps1 | iex; claude auth login".into(),
                Assistant::Codex => "npm install -g @openai/codex; codex login".into(),
                Assistant::Ollama => format!("winget install --id Ollama.Ollama -e; npm install -g @openai/codex; ollama pull {}", ollama_suggested()),
            }
        } else {
            match self {
                Assistant::Claude => "curl -fsSL https://claude.ai/install.sh | bash && ~/.local/bin/claude auth login".into(),
                Assistant::Codex => "curl -fsSL https://chatgpt.com/codex/install.sh | sh && ~/.local/bin/codex login".into(),
                Assistant::Ollama => format!("curl -fsSL https://chatgpt.com/codex/install.sh | sh && ollama pull {}", ollama_suggested()),
            }
        }
    }

    pub fn sign_in_hint(self) -> String {
        match self {
            Assistant::Claude => tr(
                "Sign in with your Claude account (Pro or Max) and press Authorize.",
                "Logga in med ditt Claude-konto (Pro eller Max) och tryck på Authorize.",
                "Log in met je Claude-account (Pro of Max) en kies Authorize.",
            ),
            Assistant::Codex => tr(
                "Choose Sign in with ChatGPT, sign in, and allow ChatGPT Codex.",
                "Välj Sign in with ChatGPT, logga in och godkänn ChatGPT Codex.",
                "Kies Sign in with ChatGPT, log in, en sta ChatGPT Codex toe.",
            ),
            Assistant::Ollama => tr(
                "Ollama opens, and a model that fits this computer's memory downloads once.",
                "Ollama öppnas, och en modell som får plats i datorns minne laddas ner en gång.",
                "Ollama opent, en een model dat in het geheugen van deze computer past wordt één keer gedownload.",
            ),
        }
    }
}

// ----- Ollama, on this computer (Assistant.swift's Ollama half)

pub const OLLAMA_URL: &str = "http://127.0.0.1:11434";
/// What a build runs on where it fits: OpenAI's open model, made for agents like this one.
pub const OLLAMA_PREFERRED: &str = "gpt-oss:20b";

/// This computer's memory, in bytes (0 when it can't be told, which offers no model).
pub fn total_memory() -> u64 {
    static M: std::sync::OnceLock<u64> = std::sync::OnceLock::new();
    *M.get_or_init(|| {
        let out = if cfg!(windows) {
            proc::capture(Path::new("powershell"), &["-NoProfile", "-Command", "(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory"], Duration::from_secs(20))
        } else if cfg!(target_os = "macos") {
            proc::capture(Path::new("/usr/sbin/sysctl"), &["-n", "hw.memsize"], Duration::from_secs(5))
        } else {
            return std::fs::read_to_string("/proc/meminfo")
                .ok()
                .and_then(|t| t.lines().find(|l| l.starts_with("MemTotal")).and_then(|l| l.split_whitespace().nth(1)).and_then(|k| k.parse::<u64>().ok()))
                .map(|k| k * 1024)
                .unwrap_or(0);
        };
        out.and_then(|r| r.out.trim().parse().ok()).unwrap_or(0)
    })
}

/// What a model may take: the memory less 3 GB for everything else. A model bigger than this fills the memory
/// and freezes the whole computer (it did, on an 8 GB Mac with a 9.6 GB model), so it's never offered or run.
pub fn ollama_budget() -> u64 {
    total_memory().saturating_sub(3 * 1_073_741_824)
}
/// Plans need gpt-oss:20b's size to come out well; with less memory, a small model, and plans said to be rougher.
pub fn ollama_roomy() -> bool {
    total_memory() >= 15 * 1_073_741_824
}
pub fn ollama_suggested() -> &'static str {
    if ollama_roomy() {
        OLLAMA_PREFERRED
    } else {
        "llama3.2:3b"
    }
}

fn ollama_get(path: &str, body: Option<serde_json::Value>) -> Option<serde_json::Value> {
    let agent = ureq::AgentBuilder::new().timeout(Duration::from_secs(4)).build();
    let url = format!("{OLLAMA_URL}{path}");
    let r = match body {
        Some(b) => agent.post(&url).send_json(b),
        None => agent.get(&url).call(),
    };
    r.ok()?.into_json().ok()
}

/// Every model Ollama has here with its size, embedding models left out; None when Ollama isn't running.
pub fn ollama_all() -> Option<Vec<(String, u64)>> {
    let v = ollama_get("/api/tags", None)?;
    Some(
        v.get("models")?
            .as_array()?
            .iter()
            .filter_map(|m| {
                let n = m.get("name")?.as_str()?.to_string();
                (!n.contains("embed")).then_some((n, m.get("size").and_then(|s| s.as_u64()).unwrap_or(u64::MAX)))
            })
            .collect(),
    )
}

/// The models that fit this computer's memory (ollama_budget).
pub fn ollama_models() -> Option<Vec<String>> {
    let budget = ollama_budget();
    ollama_all().map(|all| all.into_iter().filter(|(_, size)| *size <= budget).map(|(n, _)| n).collect())
}

/// The one chosen if Ollama has it and it fits, else gpt-oss if it fits, else the first that fits; never one too big.
pub fn ollama_model(chosen: &str) -> Option<String> {
    let have = ollama_models().unwrap_or_default();
    if !chosen.is_empty() && have.iter().any(|m| m == chosen) {
        return Some(chosen.to_string());
    }
    have.iter().find(|m| m.starts_with("gpt-oss")).or(have.first()).cloned()
}

/// Can this model think before answering (/api/show's capabilities)?
pub fn ollama_thinks(model: &str) -> bool {
    ollama_get("/api/show", Some(serde_json::json!({"model": model})))
        .and_then(|v| v.get("capabilities").and_then(|c| c.as_array()).map(|c| c.iter().any(|x| x == "thinking")))
        .unwrap_or(false)
}

/// Codex's own folder when it runs on Ollama: one of Simeon's, never signed in. A Codex signed in to ChatGPT talks
/// to chatgpt.com even when its model is local; one never signed in talks only to Ollama on this computer.
pub fn ollama_codex_home() -> PathBuf {
    let d = store::data_dir().join("codex-local");
    let _ = std::fs::create_dir_all(&d);
    d
}

/// Codex's flags for running on Ollama. With no model that fits, one that can't exist, so Codex stops at once
/// with a clear error, never a frozen computer; a model that can't think is told not to.
pub fn ollama_flags(model: &str) -> Vec<String> {
    let s = |x: &str| x.to_string();
    let Some(m) = ollama_model(model) else { return vec![s("--oss"), s("--local-provider"), s("ollama"), s("-m"), s("no-model-fits-this-computer")] };
    let mut f = vec![s("--oss"), s("--local-provider"), s("ollama"), s("-m"), m.clone()];
    if !ollama_thinks(&m) {
        f.extend([s("-c"), s("model_reasoning_effort=\"none\"")]);
    }
    f
}

/// On Windows, Codex sandboxes its commands only once its Windows sandbox is set: unset, a session
/// comes out read-only and every command is refused. "unelevated" needs no administrator. Only Ask
/// uses it now (read-only, nothing to run); a build goes without the sandbox. Nothing on a Mac, where
/// Codex uses macOS's own sandbox.
pub fn windows_sandbox() -> Vec<String> {
    if cfg!(windows) {
        vec!["-c".into(), "windows.sandbox=\"unelevated\"".into()]
    } else {
        vec![]
    }
}

/// Every way Simeon's Python can be written on Windows, for Bash and for PowerShell.
/// Simeon's Python on a Mac (the Mac app's Assistant.pythonRules): from the Simeon folder, from
/// inside local/, or by its whole path.
pub fn python_rules(root: &Path) -> Vec<String> {
    let mut starts = vec!["local/.venv/bin/python".to_string(), "./local/.venv/bin/python".into(), ".venv/bin/python".into(), "./.venv/bin/python".into()];
    let whole = root.display().to_string();
    if !whole.is_empty() {
        starts.push(format!("{whole}/local/.venv/bin/python"));
    }
    starts.into_iter().map(|st| format!("Bash({st}:*)")).collect()
}

pub fn windows_python_rules(root: &Path) -> Vec<String> {
    let whole = root.display().to_string();
    let mut starts: Vec<String> = vec![];
    for base in [String::new(), "./".into(), ".\\".into(), format!("{}/", whole.replace('\\', "/")), format!("{whole}\\")] {
        for dir in ["local/.venv/bin/", "local/.venv/Scripts/", "local\\.venv\\bin\\", "local\\.venv\\Scripts\\"] {
            for exe in ["python", "python.exe"] {
                starts.push(format!("{base}{dir}{exe}"));
            }
        }
    }
    // from inside local/, after a `cd local`
    for base in ["", "./", ".\\"] {
        for dir in [".venv/bin/", ".venv/Scripts/", ".venv\\bin\\", ".venv\\Scripts\\"] {
            for exe in ["python", "python.exe"] {
                starts.push(format!("{base}{dir}{exe}"));
            }
        }
    }
    starts.extend(["py".into(), "python".into(), "python.exe".into(), "node.exe".into()]);
    starts.sort();
    starts.dedup();
    let mut out = vec![];
    for st in &starts {
        out.push(format!("Bash({st}:*)"));
        out.push(format!("PowerShell({st}:*)"));
        out.push(format!("PowerShell(& {st}:*)"));
    }
    out
}

pub const CODEX_COMPACT_AT: u32 = 160_000;
pub const CODEX_OUTPUT_CAP: u32 = 6_000;
/// What a Codex job is told, so it stays light on the student's ChatGPT limits.
pub const CODEX_LIGHT_LINE: &str = "Keep this light on the student's ChatGPT usage limits, because everything in this conversation \
is sent again at every step. Read files in parts (rg to find the place, then sed -n or head), never a whole long file \
when a part will do, and never print back a file you've just written. Keep what you'll need later in the work \
folder's files (PROGRESS.md and your drafts) as you go: this conversation is summed up when it grows long, \
and the files are what carries the detail.";

/// The Claude Code the Claude desktop app keeps for itself once its Code tab has been opened,
/// newest version first: <version>/claude.app, or <version>/<build id>/claude.app (Mac); on
/// Windows, <version>\claude.exe or <version>\<build id>\claude.exe under %APPDATA%\Claude.
pub fn desktop_copy() -> Option<PathBuf> {
    let base = if cfg!(windows) {
        PathBuf::from(std::env::var("APPDATA").ok()?).join("Claude").join("claude-code")
    } else {
        store::home().join("Library/Application Support/Claude/claude-code")
    };
    let mut versions: Vec<String> = std::fs::read_dir(&base).ok()?.flatten().map(|e| e.file_name().to_string_lossy().to_string()).collect();
    versions.sort_by(|a, b| cmp_versions(b, a));
    let inside = |d: &Path| -> PathBuf {
        if cfg!(windows) {
            d.join("claude.exe")
        } else {
            d.join("claude.app/Contents/MacOS/claude")
        }
    };
    for v in versions {
        let dir = base.join(&v);
        let mut subs: Vec<PathBuf> = vec![dir.clone()];
        let mut inner: Vec<PathBuf> = std::fs::read_dir(&dir)
            .map(|rd| rd.flatten().filter(|e| !e.file_name().to_string_lossy().starts_with('.')).map(|e| e.path()).collect())
            .unwrap_or_default();
        inner.sort();
        subs.extend(inner);
        if let Some(bin) = subs.iter().map(|d| inside(d)).find(|b| proc::is_program(b)) {
            return Some(bin);
        }
    }
    None
}

/// "2.1.286" from `claude --version` or `codex --version`.
pub fn version(bin: &Path) -> Option<String> {
    let r = proc::capture(bin, &["--version"], Duration::from_secs(8))?;
    let text = format!("{} {}", r.out, r.err);
    Regex::new(r"\d+\.\d+\.\d+").unwrap().find(&text).map(|m| m.as_str().to_string())
}

fn cmp_versions(a: &str, b: &str) -> std::cmp::Ordering {
    let p = |s: &str| s.split('.').map(|x| x.parse::<u64>().unwrap_or(0)).collect::<Vec<_>>();
    p(a).cmp(&p(b))
}

/// The newest of several copies; one whose version can't be read counts as oldest, a tie keeps
/// the order they were found in.
pub fn newest(bins: &[PathBuf], version: impl Fn(&Path) -> Option<String>) -> Option<PathBuf> {
    if bins.len() <= 1 {
        return bins.first().cloned();
    }
    let v: Vec<Option<String>> = bins.iter().map(|b| version(b)).collect();
    let mut best = 0;
    for i in 1..bins.len() {
        let newer = match (&v[i], &v[best]) {
            (None, _) => false,
            (Some(_), None) => true,
            (Some(a), Some(b)) => cmp_versions(a, b) == std::cmp::Ordering::Greater,
        };
        if newer {
            best = i;
        }
    }
    Some(bins[best].clone())
}

fn reads_signed_out(r: &proc::Capture) -> bool {
    let all = format!("{} {}", r.out, r.err).to_lowercase();
    ["not logged in", "not signed in", "not authenticated", "please log in", "run `codex login`", "run 'codex login'"]
        .iter()
        .any(|s| all.contains(s))
}

fn reads_unsupported(r: &proc::Capture) -> bool {
    let all = format!("{} {}", r.out, r.err).to_lowercase();
    ["unrecognized", "unknown command", "unexpected argument", "usage:"].iter().any(|s| all.contains(s))
}

/// The same company's chat app is on this computer (the Claude app, the ChatGPT app), which students take for
/// Claude Code or Codex: where the assistant isn't found, the window says they're different (AppKit's
/// Assistant.chatApp on a Mac).
pub fn chat_app(who: Assistant) -> bool {
    let home = store::home();
    let env = |k: &str| std::env::var(k).ok().map(PathBuf::from);
    match who {
        Assistant::Claude if cfg!(windows) => {
            env("APPDATA").map_or(false, |a| a.join("Claude").is_dir()) || env("LOCALAPPDATA").map_or(false, |l| l.join("AnthropicClaude").is_dir())
        }
        Assistant::Claude => [PathBuf::from("/Applications/Claude.app"), home.join("Applications/Claude.app")].iter().any(|p| p.exists()),
        Assistant::Codex if cfg!(windows) => env("LOCALAPPDATA").map_or(false, |l| {
            std::fs::read_dir(l.join("Packages")).map_or(false, |rd| rd.flatten().any(|e| e.file_name().to_string_lossy().starts_with("OpenAI.ChatGPT")))
        }),
        Assistant::Codex => [PathBuf::from("/Applications/ChatGPT.app"), home.join("Applications/ChatGPT.app")].iter().any(|p| p.exists()),
        Assistant::Ollama => false,
    }
}

/// A 502, 503 or 529 said as a status ("API Error: 529", "status code 503", "HTTP/1.1 502"), not a course code
/// (BE502) or a figure (1 529). On lower-cased text. BuildRunner.busyCode on a Mac: the same pattern.
pub fn busy_code(t: &str) -> bool {
    Regex::new(r"(?:error|status|code|http)(?:/\d\.\d)?[^a-z0-9]{0,6}(?:502|503|529)\b").unwrap().is_match(t)
}

/// What to do about a job that stopped, when what it said last is a known problem (no internet, the service
/// busy, the disk full, Git missing, a file it couldn't open, Ollama not running); None when it isn't one.
/// BuildRunner.fixFor on a Mac says the same.
pub fn fix_for(text: &str, who: Assistant) -> Option<String> {
    let t = text.to_lowercase();
    let has = |ws: &[&str]| ws.iter().any(|w| t.contains(w));
    let again = tr("then try again: what's done so far is kept.", "försök sedan igen: det som är gjort hittills sparas.", "probeer het dan opnieuw: wat al gedaan is blijft bewaard.");
    if who.local() && has(&["econnrefused", "connection refused", "11434", "could not connect to ollama", "ollama is not running"]) {
        return Some(format!("{} {again}", tr("Ollama isn't running. Open the Ollama app,", "Ollama körs inte. Öppna Ollama-appen,", "Ollama draait niet. Open de Ollama-app,")));
    }
    if has(&["enospc", "no space left", "disk full", "not enough space", "there is not enough space"]) {
        return Some(format!("{} {again}", tr(
            "Your disk is full. Free up some space (empty the Bin, delete big downloads you don't need),",
            "Disken är full. Frigör lite utrymme (töm papperskorgen, radera stora nedladdningar du inte behöver),",
            "Je schijf is vol. Maak wat ruimte vrij (leeg de prullenbak, verwijder grote downloads die je niet nodig hebt),")));
    }
    if cfg!(windows) && has(&["git-bash", "git bash", "requires git", "bash.exe"]) {
        return Some(format!("{} {again}", tr(
            "Claude Code needs Git for Windows. Install it from git-scm.com (the options it suggests are fine), restart Simeon,",
            "Claude Code behöver Git för Windows. Installera det från git-scm.com (alternativen det föreslår går bra), starta om Simeon,",
            "Claude Code heeft Git voor Windows nodig. Installeer het via git-scm.com (de voorgestelde opties zijn goed), start Simeon opnieuw,")));
    }
    if has(&["enotfound", "getaddrinfo", "could not resolve host", "network error", "fetch failed", "econnreset", "etimedout",
             "connection error", "unable to connect", "network is unreachable", "no internet"]) {
        return Some(format!("{} {again}", tr("The internet dropped out partway. Check your Wi-Fi,", "Internet försvann på vägen. Kolla ditt wifi,", "Het internet viel halverwege weg. Controleer je wifi,")));
    }
    if has(&["overloaded", "service unavailable", "internal server error", "api error: 500", "bad gateway"]) || busy_code(&t) {
        let c = match who { Assistant::Claude => "Anthropic", Assistant::Codex => "OpenAI", Assistant::Ollama => "Ollama" };
        return Some(format!("{} {again}", tr(
            &format!("{c}'s service was busy or down for a moment. Nothing's wrong at your end: wait a few minutes,"),
            &format!("{c}s tjänst var upptagen eller nere en stund. Inget är fel hos dig: vänta några minuter,"),
            &format!("De dienst van {c} was even druk of onbereikbaar. Bij jou is er niets mis: wacht een paar minuten,"))));
    }
    if has(&["permission denied", "eacces", "eperm", "access is denied", "operation not permitted", "being used by another process"]) {
        return Some(format!("{} {again}", tr(
            &format!("{} wasn't allowed to open a file it needed. Close anything that has the course's files open (Word, Excel, a PDF reader),", who.name()),
            &format!("{} fick inte öppna en fil den behövde. Stäng det som har kursens filer öppna (Word, Excel, en PDF-läsare),", who.name()),
            &format!("{} mocht een bestand dat hij nodig had niet openen. Sluit wat de bestanden van de cursus open heeft (Word, Excel, een pdf-lezer),", who.name()))));
    }
    None
}

/// A failure that comes down to being signed out, however each version words it.
pub fn signed_out(error: &str) -> bool {
    let e = error.to_lowercase();
    [
        "not logged in", "not signed in", "please run /login", "run /login", "oauth token has expired", "token has expired",
        "invalid api key", "authentication_error", "authentication failed", "invalid bearer token", "please log in",
        "session expired", "401 unauthorized", "run `codex login`", "run 'codex login'", "codex login",
    ]
    .iter()
    .any(|s| e.contains(s))
        || Regex::new(r"(api error|status|status code|http)\W{0,3}401\b").unwrap().is_match(&e)
}

/// The assistant stopped because the student's usage ran out (BuildCheckpoint.usageRanOut).
pub fn usage_ran_out(text: &str) -> bool {
    let t = text.to_lowercase();
    [
        "usage limit", "hit your limit", "limit reached", "reached your limit", "out of extra usage", "rate limit", "rate_limit",
        "too many requests", "quota", "credit balance is too low", "upgrade to pro", "usage cap",
    ]
    .iter()
    .any(|s| t.contains(s))
}

/// When usage comes back, as said ("resets 3pm", "try again in 2 hours"), or a time from the
/// number Claude Code puts after "|"; "" when it doesn't say.
pub fn resets_when(text: &str) -> String {
    if let Some(c) = Regex::new(r"\|(\d{10})\b").unwrap().captures(text) {
        if let Ok(secs) = c[1].parse::<i64>() {
            if let Some(t) = chrono::DateTime::from_timestamp(secs, 0) {
                let local = t.with_timezone(&chrono::Local);
                let today = chrono::Local::now().date_naive() == local.date_naive();
                return local.format(if today { "%H:%M" } else { "%d %b %H:%M" }).to_string();
            }
        }
    }
    for p in [r"(?i)resets?\s+(at\s+)?[^.\n·|]{1,40}", r"(?i)try again (in|at|after)\s+[^.\n·|]{1,40}"] {
        if let Some(m) = Regex::new(p).unwrap().find(text) {
            return m.as_str().trim().to_string();
        }
    }
    String::new()
}

/// Every "claude-<family>-<n>" written into the program, without the dated ones.
pub fn model_ids_in(bin: &Path) -> Vec<String> {
    let real = bin.canonicalize().unwrap_or(bin.to_path_buf());
    let Ok(bytes) = std::fs::read(&real) else { return vec![] };
    let text = String::from_utf8_lossy(&bytes);
    let any = Regex::new(r"claude-(opus|sonnet|haiku|fable)-[0-9][0-9-]*").unwrap();
    let ok = Regex::new(r"^claude-[a-z]+-\d+(-\d{1,2})?$").unwrap();
    let mut out: Vec<String> = vec![];
    for m in any.find_iter(&text) {
        let id = m.as_str().trim_matches('-').to_string();
        if ok.is_match(&id) && !out.contains(&id) {
            out.push(id);
        }
    }
    out
}

/// The ones worth offering: the newest of each family (and the Opus before it), most careful
/// first, from the newest generation or the one before.
pub fn claude_models(ids: &[String]) -> Vec<(String, String, String)> {
    struct M {
        id: String,
        family: String,
        major: i32,
        minor: i32,
    }
    let ms: Vec<M> = ids
        .iter()
        .filter_map(|id| {
            let p: Vec<&str> = id.split('-').collect();
            if p.len() < 3 || p[0] != "claude" {
                return None;
            }
            let major = p[2].parse().ok()?;
            Some(M { id: id.clone(), family: p[1].into(), major, minor: p.get(3).and_then(|x| x.parse().ok()).unwrap_or(0) })
        })
        .collect();
    let Some(top) = ms.iter().map(|m| m.major).max() else { return vec![] };
    let newest = |f: &str, skip: usize| -> Option<&M> {
        let mut all: Vec<&M> = ms.iter().filter(|m| m.family == f && m.major >= top - 1).collect();
        all.sort_by_key(|m| std::cmp::Reverse((m.major, m.minor)));
        all.get(skip).copied()
    };
    let mut out = vec![];
    if let Some(o) = newest("opus", 0) {
        out.push((o.id.clone(), model_name(&o.id), tr("the most careful reader", "den noggrannaste läsaren", "de zorgvuldigste lezer")));
    }
    if let Some(o) = newest("opus", 1) {
        out.push((o.id.clone(), model_name(&o.id), tr("the Opus before it", "Opus före den", "de Opus van daarvoor")));
    }
    for f in ["fable", "sonnet", "haiku"] {
        if let Some(m) = newest(f, 0) {
            let blurb = match f {
                "sonnet" => tr("faster, usually enough", "snabbare, räcker oftast", "sneller, meestal genoeg"),
                "haiku" => tr("the quickest, for a light course", "snabbast, för en lätt kurs", "de snelste, voor een lichte cursus"),
                _ => tr("another of Claude's models", "en annan av Claudes modeller", "een ander model van Claude"),
            };
            out.push((m.id.clone(), model_name(&m.id), blurb));
        }
    }
    out
}

/// Codex's own list: the models it shows its users, as it names them.
pub fn codex_models(cache: &[u8]) -> Vec<(String, String, String)> {
    let Ok(v) = serde_json::from_slice::<serde_json::Value>(cache) else { return vec![] };
    let Some(list) = v.get("models").and_then(|m| m.as_array()) else { return vec![] };
    // in Codex's own order: its ranking ("priority", 1 the model its picker recommends), the retiring ("upgrade") last
    let mut ranked: Vec<&serde_json::Value> = list.iter().collect();
    ranked.sort_by_key(|m| (m.get("upgrade").is_some_and(|u| u.is_object()), m.get("priority").and_then(|p| p.as_u64()).unwrap_or(u64::MAX)));
    ranked
        .into_iter()
        .filter_map(|m| {
            let slug = m.get("slug")?.as_str()?.to_string();
            if m.get("visibility").and_then(|x| x.as_str()).unwrap_or("list") != "list" {
                return None;
            }
            let name = m.get("display_name").and_then(|x| x.as_str()).unwrap_or(&slug).to_string();
            let mut about = m.get("description").and_then(|x| x.as_str()).unwrap_or("").to_string();
            if about.chars().count() > 60 {
                about = about.chars().take(58).collect::<String>().trim().to_string() + "…";
            }
            Some((slug, name, about))
        })
        .collect()
}

/// Whether Codex's list was written by this copy of it ("client_version"). With no version to compare, trusted.
pub fn codex_cache_is_for(cache: &[u8], version: Option<&str>) -> bool {
    let (Some(v), Ok(obj)) = (version, serde_json::from_slice::<serde_json::Value>(cache)) else { return true };
    obj.get("client_version").and_then(|w| w.as_str()).map_or(true, |w| w == v)
}

/// Codex turned down the model it was asked for (Assistant.modelRefused): its list can name a model the
/// student's plan can't use ("… is not supported when using Codex with a ChatGPT account", model_not_found).
pub fn model_refused(text: &str) -> bool {
    let t = text.to_lowercase();
    t.contains("model_not_found") || t.contains("model_not_in_accessible_catalog") || (t.contains("model is not supported") && t.contains("codex"))
        // Claude Code: "There's an issue with the selected model (…). It may not exist or you may not have access to it."
        || t.contains("issue with the selected model") || t.contains("may not exist or you may not have access")
        || (t.contains("not_found_error") && t.contains("model"))
}

/// Older than the model asked for needs (Assistant.tooOld): "… does not support this model; version 2.1.280 or newer is required."
pub fn too_old(error: &str) -> bool {
    let e = error.to_lowercase();
    e.contains("does not support this model") || (e.contains("or newer is required") && e.contains("version"))
}

/// A failure Simeon mends by itself, by updating the assistant (Assistant.canHeal): too old for the model. Not Ollama.
pub fn can_heal(who: Assistant, _bin: &Path, said: &str) -> bool {
    match who {
        Assistant::Codex => model_refused(said) || too_old(said),
        Assistant::Claude => too_old(said) || model_refused(said), // the Claude app's copy: started again on a model it knows
        Assistant::Ollama => false,
    }
}

/// Kept up to date by Simeon (Assistant.keepCurrent): once a day, when the app opens, `codex update` or `claude update`
/// in the background. Not the Claude Code inside the Claude app, not Ollama's Codex.
pub fn keep_current(who: Assistant) {
    if who == Assistant::Ollama {
        return;
    }
    let Some(bin) = who.find(false) else { return };
    if who == Assistant::Claude && desktop_copy().as_deref() == Some(bin.as_path()) {
        return;
    }
    let key = format!("assistantUpdated.{}", who.raw());
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let last = store::get(&key).and_then(|v| v.as_u64()).unwrap_or(0);
    if now.saturating_sub(last) < 20 * 3600 {
        return;
    }
    store::set(&key, serde_json::json!(now));
    let before = version(&bin);
    let _ = proc::capture(&bin, &["update"], Duration::from_secs(300));
    if version(&bin) != before {
        forget_refused(who);
    }
}

/// A model it turned down, remembered, so the everyday model skips it (Assistant.refuse). Forgotten when the
/// assistant updates (keep_current, jobs' finish): a newer copy may well take it.
pub fn refuse(who: Assistant, model: &str) {
    let key = format!("refusedModels.{}", who.raw());
    let mut list = refused(who);
    if !model.is_empty() && !list.iter().any(|m| m == model) {
        list.push(model.to_string());
        store::set(&key, serde_json::json!(list));
    }
}

pub fn refused(who: Assistant) -> Vec<String> {
    store::get(&format!("refusedModels.{}", who.raw())).and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default()
}

pub fn forget_refused(who: Assistant) {
    store::set(&format!("refusedModels.{}", who.raw()), serde_json::Value::Null);
}

/// A Codex model's family and version, from its id: "gpt-6.2-sol" is ("sol", [6, 2]) (Assistant.codexFamily).
pub fn codex_family(slug: &str) -> (String, Vec<u32>) {
    let s = slug.to_lowercase();
    let parts: Vec<&str> = s.split('-').collect();
    let family = parts.iter().rev().find(|p| p.replace('.', "").parse::<u64>().is_err() && **p != "gpt").map(|p| p.to_string()).unwrap_or_default();
    let version = parts
        .iter()
        .find(|p| p.chars().next().is_some_and(|c| c.is_ascii_digit()))
        .map(|p| p.split('.').filter_map(|n| n.parse().ok()).collect())
        .unwrap_or_default();
    (family, version)
}

/// Codex's everyday model (Assistant.codexEveryday), chosen so a new Codex needs nothing changed here. Its list comes
/// in its own ranking (codex_models), so: the best-ranked model it calls its everyday or go-to one, not a legacy or
/// previous one; else the newest of the family chosen last time; else "", Codex's own default. Refused ones skipped.
pub fn codex_everyday(all: &[(String, String, String)]) -> String {
    let refused = refused(Assistant::Codex);
    let choices: Vec<&(String, String, String)> = all.iter().filter(|c| !refused.contains(&c.0)).collect();
    let say = |c: &(String, String, String)| c.2.to_lowercase();
    let old = |c: &(String, String, String)| ["legacy", "previous", "retir", "older"].iter().any(|w| say(c).contains(w));
    let everyday = |c: &(String, String, String)| ["everyday", "go-to", "workhorse", "default"].iter().any(|w| say(c).contains(w));
    if let Some(c) = choices.iter().find(|c| everyday(c) && !old(c)) {
        let fam = codex_family(&c.0).0;
        // (not from the tests, which would write it into this computer's own settings)
        if !cfg!(test) && !fam.is_empty() && store::get_str("codexEverydayFamily") != fam {
            store::set("codexEverydayFamily", serde_json::json!(fam));
        }
        return c.0.clone();
    }
    let fam = store::get_str("codexEverydayFamily");
    if !fam.is_empty() {
        if let Some(c) = choices.iter().filter(|c| codex_family(&c.0).0 == fam).max_by(|a, b| codex_family(&a.0).1.cmp(&codex_family(&b.0).1)) {
            return c.0.clone();
        }
    }
    String::new()
}

/// Claude's everyday model: the newest Sonnet this copy knows, else the "sonnet" alias (its newest Sonnet). Every
/// job out of Advanced runs on it, never Claude Code's own default, which on a Max plan is Opus (BuildRunner's twin:
/// Assistant.claudeEveryday).
/// One the account turned down (refuse) is skipped, for the Sonnet before it.
pub fn claude_everyday(choices: &[(String, String, String)]) -> String {
    let refused = refused(Assistant::Claude);
    if let Some(c) = choices.iter().find(|c| c.0.starts_with("claude-sonnet-") && !refused.contains(&c.0)) {
        return c.0.clone();
    }
    if refused.iter().any(|m| m == "sonnet") { String::new() } else { "sonnet".into() }
}

/// A model that uses much more of the student's usage than the everyday one: Opus, and Fable.
pub fn heavy_model(id: &str) -> bool {
    let s = id.to_lowercase();
    s.contains("opus") || s.contains("fable")
}

/// "claude-opus-5-5" is "Opus 5.5".
pub fn model_name(id: &str) -> String {
    let s = id.to_lowercase().replace("[1m]", "");
    let cap = |w: &str| {
        let mut c = w.chars();
        c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default()
    };
    if ["opus", "sonnet", "haiku", "fable"].contains(&s.as_str()) {
        return cap(&s) + &tr(" (newest)", " (senaste)", " (nieuwste)");
    }
    let Some(rest) = s.strip_prefix("claude-") else { return id.to_string() };
    let mut parts: Vec<&str> = rest.split('-').collect();
    if parts.last().map(|l| l.len() == 8 && l.parse::<u64>().is_ok()).unwrap_or(false) {
        parts.pop();
    }
    let Some(family) = parts.first() else { return id.to_string() };
    let version: Vec<&str> = parts[1..].iter().filter(|p| p.parse::<u64>().is_ok()).copied().collect();
    if version.is_empty() {
        cap(family)
    } else {
        format!("{} {}", cap(family), version.join("."))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn known_problems_say_what_to_do() {
        let has = |text: &str, who: Assistant, word: &str| fix_for(text, who).map_or(false, |f| f.contains(word));
        assert!(has("Error: getaddrinfo ENOTFOUND api.anthropic.com", Assistant::Claude, "Wi-Fi"));
        assert!(has("API Error: 529 {\"type\":\"overloaded_error\"}", Assistant::Claude, "Anthropic"));
        assert!(has("Error: ENOSPC: no space left on device", Assistant::Codex, "disk is full"));
        assert!(has("EPERM: operation not permitted, open 'notes.md'", Assistant::Claude, "allowed"));
        assert!(has("error sending request: connection refused (127.0.0.1:11434)", Assistant::Ollama, "Ollama isn't running"));
        assert!(fix_for("Something nobody has seen before", Assistant::Claude).is_none());
        // a status code, not a course code or a figure (engine review, item 8)
        for busy in ["API Error: 529 Overloaded", "status code 503", "HTTP 502", "HTTP/1.1 503"] {
            assert!(has(busy, Assistant::Claude, "Anthropic"), "{busy}");
        }
        for not_busy in ["build_app.py --subjects be502", "error in be502", "sales were 1 529 kr"] {
            assert!(fix_for(not_busy, Assistant::Claude).is_none(), "{not_busy}");
        }
        // a refused connection is only Ollama's problem when Ollama is the one chosen
        assert!(!has("connection refused", Assistant::Claude, "Ollama"));
    }

    #[test]
    fn python_on_windows() {
        let rules = windows_python_rules(Path::new(r"C:\Users\Sam\Simeon"));
        for r in [
            "Bash(local/.venv/bin/python:*)",
            "Bash(local/.venv/Scripts/python.exe:*)",
            r"PowerShell(local\.venv\Scripts\python.exe:*)",
            r"PowerShell(& .\local\.venv\Scripts\python.exe:*)",
            "Bash(C:/Users/Sam/Simeon/local/.venv/bin/python:*)",
            "Bash(.venv/bin/python:*)",
            r"PowerShell(.venv\Scripts\python.exe:*)",
            r"PowerShell(C:\Users\Sam\Simeon\local\.venv\Scripts\python.exe:*)",
        ] {
            assert!(rules.iter().any(|x| x == r), "{r}");
        }
    }

    #[test]
    fn python_on_a_mac() {
        // what a build on a Mac was refused (23 Nov 2026): `.venv/bin/python` after `cd local`,
        // and the whole path
        let rules = python_rules(Path::new("/Users/sam/Simeon"));
        for r in ["Bash(local/.venv/bin/python:*)", "Bash(.venv/bin/python:*)", "Bash(/Users/sam/Simeon/local/.venv/bin/python:*)"] {
            assert!(rules.iter().any(|x| x == r), "{r}");
        }
    }

    #[test]
    fn names_models() {
        assert_eq!(model_name("claude-opus-5-5"), "Opus 5.5");
        assert_eq!(model_name("claude-sonnet-5-20260101"), "Sonnet 5");
    }

    #[test]
    fn picks_models() {
        let ids: Vec<String> = ["claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-3"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        let m = claude_models(&ids);
        assert_eq!(m[0].0, "claude-opus-5-5");
        assert_eq!(m[1].0, "claude-opus-5");
        assert!(m.iter().any(|x| x.0 == "claude-sonnet-5-5"));
        assert!(!m.iter().any(|x| x.0 == "claude-opus-3"));
    }

    #[test]
    fn everyday_claude() {
        let m = claude_models(&["claude-opus-5-5", "claude-sonnet-5", "claude-sonnet-5-5"].iter().map(|s| s.to_string()).collect::<Vec<_>>());
        assert_eq!(claude_everyday(&m), "claude-sonnet-5-5");
        assert_eq!(claude_everyday(&[]), "sonnet");
        assert!(heavy_model("claude-opus-5-5") && heavy_model("claude-fable-5-1") && !heavy_model("claude-sonnet-5-5"));
    }

    #[test]
    fn reads_usage_and_sign_in() {
        assert!(usage_ran_out("You've hit your limit · resets 3pm"));
        assert_eq!(resets_when("You've hit your limit · resets 3pm"), "resets 3pm");
        assert!(signed_out("API Error: 401 {\"type\":\"error\"}"));
        assert!(!signed_out("all good"));
    }

    #[test]
    fn everyday_codex() {
        let c = vec![
            ("gpt-big".to_string(), "Big".to_string(), "Most capable".to_string()),
            ("gpt-sol".to_string(), "Sol".to_string(), "For coding and everyday work".to_string()),
        ];
        assert_eq!(codex_everyday(&c), "gpt-sol");
        assert!(model_refused(r#"ERROR: {"status":400,"error":{"message":"The 'gpt-x' model is not supported when using Codex with a ChatGPT account.","code":"model_not_found"}}"#));
        assert!(!model_refused("usage limit reached"));
        let today = br#"{"models":[{"slug":"gpt-5.6-sol","description":"Legacy model for coding and everyday work.","priority":9,"upgrade":{"model":"gpt-6.2-sol"}},{"slug":"gpt-6.2-astra","description":"Our most capable model.","priority":2},{"slug":"gpt-6.1-sol","description":"Previous generation model for coding and everyday work.","priority":3},{"slug":"gpt-6.2-sol","description":"Fast, go-to model for coding and everyday work.","priority":1}]}"#;
        let ranked = codex_models(today);
        assert_eq!(ranked.iter().map(|c| c.0.as_str()).collect::<Vec<_>>(), ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-sol", "gpt-5.6-sol"]);
        assert_eq!(codex_family("gpt-6.2-sol"), ("sol".to_string(), vec![6, 2]));
        assert!(model_refused("There's an issue with the selected model (claude-sonnet-6). It may not exist or you may not have access to it."));
        assert!(too_old("API Error: 400 Claude Code 2.1.221 does not support this model; version 2.1.280 or newer is required."));
        assert!(!too_old("API Error: 529 Overloaded"));
        let shared = br#"{"client_version":"0.171.0","models":[]}"#;
        assert!(codex_cache_is_for(shared, Some("0.171.0")) && !codex_cache_is_for(shared, Some("0.160.1")) && codex_cache_is_for(shared, None));
    }

    #[test]
    fn newest_copy_wins() {
        let bins = vec![PathBuf::from("/a"), PathBuf::from("/b"), PathBuf::from("/c")];
        let v = |p: &Path| match p.to_str().unwrap() {
            "/a" => Some("2.1.9".to_string()),
            "/b" => Some("2.1.10".to_string()),
            _ => None,
        };
        assert_eq!(newest(&bins, v), Some(PathBuf::from("/b")));
    }
}

#[cfg(test)]
mod ollama_live {
    /// Against an Ollama running here (run with --ignored): only models that fit are offered, and a model that
    /// can't think is told not to. Lists and asks only: loads no model.
    #[test]
    #[ignore]
    fn fits_and_thinks() {
        let all = super::ollama_all().expect("Ollama running");
        let fit = super::ollama_models().unwrap();
        let budget = super::ollama_budget();
        for (n, size) in &all {
            assert_eq!(fit.contains(n), *size <= budget, "{n} {size} {budget}");
        }
        println!("memory {:.1} GB, offered {:?}, flags {:?}", super::total_memory() as f64 / 1e9, fit, super::ollama_flags(""));
    }
}
