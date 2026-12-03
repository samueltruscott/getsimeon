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
pub const REPORT_LINE: &str = "Finish with a short report for the student, in plain words, at most six lines: what the plan now covers, \
anything the course names that you couldn't find, and any assumptions you made. Leave out tools, tests, checks and \
file names, unless a problem with one changes what the student should trust. No headings and no tables.";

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

pub fn estimate(kind: &str) -> f64 {
    let usual = match kind {
        "build" => 45.0 * 60.0,
        "plan_update" => 20.0 * 60.0,
        _ => 10.0 * 60.0,
    };
    let past: Vec<f64> = store::get(&format!("jobTimes.{kind}"))
        .and_then(|v| serde_json::from_value(v).ok())
        .unwrap_or_default();
    if past.is_empty() {
        usual
    } else {
        past.iter().sum::<f64>() / past.len() as f64
    }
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
    let _ = crate::engine::ensure_venv(&root);
    // saved here first, so there is a copy to go back to whatever the assistant does
    if r.kind == "plan_update" && !r.resume && !r.retry && std::env::var("SIMEON_TEST_NO_REBUILD").is_err() {
        crate::versions::snapshot(&root, &r.plan)?;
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
            c
        } else {
            clear_checkpoint_of(&kind); // a new one: any half-done one is set aside
            let c = Checkpoint {
                id: chrono::Local::now().format("%Y%m%d-%H%M%S").to_string(),
                req: r.clone(),
                step: 0,
                of: if kind == "build" { 8 } else { 7 },
                step_label: String::new(),
                usage: false,
                resets: String::new(),
                paused: false,
            };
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
    // Codex's report is the last message it writes to a file, not what scrolled past last
    let last_message = std::env::temp_dir().join(format!("simeon-codex-report-{}.txt", store::uid()));
    if who != Assistant::Claude {
        args.push("-o".into());
        args.push(last_message.to_string_lossy().to_string());
    }
    let mut c = proc::command_for(&bin);
    let mut path = proc::path_for(&bin);
    // last: Simeon's stand-ins for node, for a computer without Node.js (tools/nodeshim on a Mac)
    path = format!("{path}{}{}", proc::SEP, root.join("tools").join(if cfg!(windows) { "node-win" } else { "nodeshim" }).display());
    c.args(&args)
        .current_dir(&root)
        .env("PATH", path)
        // on Ollama, a Codex never signed in: nothing goes to chatgpt.com
        .envs(if who == Assistant::Ollama { vec![("CODEX_HOME", assistant::ollama_codex_home())] } else { vec![] })
        .env("PYTHONIOENCODING", "utf-8").env("PYTHONUTF8", "1")
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    let mut child = c.spawn().map_err(|e| format!("{} {}: {e}", tr("Couldn't start", "Kunde inte starta", "Kon niet starten"), who.name()))?;
    proc::give(&mut child, &prompt);

    let j = job();
    {
        let mut g = j.lock().unwrap();
        g.state = State {
            running: true,
            kind: r.kind.clone(),
            assistant: who.raw().into(),
            of: 8,
            started: SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0),
            estimate: estimate(&r.kind),
            plan: if r.kind == "build" { String::new() } else { r.plan.clone() },
            log: vec![format!("{} {}…", tr("Starting", "Startar", "Starten:"), who.name())],
            ..Default::default()
        };
        g.pid = Some(child.id());
        g.tail.clear();
        g.started = Some(Instant::now());
        g.started_at = Some(SystemTime::now());
        g.req = r.clone();
        g.stopped = false;
        g.pausing = false;
        emit(&g.state);
    }
    awake::hold(true);
    crate::counts::event(&[&format!("{}_start", r.kind)], crate::counts::attrs(&[("a", who.raw())]));

    // both pipes into one stream of lines
    let (tx, rx) = std::sync::mpsc::channel::<String>();
    for pipe in [child.stdout.take().map(|p| Box::new(p) as Box<dyn std::io::Read + Send>), child.stderr.take().map(|p| Box::new(p) as Box<dyn std::io::Read + Send>)]
        .into_iter()
        .flatten()
    {
        let tx = tx.clone();
        std::thread::spawn(move || {
            for line in BufReader::new(pipe).lines().map_while(Result::ok) {
                if tx.send(line).is_err() {
                    break;
                }
            }
        });
    }
    drop(tx);
    // everything it says, as it said it, in job.log beside the settings: when a job goes wrong on
    // a computer that isn't here, it says why
    let raw_log = store::data_dir().join("job.log");
    let _ = std::fs::write(&raw_log, format!("{} {}\n", bin.display(), args.join(" ")));
    // and if it says nothing at all for a while, the window says so rather than looking stuck
    {
        let jj = j.clone();
        let began = j.lock().unwrap().started;
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_secs(90));
            let mut g = jj.lock().unwrap();
            if g.state.running && g.started == began && g.state.log.len() <= 1 {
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
            let events = if who.streams_json() { parse(t) } else { parse_plain(t) };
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
fn tell_done(kind: &str) {
    use tauri_plugin_notification::NotificationExt;
    let title = match kind {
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
    let mut g = j.lock().unwrap();
    awake::hold(false);
    g.state.running = false;
    g.pid = None;
    let said = std::fs::read_to_string(last_message).unwrap_or_default().trim().to_string();
    let _ = std::fs::remove_file(last_message);
    let last = g.tail.iter().rev().take(3).rev().cloned().collect::<Vec<_>>().join("\n").trim().to_string();
    // Too old for the model it was given (Codex turning it down, or Claude Code saying a newer version is needed):
    // Simeon updates it itself and starts the same job again on the same model; if the update changes nothing, Codex's
    // model is remembered and skipped and the job goes again on the next everyday one. Once a job (BuildRunner.heal).
    let bin = who.find(false);
    if status != Some(0) && !g.stopped && !g.req.model.is_empty() && !g.req.retry && g.state.report.is_none()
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
    if g.state.report.is_some() && g.state.error.is_none() {
        if let Some(s) = g.started {
            remember(&kind, s.elapsed().as_secs_f64());
        }
        // the plan it made or changed, and its report kept with it
        let folder = if kind == "build" { crate::plans::touched(root, since) } else { crate::plans::folder(root, &g.req.plan) };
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
        if kind == "build" || kind == "plan_update" {
            clear_checkpoint_of(&kind);
        }
        // the study page has the new plan in it
        if std::env::var("SIMEON_TEST_NO_REBUILD").is_err() {
            let _ = crate::engine::rebuild(root);
        }
        tell_done(&kind);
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

#[cfg(test)]
mod tests {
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
        let r = Request { kind: "build".into(), source: "/x/Simeon - BE302.zip".into(), exam_date: "2026-12-10".into(), ..Default::default() };
        let p = build_prompt(&r, "/w", Assistant::Claude, &root);
        assert!(p.starts_with("/build-subject \"/x/Simeon - BE302.zip\""));
        assert!(p.contains("The exam is on 2026-12-10."));
        assert!(p.contains(REPORT_LINE));
        let c = build_prompt(&r, "/w", Assistant::Codex, &root);
        assert!(c.starts_with("Follow this procedure exactly."));
        assert!(c.contains("--- end build-subject ---"));
        assert!(c.contains(CODEX_LIGHT_LINE));
        let s = Request { kind: "summary".into(), plan: "be302".into(), notes: "the annuity questions".into(), ..Default::default() };
        let p = summary_prompt(&s, Assistant::Claude, &root);
        assert!(p.starts_with("/make-summary be302"));
        assert!(p.contains("Work from: the plan"));
        assert!(p.contains("From the student: the annuity questions"));
    }

    /// A whole job, start to report, against the Mac app's fake Codex (local/mac-app/tests/fake-codex):
    /// costs nothing, needs no account.
    #[cfg(unix)]
    #[test]
    fn a_job_end_to_end() {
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
        store::set("assistant", json!("codex"));
        store::set("binPath", json!(fake.display().to_string()));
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
        assert!(update_checkpoint().is_none() && !s.can_continue_update, "a finished update leaves nothing to continue");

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
        for k in ["assistant", "binPath", "simeonRoot"] {
            store::set(k, serde_json::Value::Null);
        }
        let _ = std::fs::remove_dir_all(tmp);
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
                      {"id": "be302", "exam": "2026-11-20", "aim": "good", "say": "", "set": false}]});
        assert_eq!(saved_aim(&b, "fin201"), Some(("top".into(), "I want the top grade".into())));
        assert_eq!(saved_aim(&b, "be302"), None);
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
    fn own_files_wording() {
        assert_eq!(own_files_line(&[]), "");
        assert!(own_files_line(&["/a".into(), "/b".into()]).starts_with("The student has also added 2 folders"));
    }
}
