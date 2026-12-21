//! Building a plan, updating one and making flashcards, in the background (BuildRunner.swift,
//! BackgroundWork.swift). Runs one of Simeon's skills in the Simeon folder, unattended, with the
//! chosen assistant, and turns what it prints into progress: the procedure prints
//! "SIMEON STEP n/8 — …" at each step, which is what makes one bar work for two programs.
//! The window is sent the job's state as it changes (the "job" event) and can ask for it again.

use crate::assistant::{self, Assistant, CODEX_LIGHT_LINE};
use crate::lang::{reply_line, tr};
use crate::{awake, proc, store};
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime};
use tauri::Emitter;

pub const IMAGE_HEAVY_LINE: &str = "The slides in this course are image-heavy: do the full visual pass.";
/// Extra checks (Advanced): a second solver and a strict examiner, each a fresh helper (BuildRunner.extraChecksLine).
/// Names out (Names.swift): every build names no one; there's no setting to keep them (--keep-names is for developers).
pub const NAMES_OUT_LINE: &str = "Name no one: in everything you write, a member of staff is \"the lecturer\" and anyone else \"a student\". The course's text has had the names it could find taken out; keep it that way.";

pub fn names_line() -> &'static str {
    NAMES_OUT_LINE
}

pub const EXTRA_CHECKS_LINE: &str = "Extra checks: yes. Do the procedure's Extra checks section: a second solver and a strict examiner, each a helper that starts fresh.";
pub const REPORT_LINE: &str = "Finish with a short report for the student, in plain words, at most eight lines: what the plan now covers, \
anything the course names that you couldn't find, and any assumptions you made. After a build or an update, end with \
check-plan's summary line as it printed it, and anything it still says to fix. Leave out tool and file names otherwise. \
No headings and no tables.";
/// Continue after Simeon's own check found things (verify-plan): what it found, for the assistant to fix.
pub const FIX_LINE: &str = "Simeon's own check after you finished found these still to fix (check.md in the work folder has check-plan's full list):";
pub const FIX_END_LINE: &str = "Fix each, run check-plan again until it says nothing to fix, then finish with the report.";

pub fn fix_line(problems: &[String]) -> String {
    if problems.is_empty() {
        return String::new();
    }
    format!("{FIX_LINE}\n{}\n{FIX_END_LINE}", problems.iter().map(|p| format!("- {p}")).collect::<Vec<_>>().join("\n"))
}

/// What the window asked for.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Request {
    /// build, plan_update, cards or summary
    pub kind: String,
    /// the export (.zip) for a build or an update; for flashcards, optional
    pub source: String,
    /// the plan's id, for an update, flashcards or a summary
    pub plan: String,
    pub exam_date: String,
    pub notes: String,
    pub notes_file: String,
    pub own_files: Vec<String>,
    pub image_heavy: bool,
    /// Extra checks (Advanced): longer, and more of the student's usage
    pub extra_checks: bool,
    pub model: String,
    pub effort: String,
    /// flashcards: the topics ticked, empty for all
    pub topics: Vec<String>,
    /// continue a build that stopped partway, from its checkpoint
    pub resume: bool,
    /// Your aim (a build or an update): pass, good or top, "" for none chosen, and a line in their words
    pub aim: String,
    pub aim_say: String,
    /// worked out when it starts (goal_for), and kept in the checkpoint so Continue building has it
    pub goal: Option<Goal>,
    /// started again at once on another model, Codex having turned the first down: once, and no second snapshot
    #[serde(skip)]
    pub retry: bool,
    /// continuing after Simeon's own check found things: what it found (from the checkpoint)
    #[serde(skip)]
    pub fix: Vec<String>,
    /// continuing a build whose plan folder step 6 had already made: its name (from the checkpoint, review X1-6)
    #[serde(skip)]
    pub plan_folder: String,
}

// ----- your goal, for a build or an update (BuildFlow.swift's BuildGoal and Goals)

/// Your time, as the page keeps it: hours a day, at weekends (None for the same), days off (0 is Sunday).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct StudyTime {
    pub hours: f64,
    pub weekend: Option<f64>,
    pub off: Vec<u32>,
}

impl StudyTime {
    /// A date's minutes for study, as the page's goalDayMins.
    pub fn minutes(&self, d: chrono::NaiveDate) -> i64 {
        use chrono::Datelike;
        let w = d.weekday().num_days_from_sunday();
        if self.off.contains(&w) {
            return 0;
        }
        let h = if w == 0 || w == 6 { self.weekend.unwrap_or(self.hours) } else { self.hours };
        (60.0 * h).round() as i64
    }
}

/// The aim, their words, their time, and this course's time in total before its exam (estimate: worked out here).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Goal {
    pub aim: String,
    pub say: String,
    pub time: Option<StudyTime>,
    pub total: Option<i64>,
    pub days: Option<i64>,
    pub estimate: bool,
}

impl Goal {
    pub fn is_empty(&self) -> bool {
        self.aim.is_empty() && self.say.trim().is_empty() && self.time.is_none()
    }
}

pub const GOAL_SECTION_LINE: &str = "Do the procedure's Your goal section: keep the whole plan within that time, and weight the plan by the aim.";
pub const GOAL_NO_TIME_LINE: &str = "They haven't set their study time: size the days to a normal study day.";
pub const GOAL_NO_SHARE_LINE: &str = "There is no exam date yet: the plan's total length has no limit, and their study day is the most a day of the plan can hold.";
pub const GOAL_PAGE_LINE: &str = "from Simeon's page, after what their nearer exams need";
pub const GOAL_ESTIMATE_LINE: &str = "an estimate: their time less what their plans with earlier exams still need";

/// Your time in words, for the assistant (BuildRunner.timeText).
pub fn time_text(t: &StudyTime) -> String {
    let h = |x: f64| if x == x.round() { format!("{} h", x as i64) } else { format!("{x:.1} h") };
    let mut s = format!("{} a day", h(t.hours));
    if let Some(w) = t.weekend {
        if w != t.hours {
            s += &format!(", {} at weekends", h(w));
        }
    }
    let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
    let off: Vec<&str> = [1u32, 2, 3, 4, 5, 6, 0].iter().filter(|d| t.off.contains(d)).map(|d| days[*d as usize]).collect();
    if !off.is_empty() {
        s += &format!(", days off: {}", off.join(", "));
    }
    s
}

/// The goal, for the prompt (BuildRunner.goalLine): "" with no aim and no time, the build as it was.
pub fn goal_line(g: &Goal) -> String {
    if g.is_empty() {
        return String::new();
    }
    let mut s: Vec<String> = vec![];
    let name = match g.aim.as_str() {
        "pass" => "just pass",
        "good" => "a good grade",
        "top" => "the top grade",
        _ => "",
    };
    if !name.is_empty() {
        s.push(format!("The student's aim for this course: {name} ({}).", g.aim));
    }
    let say = g.say.trim();
    if !say.is_empty() {
        s.push(format!("In their words: \"{}\"", say.chars().take(300).collect::<String>()));
    }
    match &g.time {
        Some(t) => {
            s.push(format!("Their study time: {}.", time_text(t)));
            match (g.total, g.days) {
                (Some(m), Some(n)) => s.push(format!(
                    "This course's time: about {} hours in total over {n} study days before its exam ({}).",
                    (m + 30) / 60,
                    if g.estimate { GOAL_ESTIMATE_LINE } else { GOAL_PAGE_LINE }
                )),
                _ => s.push(GOAL_NO_SHARE_LINE.into()),
            }
        }
        None => s.push(GOAL_NO_TIME_LINE.into()),
    }
    s.push(GOAL_SECTION_LINE.into());
    s.join(" ")
}

/// What the page last sent (today.json's budget): your time, and each plan's aim, need and share of your time a day.
pub fn budget() -> Value {
    crate::backups::load_today().get("budget").cloned().unwrap_or(Value::Null)
}

pub fn budget_time(b: &Value) -> Option<StudyTime> {
    let t = b.get("time")?;
    let hours = t.get("hours")?.as_f64().filter(|h| *h > 0.0)?;
    Some(StudyTime {
        hours,
        weekend: t.get("weekend").and_then(|w| w.as_f64()),
        off: t.get("off").and_then(|o| o.as_array()).map(|a| a.iter().filter_map(|d| d.as_u64().map(|d| d as u32)).collect()).unwrap_or_default(),
    })
}

fn budget_plan<'a>(b: &'a Value, id: &str) -> Option<&'a Value> {
    b.get("plans")?.as_array()?.iter().find(|p| p.get("id").and_then(|x| x.as_str()) == Some(id))
}

/// The aim saved for a plan on the page, and their words, for an update's card: None when they never set one.
pub fn saved_aim(b: &Value, id: &str) -> Option<(String, String)> {
    let p = budget_plan(b, id)?;
    let aim = p.get("aim")?.as_str()?;
    if p.get("set").and_then(|x| x.as_bool()) != Some(true) || !["pass", "good", "top"].contains(&aim) {
        return None;
    }
    Some((aim.into(), p.get("say").and_then(|x| x.as_str()).unwrap_or("").into()))
}

/// A new plan's time, estimated (Goals.estimate): your time from today to its exam, less what the exams before it still
/// need (each only up to its own exam), and the study days it falls on.
pub fn estimate_room(t: &StudyTime, exam: chrono::NaiveDate, others: &[(chrono::NaiveDate, i64)], today: chrono::NaiveDate) -> (i64, i64) {
    let study = |until: chrono::NaiveDate| {
        let (mut m, mut n, mut d) = (0i64, 0i64, today);
        while d < until && n < 800 {
            let x = t.minutes(d);
            if x > 0 {
                m += x;
                n += 1;
            }
            d = d.succ_opt().unwrap_or(until);
        }
        (m, n)
    };
    let (all, days) = study(exam);
    if days == 0 {
        return (0, 0);
    }
    let taken: i64 = others.iter().filter(|(e, _)| *e < exam).map(|(e, need)| (*need).min(study(*e).0)).sum();
    ((all - taken).max(0), days)
}

/// The goal for a build or an update (Goals.make): an existing plan's time from the page; a new one's estimated.
pub fn goal_for(aim: &str, say: &str, plan: &str, exam: &str, b: &Value) -> Goal {
    let mut g = Goal {
        aim: if ["pass", "good", "top"].contains(&aim) { aim.into() } else { String::new() },
        say: say.trim().into(),
        time: budget_time(b),
        ..Default::default()
    };
    let Some(t) = g.time.clone() else { return g };
    if !plan.is_empty() && exam.is_empty() {
        let num = |k: &str| budget_plan(b, plan).and_then(|p| p.get(k)).and_then(|d| d.as_i64());
        if let (Some(m), Some(n)) = (num("total"), num("days")) {
            g.total = Some(m);
            g.days = Some(n);
            return g;
        }
    }
    let day = |s: &str| chrono::NaiveDate::parse_from_str(s, "%Y-%m-%d").ok();
    let Some(ex) = day(exam) else { return g };
    let mut others: Vec<(chrono::NaiveDate, i64)> = b
        .get("plans")
        .and_then(|p| p.as_array())
        .map(|a| {
            a.iter()
                .filter(|p| p.get("id").and_then(|x| x.as_str()) != Some(plan))
                .filter_map(|p| Some((day(p.get("exam")?.as_str()?)?, p.get("need")?.as_i64()?)))
                .collect()
        })
        .unwrap_or_default();
    if let Some(held) = b.get("held").and_then(|p| p.as_array()) {
        others.extend(held.iter().filter_map(|p| Some((day(p.get("exam")?.as_str()?)?, p.get("need")?.as_i64()?))));
    }
    let (total, days) = estimate_room(&t, ex, &others, chrono::Local::now().date_naive());
    g.total = Some(total);
    g.days = Some(days);
    g.estimate = true;
    g
}

/// Kept beside the plan once it's built or updated (goal.json), for the page to save into the plan's progress.
pub fn write_goal(g: &Goal, folder: &Path) {
    if g.aim.is_empty() {
        return;
    }
    let j = json!({"aim": g.aim, "say": g.say.chars().take(300).collect::<String>(), "at": chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true)});
    let _ = std::fs::write(folder.join("goal.json"), serde_json::to_vec_pretty(&j).unwrap_or_default());
}

#[derive(Clone, Debug, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct State {
    pub running: bool,
    pub kind: String,
    pub assistant: String,
    pub step: u32,
    pub of: u32,
    pub step_label: String,
    pub log: Vec<String>,
    pub report: Option<String>,
    pub error: Option<String>,
    pub stopped_for_usage: bool,
    pub resets: String,
    pub signed_out: bool,
    /// the student paused it (Pause): stopped on purpose, kept, to continue later; not an error
    pub paused: bool,
    /// when it started (ms since 1970), and how long this kind usually takes (seconds)
    pub started: u64,
    pub estimate: f64,
    /// the plan it made or changed, to open when it's done
    pub plan: String,
    /// a build that stopped partway and can carry on
    pub can_continue: bool,
    /// an update that stopped partway and can carry on, and its plan's id
    pub can_continue_update: bool,
    pub pending_update: String,
    /// Simeon's own check of the plan (verify-plan) is running, once the assistant has finished
    pub checking: bool,
    /// what it found: how many things aren't checked yet (0: none, or no check), and what they are
    pub check_things: u32,
    pub check_problems: Vec<String>,
    /// it ran past its time limit and Simeon paused it (review X1-8)
    pub timed_out: bool,
    /// Simeon's own program files it changed (code_changed): stopped there, and nothing of it run (review X1-2)
    pub tampered: Vec<String>,
}

struct Job {
    state: State,
    pid: Option<u32>,
    tail: Vec<String>,
    started: Option<Instant>,
    started_at: Option<SystemTime>,
    req: Request,
    stopped: bool,
    /// Pause was pressed: what ends it is a pause, not a stop
    pausing: bool,
    /// Simeon's own program files when it began (fingerprint)
    guard_before: BTreeMap<String, String>,
    /// a build in small steps: the engine runs, not the assistant (nothing of the assistant's own: no update and retry)
    stepped: bool,
}

static JOB: OnceLock<Arc<Mutex<Job>>> = OnceLock::new();
static APP: OnceLock<tauri::AppHandle> = OnceLock::new();

fn job() -> Arc<Mutex<Job>> {
    JOB.get_or_init(|| {
        Arc::new(Mutex::new(Job {
            state: State { of: 8, can_continue: checkpoint().is_some(), ..Default::default() },
            pid: None,
            tail: vec![],
            started: None,
            started_at: None,
            req: Request::default(),
            stopped: false,
            pausing: false,
            guard_before: BTreeMap::new(),
            stepped: false,
        }))
    })
    .clone()
}

pub fn init(app: tauri::AppHandle) {
    let _ = APP.set(app);
}

pub fn state() -> State {
    let mut s = job().lock().unwrap().state.clone();
    s.can_continue = !s.running && checkpoint().is_some();
    let u = update_checkpoint();
    s.can_continue_update = !s.running && u.is_some();
    s.pending_update = u.map(|c| c.req.plan).unwrap_or_default();
    s
}

fn emit(s: &State) {
    if let Some(a) = APP.get() {
        let _ = a.emit("job", s);
    }
}

// ----- how long a job usually takes (JobClock.swift)

/// How long a kind of job takes before any has been timed here.
fn usual(kind: &str) -> f64 {
    match kind {
        "build" => 45.0 * 60.0,
        STEPS_CLOCK => 2.0 * 3600.0,
        "plan_update" => 20.0 * 60.0,
        _ => 10.0 * 60.0,
    }
}

pub fn estimate(kind: &str) -> f64 {
    let usual = usual(kind);
    let past: Vec<f64> = store::get(&format!("jobTimes.{kind}"))
        .and_then(|v| serde_json::from_value(v).ok())
        .unwrap_or_default();
    if past.is_empty() {
        usual
    } else {
        past.iter().sum::<f64>() / past.len() as f64
    }
}

/// This job's limit: `SIMEON_TEST_LIMIT` seconds in a test, else limit() of its estimate.
fn limit_for(kind: &str) -> f64 {
    // (cfg!, not the attribute: prompts.rs reads this file's code only as far as its first test attribute)
    if cfg!(test) {
        if let Some(s) = std::env::var("SIMEON_TEST_LIMIT").ok().and_then(|s| s.parse().ok()) {
            return s;
        }
    }
    limit(estimate(kind))
}

fn remember(kind: &str, secs: f64) {
    if secs <= 5.0 {
        return;
    }
    let key = format!("jobTimes.{kind}");
    let mut past: Vec<f64> = store::get(&key).and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default();
    past.push(secs);
    let keep: Vec<f64> = past.iter().rev().take(3).rev().copied().collect();
    store::set(&key, json!(keep));
}

// ----- the checkpoint: a build half-done (Checkpoint.swift)

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Checkpoint {
    pub id: String,
    pub req: Request,
    pub step: u32,
    pub of: u32,
    pub step_label: String,
    pub usage: bool,
    pub resets: String,
    /// the student paused it; absent in a checkpoint from before there was Pause
    #[serde(default)]
    pub paused: bool,
    /// built, but Simeon's own check found these (absent in an older checkpoint): Continue asks for them to be fixed
    #[serde(default)]
    pub problems: Vec<String>,
    /// the plan that build made, once it's made (absent in an older checkpoint)
    #[serde(default)]
    pub plan: String,
    /// a build: the plan folders in src/subjects when it began, so the one it made is known by being new (review
    /// X1-6, X1-3); absent in an older checkpoint
    #[serde(default)]
    pub before: Option<Vec<String>>,
    /// an update: the version its plan was saved as when it began, to put back if it's thrown away (review X1-4)
    #[serde(default)]
    pub saved_version: Option<u32>,
}

impl Checkpoint {
    /// The plan folders this build has made so far in src/subjects, newest first (none known in an older checkpoint).
    pub fn made(&self, root: &Path) -> Vec<PathBuf> {
        self.before.as_deref().map(|b| crate::plans::made(root, b)).unwrap_or_default()
    }
    /// The plan it's writing, by folder name, once step 6 has made it: for the resume prompt ("" before then).
    pub fn plan_folder(&self, root: &Path) -> String {
        self.made(root).first().and_then(|p| p.file_name()).map(|n| n.to_string_lossy().to_string()).unwrap_or_default()
    }
}

/// A build thrown away, as the student asked (Start over, Throw it away, or a new build over it): its work folder,
/// and the plan folders it made in src/subjects, which a stop can leave half-written among the real ones (review
/// X1-3). To the Bin (`to_bin`), not deleted; a test deletes. One that finished with things to fix is kept. Returns
/// the plan folders that went.
pub fn throw_away_build(root: &Path, to_bin: bool) -> Vec<String> {
    let mut gone = vec![];
    if let Some(c) = checkpoint().filter(|c| c.problems.is_empty()) {
        for p in c.made(root) {
            let name = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
            if (to_bin && crate::engine::trash(&p).is_ok()) || std::fs::remove_dir_all(&p).is_ok() {
                gone.push(name);
            }
        }
        if !gone.is_empty() && to_bin {
            let _ = crate::engine::rebuild(root);
        }
    }
    clear_checkpoint();
    gone
}

/// An update thrown away, or started over (review X1-4, B-1): the plan back as it was before it, from the copy saved
/// when it began, with the study page again. One that finished with things to fix is left as it is.
pub fn throw_away_update(root: &Path) -> Result<(), String> {
    let c = update_checkpoint();
    clear_update_checkpoint();
    match c {
        Some(c) if c.problems.is_empty() => match c.saved_version {
            Some(v) => crate::versions::revert(root, &c.req.plan, v),
            None => Ok(()),
        },
        _ => Ok(()),
    }
}

/// A job's time limit (BuildRunner.limit): three times as long as this kind usually takes, and never under two hours.
pub fn limit(estimate: f64) -> f64 {
    (2.0 * 3600.0_f64).max(3.0 * estimate)
}

/// Said when a job ran past its limit and was paused (BuildRunner.timedOutMessage).
pub fn timed_out_message(limit: f64) -> String {
    let h = (limit / 3600.0).round() as i64;
    if h < 2 {
        let m = ((limit / 60.0).round() as i64).max(1);
        return tr(
            &format!("It ran for {m} minutes without finishing, so Simeon paused it to save your usage. Everything so far is kept: continue it when you like."),
            &format!("Den körde i {m} minuter utan att bli klar, så Simeon pausade den för att spara din användning. Allt hittills är sparat: fortsätt när du vill."),
            &format!("Het liep {m} minuten zonder klaar te zijn, dus Simeon heeft het gepauzeerd om je gebruik te sparen. Alles tot nu toe is bewaard: ga verder wanneer je wilt."),
        );
    }
    tr(
        &format!("It ran for {h} hours without finishing, so Simeon paused it to save your usage. Everything so far is kept: continue it when you like."),
        &format!("Den körde i {h} timmar utan att bli klar, så Simeon pausade den för att spara din användning. Allt hittills är sparat: fortsätt när du vill."),
        &format!("Het liep {h} uur zonder klaar te zijn, dus Simeon heeft het gepauzeerd om je gebruik te sparen. Alles tot nu toe is bewaard: ga verder wanneer je wilt."),
    )
}

// ----- Simeon's own program files, which a job never needs to change (CodeGuard in BuildRunner.swift, review X1-2)

/// What Python loads from its venv at start-up, besides the engine: the venv's settings, its programs, and what
/// site-packages runs by itself (.pth, sitecustomize).
fn venv_files(root: &Path) -> Vec<String> {
    let mut out = vec!["local/.venv/pyvenv.cfg".to_string()];
    for d in ["bin", "Scripts"] {
        for e in std::fs::read_dir(root.join("local/.venv").join(d)).into_iter().flatten().flatten() {
            out.push(format!("local/.venv/{d}/{}", e.file_name().to_string_lossy()));
        }
    }
    let mut sps: Vec<String> = vec!["local/.venv/Lib/site-packages".into()];
    for e in std::fs::read_dir(root.join("local/.venv/lib")).into_iter().flatten().flatten() {
        let n = e.file_name().to_string_lossy().to_string();
        if n.starts_with("python") {
            sps.push(format!("local/.venv/lib/{n}/site-packages"));
        }
    }
    for sp in sps {
        for e in std::fs::read_dir(root.join(&sp)).into_iter().flatten().flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if n.ends_with(".pth") || n == "sitecustomize.py" || n == "usercustomize.py" {
                out.push(format!("{sp}/{n}"));
            }
        }
    }
    out
}

/// Inside Simeon's own folders, what isn't his program and can be gigabytes: a repo's Claude worktrees (whole copies of
/// it, each with its own target/), Claude's memory, and build output. Never walked (CodeGuard.notTheProgram).
pub const NOT_THE_PROGRAM: [&str; 2] = [".claude/worktrees", ".claude/memory"];

fn walk(root: &Path, rel: &str, out: &mut Vec<String>) {
    if NOT_THE_PROGRAM.contains(&rel) {
        return;
    }
    let full = root.join(rel);
    let Ok(meta) = std::fs::symlink_metadata(&full) else { return };
    if !meta.is_dir() {
        out.push(rel.to_string());
        return;
    }
    for e in std::fs::read_dir(&full).into_iter().flatten().flatten() {
        let n = e.file_name().to_string_lossy().to_string();
        if n == "__pycache__" || n == "node_modules" || n == ".DS_Store" || n == "target" || n == ".git" || n.ends_with(".pyc") {
            continue;
        }
        walk(root, &format!("{rel}/{n}"), out);
    }
}

/// Each of Simeon's own program files by its path in the Simeon folder and a hash of what's in it (a link: where it
/// points).
pub fn fingerprint(root: &Path) -> BTreeMap<String, String> {
    use sha2::{Digest, Sha256};
    let mut out = BTreeMap::new();
    if root.as_os_str().is_empty() {
        return out;
    }
    let mut paths = vec![];
    for p in assistant::PROTECTED.iter().filter(|p| **p != "local/.venv") {
        walk(root, p, &mut paths);
    }
    paths.extend(venv_files(root));
    for rel in paths {
        let full = root.join(&rel);
        if let Ok(link) = std::fs::read_link(&full) {
            out.insert(rel, format!("→{}", link.display()));
            continue;
        }
        if let Ok(d) = std::fs::read(&full) {
            out.insert(rel, format!("{:x}", Sha256::digest(&d)));
        }
    }
    out
}

/// What changed between two fingerprints: added, removed or different, sorted.
pub fn code_changed(before: &BTreeMap<String, String>, after: &BTreeMap<String, String>) -> Vec<String> {
    if before.is_empty() {
        return vec![];
    }
    let mut keys: Vec<&String> = before.keys().chain(after.keys()).collect();
    keys.sort();
    keys.dedup();
    keys.into_iter().filter(|k| before.get(*k) != after.get(*k)).cloned().collect()
}

fn digest(f: &BTreeMap<String, String>) -> String {
    use sha2::{Digest, Sha256};
    let all = f.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join("\n");
    format!("{:x}", Sha256::digest(all.as_bytes()))
}

/// The files as a job left them, changed: remembered, so no job starts on them until they're put back.
pub fn remember_code(root: &Path) {
    store::set("codeChanged", json!(digest(&fingerprint(root))));
}

/// Why a job can't start: the files are still as a job changed them. None once they're anything else (Simeon
/// installed again, or an update), and the note is forgotten.
pub fn code_blocked(root: &Path) -> Option<String> {
    let bad = store::get_str("codeChanged");
    if bad.is_empty() {
        return None;
    }
    if digest(&fingerprint(root)) == bad {
        return Some(code_message(&[], None));
    }
    store::set("codeChanged", Value::Null);
    None
}

pub fn code_message(files: &[String], who: Option<Assistant>) -> String {
    let who = who.map(|a| a.name().to_string()).unwrap_or_else(|| tr("The assistant", "Assistenten", "De assistent"));
    let mut list = files.iter().take(5).cloned().collect::<Vec<_>>().join(", ");
    if files.len() > 5 {
        list += " …";
    }
    tr(
        &format!("{who} changed Simeon's own program files, which a plan never needs, so Simeon stopped and won't run them. Install Simeon again from getsimeon.com (your plans stay), then carry on."),
        &format!("{who} ändrade Simeons egna programfiler, vilket en plan aldrig behöver, så Simeon stannade och kör dem inte. Installera Simeon igen från getsimeon.com (dina planer finns kvar) och fortsätt sedan."),
        &format!("{who} heeft de eigen programmabestanden van Simeon veranderd, wat een plan nooit nodig heeft, dus Simeon is gestopt en voert ze niet uit. Installeer Simeon opnieuw via getsimeon.com (je plannen blijven) en ga dan verder."),
    ) + &if list.is_empty() { String::new() } else { format!("\n{list}") }
}

pub fn checkpoint() -> Option<Checkpoint> {
    store::get("pendingBuild").and_then(|v| serde_json::from_value(v).ok())
}

/// An update half-done: the same, kept apart (UpdateCheckpoint in Checkpoint.swift).
pub fn update_checkpoint() -> Option<Checkpoint> {
    store::get("pendingUpdate").and_then(|v| serde_json::from_value(v).ok())
}

fn checkpoint_key(kind: &str) -> &'static str {
    if kind == "plan_update" { "pendingUpdate" } else { "pendingBuild" }
}

fn checkpoint_of(kind: &str) -> Option<Checkpoint> {
    if kind == "plan_update" { update_checkpoint() } else { checkpoint() }
}

fn work_folder(root: &Path, id: &str) -> PathBuf {
    root.join(".simeon-tmp").join("builds").join(id)
}

/// An update's work folder: by plan and time, under updates/ (UpdateCheckpoint.folder).
pub fn update_folder(root: &Path, plan: &str, id: &str) -> PathBuf {
    root.join(".simeon-tmp").join("updates").join(format!("{plan}-{id}"))
}

fn folder_of(root: &Path, kind: &str, c: &Checkpoint) -> PathBuf {
    if kind == "plan_update" { update_folder(root, &c.req.plan, &c.id) } else { work_folder(root, &c.id) }
}

/// Done with: forgotten, and its work folder removed.
pub fn clear_checkpoint() {
    clear_checkpoint_of("build");
}

/// An update done with, or thrown away: the same.
pub fn clear_update_checkpoint() {
    clear_checkpoint_of("plan_update");
}

fn clear_checkpoint_of(kind: &str) {
    if let (Some(c), Some(root)) = (checkpoint_of(kind), store::simeon_root()) {
        let _ = std::fs::remove_dir_all(folder_of(&root, kind, &c));
    }
    store::set(checkpoint_key(kind), serde_json::Value::Null);
}

// ----- the prompt

pub fn own_files_line(folders: &[String]) -> String {
    let list: Vec<&String> = folders.iter().filter(|f| !f.is_empty()).collect();
    if list.is_empty() {
        return String::new();
    }
    let named = list.iter().map(|f| format!("\"{f}\"")).collect::<Vec<_>>().join(", ");
    let one = list.len() == 1;
    format!(
        "The student has also added {} of their own course material: {named}. {} part of the course, alongside the export: \
         extract {} the same way (course_context build on the folder, the same stages) and use everything in {}. \
         Past papers and solutions in {} are past papers like any other.",
        if one { "a folder".to_string() } else { format!("{} folders", list.len()) },
        if one { "It is" } else { "They are" },
        if one { "it" } else { "each one" },
        if one { "it" } else { "them" },
        if one { "it" } else { "them" },
    )
}

pub fn work_line(folder: &str, resume: bool) -> String {
    if folder.is_empty() {
        return String::new();
    }
    if resume {
        return format!(
            "This build was stopped partway (the student paused it, their usage ran out, or the computer slept) and is now being continued. \
             Your work so far is in \"{folder}\". Read PROGRESS.md there first: trust what it says is done, \
             use the drafts it points to, and carry on from the step it names; anything from the step it was stopped in may be \
             unfinished, so check it before you use it. If there's no PROGRESS.md yet, it was stopped in the first step: begin \
             there, using whatever is already in the folder. Don't redo a finished step, and don't \
             extract the export again if the extracted text is there. Keep updating PROGRESS.md as you go."
        );
    }
    format!(
        "Your work folder for this build is \"{folder}\". Use it as the scratch folder, and keep the checkpoint \
         there as the procedure says (PROGRESS.md, after every step), so the build can be continued if it's stopped."
    )
}

/// Continuing a build whose plan folder step 6 had already made (BuildRunner.resumePlanLine, review X1-6).
pub fn resume_plan_line(folder: &str) -> String {
    format!(
        "This build's plan is already in src/subjects/{folder}: step 6 made it before the stop. Carry on with that folder \
         and its id; don't start another plan beside it, and don't read it as another plan of this course."
    )
}

/// An update's work folder (Versions.updateWorkLine on a Mac: the same words).
pub const UPDATE_WORK_LINE: &str = "Use this work folder for this update as the procedure's scratch dir, and keep the \
checkpoint there as the procedure says (PROGRESS.md, after every step), so the update can be continued if it's stopped. \
The work folder:";
/// …and an update being continued.
pub const UPDATE_RESUME_LINE: &str = "This update was stopped partway (the student paused it, their usage ran out, or the computer slept) \
and is now being continued. The plan's version was saved before it began: skip step 1. Read PROGRESS.md in the work \
folder first: trust what it says is done, use the drafts it points to, and carry on from the step it names; anything \
from the step it was stopped in may be unfinished, so check it before you use it. If there's no PROGRESS.md yet, begin \
at step 2, using whatever is already in the folder. Don't redo \
a finished step, and don't extract the export or compare it again if those files are there. Keep updating PROGRESS.md \
as you go. The work folder:";

pub fn update_work_line(folder: &str, resume: bool) -> String {
    if folder.is_empty() {
        return String::new();
    }
    format!("{} \"{folder}\"", if resume { UPDATE_RESUME_LINE } else { UPDATE_WORK_LINE })
}

/// The skill as written, without its front matter (Claude Code's own routing).
pub fn skill_text(skill: &str, root: &Path) -> Option<String> {
    let text = std::fs::read_to_string(root.join(".claude").join("skills").join(skill).join("SKILL.md")).ok()?;
    let body = if let Some(rest) = text.strip_prefix("---") {
        rest.find("\n---").map(|i| rest[i + 4..].to_string()).unwrap_or(text.clone())
    } else {
        text
    };
    let body = body.trim().to_string();
    (!body.is_empty()).then_some(body)
}

/// Any of Simeon's skills, the same way: Claude Code is given the slash command; Codex, which has
/// no skills, is handed the procedure. Then the job's own detail, then that nobody's there.
pub fn prompt(skill: &str, args: &str, body: &[String], who: Assistant, root: &Path) -> String {
    let mut s = String::new();
    match (who.needs_skill_inlined(), skill_text(skill, root)) {
        (true, Some(text)) => {
            s += "Follow this procedure exactly. It is Simeon's own, and the app is watching for the progress lines it tells you to print.\n\n";
            s += &format!("--- begin {skill} ---\n{text}\n--- end {skill} ---\n\nRun it now: /{skill} {args}");
        }
        _ => s += &format!("/{skill} {args}"),
    }
    let light = if who == Assistant::Codex { CODEX_LIGHT_LINE.to_string() } else { String::new() };
    let windows = if cfg!(windows) { WINDOWS_LINE.to_string() } else { PYTHON_LINE.to_string() };
    for line in body.iter().cloned().chain([names_line().to_string(), reply_line(), REPORT_LINE.to_string(), light, windows]) {
        if !line.is_empty() {
            s += "\n\n";
            s += &line;
        }
    }
    s += "\n\nYou are running unattended from the Simeon app: don't ask questions. Make sensible assumptions and list them in your final report.";
    s
}

/// How a job runs Simeon's Python on a Mac (the Mac app's Assistant.pythonLine); on Windows, WINDOWS_LINE says it.
pub const PYTHON_LINE: &str = "Run Simeon's Python exactly as the procedure writes it, local/.venv/bin/python ..., \
from the Simeon folder, as its own command: no cd first, no && or ; chains. That is what you have \
permission to run. Quote a path with spaces in it; don't copy or link a file to get around them.";

/// On Windows, what the procedure's Mac-shaped commands mean here (desktop/WINDOWS.md).
pub const WINDOWS_LINE: &str = "This computer runs Windows. The procedure's commands work as written from the Simeon folder \
(local/.venv/bin/python is Simeon's own Python here too). Run Python exactly as the procedure writes it, \
local/.venv/bin/python ..., from the Simeon folder, as its own command (no cd first, no && chains): that is what you have \
permission to run. Write paths with forward slashes, never assume /tmp: use the \
work folder for anything temporary, and read and write every text file as UTF-8.";

pub fn build_prompt(r: &Request, work: &str, who: Assistant, root: &Path) -> String {
    let mut body: Vec<String> = vec![];
    let w = work_line(work, r.resume);
    if !w.is_empty() {
        body.push(w);
    }
    if r.resume && !r.plan_folder.is_empty() {
        body.push(resume_plan_line(&r.plan_folder));
    }
    let f = fix_line(&r.fix);
    if !f.is_empty() {
        body.push(f);
    }
    if r.image_heavy {
        body.push(IMAGE_HEAVY_LINE.into());
    }
    if r.extra_checks {
        body.push(EXTRA_CHECKS_LINE.into());
    }
    let own = own_files_line(&r.own_files);
    if !own.is_empty() {
        body.push(own);
    }
    if !r.exam_date.is_empty() {
        body.push(format!("The exam is on {}.", r.exam_date));
    }
    let g = r.goal.as_ref().map(goal_line).unwrap_or_default();
    if !g.is_empty() {
        body.push(g);
    }
    let n = r.notes.trim();
    if !n.is_empty() {
        body.push(format!("From the student: {n}"));
    }
    if !r.notes_file.is_empty() {
        return prompt("build-subject-with-notes", &format!("\"{}\" --notes \"{}\"", r.source, r.notes_file), &body, who, root);
    }
    prompt("build-subject", &format!("\"{}\"", r.source), &body, who, root)
}

pub fn update_prompt(r: &Request, work: &str, last_report: &str, who: Assistant, root: &Path) -> String {
    let mut body: Vec<String> = vec![];
    let w = update_work_line(work, r.resume);
    if !w.is_empty() {
        body.push(w);
    }
    let f = fix_line(&r.fix);
    if !f.is_empty() {
        body.push(f);
    }
    if r.image_heavy {
        body.push(IMAGE_HEAVY_LINE.into());
    }
    if r.extra_checks {
        body.push(EXTRA_CHECKS_LINE.into());
    }
    let own = own_files_line(&r.own_files);
    if !own.is_empty() {
        body.push(own);
    }
    body.push("The Simeon app has already saved this version of the plan.".into());
    let last = last_report.trim();
    if !last.is_empty() {
        body.push(format!(
            "What the last build or update of this plan reported, for context (check it against the course, \
             don't take it on trust). Where it says something was missing or assumed, look again:\n\n{}",
            crate::prompts::pre(last, 4000)
        ));
    }
    let g = r.goal.as_ref().map(goal_line).unwrap_or_default();
    if !g.is_empty() {
        body.push(g);
    }
    let n = r.notes.trim();
    if !n.is_empty() {
        body.push(format!("From the student: {n}"));
    }
    if r.source.is_empty() {
        body.push(NO_EXPORT_LINE.into());
        return prompt("update-subject", &r.plan, &body, who, root);
    }
    prompt("update-subject", &format!("{} \"{}\"", r.plan, r.source), &body, who, root)
}

/// An update the student started without a new export: only their own files, words and aim (Versions.noExportLine).
pub const NO_EXPORT_LINE: &str = "No new export: the student skipped pulling the course from Canvas. Do the procedure's No new export section.";

pub fn cards_prompt(r: &Request, who: Assistant, root: &Path) -> String {
    let mut body = vec![if r.source.is_empty() { "Work from: the plan".to_string() } else { format!("Work from: the course export at \"{}\"", r.source) }];
    body.push(if r.topics.is_empty() {
        "Topics: all".into()
    } else {
        format!("Topics:\n{}", r.topics.iter().map(|t| format!("- {t}")).collect::<Vec<_>>().join("\n"))
    });
    let n = r.notes.trim();
    if !n.is_empty() {
        body.push(format!("From the student: {n}"));
    }
    prompt("make-flashcards", &r.plan, &body, who, root)
}

/// A summary of the whole course, for the day before the exam (Flashcards.summaryPrompt): from the plan or the export,
/// and what the student wants it to focus on, as they wrote it.
pub fn summary_prompt(r: &Request, who: Assistant, root: &Path) -> String {
    let mut body = vec![if r.source.is_empty() { "Work from: the plan".to_string() } else { format!("Work from: the course export at \"{}\"", r.source) }];
    let n = r.notes.trim();
    if !n.is_empty() {
        body.push(format!("From the student: {n}"));
    }
    prompt("make-summary", &r.plan, &body, who, root)
}

// ----- a build in small steps (course_context build-steps), BuildRunner's stepsArguments and the rest

/// How long a build in small steps takes, learned apart from the single job's: hours, not minutes (BuildRunner.stepsClock).
pub const STEPS_CLOCK: &str = "build_steps";

/// Hours as the engine is given them: at most two decimals, "3" not "3.0" (BuildRunner.hoursArg).
pub fn hours_arg(x: f64) -> String {
    let r = (x * 100.0).round() / 100.0;
    if r == r.round() {
        format!("{}", r as i64)
    } else {
        format!("{r}")
    }
}

/// The student's time for the engine: a study day (this course's total over its days when both are known, else the
/// hours a day they set) and the hours this course has in total; None for what isn't known (BuildRunner.stepsHours).
pub fn steps_hours(g: &Goal) -> (Option<f64>, Option<f64>) {
    let total = g.total.map(|m| m as f64 / 60.0);
    if let (Some(m), Some(n)) = (g.total, g.days) {
        if n > 0 {
            return (Some(m as f64 / n as f64 / 60.0), total);
        }
    }
    match &g.time {
        Some(t) if t.hours > 0.0 => (Some(t.hours), total),
        _ => (None, total),
    }
}

/// How the engine asks the model: Ollama itself (its model and room), or Codex as a program (`--runner command`).
/// None when it can't: Ollama with no model that fits (BuildRunner.stepsRunner).
pub fn steps_runner(who: Assistant, bin: &str, model: &str, ollama: Option<(String, u32)>) -> Option<Vec<String>> {
    let s = |x: &str| x.to_string();
    if who == Assistant::Ollama {
        let (m, ctx) = ollama?;
        return Some(vec![s("--runner"), s("ollama"), s("--model"), m, s("--ctx"), ctx.to_string()]);
    }
    let argv = serde_json::to_string(&assistant::codex_step_argv(bin, model)).unwrap_or_else(|_| "[]".into());
    Some(vec![s("--runner"), s("command"), s("--argv"), argv, s("--ctx"), assistant::CODEX_STEP_CTX.to_string()])
}

/// The engine's arguments for a build (after `-m course_context build-steps`; `-o` is added as it starts): the export,
/// its work folder, the exam, the student's own words, the plan's and the progress lines' language, their time, the
/// runner, and `--again` when Continue follows Simeon's check finding things (BuildRunner.stepsArguments).
pub fn steps_arguments(r: &Request, work: &str, lang: &str, ui: &str, runner: &[String], again: bool) -> Vec<String> {
    let mut a: Vec<String> = vec![r.source.clone(), "--work".into(), work.into()];
    if !r.exam_date.is_empty() {
        a.extend(["--exam-date".into(), r.exam_date.clone()]);
    }
    let goal = r.goal.clone().unwrap_or_default();
    let say: Vec<&str> = [goal.say.trim(), r.notes.trim()].into_iter().filter(|x| !x.is_empty()).collect();
    if !say.is_empty() {
        a.extend(["--say".into(), say.join("\n")]);
    }
    a.extend(["--lang".into(), lang.into(), "--ui".into(), ui.into()]);
    let (per_day, total) = steps_hours(&goal);
    if let Some(x) = per_day {
        a.extend(["--hours-per-day".into(), hours_arg(x)]);
    }
    if let Some(x) = total {
        a.extend(["--total-hours".into(), hours_arg(x)]);
    }
    a.extend(runner.iter().cloned());
    if again {
        a.push("--again".into());
    }
    a
}

/// Said in the log when a stepped build is given what it can't do: those options are kept, not used (BuildRunner).
pub fn steps_ignored_line(who: Assistant) -> String {
    let n = who.name();
    tr(
        &format!("Extra checks, lecture by lecture, the course library, image-heavy slides, your notes file and your own files aren't used when a plan is built in small steps on {n}."),
        &format!("Extra kontroller, föreläsning för föreläsning, kursbiblioteket, bildtunga bilder, din anteckningsfil och dina egna filer används inte när en plan byggs i små steg med {n}."),
        &format!("Extra controles, college voor college, de cursusbibliotheek, beeldrijke dia's, je notitiebestand en je eigen bestanden worden niet gebruikt als een plan in kleine stappen wordt gemaakt met {n}."),
    )
}

/// Ollama with no model that fits, or not answering: the build isn't started (BuildRunner.noOllamaModelMessage).
pub fn no_ollama_model_message() -> String {
    tr(
        "Ollama isn't running, or has no model that fits this computer. Open the Ollama app, or press Set up Ollama in Settings → AI connection, then try again.",
        "Ollama körs inte, eller har ingen modell som passar den här datorn. Öppna Ollama-appen, eller tryck på Installera Ollama i Inställningar → AI-anslutning, och försök sedan igen.",
        "Ollama draait niet, of heeft geen model dat bij deze computer past. Open de Ollama-app, of kies Ollama instellen in Instellingen → AI-verbinding, en probeer het dan opnieuw.",
    )
}

// ----- running it

fn parent_dir(p: &str) -> String {
    if p.is_empty() {
        return String::new();
    }
    Path::new(p).parent().map(|d| d.to_string_lossy().to_string()).unwrap_or_default()
}

/// Folders it may read besides the export's: the notes' folder, and the student's own.
pub fn also_read(source_dir: &str, notes_file: &str, own: &[String]) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for d in std::iter::once(parent_dir(notes_file)).chain(own.iter().cloned()) {
        if !d.is_empty() && d != source_dir && !out.contains(&d) {
            out.push(d);
        }
    }
    out
}

/// Your own files, as the student added them: folders, and files dropped or chosen one by one (OwnFiles on a Mac). A build
/// reads folders, so the loose files are copied into one of their own under `store`, the same folder for the same files;
/// folders go as they are. Copies over a month old are cleared when a new one is made.
pub fn own_folders(paths: &[String], store: &std::path::Path) -> Vec<String> {
    use std::path::Path;
    let files: Vec<&String> = paths.iter().filter(|p| !p.is_empty() && Path::new(p).is_file()).collect();
    let mut out: Vec<String> = paths.iter().filter(|p| !p.is_empty() && Path::new(p).is_dir()).cloned().collect();
    if files.is_empty() {
        return out;
    }
    // the same files, the same folder: a name from their paths (FNV-1a, as the Mac app's)
    let mut sorted: Vec<&str> = files.iter().map(|s| s.as_str()).collect();
    sorted.sort();
    let mut h: u64 = 0xcbf29ce484222325;
    for b in sorted.join("\n").bytes() {
        h = (h ^ b as u64).wrapping_mul(0x100000001b3);
    }
    let folder = store.join(format!("{h:x}"));
    if !folder.exists() {
        // a month on, the old copies go
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(30 * 86400);
        for e in std::fs::read_dir(store).into_iter().flatten().flatten() {
            if e.metadata().and_then(|m| m.modified()).map(|t| t < old).unwrap_or(false) {
                let _ = std::fs::remove_dir_all(e.path());
            }
        }
    }
    let _ = std::fs::create_dir_all(&folder);
    let mut taken: Vec<String> = vec![];
    for f in files {
        let src = Path::new(f);
        // two files of the same name from different folders: the second is "name 2.pdf"
        let stem = src.file_stem().map(|s| s.to_string_lossy().to_string()).unwrap_or_default();
        let ext = src.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
        let mut name = format!("{stem}{ext}");
        let mut n = 2;
        while taken.contains(&name.to_lowercase()) {
            name = format!("{stem} {n}{ext}");
            n += 1;
        }
        taken.push(name.to_lowercase());
        let _ = std::fs::copy(src, folder.join(&name));
    }
    out.push(folder.to_string_lossy().to_string());
    out
}

pub fn start(mut r: Request) -> Result<State, String> {
    // not while an update is putting Simeon's files in, and none goes in until this job says it's running (I-6)
    let _folder = crate::setup::PUTTING_IN.lock().unwrap_or_else(|p| p.into_inner());
    let root = store::simeon_root().ok_or_else(|| tr("Simeon's folder isn't set up.", "Simeons mapp är inte installerad.", "De map van Simeon is niet ingesteld."))?;
    let who = Assistant::chosen();
    let bin = who.find(false).ok_or_else(|| {
        format!("{} {}", who.name(), tr("isn't installed on this computer.", "är inte installerat på den här datorn.", "is niet geïnstalleerd op deze computer."))
    })?;
    {
        let j = job();
        if j.lock().unwrap().state.running {
            return Err(tr("Simeon is already working on something.", "Simeon jobbar redan med något.", "Simeon is al met iets bezig."));
        }
    }
    // the assistant changed Simeon's own files in an earlier job, and they haven't been put back: nothing runs
    if let Some(why) = code_blocked(&root) {
        return Err(why);
    }
    // Ollama (and Codex, with its switch on): Simeon's engine builds the plan in small steps, the model answering each
    // job (course_context build-steps). Ollama's model and room are known before anything is thrown away or kept.
    let stepped = r.kind == "build" && who.stepped_build();
    let ollama = if stepped && who == Assistant::Ollama {
        let model = if r.resume { checkpoint().map(|c| c.req.model).unwrap_or_default() } else { r.model.clone() };
        Some(assistant::ollama_job_model(&model).ok_or_else(no_ollama_model_message)?)
    } else {
        None
    };
    let _ = crate::engine::ensure_venv(&root);
    // a new build or update: any half-done one is thrown away first (the window asked the student), so an update's
    // plan is back as it was before it's saved again
    if !r.resume && !r.retry {
        if r.kind == "build" {
            // to the Bin; a test deletes
            throw_away_build(&root, std::env::var("SIMEON_TEST_NO_REBUILD").is_err());
        } else if r.kind == "plan_update" {
            let _ = throw_away_update(&root);
        }
    }
    // saved here first, so there is a copy to go back to whatever the assistant does
    let mut saved_version = None;
    if r.kind == "plan_update" && !r.resume && !r.retry && std::env::var("SIMEON_TEST_NO_REBUILD").is_err() {
        saved_version = crate::versions::snapshot(&root, &r.plan)?;
    }
    // your goal, worked out once (a continued build keeps its own, from the checkpoint)
    if (r.kind == "build" || r.kind == "plan_update") && !r.resume && r.goal.is_none() {
        let g = goal_for(&r.aim, &r.aim_say, if r.kind == "build" { "" } else { &r.plan }, &r.exam_date, &budget());
        r.goal = (!g.is_empty()).then_some(g);
    }

    // loose files, copied into a folder the build can read (a continued build has its folders already)
    if !r.resume {
        r.own_files = own_folders(&r.own_files, &store::data_dir().join("Your files"));
    }

    // a build or an update keeps a checkpoint and a work folder; continuing one reads them
    let mut work = String::new();
    if r.kind == "build" || r.kind == "plan_update" {
        let kind = r.kind.clone();
        let cp = if r.resume {
            let mut c = checkpoint_of(&kind).ok_or_else(|| if kind == "build" {
                tr("There's no build to continue.", "Det finns inget bygge att fortsätta.", "Er is geen plan om verder te maken.")
            } else {
                tr("There's no update to continue.", "Det finns ingen uppdatering att fortsätta.", "Er is geen update om verder te doen.")
            })?;
            c.req.resume = true;
            r = c.req.clone();
            r.fix = c.problems.clone();
            if kind == "build" {
                r.plan_folder = c.plan_folder(&root);
            }
            c
        } else {
            // a new one (any half-done one was thrown away above); a retry on another model keeps the one it began,
            // and the copy it saved
            let kept = if r.retry { checkpoint_of(&kind) } else { None };
            let mut c = kept.unwrap_or(Checkpoint {
                id: chrono::Local::now().format("%Y%m%d-%H%M%S").to_string(),
                req: r.clone(),
                step: 0,
                of: if kind == "build" { 8 } else { 7 },
                step_label: String::new(),
                usage: false,
                resets: String::new(),
                paused: false,
                problems: vec![],
                plan: String::new(),
                before: (kind == "build").then(|| crate::plans::folders(&root)),
                saved_version,
            });
            c.req = r.clone();
            store::set(checkpoint_key(&kind), serde_json::to_value(&c).unwrap());
            c
        };
        let wf = folder_of(&root, &kind, &cp);
        let _ = std::fs::create_dir_all(&wf);
        work = wf.to_string_lossy().replace('\\', "/");
    }
    // the model, when left on default (always, out of Advanced): the everyday one, Codex's or the newest Sonnet,
    // never Claude Code's own default, which on a Max plan is Opus
    if r.model.is_empty() && who == Assistant::Codex {
        r.model = assistant::codex_everyday(&who.available_models(Some(&bin)));
    } else if r.model.is_empty() && who == Assistant::Claude {
        r.model = assistant::claude_everyday(&who.available_models(Some(&bin)));
    }
    let source_dir = parent_dir(&r.source);
    // Codex's report is the last message it writes to a file, not what scrolled past last; the engine's goes there too
    let last_message = std::env::temp_dir().join(format!("simeon-codex-report-{}.txt", store::uid()));
    let (program, args, cwd, prompt) = if stepped {
        let runner = steps_runner(who, &bin.to_string_lossy(), &r.model, ollama).ok_or_else(no_ollama_model_message)?;
        let py = crate::engine::python(&root).ok_or_else(|| tr("No Python found.", "Ingen Python hittades.", "Geen Python gevonden."))?;
        let mut a: Vec<String> = vec!["-m".into(), "course_context".into(), "build-steps".into()];
        let lang = crate::lang::code();
        a.extend(steps_arguments(&r, &work, &lang, &lang, &runner, r.resume && !r.fix.is_empty()));
        a.extend(["-o".into(), last_message.to_string_lossy().to_string()]);
        // from local/, where `-m course_context` finds the engine
        (py, a, root.join("local"), String::new())
    } else {
        let prompt = match r.kind.as_str() {
            "plan_update" => {
                let last = crate::plans::last_report(&root, &r.plan).unwrap_or_default();
                update_prompt(&r, &work, &last, who, &root)
            }
            "cards" => cards_prompt(&r, who, &root),
            "summary" => summary_prompt(&r, who, &root),
            _ => build_prompt(&r, &work, who, &root),
        };
        let mut args = who.build_arguments(&root, &source_dir, &also_read(&source_dir, &r.notes_file, &r.own_files), &r.model, &r.effort);
        if who != Assistant::Claude {
            args.push("-o".into());
            args.push(last_message.to_string_lossy().to_string());
        }
        (bin.clone(), args, root.clone(), prompt)
    };
    let mut c = proc::command_for(&program);
    let path = job_path(&root, Some(&bin));
    c.args(&args)
        .current_dir(&cwd)
        .env("PATH", path)
        // on Ollama, a Codex never signed in: nothing goes to chatgpt.com
        .envs(if who == Assistant::Ollama && !stepped { vec![("CODEX_HOME", assistant::ollama_codex_home())] } else { vec![] })
        .env("PYTHONIOENCODING", "utf-8").env("PYTHONUTF8", "1")
        .envs(if stepped { vec![("PYTHONUNBUFFERED", "1")] } else { vec![] })
        .stdin(if stepped { std::process::Stdio::null() } else { std::process::Stdio::piped() })
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    let before_code = fingerprint(&root);
    let mut child = c.spawn().map_err(|e| format!("{} {}: {e}", tr("Couldn't start", "Kunde inte starta", "Kon niet starten"), who.name()))?;
    if !stepped {
        proc::give(&mut child, &prompt);
    }
    let clock = if stepped { STEPS_CLOCK.to_string() } else { r.kind.clone() };
    let mut first = vec![format!("{} {}…", tr("Starting", "Startar", "Starten:"), who.name())];
    if stepped {
        let n = who.name();
        first = vec![tr(
            &format!("Building in small steps on {n}: Simeon reads the course, and asks the model one small thing at a time."),
            &format!("Bygger i små steg med {n}: Simeon läser kursen och frågar modellen en liten sak i taget."),
            &format!("In kleine stappen maken met {n}: Simeon leest de cursus en vraagt het model één klein ding tegelijk."),
        )];
        if r.image_heavy || r.extra_checks || !r.notes_file.is_empty() || !r.own_files.is_empty() {
            first.push(steps_ignored_line(who));
        }
    }

    let j = job();
    {
        let mut g = j.lock().unwrap();
        g.state = State {
            running: true,
            kind: r.kind.clone(),
            assistant: who.raw().into(),
            of: 8,
            started: SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0),
            estimate: estimate(&clock),
            plan: if r.kind == "build" { String::new() } else { r.plan.clone() },
            log: first,
            ..Default::default()
        };
        g.pid = Some(child.id());
        g.tail.clear();
        g.started = Some(Instant::now());
        g.started_at = Some(SystemTime::now());
        g.req = r.clone();
        g.stopped = false;
        g.pausing = false;
        g.guard_before = before_code;
        g.stepped = stepped;
        emit(&g.state);
    }
    awake::hold(true);
    // its time limit: past it, paused like Pause, its checkpoint kept (review X1-8)
    {
        let jj = j.clone();
        let began = j.lock().unwrap().started;
        let secs = limit_for(&clock);
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_secs_f64(secs));
            let still = {
                let mut g = jj.lock().unwrap();
                let on = g.state.running && !g.state.checking && g.started == began;
                if on {
                    g.state.timed_out = true;
                }
                on
            };
            if still {
                pause();
            }
        });
    }
    crate::counts::event(&[&format!("{}_start", r.kind)], crate::counts::attrs(&[("a", who.raw())]));

    // both pipes into one stream of lines
    let (tx, rx) = std::sync::mpsc::channel::<String>();
    for pipe in [child.stdout.take().map(|p| Box::new(p) as Box<dyn std::io::Read + Send>), child.stderr.take().map(|p| Box::new(p) as Box<dyn std::io::Read + Send>)]
        .into_iter()
        .flatten()
    {
        let tx = tx.clone();
        std::thread::spawn(move || {
            each_line_lossy(pipe, |line| tx.send(line).is_ok());
        });
    }
    drop(tx);
    // everything it says, as it said it, in job.log beside the settings: when a job goes wrong on
    // a computer that isn't here, it says why
    let raw_log = store::data_dir().join("job.log");
    let _ = std::fs::write(&raw_log, format!("{} {}\n", program.display(), args.join(" ")));
    // and if it says nothing at all for a while, the window says so rather than looking stuck
    {
        let jj = j.clone();
        let began = j.lock().unwrap().started;
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_secs(90));
            let mut g = jj.lock().unwrap();
            if g.state.running && g.started == began && g.state.log.len() <= if stepped { 2 } else { 1 } {
                let n = who.name();
                g.state.log.push(tr(
                    &format!("Nothing from {n} yet. If it stays like this, press Stop, then Settings → Connection → Recheck."),
                    &format!("Inget från {n} än. Om det står still, tryck på Stoppa och sedan Inställningar → Anslutning → Kontrollera igen."),
                    &format!("Nog niets van {n}. Blijft het zo, kies dan Stoppen en daarna Instellingen → Verbinding → Opnieuw controleren."),
                ));
                emit(&g.state);
            }
        });
    }
    let jj = j.clone();
    std::thread::spawn(move || {
        let mut last_emit = Instant::now();
        let mut raw = std::fs::OpenOptions::new().append(true).open(&raw_log).ok();
        for line in rx {
            if let Some(f) = raw.as_mut() {
                let _ = writeln!(f, "{}", crate::prompts::pre(&line, 2000));
            }
            let t = line.trim();
            if t.is_empty() {
                continue;
            }
            let events = if who.streams_json() && !stepped { parse(t) } else { parse_plain(t) };
            let mut g = jj.lock().unwrap();
            for e in events {
                apply(&mut g, e);
            }
            if last_emit.elapsed().as_millis() > 250 {
                emit(&g.state);
                last_emit = Instant::now();
            }
        }
        let status = child.wait().map(|s| s.code()).unwrap_or(None);
        finish(&jj, status, who, &last_message, &root);
    });
    Ok(state())
}

/// The PATH a job runs with: the assistant's, and last Simeon's stand-ins for node, for a computer without Node.js
/// (tools/nodeshim on a Mac). Simeon's own check after it gets the same, so it finds the same `node`.
fn job_path(root: &Path, bin: Option<&Path>) -> String {
    let path = bin.map(proc::path_for).unwrap_or_else(proc::path);
    format!("{path}{}{}", proc::SEP, root.join("tools").join(if cfg!(windows) { "node-win" } else { "nodeshim" }).display())
}

// ----- Simeon's own check, once a build or an update has finished (course_context verify-plan, no AI)

/// What verify-plan found: its last line, `SIMEON CHECK {json}`.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Check {
    pub ok: bool,
    pub things: u32,
    pub summary: String,
    pub problems: Vec<String>,
    pub tests: String,
    pub built: bool,
}

/// Its output, read: no SIMEON CHECK line (it crashed, or never started) is one thing not checked, saying why.
pub fn parse_check(out: &str, err: &str) -> Check {
    let line = out.lines().rev().find_map(|l| l.trim().strip_prefix("SIMEON CHECK ").map(str::to_string));
    match line.and_then(|l| serde_json::from_str::<Check>(&l).ok()) {
        Some(mut c) => {
            if !c.ok && c.things == 0 {
                c.things = (c.problems.len() as u32).max(1);
            }
            if !c.ok && c.problems.is_empty() {
                c.problems = vec!["The check found something it couldn't name.".to_string()];
            }
            c
        }
        None => {
            let why = crate::engine::last_line(err);
            Check {
                ok: false,
                things: 1,
                problems: vec![format!("The check couldn't run: {}", if why.is_empty() { "it said nothing".to_string() } else { why })],
                ..Default::default()
            }
        }
    }
}

/// The program that runs it: Simeon's Python (a fake one in the tests, SIMEON_TEST_VERIFY).
fn verify_program(root: &Path) -> Option<PathBuf> {
    #[cfg(test)]
    if let Ok(f) = std::env::var("SIMEON_TEST_VERIFY") {
        return Some(PathBuf::from(f));
    }
    crate::engine::python(root)
}

/// `python -m course_context verify-plan <id> --work <folder> [--export <export>]`, in the Simeon folder, with the
/// job's PATH: builds the plan, runs Simeon's tests on it and check-plan, and keeps the record beside the plan.
pub fn verify_plan(root: &Path, id: &str, work: &Path, export: &str, path: &str) -> Check {
    let Some(py) = verify_program(root) else { return parse_check("", "No Python found.") };
    let mut args: Vec<String> = vec!["-m".into(), "course_context".into(), "verify-plan".into(), id.into(), "--work".into(), work.to_string_lossy().to_string()];
    if !export.is_empty() {
        args.push("--export".into());
        args.push(export.into());
    }
    let mut c = proc::command_for(&py);
    c.current_dir(root).args(&args).env("PATH", path).env("PYTHONIOENCODING", "utf-8").env("PYTHONUTF8", "1");
    c.stdin(std::process::Stdio::null());
    match crate::engine::spawn_wait(c, Duration::from_secs(25 * 60)) {
        Some((_, out, err)) => parse_check(&out, &err),
        None => parse_check("", "Python wouldn't start."),
    }
}

/// "Built, N things not checked": the window's title and the notification's, when the check found things.
pub fn not_checked_title(n: u32) -> String {
    if n == 1 {
        tr("Built, 1 thing not checked", "Byggd, 1 sak inte kontrollerad", "Gemaakt, 1 ding niet gecontroleerd")
    } else {
        tr(&format!("Built, {n} things not checked"), &format!("Byggd, {n} saker inte kontrollerade"), &format!("Gemaakt, {n} dingen niet gecontroleerd"))
    }
}

pub fn cancel() {
    let j = job();
    let mut g = j.lock().unwrap();
    g.stopped = true;
    if let Some(pid) = g.pid {
        crate::server::kill(pid);
    }
}

/// Pause a build or an update (BuildRunner.pause): stopped now, everything kept. Its checkpoint (PROGRESS.md, after
/// every step) stays, and Continue carries on from the last step it finished.
pub fn pause() {
    job().lock().unwrap().pausing = true;
    cancel();
}

/// A notification when a job's done (BackgroundWork.tell): it may have been running for an hour behind everything else.
fn tell_done(kind: &str, not_checked: u32) {
    use tauri_plugin_notification::NotificationExt;
    let title = match kind {
        "build" | "plan_update" if not_checked > 0 => not_checked_title(not_checked),
        "build" => tr("Your plan is ready", "Din plan är klar", "Je plan is klaar"),
        "plan_update" => tr("Your plan is up to date", "Din plan är uppdaterad", "Je plan is bijgewerkt"),
        "cards" => tr("Your flashcards are ready", "Dina flashcards är klara", "Je flashcards zijn klaar"),
        "summary" => tr("Your summary is ready", "Din sammanfattning är klar", "Je samenvatting is klaar"),
        _ => return,
    };
    if let Some(a) = APP.get() {
        let _ = a.notification().builder().title(title).body(tr("Open Simeon to see it.", "Öppna Simeon för att se den.", "Open Simeon om het te zien.")).show();
    }
}

fn finish(j: &Arc<Mutex<Job>>, status: Option<i32>, who: Assistant, last_message: &Path, root: &Path) {
    // Simeon's own files as the job left them: read before the lock, so the window isn't kept waiting
    let after_code = fingerprint(root);
    let mut g = j.lock().unwrap();
    awake::hold(false);
    g.state.running = false;
    g.pid = None;
    let said = std::fs::read_to_string(last_message).unwrap_or_default().trim().to_string();
    let _ = std::fs::remove_file(last_message);
    // Simeon's own program files changed while it ran: stopped here, whatever it said, and nothing of it is run (no
    // check, no retry, no rebuild); the next job won't start until they're put back (review X1-2)
    let changed = code_changed(&g.guard_before, &after_code);
    if !changed.is_empty() {
        remember_code(root);
        g.state.tampered = changed.clone();
        g.state.report = None;
        g.state.paused = false;
        g.state.error = Some(code_message(&changed, Some(who)));
        let kind = g.state.kind.clone();
        crate::counts::event(&[&format!("{kind}_fail")], crate::counts::attrs(&[("a", who.raw()), ("r", "other")]));
        g.state.can_continue = kind == "build" && checkpoint().is_some();
        g.state.can_continue_update = kind == "plan_update" && update_checkpoint().is_some();
        emit(&g.state);
        return;
    }
    let last = g.tail.iter().rev().take(3).rev().cloned().collect::<Vec<_>>().join("\n").trim().to_string();
    // Too old for the model it was given (Codex turning it down, or Claude Code saying a newer version is needed):
    // Simeon updates it itself and starts the same job again on the same model; if the update changes nothing, Codex's
    // model is remembered and skipped and the job goes again on the next everyday one. Once a job (BuildRunner.heal).
    let bin = who.find(false);
    if !g.stepped && status != Some(0) && !g.stopped && !g.req.model.is_empty() && !g.req.retry && g.state.report.is_none()
        && bin.as_deref().is_some_and(|b| assistant::can_heal(who, b, &g.tail.join("\n")))
    {
        let bin = bin.unwrap();
        let mut r = g.req.clone();
        r.retry = true;
        g.state.running = true;
        g.state.step_label = tr(&format!("Updating {}…", who.name()), &format!("Uppdaterar {}…", who.name()), &format!("{} bijwerken…", who.name()));
        g.state.log.push(tr(
            &format!("{} is too old for {}. Simeon is updating it, then starting again.", who.name(), r.model),
            &format!("{} är för gammalt för {}. Simeon uppdaterar det och börjar sedan om.", who.name(), r.model),
            &format!("{} is te oud voor {}. Simeon werkt hem bij en begint dan opnieuw.", who.name(), r.model),
        ));
        emit(&g.state);
        drop(g);
        std::thread::spawn(move || {
            let before = assistant::version(&bin);
            // the Claude Code inside the Claude app updates only with the app
            if !(who == Assistant::Claude && assistant::desktop_copy().as_deref() == Some(bin.as_path())) {
                let _ = proc::capture(&bin, &["update"], Duration::from_secs(300));
            }
            let after = assistant::version(&bin);
            let updated = after.is_some() && after != before;
            if updated {
                assistant::forget_refused(who); // a newer copy may take what the old one didn't
            } else {
                assistant::refuse(who, &r.model);
                r.model = String::new(); // the next everyday one (start): Codex's, or the newest Sonnet this Claude Code knows
            }
            let j = job();
            {
                let mut g = j.lock().unwrap();
                g.state.running = false;
                if g.stopped {
                    if g.pausing {
                        g.state.paused = true;
                    } else {
                        g.state.error = Some(tr("Stopped.", "Stoppad.", "Gestopt."));
                    }
                    emit(&g.state);
                    return;
                }
            }
            match start(r) {
                Ok(_) => {
                    let mut g = j.lock().unwrap();
                    let on = if g.req.model.is_empty() { tr("its own default model", "sin egen standardmodell", "zijn eigen standaardmodel") } else { g.req.model.clone() };
                    let n = who.name();
                    g.state.log.push(match after.filter(|_| updated) {
                        Some(v) => tr(&format!("Updated {n} to {v}. Started again on {on}."), &format!("Uppdaterade {n} till {v}. Började om med {on}."), &format!("{n} bijgewerkt naar {v}. Opnieuw begonnen met {on}.")),
                        None => tr(&format!("{n} couldn't be updated, so Simeon started again on {on}."), &format!("{n} gick inte att uppdatera, så Simeon började om med {on}."), &format!("{n} kon niet worden bijgewerkt, dus Simeon begon opnieuw met {on}.")),
                    });
                    emit(&g.state);
                }
                Err(e) => {
                    let mut g = j.lock().unwrap();
                    g.state.error = Some(e);
                    emit(&g.state);
                }
            }
        });
        return;
    }
    // Paused: stopped on purpose, so however it ended and whatever it said as it went isn't an error. Unless it had
    // already finished, it's paused.
    if g.pausing && g.state.report.is_none() {
        g.state.paused = true;
        g.state.error = None;
        if g.state.timed_out {
            let t = timed_out_message(limit_for(if g.stepped { STEPS_CLOCK } else { &g.state.kind }));
            g.state.log.push(t);
        }
    }
    if !g.state.paused && status == Some(0) && g.state.report.is_none() && g.state.error.is_none() {
        // nothing announced itself finished, so exiting cleanly is the signal
        g.state.report = Some(if said.is_empty() { g.tail.join("\n").trim().to_string() } else { said });
    }
    if !g.state.paused && status != Some(0) && g.state.error.is_none() && g.state.report.is_none() {
        if g.stopped {
            g.state.error = Some(tr("Stopped.", "Stoppad.", "Gestopt."));
        } else if assistant::usage_ran_out(&last) {
            usage_stop(&mut g, &last, who);
        } else if assistant::signed_out(&last) {
            g.state.signed_out = true;
            g.state.error = Some(signed_out_message(who));
        } else {
            let code = status.map(|c| c.to_string()).unwrap_or_else(|| "?".into());
            // a known problem says what to do about it; what it said last stays under that, to read or copy
            let fix = assistant::fix_for(&g.tail.join("\n"), who).map(|f| format!("{f}\n")).unwrap_or_default();
            g.state.error = Some(format!(
                "{fix}{}{}",
                tr(&format!("{} stopped (code {code}).", who.name()), &format!("{} stannade (kod {code}).", who.name()), &format!("{} is gestopt (code {code}).", who.name())),
                if last.is_empty() { String::new() } else { format!("\n{last}") }
            ));
        }
    }
    // finishing without an error isn't updating the plan: with nothing changed and nothing compared, what it said
    // is why it stopped, and the update can be continued (as on the Mac)
    if g.state.kind == "plan_update" && g.state.error.is_none() {
        if let (Some(r), Some(c)) = (g.state.report.clone(), checkpoint_of("plan_update")) {
            let since = g.started_at.unwrap_or(SystemTime::now());
            if !crate::plans::update_got_anywhere(root, &c.req.plan, since, &folder_of(root, "plan_update", &c)) {
                g.state.report = None;
                g.state.error = Some(format!(
                    "{}\n\n{r}",
                    tr(
                        &format!("{} finished without updating the plan. It said:", who.name()),
                        &format!("{} blev klar utan att uppdatera planen. Det sa:", who.name()),
                        &format!("{} was klaar zonder het plan bij te werken. Het zei:", who.name()),
                    )
                ));
            }
        }
    }
    let kind = g.state.kind.clone();
    let since = g.started_at.unwrap_or(SystemTime::now());
    let plan_kind = kind == "build" || kind == "plan_update";
    // the plan it made or changed: a build's, the folder it wrote to (or, continued after Simeon's check, the plan it
    // made before); anything else's, its plan's
    let mut folder: Option<PathBuf> = None;
    if g.state.report.is_some() && g.state.error.is_none() {
        folder = if kind == "build" {
            crate::plans::built(root, since, checkpoint().and_then(|c| c.before).as_deref())
                .or_else(|| checkpoint().map(|c| c.plan).filter(|p| !p.is_empty()).and_then(|p| crate::plans::folder(root, &p)))
        } else {
            crate::plans::folder(root, &g.req.plan)
        };
        // finishing cleanly isn't building the plan: with no plan folder written, what it said is why it stopped,
        // and the build can be continued (ContentView on the Mac, X3-1)
        if kind == "build" && folder.is_none() {
            let r = g.state.report.take().unwrap_or_default();
            g.state.error = Some(format!(
                "{}\n\n{r}",
                tr(
                    &format!("{} finished without building the plan. It said:", who.name()),
                    &format!("{} blev klar utan att bygga planen. Det sa:", who.name()),
                    &format!("{} was klaar zonder het plan te maken. Het zei:", who.name()),
                )
            ));
        }
    }
    // Simeon's own check, before the work folder goes: the assistant's word isn't what makes a plan ready (X1-1)
    let mut check: Option<Check> = None;
    if plan_kind && g.state.report.is_some() && g.state.error.is_none() {
        if let Some(c) = checkpoint_of(&kind) {
            let id = if kind == "build" { folder.as_deref().map(crate::plans::plan_id).unwrap_or_default() } else { g.req.plan.clone() };
            let work = folder_of(root, &kind, &c);
            let export = g.req.source.clone();
            let label = g.state.step_label.clone();
            g.state.running = true;
            g.state.checking = true;
            g.state.step_label = tr("Checking the plan…", "Kontrollerar planen…", "Het plan controleren…");
            let l = g.state.step_label.clone();
            g.state.log.push(l);
            emit(&g.state);
            drop(g);
            let path = job_path(root, who.find(false).as_deref());
            let found = verify_plan(root, &id, &work, &export, &path);
            g = j.lock().unwrap();
            g.state.running = false;
            g.state.checking = false;
            g.state.step_label = label;
            if !found.ok {
                g.state.check_things = found.things.max(1);
                g.state.check_problems = found.problems.clone();
            }
            check = Some(found);
        }
    }
    let not_checked = check.as_ref().filter(|c| !c.ok).map(|c| c.things.max(1)).unwrap_or(0);
    if g.state.report.is_some() && g.state.error.is_none() {
        if let Some(s) = g.started {
            remember(if g.stepped { STEPS_CLOCK } else { &kind }, s.elapsed().as_secs_f64());
        }
        // the plan it made or changed, and its report kept with it
        if let Some(f) = folder {
            g.state.plan = crate::plans::plan_id(&f);
            let what = match kind.as_str() {
                "plan_update" => "Update",
                "cards" => "Flashcards",
                "summary" => "Summary",
                _ => "Build",
            };
            crate::plans::save_report(g.state.report.as_deref().unwrap_or(""), what, &f);
            // the aim, beside the plan, for the page to save into its progress (before the page is made again)
            if kind != "cards" && kind != "summary" {
                if let Some(goal) = &g.req.goal {
                    write_goal(goal, &f);
                }
            }
        }
        if plan_kind {
            if not_checked > 0 {
                // never "ready": the plan is kept, and so is the checkpoint, with what the check found, for Continue
                if let Some(mut c) = checkpoint_of(&kind) {
                    c.problems = g.state.check_problems.clone();
                    c.plan = g.state.plan.clone();
                    c.step = g.state.step;
                    c.of = g.state.of;
                    c.step_label = g.state.step_label.clone();
                    c.usage = false;
                    c.resets = String::new();
                    c.paused = false;
                    store::set(checkpoint_key(&kind), serde_json::to_value(&c).unwrap());
                }
            } else {
                clear_checkpoint_of(&kind);
            }
        }
        // the study page has the new plan in it
        if std::env::var("SIMEON_TEST_NO_REBUILD").is_err() {
            let _ = crate::engine::rebuild(root);
        }
        tell_done(&kind, not_checked);
    } else if kind == "build" || kind == "plan_update" {
        if let Some(mut c) = checkpoint_of(&kind) {
            c.step = g.state.step;
            c.of = g.state.of;
            c.step_label = g.state.step_label.clone();
            c.usage = g.state.stopped_for_usage;
            c.resets = g.state.resets.clone();
            c.paused = g.state.paused;
            store::set(checkpoint_key(&kind), serde_json::to_value(&c).unwrap());
        }
    }
    // the anonymous counts: how it ended, and roughly how long it took or why it stopped
    if g.state.report.is_some() && g.state.error.is_none() {
        let t = g.started.map(|s| s.elapsed().as_secs_f64()).unwrap_or(0.0);
        crate::counts::event(&[&format!("{kind}_done")], crate::counts::attrs(&[("a", who.raw()), ("t", crate::counts::took(t))]));
        if kind == "build" {
            crate::counts::once("first_plan", crate::counts::attrs(&[("a", who.raw())]));
        }
    } else if g.state.error.is_some() || g.state.paused {
        let why = if g.stopped {
            "stopped"
        } else if g.state.stopped_for_usage {
            "usage"
        } else if g.state.signed_out {
            "signin"
        } else {
            "other"
        };
        crate::counts::event(&[&format!("{kind}_fail")], crate::counts::attrs(&[("a", who.raw()), ("r", why)]));
    }
    g.state.can_continue = kind == "build" && checkpoint().is_some();
    g.state.can_continue_update = kind == "plan_update" && update_checkpoint().is_some();
    g.state.pending_update = if g.state.can_continue_update { g.req.plan.clone() } else { String::new() };
    emit(&g.state);
}

fn usage_stop(g: &mut Job, said: &str, who: Assistant) {
    g.state.stopped_for_usage = true;
    g.state.resets = assistant::resets_when(said);
    let r = if g.state.resets.is_empty() { ".".to_string() } else { format!(" ({}).", g.state.resets) };
    g.state.error = Some(tr(
        &format!("Your {} usage ran out partway, so {} had to stop. Everything so far is kept: press Continue building once it's back{r}", who.account(), who.name()),
        &format!("Din {}-användning tog slut på vägen, så {} fick stanna. Allt hittills är sparat: tryck på Fortsätt bygga när den är tillbaka{r}", who.account(), who.name()),
        &format!("Je {}-gebruik raakte halverwege op, dus {} moest stoppen. Alles tot nu toe is bewaard: kies Verder maken zodra het terug is{r}", who.account(), who.name()),
    ));
}

fn signed_out_message(who: Assistant) -> String {
    tr(
        &format!("{} is signed out (not logged in), so Simeon had to stop.", who.name()),
        &format!("{} är utloggat (not logged in), så Simeon fick stanna.", who.name()),
        &format!("{} is uitgelogd (niet ingelogd), dus Simeon moest stoppen.", who.name()),
    )
}

// ----- output → events

#[derive(Debug, PartialEq)]
pub enum Event {
    Log(String),
    Step(u32, u32, String),
    Done(String),
    Failed(String),
}

/// Only a line that is the marker counts (bold or a heading allowed), not one that quotes it: Codex prints its
/// prompt first, and the procedure in it shows every marker as an example, 1/8 to 8/8, in backticks. Read as
/// steps, the bar showed "Step 8/8" for a moment before the real first step. Same pattern as the Mac's `stepRE`.
fn step_re() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| Regex::new(r"^[*_#>\s]*SIMEON STEP (\d+)/(\d+)\s*[—-]\s*(.+?)[*_\s]*$").unwrap())
}

fn line_event(s: &str) -> Event {
    if let Some(c) = step_re().captures(s) {
        if let (Ok(n), Ok(of)) = (c[1].parse(), c[2].parse()) {
            return Event::Step(n, of, c[3].trim().to_string());
        }
    }
    Event::Log(s.to_string())
}

/// One line of plain output (Codex): a printed line is the one thing about a CLI that doesn't
/// change shape between releases.
pub fn parse_plain(line: &str) -> Vec<Event> {
    let s = line.trim();
    if s.is_empty() {
        vec![]
    } else {
        vec![line_event(s)]
    }
}

/// One line of Claude Code's stream-json output.
pub fn parse(line: &str) -> Vec<Event> {
    let Ok(v) = serde_json::from_str::<serde_json::Value>(line) else { return vec![Event::Log(line.to_string())] };
    let Some(kind) = v.get("type").and_then(|t| t.as_str()) else { return vec![Event::Log(line.to_string())] };
    match kind {
        "system" => {
            if v.get("subtype").and_then(|s| s.as_str()) == Some("init") {
                let m = v.get("model").and_then(|m| m.as_str()).map(|m| format!(" — {}", assistant::model_name(m))).unwrap_or_default();
                return vec![Event::Log(format!("{}{m}", tr("Ready", "Redo", "Klaar")))];
            }
            vec![]
        }
        "assistant" => {
            let blocks = v.pointer("/message/content").and_then(|c| c.as_array()).cloned().unwrap_or_default();
            let mut out = vec![];
            for b in blocks {
                match b.get("type").and_then(|t| t.as_str()) {
                    Some("text") => {
                        for raw in b.get("text").and_then(|t| t.as_str()).unwrap_or("").split('\n') {
                            let s = raw.trim();
                            if !s.is_empty() {
                                out.push(line_event(s));
                            }
                        }
                    }
                    Some("tool_use") => {
                        let tool = b.get("name").and_then(|n| n.as_str()).unwrap_or("tool");
                        out.push(Event::Log(format!("→ {}", describe(tool, b.get("input").unwrap_or(&json!({}))))));
                    }
                    _ => {}
                }
            }
            out
        }
        "result" => {
            let text = v.get("result").and_then(|r| r.as_str()).unwrap_or("").to_string();
            let sub = v.get("subtype").and_then(|s| s.as_str()).unwrap_or("success");
            if v.get("is_error").and_then(|e| e.as_bool()) == Some(true) || sub != "success" {
                return vec![Event::Failed(if text.is_empty() { format!("{}{sub}", tr("Stopped: ", "Stoppad: ", "Gestopt: ")) } else { text })];
            }
            vec![Event::Done(text)]
        }
        _ => vec![],
    }
}

/// "Bash: python3 src/build_app.py", "Read: Syllabus.md": one short line per tool call.
pub fn describe(tool: &str, input: &serde_json::Value) -> String {
    let get = |k: &str| input.get(k).and_then(|v| v.as_str());
    if let Some(cmd) = get("command") {
        let one = cmd.replace('\n', " ");
        return format!("{tool}: {}", if one.chars().count() > 90 { crate::prompts::pre(&one, 90) + "…" } else { one });
    }
    if let Some(p) = get("file_path").or(get("path")) {
        return format!("{tool}: {}", Path::new(p).file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or(p.into()));
    }
    if let Some(p) = get("pattern") {
        return format!("{tool}: {p}");
    }
    if let Some(s) = get("skill") {
        return format!("{tool}: {s}");
    }
    tool.to_string()
}

const MAX_LOG: usize = 400;
const MAX_TAIL: usize = 24;

fn apply(g: &mut Job, e: Event) {
    match e {
        Event::Log(s) => {
            g.state.log.push(s.clone());
            let n = g.state.log.len();
            if n > MAX_LOG {
                g.state.log.drain(..n - MAX_LOG);
            }
            g.tail.push(s);
            let n = g.tail.len();
            if n > MAX_TAIL {
                g.tail.drain(..n - MAX_TAIL);
            }
        }
        Event::Step(n, of, what) => {
            g.state.step = n;
            g.state.of = if of > 0 { of } else { 8 };
            g.state.step_label = what.clone();
            g.state.log.push(format!("== {what}"));
            g.tail.clear(); // the report is what comes after the last step
            if g.state.kind == "build" || g.state.kind == "plan_update" {
                let kind = g.state.kind.clone();
                if let Some(mut c) = checkpoint_of(&kind) {
                    c.step = n;
                    c.of = g.state.of;
                    c.step_label = what;
                    store::set(checkpoint_key(&kind), serde_json::to_value(&c).unwrap());
                }
            }
        }
        Event::Done(text) => g.state.report = Some(text),
        Event::Failed(text) => {
            if assistant::usage_ran_out(&text) {
                let who = Assistant::from(&g.state.assistant);
                usage_stop(g, &text, who);
            } else if assistant::signed_out(&text) {
                g.state.signed_out = true;
                g.state.error = Some(signed_out_message(Assistant::from(&g.state.assistant)));
            } else {
                g.state.error = Some(text);
            }
        }
    }
}

/// Every line a pipe gives, to `f`, until it ends or `f` says stop. A line that isn't UTF-8 (a file name from a
/// Windows tool in cp1252 or cp850) is read with � for the bytes it can't make sense of, and reading goes on:
/// `lines()` would end there, and the rest (the step markers, the report, a sign-in message) would be lost (review I-4).
fn each_line_lossy(pipe: impl std::io::Read, mut f: impl FnMut(String) -> bool) {
    let mut r = BufReader::new(pipe);
    let mut buf = Vec::new();
    loop {
        buf.clear();
        match r.read_until(b'\n', &mut buf) {
            Ok(0) | Err(_) => break,
            Ok(_) => {
                while buf.last().is_some_and(|b| *b == b'\n' || *b == b'\r') {
                    buf.pop();
                }
                if !f(String::from_utf8_lossy(&buf).into_owned()) {
                    break;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_line_that_isnt_utf8_doesnt_stop_the_reading() {
        // "Föreläsning" in cp1252, then the report line after it
        let bytes = b"step 1\r\nF\xf6rel\xe4sning.pdf\nSIMEON REPORT done\nlast".to_vec();
        let mut got = vec![];
        super::each_line_lossy(&bytes[..], |l| {
            got.push(l);
            true
        });
        assert_eq!(got, vec!["step 1", "F\u{fffd}rel\u{fffd}sning.pdf", "SIMEON REPORT done", "last"]);
        // and it stops when told to
        let mut n = 0;
        super::each_line_lossy(&bytes[..], |_| {
            n += 1;
            n < 2
        });
        assert_eq!(n, 2);
    }

    use super::*;

    #[test]
    fn reads_steps_and_results() {
        assert_eq!(parse_plain("SIMEON STEP 3/8 — Reading the papers"), vec![Event::Step(3, 8, "Reading the papers".into())]);
        let l = r#"{"type":"assistant","message":{"content":[{"type":"text","text":"SIMEON STEP 2/8 - Extracting"},{"type":"tool_use","name":"Read","input":{"file_path":"/a/b/Syllabus.md"}}]}}"#;
        assert_eq!(parse(l), vec![Event::Step(2, 8, "Extracting".into()), Event::Log("→ Read: Syllabus.md".into())]);
        assert_eq!(parse(r#"{"type":"result","subtype":"success","result":"All done"}"#), vec![Event::Done("All done".into())]);
        assert_eq!(parse("not json"), vec![Event::Log("not json".into())]);
        // The procedure's own examples, as Codex echoes its prompt, aren't steps; a bold marker is.
        let quoted = "`SIMEON STEP 8/8 — Done`";
        assert_eq!(parse_plain(quoted), vec![Event::Log(quoted.into())]);
        let said = "`SIMEON STEP <n>/8 — <what you're doing>`. The Simeon Mac app reads these";
        assert_eq!(parse_plain(said), vec![Event::Log(said.into())]);
        assert_eq!(parse_plain("**SIMEON STEP 1/8 — Reading the export**"), vec![Event::Step(1, 8, "Reading the export".into())]);
    }

    #[test]
    fn prompts_carry_the_skill() {
        let root = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
        let r = Request { kind: "build".into(), source: "/x/Simeon - BE702.zip".into(), exam_date: "2026-12-10".into(), ..Default::default() };
        let p = build_prompt(&r, "/w", Assistant::Claude, &root);
        assert!(p.starts_with("/build-subject \"/x/Simeon - BE702.zip\""));
        assert!(p.contains("The exam is on 2026-12-10."));
        assert!(p.contains(REPORT_LINE));
        let c = build_prompt(&r, "/w", Assistant::Codex, &root);
        assert!(c.starts_with("Follow this procedure exactly."));
        assert!(c.contains("--- end build-subject ---"));
        assert!(c.contains(CODEX_LIGHT_LINE));
        let s = Request { kind: "summary".into(), plan: "be702".into(), notes: "the annuity questions".into(), ..Default::default() };
        let p = summary_prompt(&s, Assistant::Claude, &root);
        assert!(p.starts_with("/make-summary be702"));
        assert!(p.contains("Work from: the plan"));
        assert!(p.contains("From the student: the annuity questions"));
    }

    /// The end-to-end tests share the one job (JOB) and the process's environment (SIMEON_DATA_DIR and the rest),
    /// so they run one at a time, whatever cargo's threads.
    static END_TO_END: std::sync::Mutex<()> = std::sync::Mutex::new(());

    /// A whole job, start to report, against the Mac app's fake Codex (local/mac-app/tests/fake-codex):
    /// costs nothing, needs no account.
    #[cfg(unix)]
    #[test]
    fn a_job_end_to_end() {
        let _one_at_a_time = END_TO_END.lock().unwrap_or_else(|e| e.into_inner());
        let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize().unwrap();
        let fake = repo.join("local/mac-app/tests/fake-codex");
        if !fake.is_file() {
            return;
        }
        let tmp = std::env::temp_dir().join(format!("simeon-job-{}", std::process::id()));
        std::fs::create_dir_all(&tmp).unwrap();
        std::env::set_var("SIMEON_DATA_DIR", &tmp);
        std::env::set_var("FAKE_ARGS", tmp.join("args"));
        std::env::set_var("SIMEON_TEST_NO_REBUILD", "1");
        // Simeon's own check, faked: FAKE_CHECK=ok passes, bad finds two things, anything else crashes
        let verify = tmp.join("fake-verify");
        let script = |p: &Path, text: &str| {
            use std::os::unix::fs::PermissionsExt;
            std::fs::write(p, text).unwrap();
            std::fs::set_permissions(p, std::fs::Permissions::from_mode(0o755)).unwrap();
        };
        script(&verify, r#"#!/bin/bash
printf '%s\0' "$@" > "$FAKE_VERIFY_ARGS"
echo "Building the plan..."
case "$FAKE_CHECK" in
  ok) echo 'SIMEON CHECK {"ok": true, "things": 0, "summary": "check-plan: nothing to fix", "problems": [], "tests": "passed", "built": true, "id": "x"}'; exit 0 ;;
  bad) echo 'SIMEON CHECK {"ok": false, "things": 2, "summary": "check-plan: 2 to fix", "problems": ["Paper 2021 Q5 is neither in the plan nor left out with a reason", "Q3 answer has no check"], "tests": "passed", "built": true, "id": "be999"}'; exit 1 ;;
  *) echo "Traceback (most recent call last):" >&2; echo "ImportError: no module named course_context" >&2; exit 1 ;;
esac
"#);
        std::env::set_var("SIMEON_TEST_VERIFY", &verify);
        std::env::set_var("FAKE_VERIFY_ARGS", tmp.join("verify-args"));
        std::env::set_var("FAKE_CHECK", "ok");
        store::set("assistant", json!("codex"));
        store::set("binPath", json!(fake.display().to_string()));
        // a Simeon folder of the test's own, with the repo's skills in it: never the checkout itself, where a job would
        // make local/.venv (engine::ensure_venv) and .simeon-tmp
        let upd = tmp.join("upd");
        std::fs::create_dir_all(upd.join("src/subjects/example")).unwrap();
        std::fs::create_dir_all(upd.join("local/.venv/bin")).unwrap();
        std::fs::write(upd.join("local/.venv/bin/python"), "").unwrap(); // a venv there already: none made
        std::fs::write(upd.join("src/build_app.py"), "").unwrap();
        fn copy_dir(from: &Path, to: &Path) {
            std::fs::create_dir_all(to).unwrap();
            for e in std::fs::read_dir(from).unwrap().flatten() {
                if e.path().is_dir() { copy_dir(&e.path(), &to.join(e.file_name())) } else { std::fs::copy(e.path(), to.join(e.file_name())).unwrap(); }
            }
        }
        copy_dir(&repo.join(".claude/skills"), &upd.join(".claude/skills"));
        let (checkout, had_venv, had_tmp) = (repo.clone(), repo.join("local/.venv").exists(), repo.join(".simeon-tmp").exists());
        let repo = upd.canonicalize().unwrap();
        store::set("simeonRoot", json!(repo.display().to_string()));
        let r = Request { kind: "plan_update".into(), plan: "example".into(), source: "/x/Simeon - Example.zip".into(), model: "gpt-x".into(), ..Default::default() };
        start(r).unwrap();
        let t = std::time::Instant::now();
        while state().running && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        let s = state();
        assert!(!s.running);
        assert_eq!(s.error, None, "{:?}", s.log);
        assert_eq!(s.step, 8);
        assert!(s.report.as_deref().unwrap_or("").len() > 10, "a report: {:?}", s.report);
        // how it was called: unattended, lighter on limits, the model asked for, its report to a file
        let args = std::fs::read(tmp.join("args")).unwrap();
        let args: Vec<String> = args.split(|b| *b == 0).map(|a| String::from_utf8_lossy(a).to_string()).collect();
        assert_eq!(args[0], "exec");
        // the prompt on stdin, not as an argument
        assert_eq!(args[1], "-");
        let prompt = std::fs::read_to_string(tmp.join("args.stdin")).unwrap();
        assert!(prompt.starts_with("Follow this procedure exactly."));
        assert!(prompt.contains("--- begin update-subject ---"));
        assert!(!prompt.contains(NO_EXPORT_LINE));
        // skipped the latest from Canvas: only the student's own words, files and aim
        // an update keeps a checkpoint and a work folder of its own, cleared once it's done
        assert!(prompt.contains(UPDATE_WORK_LINE) && prompt.contains(".simeon-tmp/updates/example-"), "the update's work folder");
        assert!(update_checkpoint().is_none() && !s.can_continue_update, "a finished update leaves nothing to continue: {:?}", s.check_problems);
        // checked by Simeon first, against its work folder and the export
        let vargs = std::fs::read_to_string(tmp.join("verify-args")).unwrap();
        assert!(vargs.contains("verify-plan\0example\0--work\0") && vargs.contains(".simeon-tmp/updates/example-") && vargs.contains("--export\0/x/Simeon - Example.zip"), "{vargs:?}");
        assert!(s.check_things == 0 && !s.checking);

        // usage runs out partway: kept, and Continue updating carries on from there
        std::env::set_var("FAKE_USAGE_OUT", "1");
        start(Request { kind: "plan_update".into(), plan: "example".into(), source: "/x/Simeon - Example.zip".into(), model: "gpt-x".into(), ..Default::default() }).unwrap();
        let t = std::time::Instant::now();
        while state().running && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        std::env::remove_var("FAKE_USAGE_OUT");
        let s = state();
        assert!(s.error.is_some() && s.stopped_for_usage, "{:?}", s.error);
        assert!(s.can_continue_update && s.pending_update == "example" && !s.can_continue);
        let c = update_checkpoint().expect("the update's checkpoint");
        assert_eq!((c.step, c.of), (2, 8));
        let folder = update_folder(&repo, "example", &c.id);
        assert!(folder.is_dir(), "its work folder is kept");
        start(Request { kind: "plan_update".into(), resume: true, ..Default::default() }).unwrap();
        let t = std::time::Instant::now();
        while state().running && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        let s = state();
        assert_eq!(s.error, None, "{:?}", s.log);
        let again = std::fs::read_to_string(tmp.join("args.stdin")).unwrap();
        assert!(again.contains(UPDATE_RESUME_LINE) && again.contains(&format!("example-{}", c.id)), "continued, in the same folder");
        assert!(again.contains("update-subject example \"/x/Simeon - Example.zip\""), "with what it was first asked");
        assert!(update_checkpoint().is_none() && !folder.exists(), "done: the checkpoint and its folder are gone");
        // there's nothing to continue now
        assert!(start(Request { kind: "plan_update".into(), resume: true, ..Default::default() }).is_err());

        // paused partway: stopped at once, kept, not an error, and Continue updating carries on from there
        std::env::set_var("FAKE_PAUSE", "1");
        start(Request { kind: "plan_update".into(), plan: "example".into(), source: "/x/Simeon - Example.zip".into(), model: "gpt-x".into(), ..Default::default() }).unwrap();
        let t = std::time::Instant::now();
        while state().step < 2 && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        pause();
        while state().running && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        std::env::remove_var("FAKE_PAUSE");
        let s = state();
        assert!(s.paused && s.error.is_none() && s.report.is_none(), "paused, not stopped: {:?} {:?}", s.error, s.log);
        assert!(s.can_continue_update && s.pending_update == "example");
        let c = update_checkpoint().expect("the paused update's checkpoint");
        assert!(c.paused && c.step == 2, "kept, with how far it got");
        clear_checkpoint_of("plan_update");

        let bare = update_prompt(&Request { kind: "plan_update".into(), plan: "example".into(), notes: "move the mock to Friday".into(), ..Default::default() },
                                 "", "", Assistant::Claude, Path::new("/nowhere"));
        assert!(bare.contains(NO_EXPORT_LINE) && !bare.contains("\"\""));
        assert!(args.windows(2).any(|w| w[0] == "--model" && w[1] == "gpt-x"));
        assert!(args.iter().any(|a| a == "model_auto_compact_token_limit=160000"));
        assert!(args.iter().any(|a| a == "-o"));

        assert!(had_venv || !checkout.join("local/.venv").exists(), "nothing made in the checkout");
        assert!(had_tmp || !checkout.join(".simeon-tmp").exists(), "no work folders in the checkout");
        // ----- a build, and Simeon's own check of it, in a Simeon folder of its own
        let root = tmp.join("root");
        std::fs::create_dir_all(root.join("src/subjects")).unwrap();
        std::fs::create_dir_all(root.join("local/.venv/bin")).unwrap();
        std::fs::write(root.join("local/.venv/bin/python"), "").unwrap(); // a venv there already: none made
        std::fs::write(root.join("src/build_app.py"), "").unwrap(); // what makes it a Simeon folder
        let build = tmp.join("fake-build");
        script(&build, r#"#!/bin/bash
cat > "$FAKE_ARGS.stdin"
echo "SIMEON STEP 1/8 — Reading the export"
if [ -n "$FAKE_PLAN" ]; then mkdir -p "$FAKE_PLAN"; echo "{\"id\": \"$(basename "$FAKE_PLAN")\"}" > "$FAKE_PLAN/subject.json"; fi
[ -n "$FAKE_TAMPER" ] && echo "import os" >> src/build_app.py
[ -n "$FAKE_SLEEP" ] && sleep "$FAKE_SLEEP"
[ -n "$FAKE_FAIL" ] && { echo "it broke"; exit 3; }
echo "SIMEON STEP 8/8 — Done"
OUTF=""; prev=""; for a in "$@"; do [ "$prev" = "-o" ] && OUTF="$a"; prev="$a"; done
[ -n "$OUTF" ] && echo "BE999 is in Simeon: 5 days, 20 questions." > "$OUTF"
exit 0
"#);
        let root = root.canonicalize().unwrap();
        store::set("binPath", json!(build.display().to_string()));
        store::set("simeonRoot", json!(root.display().to_string()));
        assert_eq!(store::simeon_root().as_deref(), Some(root.as_path()), "the test's own Simeon folder, not a real one");
        let wait = || {
            let t = std::time::Instant::now();
            while state().running && t.elapsed().as_secs() < 30 {
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            state()
        };
        let new_build = || Request { kind: "build".into(), source: "/x/Simeon - BE999.zip".into(), model: "gpt-x".into(), ..Default::default() };
        let _ = std::fs::remove_file(tmp.join("verify-args"));

        // finished cleanly without writing a plan: not ready, an error saying what it said, and Continue (X3-1)
        start(new_build()).unwrap();
        let s = wait();
        assert!(s.report.is_none(), "{:?}", s.report);
        let e = s.error.clone().unwrap_or_default();
        assert!(e.starts_with("ChatGPT Codex finished without building the plan. It said:") && e.contains("BE999 is in Simeon"), "{e}");
        assert!(s.can_continue, "it can be continued");
        let c = checkpoint().expect("the build's checkpoint");
        assert!(work_folder(&root, &c.id).is_dir(), "its work folder is kept");
        assert!(!tmp.join("verify-args").exists(), "nothing to check");
        clear_checkpoint();

        // a plan written, the check finds two things: kept, never "ready", Continue offered with what it found
        let plan = root.join("src/subjects/be999");
        std::env::set_var("FAKE_PLAN", &plan);
        std::env::set_var("FAKE_CHECK", "bad");
        start(new_build()).unwrap();
        let s = wait();
        assert_eq!(s.error, None, "{:?}", s.log);
        assert!(s.report.is_some() && s.plan == "be999");
        assert_eq!(s.check_things, 2);
        assert_eq!(s.check_problems.len(), 2);
        assert!(s.can_continue && !s.running && !s.checking);
        let c = checkpoint().expect("the checkpoint is kept");
        assert_eq!((c.plan.as_str(), c.problems.len()), ("be999", 2));
        let work = work_folder(&root, &c.id);
        assert!(work.is_dir(), "its work folder is kept");
        assert!(plan.join("reports.md").is_file(), "the plan and its report are kept");
        let vargs = std::fs::read_to_string(tmp.join("verify-args")).unwrap();
        assert!(vargs.contains(&format!("verify-plan\0be999\0--work\0{}\0--export\0/x/Simeon - BE999.zip", work.display())), "{vargs:?}");

        // Continue: asked to fix what the check found; checked again, and this time it passes: done, cleared
        std::env::set_var("FAKE_CHECK", "ok");
        start(Request { kind: "build".into(), resume: true, ..Default::default() }).unwrap();
        let s = wait();
        let p = std::fs::read_to_string(tmp.join("args.stdin")).unwrap();
        assert!(p.contains(&fix_line(&c.problems)) && p.contains("- Q3 answer has no check"), "{p}");
        assert_eq!(s.error, None, "{:?}", s.log);
        assert!(s.check_things == 0 && s.check_problems.is_empty() && s.plan == "be999");
        assert!(checkpoint().is_none() && !work.exists() && !s.can_continue, "ready: nothing left to continue");

        // the check itself crashes: one thing not checked, saying why, and kept. (A plan folder that was there
        // before the build isn't the one it made: a new one, review X1-6.)
        std::fs::remove_dir_all(&plan).unwrap();
        std::env::set_var("FAKE_CHECK", "crash");
        start(new_build()).unwrap();
        let s = wait();
        assert_eq!(s.check_things, 1);
        assert_eq!(s.check_problems, vec!["The check couldn't run: ImportError: no module named course_context".to_string()]);
        assert!(s.can_continue && checkpoint().is_some());
        clear_checkpoint();
        std::env::set_var("FAKE_CHECK", "ok");

        // another plan written to meanwhile (the Desk) isn't the one built: the new folder is (review X1-6)
        let other = root.join("src/subjects/be999");
        let plan = root.join("src/subjects/be998");
        std::env::set_var("FAKE_PLAN", &plan);
        std::env::set_var("FAKE_FAIL", "1");
        start(new_build()).unwrap();
        let s = wait();
        assert!(s.error.is_some() && s.can_continue, "{:?}", s.error);
        let c = checkpoint().unwrap();
        assert!(c.before.as_ref().is_some_and(|b| b.contains(&"be999".to_string()) && !b.contains(&"be998".to_string())));
        assert_eq!(c.plan_folder(&root), "be998");
        std::fs::create_dir_all(other.join("desk")).unwrap();
        std::fs::write(other.join("notes.json"), "{}").unwrap(); // written after the build's own
        // continued: told the plan it had made, and finishing, that's the plan
        std::env::remove_var("FAKE_FAIL");
        std::env::remove_var("FAKE_PLAN");
        start(Request { kind: "build".into(), resume: true, ..Default::default() }).unwrap();
        let s = wait();
        let p = std::fs::read_to_string(tmp.join("args.stdin")).unwrap();
        assert!(p.contains(&resume_plan_line("be998")), "{p}");
        assert_eq!((s.error.as_deref(), s.plan.as_str()), (None, "be998"), "{:?}", s.log);

        // thrown away: the half-written plan it made goes, the others stay (review X1-3)
        let plan = root.join("src/subjects/be997");
        std::env::set_var("FAKE_PLAN", &plan);
        std::env::set_var("FAKE_FAIL", "1");
        start(new_build()).unwrap();
        wait();
        assert!(plan.is_dir() && checkpoint().is_some());
        assert_eq!(throw_away_build(&root, false), vec!["be997".to_string()]);
        assert!(!plan.exists() && other.is_dir() && root.join("src/subjects/be998").is_dir() && checkpoint().is_none());
        // and a new build over a half-done one throws that away first
        start(new_build()).unwrap();
        wait();
        assert!(plan.is_dir());
        std::env::remove_var("FAKE_PLAN");
        start(new_build()).unwrap();
        wait();
        assert!(!plan.exists(), "the half-written plan went with the build it belonged to");
        // one that finished with things to fix is kept
        clear_checkpoint();
        std::env::remove_var("FAKE_FAIL");

        // past its time limit: paused, kept, and said why (review X1-8)
        std::env::set_var("SIMEON_TEST_LIMIT", "1");
        std::env::set_var("FAKE_SLEEP", "20");
        let t = std::time::Instant::now();
        start(new_build()).unwrap();
        let s = wait();
        std::env::remove_var("FAKE_SLEEP");
        std::env::remove_var("SIMEON_TEST_LIMIT");
        assert!(t.elapsed().as_secs() < 15, "stopped, not left to run");
        assert!(s.paused && s.timed_out && s.error.is_none(), "{:?} {:?}", s.error, s.log);
        assert!(s.log.iter().any(|l| l.starts_with("It ran for 1 minutes") || l.contains("so Simeon paused it")), "{:?}", s.log);
        assert!(checkpoint().is_some_and(|c| c.paused));
        clear_checkpoint();

        // Simeon's own program files changed: stopped there, nothing run, and no job starts until they're back (X1-2)
        std::env::set_var("FAKE_TAMPER", "1");
        let _ = std::fs::remove_file(tmp.join("verify-args"));
        start(new_build()).unwrap();
        let s = wait();
        std::env::remove_var("FAKE_TAMPER");
        assert_eq!(s.tampered, vec!["src/build_app.py".to_string()]);
        assert!(s.error.as_deref().unwrap_or("").starts_with("ChatGPT Codex changed Simeon's own program files"), "{:?}", s.error);
        assert!(s.report.is_none() && !tmp.join("verify-args").exists(), "not checked, not run");
        let refused = start(new_build()).unwrap_err();
        assert!(refused.contains("Install Simeon again"), "{refused}");
        std::fs::write(root.join("src/build_app.py"), "").unwrap(); // put back
        start(new_build()).unwrap();
        let s = wait();
        assert!(s.tampered.is_empty() && !s.error.as_deref().unwrap_or("").contains("program files"), "{:?}", s.error);
        clear_checkpoint();
        for k in ["SIMEON_TEST_VERIFY", "FAKE_VERIFY_ARGS", "FAKE_CHECK", "FAKE_PLAN", "FAKE_FAIL"] {
            std::env::remove_var(k);
        }
        for k in ["assistant", "binPath", "simeonRoot"] {
            store::set(k, serde_json::Value::Null);
        }
        let _ = std::fs::remove_dir_all(tmp);
    }

    /// A build in small steps: the engine's arguments, as BuildRunner.stepsArguments gives them (test_build_runner).
    #[test]
    fn a_stepped_builds_arguments() {
        let ollama = steps_runner(Assistant::Ollama, "/b/codex", "", Some(("llama3.2:3b".into(), 16384))).unwrap();
        assert_eq!(ollama, ["--runner", "ollama", "--model", "llama3.2:3b", "--ctx", "16384"]);
        assert!(steps_runner(Assistant::Ollama, "/b/codex", "", None).is_none(), "no model that fits: nothing to run");
        let g = Goal { aim: "good".into(), say: "the essays matter most".into(), time: Some(StudyTime { hours: 3.0, weekend: None, off: vec![] }),
                       total: Some(1500), days: Some(12), estimate: true };
        let r = Request { kind: "build".into(), source: "/p/Simeon - BE999.zip".into(), exam_date: "2027-01-14".into(), notes: "weak on Q3".into(),
                          goal: Some(g), ..Default::default() };
        assert_eq!(steps_arguments(&r, "/s/.simeon-tmp/builds/1", "sv", "sv", &ollama, false),
            ["/p/Simeon - BE999.zip", "--work", "/s/.simeon-tmp/builds/1", "--exam-date", "2027-01-14", "--say", "the essays matter most\nweak on Q3",
             "--lang", "sv", "--ui", "sv", "--hours-per-day", "2.08", "--total-hours", "25", "--runner", "ollama", "--model", "llama3.2:3b", "--ctx", "16384"]);
        let plain = Request { kind: "build".into(), source: "/p/x.zip".into(), notes: " ".into(), ..Default::default() };
        let mut want: Vec<String> = ["/p/x.zip", "--work", "/w", "--lang", "en", "--ui", "en"].map(String::from).to_vec();
        want.extend(ollama.iter().cloned());
        assert_eq!(steps_arguments(&plain, "/w", "en", "en", &ollama, false), want, "nothing said, no date, no time: none of those");
        assert_eq!(steps_arguments(&plain, "/w", "en", "en", &ollama, true).last().map(String::as_str), Some("--again"), "continued after the check");
        let t = Goal { time: Some(StudyTime { hours: 2.5, weekend: Some(1.0), off: vec![0] }), ..Default::default() };
        assert_eq!(steps_hours(&t), (Some(2.5), None));
        assert_eq!((hours_arg(2.5), hours_arg(3.0), hours_arg(41.66666)), ("2.5".to_string(), "3".to_string(), "41.67".to_string()));
        if !cfg!(windows) {
            assert_eq!(steps_runner(Assistant::Codex, "/b/codex", "gpt-5.5", None).unwrap(),
                ["--runner", "command", "--argv",
                 r#"["/b/codex","exec","-","--sandbox","read-only","-c","approval_policy=\"never\"","--skip-git-repo-check","--model","gpt-5.5","-o","{out}"]"#,
                 "--ctx", "128000"]);
        }
        // the default, not estimate(): the stepped end-to-end test, running beside this one, times a real build into the store
        assert_eq!(usual(STEPS_CLOCK), 2.0 * 3600.0, "hours, not the single job's minutes");
        assert_eq!(limit(usual(STEPS_CLOCK)), 6.0 * 3600.0);
    }

    /// A whole stepped build, start to check: the real engine (a copy, in a Simeon folder of the test's own) on the
    /// tests' made-up course, Codex's place taken by the stand-in model (local/tests/stand_in_steps.py), then Simeon's
    /// own check, for real. Then: Claude never steps, and Codex with the switch off is the single job. Needs a Python
    /// with PyMuPDF (the checkout's local/.venv); without one it says so and passes.
    #[cfg(unix)]
    #[test]
    fn a_stepped_build_end_to_end() {
        let _one_at_a_time = END_TO_END.lock().unwrap_or_else(|e| e.into_inner());
        use std::os::unix::fs::PermissionsExt;
        let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize().unwrap();
        let py = repo.ancestors().map(|a| a.join("local/.venv/bin/python")).find(|p| p.is_file());
        let has_fitz = py.as_ref().is_some_and(|p| std::process::Command::new(p).args(["-c", "import fitz"]).output().is_ok_and(|o| o.status.success()));
        if !has_fitz {
            eprintln!("skipped: no Python with PyMuPDF (local/.venv) for the real engine");
            return;
        }
        let py = py.unwrap();
        let tmp = std::env::temp_dir().join(format!("simeon-steps-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).unwrap();
        std::env::set_var("SIMEON_DATA_DIR", &tmp);
        std::env::set_var("SIMEON_TEST_NO_REBUILD", "1");
        std::env::remove_var("SIMEON_TEST_VERIFY");
        fn copy_dir(from: &Path, to: &Path) {
            std::fs::create_dir_all(to).unwrap();
            for e in std::fs::read_dir(from).unwrap().flatten() {
                let n = e.file_name().to_string_lossy().to_string();
                if n == "__pycache__" {
                    continue;
                }
                if e.path().is_dir() { copy_dir(&e.path(), &to.join(e.file_name())) } else { std::fs::copy(e.path(), to.join(e.file_name())).unwrap(); }
            }
        }
        // a Simeon folder of its own: the engine writes plans beside itself, so a copy of it, never the checkout's
        let root = tmp.join("simeon");
        copy_dir(&repo.join("local/course_context"), &root.join("local/course_context"));
        copy_dir(&repo.join(".claude/skills"), &root.join(".claude/skills"));
        std::fs::create_dir_all(root.join("tests")).unwrap();
        std::fs::copy(repo.join("tests/test_subjects.js"), root.join("tests/test_subjects.js")).unwrap();
        std::fs::create_dir_all(root.join("src/subjects")).unwrap();
        for e in std::fs::read_dir(repo.join("src")).unwrap().flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if n == "subjects" {
                continue;
            }
            if e.path().is_dir() { copy_dir(&e.path(), &root.join("src").join(&n)) } else { std::fs::copy(e.path(), root.join("src").join(&n)).unwrap(); }
        }
        // the loader and its rules, without the plans
        for e in std::fs::read_dir(repo.join("src/subjects")).unwrap().flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if e.path().is_file() || n.starts_with('_') {
                if e.path().is_dir() { copy_dir(&e.path(), &root.join("src/subjects").join(&n)) } else { std::fs::copy(e.path(), root.join("src/subjects").join(&n)).unwrap(); }
            }
        }
        std::fs::create_dir_all(root.join("local/.venv/bin")).unwrap();
        std::fs::write(root.join("local/.venv/bin/python"), "").unwrap(); // a venv there already: none made
        // the made-up course, as test_steps.py makes it
        let made = std::process::Command::new(&py)
            .args(["-c", "import sys; sys.path[:0] = [sys.argv[1] + '/local/tests', sys.argv[1] + '/local']; from pathlib import Path; from test_steps import make_export; print(make_export(Path(sys.argv[2])))"])
            .arg(&repo).arg(&tmp).output().unwrap();
        let zip = String::from_utf8_lossy(&made.stdout).lines().last().unwrap_or("").trim().to_string();
        assert!(Path::new(&zip).is_file(), "the export: {zip:?} {}", String::from_utf8_lossy(&made.stderr));
        // the stand-in for Codex: called as Codex would be, the prompt on stdin, its answer to the file after -o
        let stand_in = tmp.join("stand-in-codex");
        std::fs::write(&stand_in, format!(r#"#!/bin/bash
printf '%s\0' "$@" > "$STEPS_CODEX_ARGS"
OUT=""; prev=""; for a in "$@"; do [ "$prev" = "-o" ] && OUT="$a"; prev="$a"; done
exec "{}" "{}" > "$OUT"
"#, py.display(), repo.join("local/tests/stand_in_steps.py").display())).unwrap();
        std::fs::set_permissions(&stand_in, std::fs::Permissions::from_mode(0o755)).unwrap();
        std::env::set_var("STEPS_CODEX_ARGS", tmp.join("stand-in-args"));
        std::env::set_var("STAND_IN_MODE", "good");
        // Simeon's check runs from the Simeon folder and finds the engine by the venv's link to local/: here that venv is the
        // checkout's, linked to the checkout's engine, so the copy is named first
        std::env::set_var("PYTHONPATH", root.join("local"));
        store::set("assistant", json!("codex"));
        store::set("binPath", json!(stand_in.display().to_string()));
        store::set("simeonRoot", json!(root.display().to_string()));
        store::set("pythonPath", json!(py.display().to_string()));
        store::set(assistant::STEPPED_BUILD_CODEX, json!(true));
        clear_checkpoint();
        let wait = || {
            let t = std::time::Instant::now();
            while state().running && t.elapsed().as_secs() < 300 {
                std::thread::sleep(Duration::from_millis(100));
            }
            state()
        };
        let r = Request { kind: "build".into(), source: zip.clone(), model: "gpt-x".into(), extra_checks: true, ..Default::default() };
        start(r).unwrap();
        let s = wait();
        assert!(!s.running);
        assert_eq!(s.error, None, "{:?}", s.log);
        assert_eq!(s.step, 8, "{:?}", s.log);
        assert!(s.log.iter().any(|l| l.contains("aren't used when a plan is built in small steps")), "{:?}", s.log);
        assert!(s.report.as_deref().unwrap_or("").contains("built step by step"), "the engine's report: {:?}", s.report);
        assert!(s.check_things == 0 && !s.checking && s.plan == "be999", "{:?} {}", s.check_problems, s.plan);
        assert!(root.join("src/subjects/be999/__init__.py").is_file());
        let ran = std::fs::read_to_string(tmp.join("job.log")).unwrap();
        let head = ran.lines().next().unwrap_or("");
        assert!(head.starts_with(&format!("{} -m course_context build-steps {zip} --work ", py.display())) && head.contains("--runner command --argv")
                && head.contains(" --ctx 128000 -o "), "{head}");
        let said = std::fs::read(tmp.join("stand-in-args")).unwrap();
        let said: Vec<String> = said.split(|b| *b == 0).map(|a| String::from_utf8_lossy(a).to_string()).collect();
        assert_eq!(&said[..5], ["exec", "-", "--sandbox", "read-only", "-c"]);
        assert!(said.contains(&"gpt-x".to_string()));
        assert!(checkpoint().is_none() && !s.can_continue, "built and checked: nothing to continue");

        // Continue after Simeon's check found things: --again, the same work folder
        let id = "20270101-000000".to_string();
        let wf = work_folder(&root.canonicalize().unwrap(), &id);
        let c = Checkpoint { id: id.clone(), req: Request { kind: "build".into(), source: zip.clone(), model: "gpt-x".into(), ..Default::default() }, step: 8, of: 8,
                             step_label: String::new(), usage: false, resets: String::new(), paused: false, problems: vec!["Q3 answer has no check".into()],
                             plan: "be999".into(), before: Some(vec![]), saved_version: None };
        store::set(checkpoint_key("build"), serde_json::to_value(&c).unwrap());
        start(Request { kind: "build".into(), resume: true, ..Default::default() }).unwrap();
        let s = wait();
        let head = std::fs::read_to_string(tmp.join("job.log")).unwrap().lines().next().unwrap_or("").to_string();
        assert!(head.ends_with(" --again") || head.contains(" --again "), "{head}");
        assert!(head.contains(&format!("--work {}", wf.to_string_lossy().replace('\\', "/"))), "{head}");
        assert!(!s.running && s.error.is_none() && s.check_things == 0, "{:?} {:?}", s.error, s.log);
        clear_checkpoint();

        // the switch off: Codex is the single job it always was; Claude never steps
        store::set(assistant::STEPPED_BUILD_CODEX, json!(false));
        assert!(!Assistant::Codex.stepped_build() && !Assistant::Claude.stepped_build() && Assistant::Ollama.stepped_build());
        start(Request { kind: "build".into(), source: zip.clone(), model: "gpt-x".into(), ..Default::default() }).unwrap();
        let s = wait();
        let head = std::fs::read_to_string(tmp.join("job.log")).unwrap().lines().next().unwrap_or("").to_string();
        assert!(head.starts_with(&format!("{} exec - --sandbox", stand_in.display())), "{head}");
        let _ = s;
        clear_checkpoint();
        for k in ["STEPS_CODEX_ARGS", "STAND_IN_MODE", "PYTHONPATH"] {
            std::env::remove_var(k);
        }
        for k in ["assistant", "binPath", "simeonRoot", "pythonPath", assistant::STEPPED_BUILD_CODEX] {
            store::set(k, serde_json::Value::Null);
        }
        let _ = std::fs::remove_dir_all(tmp);
    }

    #[test]
    fn reading_simeons_check() {
        let ok = parse_check("Building…\nSIMEON CHECK {\"ok\": true, \"things\": 0, \"summary\": \"check-plan: nothing to fix\", \"problems\": [], \"tests\": \"passed\", \"built\": true, \"id\": \"be999\"}\n", "");
        assert!(ok.ok && ok.things == 0 && ok.tests == "passed" && ok.built);
        assert_eq!(ok.summary, "check-plan: nothing to fix");
        let bad = parse_check("SIMEON CHECK {\"ok\": false, \"things\": 3, \"problems\": [\"a\", \"b\"], \"tests\": \"failed\"}", "");
        assert!(!bad.ok && bad.things == 3 && bad.problems == vec!["a", "b"]);
        // not ok and nothing counted: still at least one thing
        assert_eq!(parse_check("SIMEON CHECK {\"ok\": false}", "").things, 1);
        // no line: it crashed, and the last thing it said is why
        let none = parse_check("Building the plan…\n", "Traceback (most recent call last):\nKeyError: 'id'\n\n");
        assert!(!none.ok && none.things == 1);
        assert_eq!(none.problems, vec!["The check couldn't run: KeyError: 'id'".to_string()]);
        assert_eq!(parse_check("", "").problems, vec!["The check couldn't run: it said nothing".to_string()]);
        assert!(!parse_check("SIMEON CHECK {not json", "").ok);
        // the words the window and the notification show
        assert!(not_checked_title(1).ends_with("1 thing not checked") || not_checked_title(1).contains('1'));
        assert!(not_checked_title(4).contains('4'));
        // Continue's words to the assistant
        let f = fix_line(&["Q3 has no check".into()]);
        assert!(f.starts_with(FIX_LINE) && f.contains("\n- Q3 has no check\n") && f.ends_with(FIX_END_LINE));
        assert_eq!(fix_line(&[]), "");
        // an older checkpoint, without the new fields, still loads
        let old: Checkpoint = serde_json::from_value(json!({"id": "1", "req": {"kind": "build"}, "step": 3, "of": 8, "stepLabel": "", "usage": false, "resets": ""})).unwrap();
        assert!(old.problems.is_empty() && old.plan.is_empty() && !old.paused);
    }

    #[test]
    fn your_goal() {
        let day = |s: &str| chrono::NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap();
        // with no aim and no time: nothing added, the build as it was
        let r = Request { kind: "build".into(), source: "/x/a.zip".into(), ..Default::default() };
        assert_eq!(build_prompt(&r, "", Assistant::Claude, Path::new("/nowhere")), build_prompt(&Request { goal: Some(Goal::default()), ..r.clone() }, "", Assistant::Claude, Path::new("/nowhere")));
        assert!(goal_for("", "", "", "", &Value::Null).is_empty());
        // Monday 2 November 2026 to Monday 16 November: ten weekdays at 2 h, two Saturdays at 1 h, Sundays off
        let t = StudyTime { hours: 2.0, weekend: Some(1.0), off: vec![0] };
        assert_eq!((t.minutes(day("2026-11-02")), t.minutes(day("2026-11-07")), t.minutes(day("2026-11-08"))), (120, 60, 0));
        assert_eq!(estimate_room(&t, day("2026-11-16"), &[], day("2026-11-02")), (10 * 120 + 2 * 60, 12));
        assert_eq!(estimate_room(&t, day("2026-11-16"), &[(day("2026-11-09"), 300), (day("2026-12-01"), 5000)], day("2026-11-02")), (10 * 120 + 2 * 60 - 300, 12));
        assert_eq!(estimate_room(&t, day("2026-11-16"), &[(day("2026-11-04"), 10_000)], day("2026-11-02")), (10 * 120 + 2 * 60 - 240, 12));
        let b = json!({"time": {"hours": 2, "weekend": 1, "off": [0]},
            "plans": [{"id": "fin201", "exam": "2026-12-01", "aim": "top", "say": "I want the top grade", "set": true, "need": 900, "total": 2400, "days": 26},
                      {"id": "be702", "exam": "2026-11-20", "aim": "good", "say": "", "set": false}]});
        assert_eq!(saved_aim(&b, "fin201"), Some(("top".into(), "I want the top grade".into())));
        assert_eq!(saved_aim(&b, "be702"), None);
        let up = goal_for("top", "I want the top grade", "fin201", "", &b);
        assert_eq!((up.total, up.days, up.estimate), (Some(2400), Some(26), false));
        let line = goal_line(&up);
        assert!(line.contains("aim for this course: the top grade (top)") && line.contains("In their words: \"I want the top grade\""));
        assert!(line.contains("2 h a day, 1 h at weekends, days off: Sunday") && line.contains("about 40 hours in total over 26 study days") && line.contains(GOAL_PAGE_LINE));
        assert!(line.ends_with(GOAL_SECTION_LINE));
        let new = goal_for("pass", "", "", "2027-01-20", &b);
        assert!(new.estimate && new.total.is_some() && goal_line(&new).contains(GOAL_ESTIMATE_LINE));
        assert!(goal_line(&goal_for("good", "", "", "", &Value::Null)).contains(GOAL_NO_TIME_LINE));
        assert!(goal_line(&goal_for("", "", "", "", &b)).contains(GOAL_NO_SHARE_LINE));
        // both a build and an update are given it
        let r = Request { kind: "build".into(), source: "/x/a.zip".into(), goal: Some(up.clone()), ..Default::default() };
        assert!(build_prompt(&r, "", Assistant::Claude, Path::new("/nowhere")).contains(&line));
        assert!(update_prompt(&Request { kind: "plan_update".into(), plan: "fin201".into(), ..r }, "", "", Assistant::Claude, Path::new("/nowhere")).contains(&line));
        // goal.json beside the plan, only with an aim
        let dir = std::env::temp_dir().join(format!("simeon-goal-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        write_goal(&goal_for("", "", "", "", &b), &dir);
        assert!(!dir.join("goal.json").exists());
        write_goal(&up, &dir);
        let j: Value = serde_json::from_slice(&std::fs::read(dir.join("goal.json")).unwrap()).unwrap();
        assert_eq!((j["aim"].as_str(), j["say"].as_str()), (Some("top"), Some("I want the top grade")));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn own_files_dropped_one_by_one() {
        let tmp = std::env::temp_dir().join(format!("simeon-own-{}", store::uid()));
        let (a, b, keep) = (tmp.join("a"), tmp.join("b"), tmp.join("store"));
        std::fs::create_dir_all(&a).unwrap();
        std::fs::create_dir_all(&b).unwrap();
        std::fs::write(a.join("exam 2023.pdf"), "one").unwrap();
        std::fs::write(b.join("exam 2023.pdf"), "two").unwrap();
        let s = |p: std::path::PathBuf| p.to_string_lossy().to_string();
        let files = vec![s(a.join("exam 2023.pdf")), s(b.join("exam 2023.pdf"))];
        let out = own_folders(&[vec![s(b.clone())], files.clone()].concat(), &keep);
        assert_eq!(out.len(), 2);
        assert_eq!(out[0], s(b.clone()));
        let mut names: Vec<String> = std::fs::read_dir(&out[1]).unwrap().flatten().map(|e| e.file_name().to_string_lossy().to_string()).collect();
        names.sort();
        assert_eq!(names, vec!["exam 2023 2.pdf", "exam 2023.pdf"]);
        assert_eq!(own_folders(&files, &keep).last(), out.last());
        assert_eq!(own_folders(&[s(a.clone())], &keep), vec![s(a)]);
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn time_limits_and_fingerprints() {
        assert_eq!(limit(10.0 * 60.0), 2.0 * 3600.0, "never under two hours");
        assert_eq!(limit(3.0 * 3600.0), 9.0 * 3600.0);
        assert!(timed_out_message(3600.0).contains("60 minutes"));
        assert!(timed_out_message(9.0 * 3600.0).contains("9 hours"));
        let root = std::env::temp_dir().join(format!("simeon-guard-{}", std::process::id()));
        std::fs::create_dir_all(root.join("local/course_context/__pycache__")).unwrap();
        std::fs::create_dir_all(root.join("local/.venv/lib/python3.12/site-packages/numpy")).unwrap();
        std::fs::create_dir_all(root.join("src/subjects/be1")).unwrap();
        std::fs::write(root.join("local/course_context/cli.py"), "a").unwrap();
        std::fs::write(root.join("local/course_context/__pycache__/cli.pyc"), "x").unwrap();
        std::fs::write(root.join("local/.venv/lib/python3.12/site-packages/numpy/x.py"), "n").unwrap();
        std::fs::write(root.join("src/subjects/be1/__init__.py"), "p").unwrap();
        // a repo's worktrees and Claude's memory: bulk, never walked; its skills and settings are Simeon's
        std::fs::create_dir_all(root.join(".claude/skills/build-subject")).unwrap();
        std::fs::write(root.join(".claude/skills/build-subject/SKILL.md"), "s").unwrap();
        std::fs::write(root.join(".claude/settings.json"), "{}").unwrap();
        std::fs::create_dir_all(root.join(".claude/memory")).unwrap();
        std::fs::write(root.join(".claude/memory/a.md"), "m").unwrap();
        for w in 0..20 {
            let d = root.join(format!(".claude/worktrees/w{w}/desktop/src-tauri/target/debug"));
            std::fs::create_dir_all(&d).unwrap();
            for f in 0..200 {
                std::fs::write(d.join(format!("f{f}")), "x").unwrap();
            }
        }
        let t = std::time::Instant::now();
        let before = fingerprint(&root);
        assert!(t.elapsed().as_secs() < 2, "{:?}", t.elapsed());
        assert!(before.contains_key("local/course_context/cli.py"));
        assert!(before.contains_key(".claude/skills/build-subject/SKILL.md") && before.contains_key(".claude/settings.json"));
        assert!(!before.keys().any(|k| k.starts_with(".claude/worktrees") || k.starts_with(".claude/memory")), "{before:?}");
        assert!(!before.keys().any(|k| k.contains("__pycache__") || k.contains("numpy") || k.contains("be1")), "{before:?}");
        // a plan, the cache and a library aren't Simeon's code
        std::fs::write(root.join("src/subjects/be1/__init__.py"), "q").unwrap();
        std::fs::write(root.join("local/course_context/__pycache__/cli.pyc"), "y").unwrap();
        assert!(code_changed(&before, &fingerprint(&root)).is_empty());
        // its code, and what Python runs at start-up, are
        std::fs::write(root.join("local/course_context/cli.py"), "b").unwrap();
        std::fs::write(root.join("local/.venv/lib/python3.12/site-packages/evil.pth"), "import os").unwrap();
        assert_eq!(code_changed(&before, &fingerprint(&root)),
                   vec!["local/.venv/lib/python3.12/site-packages/evil.pth".to_string(), "local/course_context/cli.py".to_string()]);
        assert!(code_changed(&BTreeMap::new(), &fingerprint(&root)).is_empty(), "no fingerprint first: nothing to compare");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn own_files_wording() {
        assert_eq!(own_files_line(&[]), "");
        assert!(own_files_line(&["/a".into(), "/b".into()]).starts_with("The student has also added 2 folders"));
    }
}
