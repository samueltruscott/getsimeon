// Simeon's window: the home screen, building a plan a card at a time, updating one, making
// flashcards, Settings, and the bar along the bottom while a job runs. The Mac app's screens
// (ContentView.swift, BuildFlow.swift, BackgroundWork.swift), as web pages for Windows and the Mac.
"use strict";

const S = {
  screen: "home",
  info: null,          // app_info
  conn: null,          // connection
  plans: null,         // list_plans
  today: null,         // today.json, from the study page
  job: null,           // job_state
  chat: { q: "", a: "", busy: false },
  flow: null,          // the build / update / cards flow in progress
  tab: "general",
  err: "",
  canvas: { host: "", phase: "", courses: [], pick: "", text: "", path: "" },
  obChange: false,     // the walk-through: step 1's Change pressed, the three assistants again
  imp: null,           // the student's own plans, back from a recovery code, being asked about
};
const $ = s => document.querySelector(s);
const app = $("#app");

// ---------- words, in English, Swedish and Dutch

let LANG = "en";
function tr(en, sv, nl) { return LANG === "sv" ? sv : LANG === "nl" ? nl : en }
function esc(s) { return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])) }
/** **bold**, and a newline as a line: for what an assistant says (escaped first). */
function rich(s) { return esc(s).replace(/\*\*(.+?)\*\*/g, "<b>$1</b>") }
/** A job's report in paragraphs, as the Mac app's ReportText lays it out (Reports.lines): no "SIMEON STEP"
 *  line or rules, a heading, a line's opening label ("Still missing:") emphasised, points in a list. */
function reportLines(text) {
  return String(text || "").split("\n").map(l => l.trim())
    .filter(l => l && !/^[-=*#_]+$/.test(l) && !/^[*_#>\s]*SIMEON STEP \d+\/\d+/.test(l));
}
function reportHTML(lines) {
  return lines.map(l => {
    if (/^#/.test(l)) return `<div class="rh">${rich(l.replace(/^#+\s*/, "").replace(/^\*\*(.+)\*\*$/, "$1"))}</div>`;
    let mark = "", m = l.match(/^([-*•]|\d{1,2}[.)])\s+/);
    if (m) { mark = /^[-*•]$/.test(m[1]) ? "•" : m[1]; l = l.slice(m[0].length) }
    let label = "", k = l.match(/^(\*\*)?(\p{L}[\p{L} '’\/&-]{1,30}:)(\*\*)?\s+/u);
    if (k && k[2].split(" ").length <= 4 && l.length > k[0].length) { label = `<b>${esc(k[2])}</b> `; l = l.slice(k[0].length) }
    const p = label + rich(l);
    return mark ? `<div class="rp rb"><span class="rm">${esc(mark)}</span><span>${p}</span></div>` : `<div class="rp">${p}</div>`;
  }).join("");
}
function toast(msg, ms) {
  const t = document.createElement("div"); t.className = "toast"; t.textContent = msg; document.body.appendChild(t);
  setTimeout(() => t.remove(), ms || 2600);
}
async function call(cmd, args) {
  try { return await simeon.call(cmd, args) }
  catch (e) { toast(String(e)); throw e }
}

// ---------- Simeon himself, drawn from his frames

function drawSimeon(canvas, frame) {
  const sp = window.SIMEON_SPRITE; if (!sp || !canvas) return;
  const rows = sp.frames[frame || "idleA"]; const h = rows.length, w = rows[0].length;
  canvas.width = w; canvas.height = h;
  const g = canvas.getContext("2d"); g.clearRect(0, 0, w, h);
  rows.forEach((r, y) => [...r].forEach((c, x) => { if (sp.pal[c]) { g.fillStyle = sp.pal[c]; g.fillRect(x, y, 1, 1) } }));
}
let blink = 0;
setInterval(() => {
  blink++;
  document.querySelectorAll("canvas.simeon").forEach(c => drawSimeon(c, c.classList.contains("running") ? (blink % 2 ? "runA" : "runB") : blink % 6 === 0 ? "idleB" : "idleA"));
}, 230);

// ---------- icons: icons.js

// ---------- the look, as Settings and the study page share it

function applyLook() {
  const p = (S.info && S.info.prefs) || {};
  const root = document.documentElement;
  root.dataset.theme = p.theme || "auto";
  root.dataset.accent = p.accent || "orange";
  root.dataset.font = p.font || "simeon";
  root.style.fontSize = { s: "14px", m: "15px", l: "16.5px", xl: "18px" }[p.size || "m"];
  root.lang = LANG;
}

// ---------- start

async function load() {
  S.info = await call("app_info");
  LANG = S.info.lang || "en";
  applyLook();
  // a computer where the app sets Simeon up itself (Windows): his folder, his Python, the study page
  S.setup = await call("setup_state").catch(() => null);
  if (S.setup && S.setup.canSetUp && !S.setup.ready) { S.screen = "setup"; render(); setupGo(); return }   // by itself: nothing to press before the walk-through
  // the stand-in only (bridge.js): ?screen=build and the like, for screenshots
  if (!simeon.real) { const q = new URLSearchParams(location.search); if (q.get("screen")) S.screen = q.get("screen"); if (q.get("tab")) S.tab = q.get("tab"); }
  S.job = await call("job_state");
  S.todayPage = await call("today");
  S.timeShare = await call("time_share").catch(() => null);
  S.seasonShare = await call("season_share").catch(() => null); todayHere();
  S.remindShare = await call("remind_share").catch(() => null);
  S.restore = await call("restore_state").catch(() => null);
  render();
  call("connection", { fresh: false }).then(c => { S.conn = c; render() }).catch(() => {});
  call("photo").then(p => { S.photo = p; render() }).catch(() => {});
  call("update_status").then(u => { S.upd = u; render() }).catch(() => {});
  trayRefresh();
  simeon.call("whats_new").then(async tag => {
    if (!tag) return;
    const e = clEntries(await call("changelog")).find(x => x.tag === tag);
    if (e && S.screen === "home") { S.whatsNew = e; go("whatsnew") }
  }).catch(() => {});
  call("login_item").then(v => { S.login = v; render() }).catch(() => {});
  if (S.info.root) call("list_plans").then(p => {
    S.plans = p;
    // a fresh install opens on the walk-through; a copy with plans skips it (Onboarding.swift)
    if (!p.length && !(S.info.settings || {}).onboarded && S.screen === "home") S.screen = "welcome";
    render();
  }).catch(e => { S.plans = []; S.err = String(e); render() });
}
simeon.on("job", j => { S.job = j; renderJob(); if (!j.running) { call("list_plans").then(p => { S.plans = p; render() }).catch(() => {}) } });
simeon.on("today", () => call("today").then(async t => { S.todayPage = t; todayHere(); S.restore = await call("restore_state").catch(() => S.restore); if (S.screen === "home") render() }));
simeon.on("prefs", () => call("app_info").then(i => { S.info = i; applyLook(); render() }));
simeon.on("season", () => call("season_share").then(t => { S.seasonShare = t; todayHere(); if (S.screen === "home") render() }).catch(() => {}));
simeon.on("time", () => call("time_share").then(t => { S.timeShare = t; if (S.screen === "home" || S.screen === "settings") render() }).catch(() => {}));
simeon.on("remind", () => call("remind_share").then(t => { S.remindShare = t; if (S.screen === "settings") render() }).catch(() => {}));
simeon.on("restore-asked", () => call("restore_state").then(t => { S.restore = t; if (S.screen === "settings") render() }).catch(() => {}));
// miniSimeon (minisimeon.js): a setting it changed itself (moved, hidden), and its ⋯ → Settings for miniSimeon…
simeon.on("mini-settings", () => call("app_info").then(i => { S.info = i; if (S.screen === "settings" || S.screen === "home") render() }));
simeon.on("mini-open-settings", () => { go("settings", { tab: "desktop" }); requestAnimationFrame(() => {
  const el = app.querySelector("[data-minisection]"), b = app.querySelector(".sheetbody");
  if (el && b) b.scrollTop += el.getBoundingClientRect().top - b.getBoundingClientRect().top - 8;
}) });
// the study page's Fix (server.rs /fix/act): one check's fix, here, at Settings → AI connection to watch it
simeon.on("fix-act", a => { go("settings", { tab: "connection" }); act({ python: "setupPython", git: "installGit" }[a] || a) });
simeon.on("canvas", e => {
  const c = S.canvas;
  if (e.phase === "ready" && !c.courses.length && c.phase !== "exporting") loadCourses()
  if (e.phase === "signin" && c.phase === "opening") c.phase = "signin"
  if (e.phase === "opening" && c.phase === "signin") c.phase = "opening"   // signed in: Canvas out of sight while the courses come
  if (e.phase === "exporting") { const t = exportSays(e); c.phase = "exporting"; if (t && t !== c.text) c.heard = Date.now(); c.text = t || c.text; if (e.step) c.share = exportShare(e) }
  if (e.phase === "failed") { c.phase = "failed"; c.text = exportSays(Object.assign({ kind: "error" }, e)); S.buildOnArrival = false; if (S.updWait) { S.updWait = ""; S.updErr = c.text } }
  // the Canvas window closed before anything was coming down (canvas.rs): nothing is on its way, so nothing waits for it
  if (e.phase === "closed" && c.phase !== "exporting" && c.phase !== "done") { c.phase = ""; c.text = ""; S.buildOnArrival = false; S.updWait = "" }
  // an Update's course comes first: the walk-through's flag never turns it into a new plan
  if (e.phase === "done") { c.phase = "done"; c.path = e.path; c.exam = pickedExam(); c.missing = exportMissing(e.problems); if (c.missing) toast(c.missing, 15000); if (S.updWait) { S.buildOnArrival = false; return updateOnArrival() } if (S.buildOnArrival) return buildOnArrival() }
  if (S.screen === "canvas" || S.screen === "welcome" || (S.screen === "update" && !S.updChange)) render();
});
/** Straight from the walk-through: the course is in, so the plan starts.
    The AI terms are still asked first; not connected yet, it waits on the build screen for Build my plan. */
function buildOnArrival() {
  S.buildOnArrival = false;
  S.flow = newFlow("build"); S.flow.source = S.canvas.path; S.flow.examDate = S.canvas.exam || "";
  S.flow.at = S.flow.reached = 1;
  S.canvas = { host: S.canvas.host, phase: "", courses: [], pick: "", text: "", path: "" };
  const ready = S.conn && S.conn.path && S.conn.signedIn !== false;
  if (!ready || (S.job && S.job.running)) return go("build");
  if (needsTerms()) { S.aiTerms = "start"; go("build") } else startFlow();
}
let askingCourses = 0;
async function loadCourses() {
  const c = S.canvas, mine = ++askingCourses;
  try {
    const r = await simeon.call("canvas_ask", { msg: { type: "SIMEON_COURSES" } });
    // each Canvas page that loads asks again, and only the newest answer counts
    if (mine !== askingCourses || c.phase === "exporting" || c.phase === "done") return;
    if (r && r.login) { c.phase = "signin"; render(); return }
    if (!r || !r.ok) {
      // Signing in ends on a few pages in a row, and a question cut off by the next page fails ("Load failed")
      // though that page's answer lists the courses: a failure counts only if no page asks again soon after.
      if (c.courses.length) return;
      await new Promise(res => setTimeout(res, 2500));
      if (mine !== askingCourses || c.courses.length || c.phase === "exporting" || c.phase === "done") return;
      c.phase = "failed"; c.text = (r && exportSays(r, "error")) || tr("Canvas would not answer.", "Canvas svarade inte.", "Canvas gaf geen antwoord."); render(); return }
    const found = !!c.pick && (r.courses || []).some(x => x.id === c.pick);
    c.courses = r.courses || []; c.pick = found ? c.pick : (c.courses[0] || {}).id || "";
    c.phase = c.courses.length ? "ready" : "failed";
    // Update's one press: the plan's own course is got at once, with no Get this course to press
    if (c.auto && found) { c.auto = false; return act("canvasExport") }
    if (!c.courses.length) c.text = tr("No current courses here.", "Inga pågående kurser här.", "Geen lopende cursussen hier.");
  } catch (e) { c.phase = "signin"; c.text = "" }
  render();
}
// simeon://share (an older page's Share this plan): plans aren't shared any more, so Tell a friend instead
simeon.on("link", url => {
  const u = String(url);
  if (/^simeon:\/\/share/.test(u)) return act("shareSimeon");
  // simeon://library (the page's Make a course library…, shown when another plan has one): made in the Mac app only
  if (/^simeon:\/\/library/.test(u)) return toast(tr("Course libraries are made in Simeon on a Mac. A plan with one, copied here, can still be referenced.", "Kursbibliotek görs i Simeon på en Mac. En plan som har ett och kopieras hit kan ändå användas som referens.", "Cursusbibliotheken worden gemaakt in Simeon op een Mac. Een plan met een bibliotheek dat je hierheen kopieert, kun je nog steeds raadplegen."));
  // simeon://cards?plan=<id> and simeon://summary?plan=<id>&focus=<their words>, from the study page: that plan picked,
  // and for a summary the focus written there, open to read over before Continue
  // simeon://build?exam=<date> and simeon://update?plan=<id>, from This exam season: that date, or that plan picked
  const m = /^simeon:\/\/(cards|summary|build|update)\b/.exec(u);
  if (!m || (S.job && S.job.running)) return;
  let q; try { q = new URL(u).searchParams } catch (e) { q = new URLSearchParams() }
  const f = S.flow = newFlow(m[1]), plan = q.get("plan") || "", focus = (q.get("focus") || "").slice(0, 600);
  if (plan) f.plan = plan;
  if (m[1] === "build" && /^\d{4}-\d{2}-\d{2}$/.test(q.get("exam") || "")) f.examDate = q.get("exam");
  // simeon://build?name=<the exam's name>: so Build says which exam it was pressed for
  if (m[1] === "build") f.seasonExam = (q.get("name") || "").trim().slice(0, 80);
  // a new aim on the page, still to go into the plan
  if (m[1] === "update" && plan && ["pass", "good", "top"].includes(q.get("aim"))) { f.aim = f.aimAsked = q.get("aim"); f.aimFor = plan; f.aimOpen = true; S.updChange = true; f.at = f.reached = 1 }
  else if (m[1] === "update") S.updChange = false;
  if (m[1] === "summary" && plan) { f.notes = focus; f.at = f.reached = 2 }
  go(m[1]);
});
simeon.on("restore", e => { if (!e || !e.file) return; S.imp = { file: e.file, restore: true, names: e.names || [], phase: "ask" }; go("import") });
simeon.on("plans", () => call("list_plans").then(p => { S.plans = p; render() }));
// from the tray's menu (StatusMenu.swift)
simeon.on("tray", a => {
  if (a === "settings") return go("settings");
  if (a === "bug") return act("bug");
  if (a === "ask") { S.askHere = true; go("home"); const i = app.querySelector("[data-form=chat] input"); if (i) i.focus(); return }
  if (["build", "update", "cards"].includes(a) && !(S.job && S.job.running)) { S.flow = newFlow(a); go(a) }
});
simeon.on("mini-settings", () => trayRefresh());
simeon.on("today", () => trayRefresh());
/** Today's list in the tray's menu. */
function trayRefresh() {
  const s = S.today; let heading = null, plans = [];
  if (s && Array.isArray(s.plans)) {
    const date = isoOf(new Date()), n = MiniLogic.doneCount(s, date);
    heading = !s.plans.length ? tr("No plans yet.", "Inga planer än.", "Nog geen plannen.")
      : n.of === 0 ? tr("Every plan done", "Alla planer klara", "Alle plannen klaar")
      : tr(`${n.done} of ${n.of} done today`, `${n.done} av ${n.of} klara i dag`, `${n.done} van ${n.of} klaar vandaag`);
    plans = MiniLogic.plans(s, false, date).map(p => {
      const d = MiniLogic.day(s, p, date).day;
      return { title: p.finished ? p.name : tr(`${p.name} · day ${d}`, `${p.name} · dag ${d}`, `${p.name} · dag ${d}`), done: !!MiniLogic.doneToday(s, p, date), plan: p.id, day: d };
    });
  }
  simeon.call("tray_today", { heading, plans }).catch(() => {});
}
setInterval(trayRefresh, 30 * 60 * 1000);
// the job's card: plug in, once it's on battery and under a third (BackgroundWork.batteryLow)
setInterval(() => { if (S.job && S.job.running) simeon.call("battery_low").then(v => { if (v !== S.lowBat) { S.lowBat = v; renderJob() } }).catch(() => {}) }, 60 * 1000);

// ---------- All updates, and what's new after one (Changelog.swift)
function clEntries(text) {
  const out = []; let e = null;
  for (const line of String(text || "").split("\n")) {
    if (line.startsWith("## ")) {
      const h = line.slice(3).trim(), m = /^(v[0-9][0-9.]*)\s*\((.+)\)\s*$/.exec(h);
      e = { title: m ? m[1] : h, date: m ? m[2] : "", tag: m ? m[1] : null, notes: [] }; out.push(e);
    } else if (e && line.trim()) e.notes.push(line.trim());
  }
  return out;
}
const clNotes = e => e.notes.map(p => `<p style="margin:0 0 8px">${esc(p).replace(/\*\*(.+?)\*\*/g, "<b>$1</b>")}</p>`).join("");
function changelogView() {
  const es = S.changelog || [], yours = S.upd && S.upd.version;
  return `${topBar(tr("All updates", "Alla uppdateringar", "Alle updates"), true)}<div style="padding:0 24px 90px;user-select:text">${es.length ? es.map(e => `<h3 style="margin:18px 0 6px;font-size:14px">${esc(e.title)}${e.tag && e.tag === yours ? ` (${tr("Installed", "Installerad", "Geïnstalleerd")})` : ""} ${e.date ? `<span class="mut small">${esc(e.date)}</span>` : ""}</h3>${clNotes(e)}`).join("") : `<p class="mut">${tr("No updates to show yet.", "Inga uppdateringar att visa än.", "Nog geen updates om te tonen.")}</p>`}</div>`;
}
function whatsNewView() {
  const e = S.whatsNew; if (!e) return home();
  return `${topBar(tr("Simeon updated himself", "Simeon har uppdaterat sig själv", "Simeon heeft zichzelf bijgewerkt"), true, tr(`Now ${esc(e.title)}. Here's what's new.`, `Nu ${esc(e.title)}. Här är vad som är nytt.`, `Nu ${esc(e.title)}. Dit is er nieuw.`))}
    <div style="padding:0 24px 90px;user-select:text">${clNotes(e)}<div class="row" style="justify-content:flex-end;margin-top:12px"><button class="btn primary" data-go="home">${tr("Got it", "Uppfattat", "Begrepen")}</button></div></div>`;
}

// ---------- Simeon runs, while you wait (WhileYouWait.swift): its own place, so the bar drawing itself never restarts a run
function toggleGame() {
  const g = $("#gamebar"), open = g.hidden;
  if (!open) { g.hidden = true; g.innerHTML = ""; renderJob(); return }
  const m = /(\d+)\D+(\d+)\D+(\d+)/.exec(getComputedStyle(document.body).backgroundColor) || [0, 255, 255, 255];
  const hex = [m[1], m[2], m[3]].map(x => (+x).toString(16).padStart(2, "0")).join(""), dark = (+m[1] + +m[2] + +m[3]) / 3 < 128;
  g.innerHTML = `<iframe src="run-game.html?app=1&theme=${dark ? "dark" : "light"}&bg=${hex}&lang=${LANG}" title="${tr("Simeon runs", "Simeon springer", "Simeon rent")}" style="width:100%;height:100%;border:0;display:block"></iframe>`;
  g.hidden = false; renderJob();
  g.style.bottom = ($("#jobbar").offsetHeight + 12) + "px";
}

// ---------- files dropped on the window: Tauri says where they are (never what's in them) and where the pointer is.
// They go to the drop zone under the pointer, or the only one showing; with none, nothing happens.
function dropTo(pos) {
  const zones = [...document.querySelectorAll("[data-drop]")];
  const at = pos && document.elementFromPoint(pos.x / devicePixelRatio, pos.y / devicePixelRatio);
  return (at && at.closest("[data-drop]")) || (zones.length === 1 ? zones[0] : null);
}
function dragLight(pos) {
  const t = dropTo(pos);
  document.querySelectorAll("[data-drop]").forEach(z => { z.classList.add("dragging"); z.classList.toggle("over", z === t) });
}
function dragOff() { document.querySelectorAll("[data-drop]").forEach(z => z.classList.remove("dragging", "over")) }
function addOwn(paths, folders) {
  const f = S.flow; if (!f) return;
  paths.forEach((p, i) => { if (!f.ownFiles.includes(p)) f.ownFiles.push(p); f.ownFolders[p] = !!folders[i] });
  render();
}
async function dropped(paths, pos) {
  const z = dropTo(pos), f = S.flow; dragOff();
  if (!z || !f || !paths || !paths.length) return;
  const folders = simeon.real ? await call("folders_of", { paths }) : paths.map(p => !/\.[a-z0-9]+$/i.test(p));
  if (z.dataset.drop === "own") return addOwn(paths, folders);
  // the course export: Simeon's .zip, or its folder
  const i = paths.findIndex((p, k) => folders[k] || /\.zip$/i.test(p));
  if (i < 0) return toast(tr("That isn't a course export: drop its .zip or folder.", "Det är ingen kursexport: släpp dess .zip eller mapp.", "Dat is geen cursusexport: zet de .zip of de map neer."));
  f.source = paths[i]; render();
}
simeon.on("tauri://drag-enter", e => dragLight(e && e.position));
simeon.on("tauri://drag-over", e => dragLight(e && e.position));
simeon.on("tauri://drag-leave", dragOff);
simeon.on("tauri://drag-drop", e => dropped(e && e.paths, e && e.position));
// opened as a plain page (the stand-in): the browser's own drag and drop, with made-up paths
if (!simeon.real) {
  addEventListener("dragover", e => { e.preventDefault(); dragLight({ x: e.clientX * devicePixelRatio, y: e.clientY * devicePixelRatio }) });
  addEventListener("dragleave", e => { if (!e.relatedTarget) dragOff() });
  addEventListener("drop", e => { e.preventDefault(); dropped([...e.dataTransfer.files].map(x => "/Users/you/Downloads/" + x.name), { x: e.clientX * devicePixelRatio, y: e.clientY * devicePixelRatio }) });
}

function go(screen, extra) {
  // leaving the Canvas screen with nothing coming down: Update and the walk-through stop waiting for a course
  if (S.screen === "canvas" && screen !== "canvas" && S.canvas.phase !== "exporting" && S.canvas.phase !== "done") { S.updWait = ""; S.buildOnArrival = false }
  S.screen = screen; S.more = false; Object.assign(S, extra || {}); render(); app.scrollTop = 0 }
// Do more closes on any click but its own button's, once that click has done its job, and on Escape
document.addEventListener("click", e => { if (S.more && !e.target.closest('[data-act="more"]')) setTimeout(() => { if (S.more) { S.more = false; render() } }) });
document.addEventListener("keydown", e => { if (e.key === "Escape" && S.more) { S.more = false; render() } });
window.addEventListener("keydown", e => {
  if (S.screen === "setup") return;   // first-run setup: there's nowhere else to be until the folder is there
  if ((e.metaKey || e.ctrlKey) && e.key === ",") { e.preventDefault(); go("settings") }
  if (e.key === "Escape" && S.screen !== "home") go("home");
});

/** The window's contents scale with it, as one piece, so the cards always fit: 1 at the size it
 *  opens at (620×720), smaller down to the smallest window, larger up to the largest (tauri.conf.json). */
function fit() {
  const z = Math.max(0.8, Math.min(1.4, innerWidth / 620, innerHeight / 720));
  document.body.style.zoom = z;
  document.documentElement.style.setProperty("--vh", innerHeight / z + "px");
  document.documentElement.style.setProperty("--vw", innerWidth / z + "px");
}
addEventListener("resize", fit);
fit();

function render() {
  if (!S.info) return;
  if (S.screen === "setup") { app.innerHTML = setupView(); wire(); return }
  if (!S.info.root) { app.innerHTML = noFolder(); renderJob(); return }
  const v = { changelog: changelogView, whatsnew: whatsNewView, home, build: flowView, update: flowView, cards: flowView, summary: flowView, settings, canvas: canvasView, welcome, import: importView }[S.screen] || home;
  const sfEl = document.activeElement, sfHad = sfEl && sfEl.matches && sfEl.matches("[data-sfin]") ? [sfEl.selectionStart, sfEl.selectionEnd] : null;   // Settings' search, being typed in
  const nmEl = sfEl && sfEl.matches && sfEl.matches("[data-ssname]") ? sfEl : null, nm = nmEl && [nmEl.dataset.ssname, nmEl.value, nmEl.selectionStart, nmEl.selectionEnd];   // an exam's name, the same
  if (nmEl) nmEl.onblur = null;         // taken away by this, not left
  app.innerHTML = v();
  wire();
  sfWire();
  if (nm) { const i = app.querySelector("[data-ssname]"); if (i && i.dataset.ssname === nm[0]) { i.value = nm[1]; i.focus(); i.setSelectionRange(nm[2], nm[3]) } }
  if (sfHad) { const i = app.querySelector("[data-sfin]"); if (i) { i.focus(); i.setSelectionRange(sfHad[0], sfHad[1]) } }
  renderJob();
}

/** The streak on the student's round (StreakBadge in the Mac app, youChip on the page): the flame and the days, in the accent
 *  once they've studied today; nothing until there's a streak. */
function streakBadge() {
  const st = streak(); if (!st.n) return "";
  const today = !!(((S.today || {}).dates || {})[isoOf(new Date())]);
  return `<span class="stk${today ? " on" : ""}">${icon("flame", 9)}<b>${st.n}</b></span>`;
}

/** The top of a screen, as the Mac app's. Home: Settings as a pill on the left, the student round on
 *  the right. Any other screen: ‹ Simeon at the top left, the title and its line in the middle. */
function topBar(title, back, sub) {
  if (!back) {
    const name = (S.info.name || "").trim();
    const face = S.photo ? `<img src="${S.photo}" alt="">` : esc((name[0] || "S").toUpperCase());
    return `<div class="top"><div class="grow"></div><button class="cog" data-go="settings" title="${tr("Settings", "Inställningar", "Instellingen")}" aria-label="${tr("Settings", "Inställningar", "Instellingen")}">${icon("gear", 17)}</button>
      <button class="avatar" data-open="you" data-page="you" title="${hoursLine()}${tr("Your progress and streak", "Dina framsteg och din svit", "Je voortgang en reeks")}">${face}${hoursRing()}${streakBadge()}</button></div>`;
  }
  return `<div class="head"><button class="back" data-go="home" title="${tr("Back to the home screen", "Tillbaka till startskärmen", "Terug naar het startscherm")}">${icon("back", 13)}<span>Simeon</span></button>
    <div class="title">${title}</div>${sub ? `<div class="sub">${sub}</div>` : ""}</div>`;
}

// ---------- setting Simeon up, the first time (Windows: setup.rs)

simeon.on("setup", e => { if (!S.setup) return; S.setup.phase = e.phase; S.setup.text = e.text; if (S.screen === "setup") render() });

function setupView() {
  const st = S.setup || {};
  const busy = st.busy;
  const needPython = st.error && /python/i.test(st.error);
  let body;
  if (needPython) {
    body = `<h1 class="obh">${tr("One more thing: Python", "En sak till: Python", "Nog één ding: Python")}</h1>
      <p class="obb">${tr("Simeon reads your course with Python, which is free. Press Install Python: a window opens and Microsoft's own installer puts it on this computer (about a minute). As soon as it's in, Simeon carries on by himself.",
        "Simeon läser din kurs med Python, som är gratis. Tryck på Installera Python: ett fönster öppnas och Microsofts egen installerare lägger in det på datorn (ungefär en minut). Så fort det är klart fortsätter Simeon av sig själv.",
        "Simeon leest je cursus met Python, dat gratis is. Kies Python installeren: er opent een venster en het installatieprogramma van Microsoft zet het op deze computer (ongeveer een minuut). Zodra het erop staat, gaat Simeon vanzelf verder.")}</p>
      <div class="row"><button class="btn" data-act="setupPython">${tr("Install Python", "Installera Python", "Python installeren")}</button>
      <button class="btn primary" data-act="setupGo">${tr("Carry on", "Fortsätt", "Verder")}</button></div>
      <p class="obs">${tr("No window, or it says winget isn't there? Get Python from", "Inget fönster, eller står det att winget saknas? Hämta Python från", "Geen venster, of staat er dat winget ontbreekt? Haal Python van")} <a data-act="pythonOrg">python.org</a>${tr(", and install it: Simeon carries on when it's in.", " och installera det: Simeon fortsätter när det är klart.", " en installeer het: Simeon gaat verder zodra het erop staat.")}</p>
      <p class="obs" style="opacity:.7">${tr("What Simeon saw:", "Det Simeon såg:", "Wat Simeon zag:")} ${esc(st.error)}</p>`;
  } else if (busy) {
    body = `<h1 class="obh">${tr("Setting Simeon up…", "Installerar Simeon…", "Simeon instellen…")}</h1>
      <p class="obb">${esc(st.text || tr("Starting…", "Startar…", "Starten…"))}</p>
      <div class="bar setupbar"><i></i></div>
      <p class="obs">${tr("What I need to read your courses, in a folder called Simeon in your user folder. A few minutes, once.", "Det jag behöver för att läsa dina kurser, i en mapp som heter Simeon i din användarmapp. Några minuter, en gång.", "Wat ik nodig heb om je cursussen te lezen, in een map met de naam Simeon in je gebruikersmap. Een paar minuten, één keer.")}</p>`;
  } else {
    body = `<h1 class="obh">${tr("Let's set Simeon up", "Nu installerar vi Simeon", "Laten we Simeon instellen")}</h1>
      <p class="obb">${tr("He downloads what he needs to read your courses and make your plans, into a folder called Simeon in your user folder. It takes a few minutes, once. Your plans stay in that folder, and he keeps it up to date himself.",
        "Han laddar ner det han behöver för att läsa dina kurser och göra dina planer, till en mapp som heter Simeon i din användarmapp. Det tar några minuter, en gång. Dina planer stannar i den mappen, och han håller den uppdaterad själv.",
        "Hij downloadt wat hij nodig heeft om je cursussen te lezen en je plannen te maken, in een map met de naam Simeon in je gebruikersmap. Dat duurt een paar minuten, één keer. Je plannen blijven in die map, en hij houdt hem zelf bij.")}</p>
      ${st.error ? `<p class="obs" style="color:var(--warn)">${esc(st.error)}</p>` : ""}
      <div class="row"><button class="btn primary" data-act="setupGo">${st.error ? tr("Try again", "Försök igen", "Opnieuw proberen") : tr("Set Simeon up", "Installera Simeon", "Simeon instellen")}</button></div>`;
  }
  if (needPython) setTimeout(watchPython);
  return `<div class="ob"><div class="obtop"></div><div class="obpage"><div class="obinner"><div class="obbob"><canvas class="simeon bob"></canvas></div>${body}</div></div></div>`;
}

/** While the Python step shows: Simeon looks for Python every few seconds (and as soon as his window
 *  comes back to the front), and carries on by himself once he's found it twice running (an install
 *  half done can show python.exe before it runs). Carry on stays, for anyone quicker. */
let pythonWatch = null;
function watchPython() {
  if (pythonWatch) return;
  let seen = 0, busy = false;
  const stop = () => { clearInterval(pythonWatch); pythonWatch = null; removeEventListener("focus", look) };
  const look = async () => {
    const st = S.setup;
    if (S.screen !== "setup" || !st || st.busy || !(st.error && /python/i.test(st.error))) return stop();
    if (busy) return;
    busy = true;
    let now = null;
    try { now = await call("setup_state") } catch (e) {}
    busy = false;
    seen = now && now.python ? seen + 1 : 0;
    if (seen >= 2 && pythonWatch) { stop(); call("come_forward").catch(() => {}); setupGo() }
  };
  pythonWatch = setInterval(look, 3000);
  addEventListener("focus", look);
}

async function setupGo() {
  const st = S.setup; st.busy = true; st.error = ""; render();
  try {
    await simeon.call("setup_first");
    st.busy = false; S.info = await call("app_info"); S.setup = await call("setup_state");
    S.plans = await call("list_plans").catch(() => []);
    S.screen = !(S.info.settings || {}).onboarded ? "welcome" : "home";
    render();
  } catch (e) { st.busy = false; st.error = String(e); render() }
}

// ---------- no Simeon folder

function noFolder() {
  return `<div class="wrap">${topBar("", false)}
    <div class="hello"><canvas class="simeon"></canvas><div><h1>${tr("Simeon's folder isn't here yet", "Simeons mapp finns inte här än", "De map van Simeon is er nog niet")}</h1>
    <p class="mut">${tr("Simeon keeps your plans in a folder called Simeon in your home folder. Install it from getsimeon.com, or choose where it is.",
      "Simeon sparar dina planer i en mapp som heter Simeon i din hemmapp. Installera den från getsimeon.com, eller välj var den finns.",
      "Simeon bewaart je plannen in een map die Simeon heet in je thuismap. Installeer hem via getsimeon.com, of kies waar hij staat.")}</p></div></div>
    <div class="row">${S.setup && S.setup.canSetUp ? `<button class="btn primary" data-act="toSetup">${tr("Set Simeon up", "Installera Simeon", "Simeon instellen")}</button>` : ""}<button class="btn${S.setup && S.setup.canSetUp ? "" : " primary"}" data-act="site">getsimeon.com</button><button class="btn" data-act="chooseRoot">${tr("Choose the folder…", "Välj mappen…", "Kies de map…")}</button></div>
  </div>`;
}

// ---------- the anonymous counts, asked once (Counts.swift, countsCard)

function countsWhat() {
  return tr("Simeon would love to send Sam (who made him) a few anonymous totals, like “a computer opened Simeon today”, “a plan got built” or “flashcards got made”. Only Sam sees them, and only to make Simeon better. Never your name, your course, your plans or your progress, and nothing that could tell your computer from anyone else's. Pinky promise.",
    "Simeon skulle gärna skicka några anonyma summor till Sam (som gjorde honom), som ”en dator öppnade Simeon i dag”, ”en plan byggdes” eller ”flashcards gjordes”. Bara Sam ser dem, och bara för att göra Simeon bättre. Aldrig ditt namn, din kurs, dina planer eller dina framsteg, och inget som kan skilja din dator från någon annans. Hand på hjärtat.",
    "Simeon stuurt Sam (die hem gemaakt heeft) graag een paar anonieme totalen, zoals “een computer opende Simeon vandaag”, “er is een plan gemaakt” of “er zijn flashcards gemaakt”. Alleen Sam ziet ze, en alleen om Simeon beter te maken. Nooit je naam, je vak, je plannen of je voortgang, en niets wat jouw computer van die van een ander kan onderscheiden. Erewoord.");
}
function countsCard() {
  const c = S.info.counts || {};
  if (!c.ask) return "";
  return `<div class="card" style="margin-bottom:14px"><h3>${tr("Help Simeon get better?", "Vill du hjälpa Simeon att bli bättre?", "Simeon helpen beter te worden?")}</h3>
    <p class="mut small">${countsWhat()}</p>
    <div class="row"><button class="btn primary" data-act="countsYes">${tr("Sure, happy to help", "Visst, gärna", "Tuurlijk, graag")}</button>
      <button class="btn" data-act="countsNo">${tr("No thanks", "Nej tack", "Nee, bedankt")}</button><div style="flex:1"></div>
      <a class="small" data-act="countsHelp">${tr("What's sent", "Vad som skickas", "Wat er wordt gestuurd")}</a></div></div>`;
}

// ---------- the home screen

function greeting() {
  const h = new Date().getHours();
  const name = (S.info.name || "").trim();
  const g = h < 5 ? tr("Up late", "Uppe sent", "Laat op") : h < 12 ? tr("Good morning", "God morgon", "Goedemorgen") : h < 18 ? tr("Good afternoon", "God eftermiddag", "Goedemiddag") : tr("Good evening", "God kväll", "Goedenavond");
  return name ? `${g}, ${esc(name)}!` : `${g}!`;
}

function daysTo(iso) {
  if (!iso) return null;
  const d = new Date(iso + "T00:00:00"), n = new Date(); n.setHours(0, 0, 0, 0);
  return Math.round((d - n) / 86400000);
}

function streak() {
  const t = S.today || {}, dates = t.dates || {};
  // the page's streakOf, from the summary's dates and rule: days studied in a row, a day off never breaking it, a missed
  // day using a freeze (MiniLogic.streakOf; Profile.streak in the Mac app)
  const k = MiniLogic.streakOf(dates, isoOf(new Date()), t.rule);
  return { n: k.days, held: k.held, frozen: k.frozen };
}

const isoOf = x => new Date(x.getTime() - x.getTimezoneOffset() * 60000).toISOString().slice(0, 10);

/** "12 days to go", or nothing once the exam is past (TodayWidget.countdown). */
function countdown(exam) {
  const n = daysTo(exam);
  if (n == null || n < 0) return "";
  return n === 0 ? tr("Exam today", "Tentan i dag", "Tentamen vandaag") : n === 1 ? tr("Exam tomorrow", "Tentan i morgon", "Tentamen morgen")
    : tr(`${n} days to go`, `${n} dagar kvar`, `nog ${n} dagen`);
}

/** The one thing to do next, across the home screen (TodayStrip, todayStrip on the page): the first plan not done today, in
 *  the student's order, what's left of its day, and Continue. Done for today once none's left. */
function todayStrip() {
  const t = S.today;
  if (!t || !Array.isArray(t.plans) || !t.plans.length) return "";
  const todayIso = isoOf(new Date()), dayOf = p => (todayIso === t.date ? p.today : p.next) || {};
  const doneToday = p => { const d = dayOf(p); return p.finished || (todayIso === t.date && (d.total === 0 ? p.studied > 0 : d.done >= d.total)) };
  const shown = (t.layout || t.plans.map(p => p.id)).map(id => t.plans.find(p => p.id === id)).filter(Boolean);
  if (!shown.length) return "";
  const waits = p => !doneToday(p) && (todayIso !== t.date || p.sched === null || p.sched === undefined || p.sched >= 5);
  const waiting = shown.filter(waits), p = waiting[0] || shown[0], d = dayOf(p), more = waiting.length - 1;
  const colour = p.colour || "var(--acc)", cd = countdown(p.exam);
  const unit = { Block: tr("Block", "Block", "Blok"), Week: tr("Week", "Vecka", "Week"), Session: tr("Session", "Pass", "Sessie") }[p.unit] || tr("Day", "Dag", "Dag");
  const status = !waiting.length ? tr("Done for today", "Klart för i dag", "Klaar voor vandaag")
    : p.finished ? tr("Time for the mock and your weak spots", "Dags för provtentan och dina svaga punkter", "Tijd voor de proeftoets en je zwakke punten")
    : d.total === 0 ? tr("Reading and notes", "Läsning och anteckningar", "Lezen en aantekeningen")
    : tr(`${d.done} of ${d.total} questions`, `${d.done} av ${d.total} frågor`, `${d.done} van ${d.total} vragen`) + (d.mins ? ` · ${d.mins} min` : "");
  const page = d.day ? "day/" + d.day : "dash";
  return `<div class="strip" style="--tint:${esc(colour)}" data-open="${esc(p.id)}" data-page="${page}" tabindex="0" role="button" title="${tr("Open this in your plan", "Öppna det här i din plan", "Open dit in je plan")}">
    <span class="bubble" style="background:${esc(colour)}">${planIcon(p.icon)}</span>
    <div class="grow"><small>${[esc(p.name), p.finished ? "" : `${unit} ${d.day || ""}`, cd].filter(Boolean).join(" · ")}</small>
      ${p.finished ? "" : `<strong>${esc(d.title || "")}</strong>`}
      <small class="${waiting.length ? "" : "done"}">${status}${more > 0 ? " · " + tr(`${more} more ${more === 1 ? "plan" : "plans"} today`, `${more} ${more === 1 ? "plan" : "planer"} till i dag`, `nog ${more} ${more === 1 ? "plan" : "plannen"} vandaag`) : ""}</small></div>
    ${waiting.length ? `<span class="go first">${tr("Continue →", "Fortsätt →", "Verder →")}</span>` : ""}</div>`;
}

/** Today's hours, as a ring round the student's picture (HoursRing, youRing on the page): the time studied, all plans together,
 *  against your goal's hours, in each plan's colour. None on a day off, or with Your hours hidden. Read on a later date than
 *  the page's, today starts at 0. */
const goalTime = m => { m = Math.round(m / 5) * 5; const h = Math.floor(m / 60), r = m % 60, u = LANG === "nl" ? "u" : "h"; return h ? (r ? `${h} ${u} ${r} min` : `${h} ${u}`) : `${r} min` };
const hoursOf = () => { const t = S.today, g = t && t.goal; return g && g.goal && (!t.layout || t.layout.includes("goal")) ? { g, parts: t.date === isoOf(new Date()) ? g.parts : [], done: t.date === isoOf(new Date()) ? g.done : 0 } : null };
function hoursRing() {
  const h = hoursOf(); if (!h) return "";
  const r = 17.5, c = 2 * Math.PI * r; let at = 0;
  const arcs = h.parts.map(p => { const len = Math.max(0, Math.min(c - at, c * p.m / h.g.goal)); const o = len > 0 ? `<circle class="on" cx="20" cy="20" r="${r}" style="stroke:${esc(p.colour)}" stroke-dasharray="${len.toFixed(1)} ${c.toFixed(1)}" stroke-dashoffset="${(-at).toFixed(1)}"/>` : ""; at += len; return o }).join("");
  return `<svg class="hring" viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="${r}"/>${arcs}</svg>`;
}
function hoursLine() {
  const h = hoursOf(); if (!h) return "";
  const done = goalTime(h.done), of = goalTime(h.g.goal);
  return tr(`Today: ${done} of ${of}`, `I dag: ${done} av ${of}`, `Vandaag: ${done} van ${of}`) + " · ";
}

/** "What do you want to do today?": the turns so far, then the line (homeChat). */
function homeChat() {
  // off for a cleaner home screen (Settings → General), as on the Mac; the tray's Ask Simeon shows it all the same
  if (!(S.info.settings || {}).homeChatOn && !S.askHere) return "";
  const turns = S.chat.q ? `<div class="turns"><div class="me">${esc(S.chat.q)}</div>
    <div class="him"><canvas class="simeon"></canvas><div>${S.chat.busy ? `<span class="mut">${tr("Simeon is thinking…", "Simeon tänker…", "Simeon denkt na…")}</span>` : chatAnswer(S.chat.a || "")}</div></div></div>` : "";
  return `${turns}<form class="chat" data-form="chat"><input type="text" name="q" placeholder="${tr("What do you want to do today?", "Vad vill du göra i dag?", "Wat wil je vandaag doen?")}" ${S.chat.busy ? "disabled" : ""} aria-label="${tr("What do you want to do today?", "Vad vill du göra i dag?", "Wat wil je vandaag doen?")}">
    <button class="send" ${S.chat.busy ? "disabled" : ""} title="${tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon")}">${icon("up", 13)}</button></form>`;
}

/** Only when the app's own server didn't start: the home screen's one line at its foot. Help, Support and
 *  Report a bug are under Do more; Privacy and terms in Settings → General. */
function serverNote() {
  return S.info.serverError ? `<div class="foot">${esc(S.info.serverError)}</div>` : "";
}

/** This exam season on the home screen (the page's seasonSummaryOut, SeasonCard in TodayViews.swift). */
/** Today, its own card above This exam season: a heading and today's strip (the page's todayCard). */
function todayCard() {
  const strip = todayStrip();
  return strip ? `<section class="seasoncard todaycard"><div class="seasonhead"><b>${tr("Today", "I dag", "Vandaag")}</b></div>${strip}</section>` : "";
}

/** The page's summary (S.todayPage) as the home screen shows it (S.today): until the page has taken them, plans renamed, hidden
 *  or deleted here are so on it too, since nothing works the summary out again with the page closed. */
function todayHere() {
  const t = S.todayPage, ss = S.seasonShare; S.today = t;
  if (!t || !ss || !((+ss.at || 0) > (+t.seasonAt || 0))) return;
  const names = ss.names || {}, hide = ss.hide || {}, gone = ss.gone || [];
  const here = (l, hidden) => Array.isArray(l) ? l.filter(p => !gone.includes(p.id) && !(hidden && hide[p.id])).map(p => names[p.id] ? Object.assign({}, p, { name: names[p.id] }) : p) : l;
  S.today = Object.assign({}, t, { plans: here(t.plans, true), season: here(t.season, true), seasonPast: here(t.seasonPast, false), names: Object.assign({}, t.names || {}, names) });
}
/** This exam season's rows: the page's summary, or, when something was set up here since (newer than its seasonAt), the plans
 *  from it with any dates moved here and the exams written down as kept here (season_share), the nearest first (SeasonShare.rows). */
function seasonRowsList() {
  const page = S.today && Array.isArray(S.today.season) ? S.today.season : [];
  const ss = S.seasonShare; if (!ss || !((+ss.at || 0) > (+(S.today && S.today.seasonAt) || 0))) return page;
  const d = ss.dates || {}, today = isoOf(new Date());
  const plans = page.filter(r => r.plan).map(r => Object.assign({}, r, { date: d[r.id] || r.date }));
  const own = (ss.exams || []).filter(e => !e.date || e.date >= today).map(e => ({ id: e.id, name: e.name, colour: "", date: e.date || "", plan: false, state: "", mins: 0 }));
  // a plan added here that the page's summary hasn't got yet (just built, or it was hidden)
  const there = new Set(page.map(r => r.id)), behind = seasonBehind(), hide = ss.hide || {}, names = ss.names || {};
  const added = (S.plans || []).filter(p => !there.has(p.id) && !behind.has(p.id) && !(ss.gone || []).includes(p.id) && hide[p.id] !== true && (hide[p.id] === false || d[p.id]))
    .map(p => { const e = d[p.id] || p.exam || ""; return { id: p.id, name: names[p.id] || p.name, colour: "", date: e >= today ? e : "", plan: true, state: "", mins: 0, own: 0 } });
  return plans.concat(added, own).sort((a, b) => (a.date || "9999").localeCompare(b.date || "9999") || a.name.localeCompare(b.name));
}
const seasonBehind = () => new Set(((S.today && S.today.seasonPast) || []).map(p => p.id));
/** The plans that can be added to the season (SeasonShare.addable): not on it, not behind you (Bring back is for those), not
 *  deleted. One just built is here until the study page has been open; a hidden one until it's added. */
function seasonAddable() {
  const on = new Set(seasonRowsList().map(r => r.id)), behind = seasonBehind(), gone = (S.seasonShare || {}).gone || [];
  return (S.plans || []).filter(p => !on.has(p.id) && !behind.has(p.id) && !gone.includes(p.id));
}
/** A plan there is, put on the season: shown (`hide` false), with its exam's date if there's one still to come. */
async function seasonAddPlan(p, date) {
  const v = date || (p.exam >= isoOf(new Date()) ? p.exam : "");
  S.ssHid = null; S.seasonSaid = tr(`${p.name} is on your exam season`, `${p.name} finns nu i din tentaperiod`, `${p.name} staat nu in je tentamenperiode`);
  await seasonSet({ dates: v ? { [p.id]: v } : {}, plans: { hide: { [p.id]: false } } });
}
function seasonCard() {
  const rows = seasonRowsList();
  if (!rows.length) return "";
  const say = r => {
    if (!r.plan) return [tr("No plan yet", "Ingen plan än", "Nog geen plan"), ""];
    const st = { fits: [tr("It fits", "Det går ihop", "Het past"), "g"], tight: [tr("It's tight", "Det är tajt", "Het is krap"), ""], short: [tr("Doesn't fit", "Går inte ihop", "Past niet"), "r"], nodays: [tr("Doesn't fit", "Går inte ihop", "Past niet"), "r"], done: [tr("All done", "Allt klart", "Helemaal klaar"), "g"] }[r.state] || ["", ""];
    const m = r.mins >= 5 ? tr(`about ${hm(r.mins)} today`, `cirka ${hm(r.mins)} i dag`, `ongeveer ${hm(r.mins)} vandaag`) : "";
    return [[st[0], m].filter(Boolean).join(" · "), st[1]];
  };
  const list = rows.map(r => { const l = say(r); return `<div class="seasonrow" tabindex="0" role="button" ${r.plan ? `data-open="${esc(r.id)}" data-page="dash"` : `data-seasonbuild="${esc(r.id)}"`}>
      <i style="background:${esc(r.colour || "var(--line)")}"></i><span class="grow"><span>${esc(r.name)}</span>${l[0] ? `<small class="${l[1]}">${l[0]}</small>` : ""}</span>
      <small>${esc(countdown(r.date) || (r.date ? "" : tr("No date yet", "Inget datum än", "Nog geen datum")))}</small>${r.plan ? "" : `<b class="sm">${tr("Build", "Bygg", "Maak")}</b>`}</div>`; }).join("");
  const big = bigHours(rows);
  return `<section class="seasoncard"><div class="seasonhead"><b>${tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode")}</b>
      <button class="btn small" data-act="seasonSheet">${tr("Edit", "Redigera", "Wijzigen")}</button></div>
    ${big ? `<div class="seasonbody">${big}<div class="seasonlist">${list}</div></div>${S.timeShow ? timeSliders(rows) : ""}` : list}</section>`;
}
/** 4.25 → "4¼", as the page's fmtHours without its "h". */
function quarters(h) { const q = Math.round(h * 4), w = Math.floor(q / 4), f = ["", "¼", "½", "¾"][q % 4]; return !w && f ? f : `${w}${f}` }
/** Time a day as one big figure beside the plans (the page's seasonHoursHTML); pressing it shows the sliders under them.
 *  Until it's set, the link says so (Set yours) instead of a line saying it's Simeon's guess. */
function bigHours(rows) {
  const plans = rows.filter(r => r.plan), n = timeNow(plans); if (!n || !plans.length) return "";
  return `<button class="bighours" data-tsshow aria-expanded="${!!S.timeShow}" title="${tr("Change your time a day", "Ändra din tid om dagen", "Je tijd per dag wijzigen")}">
    <span class="bh"><b data-bignum>${quarters(n.hours)}</b><span>${tr("h a day", "h om dagen", "u per dag")}</span></span>
    ${n.guess ? "" : `<small>${tr("Shared by your plans", "Delas av dina planer", "Gedeeld door je plannen")}</small>`}
    <small class="go">${S.timeShow ? tr("Done", "Klar", "Klaar") : n.guess ? tr("Set yours", "Ställ in din", "Stel de jouwe in") : tr("Change", "Ändra", "Wijzigen")}</small></button>`;
}

/** Your time a day, as on the page's home screen (timeSliderHTML) and the Mac's (TimeSliders in TodayViews.swift): Time a
 *  day, shared by your plans, and Per course, where a plan can have its own time (Auto gives it back, 0 pauses it). A
 *  change goes to the page through time_share (GET/POST /time) and shows here at once. */
function timeNow(rows) {
  const t = S.today && S.today.time; if (!t) return null;
  const ts = S.timeShare || { at: 0, own: {} }, mine = (+ts.at || 0) > (+t.at || 0);
  const own = {}; rows.forEach(r => { const o = mine && ts.own && ts.own[r.id] != null ? ts.own[r.id] : (r.own || 0); own[r.id] = o; });
  return { hours: mine && ts.hours != null ? ts.hours : t.hours, guess: mine ? ts.hours == null : t.assumed, own };
}
function timeSliders(rows) {
  rows = rows.filter(r => r.plan); const n = timeNow(rows); if (!n || !rows.length) return "";
  const owns = rows.reduce((a, r) => a + Math.max(0, n.own[r.id]), 0), lo = Math.max(0.25, Math.ceil(owns / 15) / 4), hrs = Math.max(lo, n.hours);
  const say = (r, v) => n.own[r.id] > 0 ? hm(v) : v >= 5 ? tr(`about ${hm(v)}`, `cirka ${hm(v)}`, `ongeveer ${hm(v)}`) : tr("not today", "inte i dag", "vandaag niet");
  return `<div class="timesl"><div class="tsrow"><span class="grow"><b>${tr("Time a day", "Tid om dagen", "Tijd per dag")}</b><small>${n.guess
      ? tr("Simeon's guess: 1½ h for each plan", "Simeons gissning: 1½ h för varje plan", "Simeons schatting: 1½ u voor elk plan") : tr("Shared by your plans", "Delas av dina planer", "Gedeeld door je plannen")}</small></span>
    <input type="range" data-tstotal min="${lo}" max="14" step="0.25" value="${hrs}" aria-label="${tr("Time a day", "Tid om dagen", "Tijd per dag")}"><output data-tstotalsays>${hm(hrs * 60)}</output></div>
    <details${S.timeOpen ? " open" : ""} data-tsopen><summary>${tr("Per course", "Per kurs", "Per cursus")}</summary>
    ${rows.map(r => { const own = n.own[r.id] > 0, v = own ? n.own[r.id] : Math.round((r.mins || 0) / 15) * 15;
      return `<div class="tsrow"><i style="background:${esc(r.colour || "var(--line)")}"></i><span class="grow">${esc(r.name)}</span>
        <input type="range" data-tsown="${esc(r.id)}" class="${own ? "" : "auto"}" min="0" max="240" step="15" value="${v}" aria-label="${esc(tr(`Time a day for ${r.name}`, `Tid om dagen för ${r.name}`, `Tijd per dag voor ${r.name}`))}">
        <output data-tsownsays="${esc(r.id)}">${say(r, v)}</output>${own ? `<button class="link" data-tsauto="${esc(r.id)}">${tr("Auto", "Auto", "Auto")}</button>` : `<small class="mut">${tr("Auto", "Auto", "Auto")}</small>`}</div>`; }).join("")}
    </details></div>`;
}
/** Send what the sliders say: changed, the one moved (0 pauses it), auto: give it back to your time. */
async function timeSend(changed, v, auto) {
  const rows = ((S.today && S.today.season) || []).filter(r => r.plan), n = timeNow(rows); if (!n) return;
  const own = {}; rows.forEach(r => { own[r.id] = r.id === changed ? (auto ? 0 : v > 0 ? v : -1) : Math.max(0, n.own[r.id]) });
  let hours = n.guess ? null : n.hours;
  const owns = Object.values(own).filter(x => x > 0).reduce((a, x) => a + x, 0) / 60;
  if (hours != null && owns > hours) hours = Math.ceil(owns * 4) / 4;
  await call("set_time_share", { hours, own }).catch(() => {});
  S.timeShare = await call("time_share").catch(() => S.timeShare); render();
}

/** Settings → Your time, here in the app (YourTimeSettings in TimeSettings.swift; the page's Settings → Your time): your
 *  hours, the weekend's, the days you study, the days you can't, and what each plan covers and when it starts. A change goes
 *  to the page through time_share (GET/POST /time), the whole of it at once; the page takes it the next time it opens.
 *  Your time as it is now: what was changed here, or the page's summary if that's newer (TimeShare.now). */
function timeAll() {
  const t = S.today && S.today.time, ts = S.timeShare || { at: 0, own: {} }, mine = !t || (+ts.at || 0) > (+t.at || 0);
  const rows = seasonRowsList().filter(r => r.plan), own = {};
  rows.forEach(r => { own[r.id] = r.own || 0 }); if (mine) Object.assign(own, ts.own || {});
  const pick = (k, page, none) => (mine ? (ts[k] != null ? ts[k] : page) : (page != null ? page : ts[k])) || none;
  const tw = t && t.weekend != null && t.weekend >= 0.25 ? t.weekend : null;
  return { hours: mine ? (ts.hours != null ? ts.hours : null) : (!t || t.assumed ? null : t.hours),
    weekend: mine ? (ts.weekend != null ? (ts.weekend >= 0.25 ? ts.weekend : null) : tw) : tw,
    off: pick("off", t && t.off, []).slice(), away: pick("away", t && t.away, []).slice(),
    starts: Object.assign({}, pick("starts", t && t.starts, {})), aims: Object.assign({}, pick("aims", t && t.aims, {})), own };
}
async function timeChange(f) {
  const n = timeAll(); f(n);
  await call("set_time_all", { time: n }).catch(() => {});
  S.timeShare = await call("time_share").catch(() => S.timeShare); render();
}
/** The days to come, runs of days as one (the page's timeAwayRuns). */
function awayRuns(dates) {
  const out = [], next = d => { const x = new Date(d + "T12:00:00"); x.setDate(x.getDate() + 1); return isoOf(x) };
  dates.slice().sort().forEach(d => { const l = out[out.length - 1]; if (l && next(l.to) === d) l.to = d; else out.push({ from: d, to: d }) });
  return out;
}
const dayName = (d, long) => { try { return new Date(d + "T12:00:00").toLocaleDateString(LANG, long ? { weekday: "long", day: "numeric", month: "long" } : { weekday: "short", day: "numeric", month: "short" }) } catch (e) { return d } };
function timeSettings() {
  const n = timeAll(), plans = seasonRowsList().filter(r => r.plan), today = isoOf(new Date());
  const wk = [1, 2, 3, 4, 5, 6, 0].map(d => { const x = new Date(2027, 0, 3 + d); return [d, x.toLocaleDateString(LANG, { weekday: "short" }).slice(0, 2), x.toLocaleDateString(LANG, { weekday: "long" })] });
  const num = (attr, v) => `<input type="number" ${attr} min="0.25" max="14" step="0.25" value="${v}" style="width:76px"> <span class="small mut">${tr("h a day", "h om dagen", "u per dag")}</span>`;
  const runs = awayRuns(n.away.filter(d => d >= today));
  const weekendOn = n.weekend != null;
  return `<div class="card field"><h3>${tr("Your hours", "Dina timmar", "Je uren")}</h3>
      <div class="field"><span class="lab">${tr("Time a day", "Tid om dagen", "Tijd per dag")}</span><div class="row">${n.hours != null ? num('data-tmhours', n.hours)
        : `<span class="small mut grow">${tr("Simeon's guess, for now: 1½ h for each plan.", "Simeons gissning, tills vidare: 1½ h för varje plan.", "Simeons schatting, voorlopig: 1½ u voor elk plan.")}</span><button class="btn small" data-act="timeOwn">${tr("Set your own", "Ställ in din egen", "Stel je eigen in")}</button>`}</div>
        <div class="small mut">${tr("How long you study a day, shared by your plans. Each plan's share, and its own time if you give it one, are on the home screen: press the big number on This exam season.", "Hur länge du pluggar om dagen, delat mellan dina planer. Varje plans del, och dess egen tid om du ger den en, finns på startskärmen: tryck på den stora siffran under Den här tentaperioden.", "Hoe lang je per dag studeert, gedeeld door je plannen. Het deel van elk plan, en de eigen tijd als je die geeft, staan op het startscherm: druk op het grote getal bij Deze tentamenperiode.")}</div></div>
      <div class="field"><span class="lab">${tr("Days you study", "Dagar du pluggar", "Dagen dat je studeert")}</span><div class="daychips">${wk.map(([d, s, l]) => { const lit = !n.off.includes(d);
          return `<button class="${lit ? "on" : ""}" data-tmday="${d}" aria-pressed="${lit}" aria-label="${esc(l)}" title="${esc(l)}">${esc(s)}</button>` }).join("")}</div>
        <div class="small mut">${tr("A day that isn't lit gets no study, and doesn't break your streak.", "En dag som inte är tänd får inget plugg, och bryter inte din svit.", "Een dag die niet oplicht krijgt geen studie, en breekt je reeks niet.")}</div></div>
      ${n.hours != null && !(n.off.includes(0) && n.off.includes(6)) ? `<div class="field"><span class="lab">${tr("At weekends", "På helger", "In het weekend")}</span><div class="row">
        <div class="seg" data-tmweekend><button data-v="0" class="${weekendOn ? "" : "on"}">${tr("The same", "Samma", "Hetzelfde")}</button><button data-v="1" class="${weekendOn ? "on" : ""}">${tr("Different", "Annan", "Anders")}</button></div>
        ${weekendOn ? num('data-tmweekendh', n.weekend) : ""}</div></div>` : ""}</div>
    <div class="card field"><h3>${tr("Days you can't study", "Dagar du inte kan plugga", "Dagen dat je niet kunt studeren")}</h3>
      ${runs.length ? runs.map(r => `<div class="row awayrow"><span class="grow">${esc(r.from === r.to ? dayName(r.from) : `${dayName(r.from)} – ${dayName(r.to)}`)}</span>
        <button class="link" data-tmawayx="${r.from}|${r.to}" title="${tr("Take these days off the list", "Ta bort de här dagarna från listan", "Deze dagen van de lijst halen")}" aria-label="${tr("Take these days off the list", "Ta bort de här dagarna från listan", "Deze dagen van de lijst halen")}">✕</button></div>`).join("")
        : `<p class="small mut">${tr("None coming up", "Inga på gång", "Geen binnenkort")}</p>`}
      <form class="field" data-form="away"><span class="lab">${tr("Add", "Lägg till", "Toevoegen")}</span><div class="row">
        <input type="date" name="from" min="${today}" value="${today}" aria-label="${tr("From", "Från", "Van")}"><span class="mut">–</span><input type="date" name="to" min="${today}" value="${today}" aria-label="${tr("To", "Till", "Tot")}">
        <button class="btn small">${tr("Add", "Lägg till", "Toevoegen")}</button></div>
        <div class="small mut">${tr("A trip, a wedding, a week of other exams: no study on those days, and your streak is safe.", "En resa, ett bröllop, en vecka med andra tentor: inget plugg de dagarna, och din svit är säker.", "Een reis, een bruiloft, een week met andere tentamens: geen studie op die dagen, en je reeks is veilig.")}</div></form></div>
    ${plans.length ? `<div class="card field"><h3>${tr("What to cover", "Vad som ska ingå", "Wat erin moet")}</h3>${plans.map(r => { const a = n.aims[r.id] || "good", st = n.starts[r.id] || "";
        return `<div class="field coverrow"><div>${esc(r.name)}</div><div class="seg" data-tmaim="${esc(r.id)}">${["pass", "good", "top"].map(x => `<button data-v="${x}" class="${a === x ? "on" : ""}">${aimName(x)}</button>`).join("")}</div>
          <div class="row"><label class="check"><input type="checkbox" data-tmstart="${esc(r.id)}" ${st ? "checked" : ""}><span>${tr("Not before", "Inte före", "Niet voor")}</span></label>
          ${st ? `<input type="date" value="${esc(st)}" data-tmstartday="${esc(r.id)}" aria-label="${esc(tr(`Not before, for ${r.name}`, `Inte före, för ${r.name}`, `Niet voor, voor ${r.name}`))}">` : ""}</div></div>` }).join("")}</div>` : ""}
    <p class="small mut">${tr("Your study page takes these the next time it opens. Your calendar file is on your study page, under Settings → Your time.", "Din studiesida tar dessa nästa gång den öppnas. Din kalenderfil finns på din studiesida, under Inställningar → Din tid.", "Je studiepagina neemt deze over zodra hij weer opent. Je agendabestand staat op je studiepagina, onder Instellingen → Je tijd.")}</p>`;
}

/** Study reminders, set here (RemindersSettings in TimeSettings.swift; the page's Settings → Your time → Study reminders),
 *  through remind_share (GET/POST /remind): held until a page has said how they're set (at > 0), so a default here never
 *  undoes a choice made there. This app has no page out of sight: a change here reaches the page the next time it opens. */
function remindNow() {
  const d = { on: false, via: "app", skipDone: true, stopAfterExam: true, pause: "", together: true, sound: true, say: { step: true, left: true, exam: true }, times: ["18:00"] };
  const r = Object.assign(d, (S.remindShare && S.remindShare.remind) || {}); r.say = Object.assign({ step: true, left: true, exam: true }, r.say || {});
  return r;
}
async function remindSet(f) {
  const r = remindNow(); f(r);
  await call("set_remind_share", { remind: r }).catch(() => {});
  S.remindShare = await call("remind_share").catch(() => S.remindShare); render();
}
function remindSettings() {
  if (!(S.remindShare && +S.remindShare.at > 0)) return `<div class="field"><span class="lab">${tr("Set them here", "Ställ in dem här", "Stel ze hier in")}</span><div class="row">
      <span class="small mut grow">${tr("Open your study page once, and your reminders show here to change.", "Öppna din studiesida en gång, så visas dina påminnelser här och kan ändras.", "Open je studiepagina één keer, dan staan je herinneringen hier om te wijzigen.")}</span>
      <button class="btn small" data-act="study">${tr("Open study page", "Öppna studiesidan", "Studiepagina openen")}</button></div></div>`;
  const r = remindNow(), box = (k, l) => `<label class="check field"><input type="checkbox" data-rem="${k}" ${r[k] ? "checked" : ""}><span>${l}</span></label>`;
  const times = Array.isArray(r.times) && r.times.length ? r.times : ["18:00"];
  return `<label class="check field"><input type="checkbox" data-rem="on" ${r.on ? "checked" : ""}><span>${tr("Remind me to study", "Påminn mig om att plugga", "Herinner me aan studeren")}<br>
      <span class="small mut">${tr("A notification at the times you choose, saying where each plan has got to, on the days your schedule gives a plan. They arrive while Simeon is open. A change here reaches your study page the next time it opens.", "En notis vid de tider du väljer, som säger var varje plan är, de dagar ditt schema ger en plan. De kommer medan Simeon är öppen. En ändring här når din studiesida nästa gång den öppnas.", "Een melding op de tijden die je kiest, met waar elk plan staat, op de dagen die je schema aan een plan geeft. Ze komen terwijl Simeon open is. Een wijziging hier komt op je studiepagina zodra die weer opent.")}</span></span></label>
    ${r.on ? `<div class="field"><span class="lab">${tr("Send them from", "Skicka dem från", "Versturen vanuit")}</span><div class="seg" data-remvia>
        ${[["app", tr("Simeon app", "Simeon-appen", "Simeon-app")], ["browser", tr("Your browser", "Din webbläsare", "Je browser")], ["both", tr("Both", "Båda", "Allebei")]].map(([v, l]) => `<button data-v="${v}" class="${r.via === v ? "on" : ""}">${l}</button>`).join("")}</div></div>
      <div class="field"><span class="lab">${tr("At", "Klockan", "Om")}</span><div class="row">${times.map((t, i) => `<input type="time" value="${esc(t)}" data-remtime="${i}" aria-label="${tr("At", "Klockan", "Om")}">${times.length > 1 ? `<button class="link" data-remtimex="${i}" aria-label="${tr("Remove", "Ta bort", "Verwijderen")}">✕</button>` : ""}`).join("")}
        ${times.length < 8 ? `<button class="btn small quiet" data-act="remTimeAdd">${tr("+ Add a time", "+ Lägg till en tid", "+ Tijd toevoegen")}</button>` : ""}</div></div>
      <div class="field"><span class="lab">${tr("Pause until", "Pausa till", "Pauzeren tot")}</span><div class="row">${/^\d{4}-\d{2}-\d{2}$/.test(r.pause || "")
        ? `<input type="date" min="${isoOf(new Date())}" value="${esc(r.pause)}" data-rempause aria-label="${tr("Pause until", "Pausa till", "Pauzeren tot")}"><button class="btn small quiet" data-act="remResume">${tr("Resume now", "Fortsätt nu", "Nu hervatten")}</button>`
        : `<button class="btn small quiet" data-act="remPause">${tr("Pause…", "Pausa…", "Pauzeren…")}</button>`}</div></div>
      <div class="field"><span class="lab">${tr("What they say", "Vad de säger", "Wat erin staat")}</span><div class="row">
        ${[["step", tr("The next day", "Nästa dag", "De volgende dag")], ["left", tr("Questions to go", "Frågor kvar", "Vragen te gaan")], ["exam", tr("Days to the exam", "Dagar till tentan", "Dagen tot het tentamen")]].map(([k, l]) => `<label class="check"><input type="checkbox" data-remsay="${k}" ${r.say[k] !== false ? "checked" : ""}><span>${l}</span></label>`).join("")}</div></div>
      ${box("skipDone", tr("Not once I've studied that day", "Inte när jag redan har pluggat den dagen", "Niet als ik die dag al heb gestudeerd"))}
      ${box("together", tr("One reminder when plans share a time", "En påminnelse när planer har samma tid", "Eén herinnering als plannen dezelfde tijd hebben"))}
      ${box("stopAfterExam", tr("Stop after each plan's exam", "Sluta efter varje plans tenta", "Stoppen na het tentamen van elk plan"))}
      ${box("sound", tr("With a sound", "Med ljud", "Met geluid"))}
      <p class="small mut">${tr("A plan can have its own times on your study page.", "En plan kan ha egna tider på din studiesida.", "Een plan kan eigen tijden hebben op je studiepagina.")}</p>` : ""}`;
}

/** Put a day back (PutBackSetting in TimeSettings.swift): the days there's a copy of, and one put back by the study page the
 *  next time it's open (GET /backup/ask), merged as its own Restore… does: anything newer is kept. */
function putBack() {
  const R = S.restore || { days: [] }, days = R.days || [], asked = R.ask && R.ask.day;
  return `<div class="field"><span class="lab">${tr("Put a day back", "Lägg tillbaka en dag", "Een dag terugzetten")}</span>
    ${asked ? `<div class="row"><span class="small grow">${esc(tr(`Your study page puts back ${dayName(asked, 1)} the next time it's open.`, `Din studiesida lägger tillbaka ${dayName(asked, 1)} nästa gång den är öppen.`, `Je studiepagina zet ${dayName(asked, 1)} terug zodra hij weer open is.`))}</span>
      <button class="btn small quiet" data-act="putBackCancel">${tr("Cancel", "Avbryt", "Annuleren")}</button></div>` : ""}
    ${S.putBackDay ? `<div class="card"><b>${esc(tr(`Put back ${dayName(S.putBackDay, 1)}?`, `Lägga tillbaka ${dayName(S.putBackDay, 1)}?`, `${dayName(S.putBackDay, 1)} terugzetten?`))}</b>
        <div class="small mut" style="margin:4px 0 8px">${tr("Your study page opens and puts it back. Anything newer there is kept.", "Din studiesida öppnas och lägger tillbaka den. Allt nyare där finns kvar.", "Je studiepagina opent en zet hem terug. Alles wat daar nieuwer is, blijft.")}</div>
        <div class="row"><button class="btn small primary" data-act="putBackYes">${tr("Put back", "Lägg tillbaka", "Terugzetten")}</button><button class="btn small quiet" data-act="putBackNo">${tr("Cancel", "Avbryt", "Annuleren")}</button></div></div>`
      : days.length ? `<div class="row"><select data-putbackday aria-label="${tr("Put a day back", "Lägg tillbaka en dag", "Een dag terugzetten")}">${days.map(d => `<option value="${esc(d)}">${esc(dayName(d, 1))}</option>`).join("")}</select>
        <button class="btn small" data-act="putBackAsk">${tr("Put back…", "Lägg tillbaka…", "Terugzetten…")}</button></div>`
      : `<div class="small mut">${tr("No days kept yet", "Inga dagar sparade än", "Nog geen dagen bewaard")}</div>`}
    <div class="small mut">${tr("Your progress as it was at the end of a day, put back into your study page. Anything newer there is kept, so nothing is lost.", "Dina framsteg som de var i slutet av en dag, tillbaka på din studiesida. Allt nyare där finns kvar, så inget går förlorat.", "Je voortgang zoals die aan het eind van een dag was, terug op je studiepagina. Alles wat daar nieuwer is, blijft, dus er gaat niets verloren.")}</div></div>`;
}

/** The home screen with no exams on the season yet: the way into it, on the page (SeasonSetupCard in TodayViews.swift). */
function seasonSetup(first) {
  const plan = seasonAddable().length > 0;
  return `<div class="seasonsetup"><span class="seasonic">${icon("calendar", 18)}</span>
    <div class="grow"><b>${tr("Set up this exam season", "Lägg upp den här tentaperioden", "Stel deze tentamenperiode in")}</b>
      <span>${plan ? tr("Add the plan you have, and write down your other exams.", "Lägg till planen du har, och skriv upp dina andra tentor.", "Voeg het plan toe dat je hebt, en schrijf je andere tentamens op.") : tr("Write down your exams. You can build their plans whenever you're ready.", "Skriv upp dina tentor. Du kan bygga planerna när du är redo.", "Schrijf je tentamens op. Je kunt de plannen maken wanneer je er klaar voor bent.")}</span></div>
    <button class="btn${first ? " primary" : ""}" data-act="seasonSheet">${tr("Set up", "Lägg upp", "Instellen")}</button></div>`;
}
function seasonRowsNow() { return seasonRowsList().length > 0 }

/** This exam season, set up here (SeasonSheet in TodayViews.swift; the page's Edit and Add an exam): each exam's date to
 *  change, an exam written down to build or take off, and Add an exam. A change goes to the page through season_share
 *  (GET/POST /season); a plan's new date is put in on the page through Changes to this plan, so it can be undone there.
 *  A name is changed by pressing it. × on a plan asks: Hide (its marks kept, with Undo) or Delete (delete_plan). */
function seasonAsk(id, name, past) {
  const busy = S.ssDeleting === id;
  return `<div class="ssask"><p class="small mut">${past
      ? tr(`Delete ${esc(name)}? The plan goes, and so does all your progress on it. This can't be undone.`, `Radera ${esc(name)}? Planen försvinner, och alla dina framsteg i den också. Det går inte att ångra.`, `${esc(name)} verwijderen? Het plan verdwijnt, en al je voortgang erin ook. Dit kan niet ongedaan worden gemaakt.`)
      : tr("Hide takes it off your home screen and keeps the plan and your marks. Delete removes the plan and all your progress on it, and can't be undone.", "Dölj tar bort den från startskärmen och behåller planen och dina poäng. Radera tar bort planen och alla dina framsteg i den, och går inte att ångra.", "Verbergen haalt het van je beginscherm en bewaart het plan en je punten. Verwijderen wist het plan en al je voortgang erin, en kan niet ongedaan worden gemaakt.")}</p>
    <div class="row">${past ? "" : `<button class="btn small" data-sshide="${esc(id)}"${S.ssDeleting ? " disabled" : ""}>${tr("Hide", "Dölj", "Verbergen")}</button>`}
      <button class="btn small danger" data-ssdelete="${esc(id)}"${S.ssDeleting ? " disabled" : ""}>${busy ? tr("Deleting…", "Raderar…", "Verwijderen…") : tr("Delete the plan", "Radera planen", "Het plan verwijderen")}</button>
      <button class="btn small quiet" data-act="ssAskNo"${S.ssDeleting ? " disabled" : ""}>${tr("Cancel", "Avbryt", "Annuleren")}</button></div></div>`;
}
function seasonSheet() {
  const rows = seasonRowsList(), today = isoOf(new Date()), more = seasonAddable();
  const addRow = p => `<div class="ssrow"><span class="grow"><span>${esc(p.name)}</span><small class="mut">${esc((p.exam >= today && countdown(p.exam)) || tr("No date yet", "Inget datum än", "Nog geen datum"))}</small></span>
      <button class="btn small" data-ssaddplan="${esc(p.id)}" aria-label="${esc(tr(`Add ${p.name}`, `Lägg till ${p.name}`, `${p.name} toevoegen`))}">${tr("Add", "Lägg till", "Toevoegen")}</button></div>`;
  const row = r => `<div class="ssrow"><i style="background:${esc(r.colour || "var(--line)")}"></i>
      <span class="grow">${S.ssNaming === r.id
        ? `<input type="text" maxlength="80" value="${esc(r.name)}" data-ssname="${esc(r.id)}" aria-label="${tr("Name", "Namn", "Naam")}">`
        : `<button class="ssname" data-ssrename="${esc(r.id)}" title="${tr("Rename it", "Byt namn på den", "Naam wijzigen")}" aria-label="${esc(tr(`Rename ${r.name}`, `Byt namn på ${r.name}`, `Naam van ${r.name} wijzigen`))}"><span>${esc(r.name)}</span><i aria-hidden="true">✎</i></button>`}<small class="mut">${r.plan ? esc(countdown(r.date) || tr("No date yet", "Inget datum än", "Nog geen datum")) : tr("No plan yet", "Ingen plan än", "Nog geen plan")}</small></span>
      <input type="date" min="${today}" value="${esc(r.date)}" data-ssdate="${esc(r.id)}" data-plan-row="${r.plan ? 1 : ""}" aria-label="${esc(tr(`Exam date for ${r.name}`, `Tentadatum för ${r.name}`, `Tentamendatum voor ${r.name}`))}">
      ${r.plan && !r.date ? `<button class="btn small" data-ssfinish="${esc(r.id)}" title="${tr("It's over: it leaves Today and takes none of your time", "Den är över: den lämnar I dag och tar ingen av din tid", "Het is voorbij: het verdwijnt uit Vandaag en kost je geen tijd")}">${tr("Finish", "Avsluta", "Afronden")}</button>` : ""}
      ${r.plan ? "" : `<button class="btn small" data-seasonbuild="${esc(r.id)}">${tr("Build", "Bygg", "Maak")}</button>`}
      <button class="link" ${r.plan ? `data-ssask` : `data-ssx`}="${esc(r.id)}"${S.ssDeleting ? " disabled" : ""} title="${r.plan ? tr("Hide or delete it", "Dölj eller radera den", "Verbergen of verwijderen") : tr("Take it off the list", "Ta bort den från listan", "Van de lijst halen")}" aria-label="${esc(tr(`Remove ${r.name}`, `Ta bort ${r.name}`, `${r.name} verwijderen`))}">✕</button></div>${r.plan && S.ssAsk === r.id ? seasonAsk(r.id, r.name, false) : ""}`;
  return `<div class="scrim"><div class="sheet season" role="dialog" aria-label="${tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode")}"><div class="sheetbody">
    <h3 style="margin-top:0">${tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode")}</h3>
    <p class="mut small">${tr("Write down your exams. You can build their plans whenever you're ready.", "Skriv upp dina tentor. Du kan bygga planerna när du är redo.", "Schrijf je tentamens op. Je kunt de plannen maken wanneer je er klaar voor bent.")}</p>
    ${rows.length ? rows.map(row).join("") : more.length ? "" : `<p class="mut small">${tr("Nothing on it yet.", "Inget på den än.", "Er staat nog niets op.")}</p>`}
    ${more.length ? `<div class="ssplans"><b>${tr("Add a plan you have", "Lägg till en plan du har", "Een plan toevoegen dat je hebt")}</b>${more.map(addRow).join("")}</div>` : ""}
    ${seasonPastHTML()}
    <form class="ssadd" data-form="season"><b>${tr("Add an exam", "Lägg till en tenta", "Een tentamen toevoegen")}</b>
      <div class="row"><input type="text" name="name" style="flex:1" placeholder="${tr("The exam, as you'd call it", "Tentan, som du kallar den", "Het tentamen, zoals jij het noemt")}">
      <input type="date" name="date" min="${today}" aria-label="${tr("Exam date, if you know it", "Tentadatum, om du vet det", "Tentamendatum, als je het weet")}"><button class="btn">${tr("Add", "Lägg till", "Toevoegen")}</button></div>
      ${S.ssHid ? `<small class="mut">${esc(tr(`${S.ssHid.name} is hidden. Your marks are kept.`, `${S.ssHid.name} är dold. Dina poäng finns kvar.`, `${S.ssHid.name} is verborgen. Je punten blijven bewaard.`))} <button type="button" class="link" data-act="ssUnhide">${tr("Undo", "Ångra", "Ongedaan maken")}</button></small>` : S.seasonSaid ? `<small class="mut">${esc(S.seasonSaid)}</small>` : ""}</form></div>
    <div class="sheetfoot"><button class="btn quiet" data-act="seasonMore">${tr("Open the season on your study page", "Öppna tentaperioden på din studiesida", "De tentamenperiode openen op je studiepagina")}</button><span class="grow"></span>
      <button class="btn primary" data-act="seasonDone">${tr("Done", "Klar", "Klaar")}</button></div></div></div>`;
}
/** Past exams, folded away (the Mac's SeasonSheet; the page's seasonPastHTML): how far each got, and Bring back with a new
 *  date and a clean start or not, which goes to the page through season_share's `bring`. */
function seasonPastHTML() {
  const past = (S.today && S.today.seasonPast) || []; if (!past.length) return "";
  const today = isoOf(new Date()), soon = (() => { const d = new Date(); d.setDate(d.getDate() + 30); return isoOf(d) })();
  const row = p => { const when = p.date ? dayName(p.date, 0) : tr("Finished", "Avslutad", "Afgerond"), open = S.bringing === p.id;
    return `<div class="pastrow"><div class="row"><span class="grow"><span>${esc(p.name)}</span><small class="mut">${esc(when)} · ${tr(`${p.done} of ${p.total} questions`, `${p.done} av ${p.total} frågor`, `${p.done} van ${p.total} vragen`)}</small></span>
      ${open ? "" : `<button class="btn small" data-bring="${esc(p.id)}">${tr("Bring back", "Ta tillbaka", "Terughalen")}</button>
      <button class="link" data-ssask="${esc(p.id)}"${S.ssDeleting ? " disabled" : ""} title="${tr("Delete it", "Radera den", "Verwijderen")}" aria-label="${esc(tr(`Remove ${p.name}`, `Ta bort ${p.name}`, `${p.name} verwijderen`))}">✕</button>`}</div>
      ${!open && S.ssAsk === p.id ? seasonAsk(p.id, p.name, true) : ""}
      ${open ? `<div class="bringform"><div class="row"><span class="small mut">${tr("New exam date", "Nytt tentadatum", "Nieuwe tentamendatum")}</span><input type="date" min="${today}" value="${soon}" data-bringdate aria-label="${tr("New exam date", "Nytt tentadatum", "Nieuwe tentamendatum")}"></div>
        <label class="check"><input type="checkbox" data-bringclean checked><span>${tr("Start clean. Your old marks are kept to look back at.", "Börja från början. Dina gamla poäng sparas så att du kan titta tillbaka.", "Opnieuw beginnen. Je oude punten blijven bewaard om terug te kijken.")}</span></label>
        <div class="row"><button class="btn small primary" data-act="bringYes">${tr("Bring back", "Ta tillbaka", "Terughalen")}</button><button class="btn small quiet" data-act="bringNo">${tr("Cancel", "Avbryt", "Annuleren")}</button></div></div>` : ""}</div>`; };
  return `<div class="pastexams"><button class="link" data-act="pastOpen" aria-expanded="${!!S.pastOpen}">${S.pastOpen ? "▾" : "▸"} ${tr(`Past exams (${past.length})`, `Tidigare tentor (${past.length})`, `Eerdere tentamens (${past.length})`)}</button>
    ${S.pastOpen ? past.map(row).join("") : ""}</div>`;
}
/** A name written down that's a plan already there (the page's seasonMatch). */
function seasonMatch(name, rows) {
  const norm = x => String(x || "").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ""), n = norm(name); if (n.length < 3) return null;
  return rows.find(r => { const m = norm(r.name); return m.length >= 3 && (m === n || (Math.min(m.length, n.length) >= 4 && (m.includes(n) || n.includes(m)))) }) || null;
}
/** Changed here: the whole list (or as it is), a plan's date moved, or which exam Build was pressed for. */
async function seasonSet(o) {
  await call("set_season_share", Object.assign({ pageAt: +(S.today && S.today.seasonAt) || 0 }, o)).catch(() => {});
  S.seasonShare = await call("season_share").catch(() => S.seasonShare); todayHere(); render();
}
async function seasonBase() { const b = await call("season_base").catch(() => null); return Array.isArray(b) ? b : [] }

function home() {
  const plans = S.plans || [];
  const loading = S.plans == null;
  const hasPlans = plans.length || (S.today && (S.today.plans || []).length);
  if (!loading && !hasPlans) return firstRun();
  const t = S.today, todayIso = isoOf(new Date());
  const todayEmpty = t ? !(t.plans || []).length : !plans.length;
  const waiting = t && t.plans ? t.plans.filter(p => { const d = (todayIso === t.date ? p.today : p.next) || {}; return !(p.finished || (todayIso === t.date && (d.total === 0 ? p.studied > 0 : d.done >= d.total))) }) : plans;
  const total = t && t.plans ? t.plans.length : plans.length;
  const sub = loading ? "" : !waiting.length ? (total ? tr("All done for today. Nice.", "Allt klart för i dag. Snyggt.", "Alles klaar voor vandaag. Mooi.") : "")
    : waiting.length === 1 ? (total === 1 ? tr("Your plan is waiting for you.", "Din plan väntar på dig.", "Je plan wacht op je.") : tr(`${esc(waiting[0].name)} is waiting for you.`, `${esc(waiting[0].name)} väntar på dig.`, `${esc(waiting[0].name)} wacht op je.`))
    : tr(`${waiting.length} plans are waiting for you.`, `${waiting.length} planer väntar på dig.`, `${waiting.length} plannen wachten op je.`);
  const resume = S.job && S.job.canContinue && !S.job.running ? `<div class="card" style="margin-top:22px"><h3>${tr("A plan is half-built", "En plan är halvbyggd", "Een plan is half af")}</h3>
    <p class="mut small">${tr("Everything so far is kept. Carry on from where it stopped.", "Allt hittills är sparat. Fortsätt där det stannade.", "Alles tot nu toe is bewaard. Ga verder waar het stopte.")}</p>
    <div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="forget">${tr("Start over", "Börja om", "Opnieuw beginnen")}</button><button class="btn primary" data-act="continue">${tr("Continue building", "Fortsätt bygga", "Verder maken")}</button></div></div>` : "";
  const resumeUpdate = S.job && S.job.canContinueUpdate && !S.job.running ? `<div class="card" style="margin-top:22px"><h3>${tr(`An update is half-done: ${esc(planName(S.job.pendingUpdate))}`, `En uppdatering är halvklar: ${esc(planName(S.job.pendingUpdate))}`, `Een update is half af: ${esc(planName(S.job.pendingUpdate))}`)}</h3>
    <p class="mut small">${tr("Everything so far is kept. Carry on from where it stopped.", "Allt hittills är sparat. Fortsätt där det stannade.", "Alles tot nu toe is bewaard. Ga verder waar het stopte.")}</p>
    <div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="forgetUpdate">${tr("Throw it away", "Släng den", "Weggooien")}</button><button class="btn primary" data-act="continueUpdate">${tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken")}</button></div></div>` : "";
  return `<div class="wrap home">${topBar("", false)}
    ${countsCard()}
    <div class="homebody">
    <div class="hello"><canvas class="simeon bob"></canvas><div><h1>${greeting()}</h1>${sub ? `<p>${sub}</p>` : ""}</div></div>
    ${todayCard()}${seasonRowsNow() ? seasonCard() : seasonSetup(todayEmpty)}${resume}${resumeUpdate}${S.seasonSheet ? seasonSheet() : ""}
    ${homeChat()}
    <div class="homerow">
      ${todayEmpty && seasonRowsNow() ? `<button class="btn primary" data-go="build" title="${tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")}">${icon("plus", 14)}${tr("Build a plan", "Bygg en plan", "Maak een plan")}</button>`
        : `<button class="btn" data-go="build" title="${tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")}">${icon("plus", 14)}${tr("New plan", "Ny plan", "Nieuw plan")}</button>`}
      <button class="btn" data-act="study" title="${tr("Open your study plans", "Öppna dina studieplaner", "Open je studieplannen")}">${tr("My plans", "Mina planer", "Mijn plannen")}</button>
      ${doMore()}
    </div>
    </div>
    ${serverNote()}
  </div>`;
}

/** A plan's name, from its id, for a line about it (its id when it isn't listed). */
function planName(id) {
  const p = (S.plans || []).find(x => x.id === id);
  return p ? p.name : id || "";
}

/** The home chat's answer: its [[open:plan/page]] tags as buttons. */
function chatAnswer(a) {
  return rich(a).replace(/\[\[open:([A-Za-z0-9_-]+)(?:\/([A-Za-z0-9_/-]+))?\]\]/g, (m, plan, page) => {
    const p = (S.plans || []).find(x => x.id === plan);
    return `<button class="btn small" data-open="${plan}" data-page="${page || "dash"}">${esc(p ? p.name : plan)} →</button>`;
  });
}

/** Do more: everything that isn't today's study, one button opening them, each with a line (DoMore in TodayViews.swift). */
function doMore() {
  const item = (attr, ic, h, line) => `<button ${attr}><span class="dmic">${icon(ic, 14)}</span><span><b>${h}</b><span>${line}</span></span></button>`;
  return `<div class="domore${S.more ? " open" : ""}"><button class="btn" data-act="more" aria-expanded="${!!S.more}">${tr("Do more", "Gör mer", "Meer doen")}${icon("chevdown", 12)}</button>
    ${S.more ? `<div class="dmmenu">
      ${item('data-act="seasonSheet"', "calendar", tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode"), tr("Your exams and your time, in one place", "Dina tentor och din tid, på ett ställe", "Je tentamens en je tijd, op één plek"))}
      ${item('data-go="cards"', "cards", tr("Make flashcards", "Gör flashcards", "Flashcards maken"), tr("A deck from a plan, or only the topics you pick", "En kortlek från en plan, eller bara ämnena du väljer", "Een stapel uit een plan, of alleen de onderwerpen die je kiest"))}
      ${item('data-go="summary"', "doc", tr("Make a summary", "Gör en sammanfattning", "Een samenvatting maken"), tr("A whole course on a few pages, for the day before", "En hel kurs på några sidor, för dagen innan", "Een hele cursus op een paar pagina's, voor de dag ervoor"))}
      ${item('data-go="update"', "update", tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken"), tr("New lectures or a moved exam, your progress kept", "Nya föreläsningar eller en flyttad tenta, dina framsteg kvar", "Nieuwe colleges of een verzet tentamen, je voortgang blijft"))}
      ${item('data-act="shareSimeon"', "share", tr("Tell a friend", "Tipsa en kompis", "Tip een vriend"), tr("A link to Simeon, to send on", "En länk till Simeon, att skicka vidare", "Een link naar Simeon, om door te sturen"))}
      ${item('data-act="tour"', "sparkles", tr("Getting started", "Kom igång", "Aan de slag"), tr("The walk-through again", "Genomgången igen", "De rondleiding opnieuw"))}
      ${item('data-act="support"', "heart", tr("Support Simeon", "Stöd Simeon", "Steun Simeon"), tr("He's free; a coffee keeps him going", "Han är gratis; en kaffe håller honom igång", "Hij is gratis; een koffie houdt hem draaiende"))}
      ${item('data-act="help"', "lifebuoy", tr("Help", "Hjälp", "Hulp"), tr("Every feature, with search", "Varje funktion, med sökning", "Elke functie, met zoeken"))}
      ${item('data-act="changelog"', "update", tr("All updates", "Alla uppdateringar", "Alle updates"), tr("Everything new in Simeon, newest first", "Allt nytt i Simeon, nyast först", "Alles wat nieuw is in Simeon, nieuwste eerst"))}
      ${item('data-act="showFolder"', "doc", tr("Show Simeon's folder", "Visa Simeons mapp", "Toon de map van Simeon"), tr("Where your plans are kept", "Där dina planer sparas", "Waar je plannen staan"))}
      ${item('data-act="email"', "bubble", tr("Email Simeon", "Mejla Simeon", "Mail Simeon"), tr("A question, or an idea", "En fråga, eller en idé", "Een vraag, of een idee"))}
      ${item('data-act="bug"', "bubble", tr("Report a bug", "Rapportera ett fel", "Bug melden"), tr("An email to Sam, the version filled in", "Ett mejl till Sam, versionen redan ifylld", "Een mail aan Sam, de versie al ingevuld"))}
    </div>` : ""}</div>`;
}

/** Before there are plans: a welcome, Getting started as a short list (the step to do next the one orange
 *  button), and the example plan for a look around first (firstHome in ContentView.swift). */
function firstRun() {
  const name = (S.info.name || "").trim(), c = S.conn, connected = !!(c && c.path && c.signedIn !== false);
  const making = !!(S.job && S.job.running && S.job.kind === "build") || (S.buildOnArrival && S.canvas.phase === "exporting");   // the walk-through's plan, on its way
  const step = (done, next, h, line, btn) => `<div class="ststep${done ? " done" : ""}${next ? " next" : ""}"><span class="tick">${done ? icon("check", 12) : ""}</span>
    <div class="grow"><b>${h}</b>${line && !done ? `<span>${line}</span>` : ""}</div>${done ? "" : btn || ""}</div>`;
  return `<div class="wrap home">${topBar("", false)}
    ${countsCard()}
    <div class="homebody first">
    <div class="hello"><canvas class="simeon bob"></canvas><div><h1>${name ? tr(`Welcome, ${esc(name)}.`, `Välkommen, ${esc(name)}.`, `Welkom, ${esc(name)}.`) : tr("Welcome to Simeon.", "Välkommen till Simeon.", "Welkom bij Simeon.")}</h1>
      <p>${making ? tr("Your first plan is on its way.", "Din första plan är på väg.", "Je eerste plan is onderweg.") : connected ? tr("One thing left before we start: your first course.", "En sak kvar innan vi börjar: din första kurs.", "Nog één ding voordat we beginnen: je eerste cursus.") : tr("Two things left before we start.", "Två saker kvar innan vi börjar.", "Nog twee dingen voordat we beginnen.")}</p></div></div>
    <div class="sthead"><span>${tr("GETTING STARTED", "KOM IGÅNG", "AAN DE SLAG")}</span><span>${tr(`${connected ? 2 : 1} of 3 done`, `${connected ? 2 : 1} av 3 klara`, `${connected ? 2 : 1} van 3 klaar`)}</span></div>
    <div class="stlist">
      ${step(true, false, tr("Meet Simeon", "Träffa Simeon", "Maak kennis met Simeon"))}
      ${step(connected, false, tr(`Connect ${who()}`, `Anslut ${who()}`, `Verbind ${who()}`), tr("So he can read your course", "Så att han kan läsa din kurs", "Zodat hij je cursus kan lezen"),
        c ? connectButton(c, "btn") : `<button class="btn" disabled>${tr("Checking…", "Kontrollerar…", "Controleren…")}</button>`)}
      ${making ? step(false, true, tr("Your first plan is being built", "Din första plan byggs", "Je eerste plan wordt gemaakt"), tr("I'll tell you when it's ready. Your exams can go in meanwhile.", "Jag säger till när den är klar. Dina tentor kan du lägga in under tiden.", "Ik laat het weten als het klaar is. Je tentamens kun je intussen invullen."),
        S.canvas.phase === "exporting" ? `<button class="btn" data-go="canvas">${tr("Show", "Visa", "Tonen")}</button>` : "") : step(false, true, tr("Build your first plan", "Bygg din första plan", "Maak je eerste plan"), tr("Pick a course and an exam date, then leave it running.", "Välj en kurs och ett tentadatum, och låt det sedan gå.", "Kies een cursus en een tentamendatum, en laat het dan lopen."),
        `<button class="btn primary" data-go="build">${icon("plus", 14)}${tr("Build a plan", "Bygg en plan", "Maak een plan")}</button>`)}
    </div>
    ${seasonRowsNow() ? seasonCard() : seasonSetup(making)}
    <div class="trycard"><div class="grow"><b>${tr("Not sure yet? Look around first.", "Osäker än? Titta runt först.", "Nog niet zeker? Kijk eerst rond.")}</b>
      <span>${tr("An example plan, a week in, with its exam a few weeks off.", "En exempelplan, en vecka in, med tentan om några veckor.", "Een voorbeeldplan, een week op weg, met het tentamen over een paar weken.")}</span></div>
      <button class="btn" data-act="demo">${tr("Try the example", "Prova exemplet", "Probeer het voorbeeld")}</button></div>
    ${homeChat()}
    </div>
    ${serverNote()}
  </div>`;
}

/** When the assistant isn't installed or signed in: a card saying so, with the way to fix it. */
function connectNudge() {
  const c = S.conn;
  if (!c || (c.path && c.signedIn !== false)) return "";
  return `<div class="card" style="margin-bottom:14px"><h3>${c.path ? tr(`Sign in to ${c.name}`, `Logga in i ${c.name}`, `Log in bij ${c.name}`) : tr(`First, ${c.name}`, `Först ${c.name}`, `Eerst ${c.name}`)}</h3>
    <p class="mut small">${tr(`Simeon works through ${c.name} on your own ${c.account} account.`, `Simeon arbetar genom ${c.name} på ditt eget ${c.account}-konto.`, `Simeon werkt via ${c.name} op je eigen ${c.account}-account.`)}</p>
    ${connectButton(c, "btn primary")}
    <button class="btn quiet" data-go="settings" data-tab="connection">${tr("More", "Mer", "Meer")}</button></div>`;
}

// ---------- building, updating, flashcards: a card at a time, then an Overview

function newFlow(kind) {
  const f = { kind, at: 0, reached: 0, advanced: false, source: "", plan: "", examDate: "", notes: "", notesFile: "", ownFiles: [], ownFolders: {}, imageHeavy: false, aim: "", aimSay: "", aimFor: "", aimOpen: false, goal: null,
    model: (S.info.settings && S.info.settings.model) || "", topics: [], allTopics: true, from: "plan" };
  if (kind === "build") call("newest_export").then(p => { if (p && !f.source) { f.source = p; render() } }).catch(() => {});
  return f;
}

/** The steps in order, the Overview last (BuildStep, UpdateStep, CardsStep). Advanced adds pictures and the model. */
function steps(f) {
  if (f.kind === "build") return f.advanced ? ["course", "exam", "focus", "aim", "files", "pictures", "model", "overview"] : ["course", "exam", "focus", "files", "overview"];   // your aim only in Advanced, as on the Mac
  // Change a plan (Update's one press is quickUpdateView): what to cover first, the latest from Canvas only if wanted
  if (f.kind === "update") return f.advanced ? ["plan", "aim", "know", "latest", "model", "overview"] : ["plan", "aim", "know", "latest", "overview"];
  if (f.kind === "summary") return ["plan", "from", "focus", "overview"];
  return ["plan", "from", "topics", "extra", "overview"];
}
const optionalStep = (f, s) => f.kind === "build" ? !["course", "aim", "overview"].includes(s) : f.kind === "update" ? (s === "latest" ? !f.source : s === "know" || (s === "aim" && !f.aimOpen && !f.aim && !f.aimSay)) : s === "extra" || s === "focus";

function base(p) { return String(p || "").split(/[\\/]/).pop() }
function courseName(p) { return base(p).replace(/\.zip$/i, "").replace(/^Simeon - /, "") }
function who() { return S.conn ? S.conn.name : ((S.info.settings || {}).assistant === "codex" ? "ChatGPT Codex" : "Claude Code") }

function stepTitle(f, s) {
  if (f.kind === "update") return { plan: tr("Which plan?", "Vilken plan?", "Welk plan?"), latest: tr("The latest from Canvas", "Det senaste från Canvas", "Het nieuwste uit Canvas"),
    know: tr("Anything to know?", "Något att veta?", "Nog iets om te weten?"), aim: tr("What to cover", "Vad som ska ingå", "Wat erin moet"), model: tr("Model and effort", "Modell och ansträngning", "Model en inspanning"), overview: tr("Overview", "Översikt", "Overzicht") }[s];
  if (f.kind === "summary") return { plan: tr("Which plan is it for?", "Vilken plan är den till?", "Voor welk plan is hij?"), from: tr("What should it come from?", "Vad ska den göras från?", "Waar moet hij vandaan komen?"),
    focus: tr("Anything to focus on?", "Något att fokusera på?", "Iets om op te focussen?"), overview: tr("Overview", "Översikt", "Overzicht") }[s];
  if (f.kind === "cards") return { plan: tr("Which plan are they for?", "Vilken plan är de till?", "Voor welk plan zijn ze?"), from: tr("What should they come from?", "Vad ska de göras från?", "Waar moeten ze vandaan komen?"),
    topics: tr("Which topics?", "Vilka ämnen?", "Welke onderwerpen?"), extra: tr("Anything else?", "Något mer?", "Nog iets?"), overview: tr("Overview", "Översikt", "Overzicht") }[s];
  return { course: tr("Your course", "Din kurs", "Je cursus"), exam: tr("Your exam", "Din tenta", "Je tentamen"), focus: tr("Anything to focus on?", "Något att fokusera på?", "Iets om op te focussen?"), aim: tr("What to cover", "Vad som ska ingå", "Wat erin moet"),
    files: tr("Your own files and notes", "Dina egna filer och anteckningar", "Je eigen bestanden en aantekeningen"), pictures: tr("Pictures", "Bilder", "Afbeeldingen"),
    model: tr("Model and effort", "Modell och ansträngning", "Model en inspanning"), overview: tr("Overview", "Översikt", "Overzicht") }[s];
}

const AIM_WHY = () => tr("This decides how much goes in the plan, and your time decides how long each day is.",
  "Det här avgör hur mycket som ingår i planen, och din tid avgör hur lång varje dag är.", "Dit bepaalt hoeveel er in het plan zit, en je tijd bepaalt hoe lang elke dag is.");
const aimName = a => ({ pass: tr("The essentials", "Det viktigaste", "Het belangrijkste"), good: tr("The full plan", "Hela planen", "Het hele plan"), top: tr("Everything", "Allt", "Alles") })[a] || "";

function stepWhy(f, s) {
  const w = who();
  if (s === "aim") return AIM_WHY();
  if (f.kind === "update") return {
    plan: tr("The plan keeps your progress: an update adds to it and corrects it, and never renames or removes a question.", "Planen behåller dina framsteg: en uppdatering lägger till och rättar, och byter aldrig namn på eller tar bort en fråga.", "Het plan houdt je voortgang: een update vult het aan en verbetert het, en hernoemt of verwijdert nooit een vraag."),
    latest: tr("Export the course again. Simeon compares it with the export the plan was built from.", "Exportera kursen igen. Simeon jämför den med exporten planen byggdes från.", "Exporteer de cursus opnieuw. Simeon vergelijkt hem met de export waar het plan van is gemaakt."),
    know: tr("Optional, in your own words — e.g. \"the exam moved to 14 January\" or \"we skipped Lecture 9\".", "Valfritt, med dina egna ord – t.ex. \"tentan flyttades till 14 januari\" eller \"vi hoppade över föreläsning 9\".", "Optioneel, in je eigen woorden — bijv. \"het tentamen is verschoven naar 14 januari\" of \"we hebben college 9 overgeslagen\"."),
    model: tr(`${w}'s own defaults are right for most updates. Choose from the list to override them.`, `${w}s egna standardval passar de flesta uppdateringar. Välj i listan för att ändra dem.`, `De standaardinstellingen van ${w} passen bij de meeste updates. Kies uit de lijst om ze te veranderen.`),
    overview: tr("Check it over, then update.", "Titta igenom det, och uppdatera sedan.", "Kijk het na, en werk dan bij.") }[s];
  if (f.kind === "summary") return {
    plan: tr("The summary goes in the plan: a page of its own, and first on Today the day before the exam.", "Sammanfattningen hamnar i planen: en egen sida, och först under I dag dagen före tentan.", "De samenvatting komt in het plan: een eigen pagina, en bovenaan Vandaag de dag voor het tentamen."),
    from: f.from === "plan" ? tr("The plan already holds the topics, the questions with their marking points and the formula sheet.", "Planen har redan ämnena, frågorna med rättningspunkter och formelbladet.", "Het plan bevat al de onderwerpen, de vragen met hun beoordelingspunten en het formuleblad.")
      : tr("Everything in the course export — every slide, reading and past paper, not only what made it into the plan.", "Allt i kursexporten – varje slide, text och gammal tenta, inte bara det som kom med i planen.", "Alles in de cursusexport — elke slide, tekst en elk oud tentamen, niet alleen wat in het plan terechtkwam."),
    focus: tr("Optional, in your own words — it's passed on as you write it. Every topic is still in it; this says where the words go.", "Valfritt, med dina egna ord – det skickas vidare som du skriver det. Alla ämnen finns ändå med; det här säger var orden hamnar.", "Optioneel, in je eigen woorden — het wordt doorgegeven zoals je het schrijft. Elk onderwerp blijft erin; dit zegt waar de woorden heen gaan."),
    overview: tr("Check it over, then make the summary.", "Titta igenom det, och gör sedan sammanfattningen.", "Kijk het na, en maak dan de samenvatting.") }[s];
  if (f.kind === "cards") return {
    plan: tr("Flashcards live in a plan: they get their own page in it, and go to Anki from there.", "Flashcards hör till en plan: de får en egen sida i den, och går till Anki därifrån.", "Flashcards horen bij een plan: ze krijgen daarin een eigen pagina, en gaan vandaar naar Anki."),
    from: f.from === "plan" ? tr("The plan already holds the questions, their model answers, the formula sheet and the topics.", "Planen har redan frågorna, lösningsförslagen, formelbladet och ämnena.", "Het plan bevat al de vragen, hun modelantwoorden, het formuleblad en de onderwerpen.")
      : tr("Everything in the course export — every slide, reading and past paper, not only what made it into the plan.", "Allt i kursexporten – varje slide, text och gammal tenta, inte bara det som kom med i planen.", "Alles in de cursusexport — elke slide, tekst en elk oud tentamen, niet alleen wat in het plan terechtkwam."),
    topics: tr("Untick any you don't want cards for.", "Bocka ur de du inte vill ha kort för.", "Vink uit waar je geen kaarten voor wilt."),
    extra: tr("Optional, in your own words — it's passed on as you write it.", "Valfritt, med dina egna ord – det skickas vidare som du skriver det.", "Optioneel, in je eigen woorden — het wordt doorgegeven zoals je het schrijft."),
    overview: tr("Check it over, then make the deck.", "Titta igenom det, och gör sedan kortleken.", "Kijk het na, en maak dan de stapel.") }[s];
  return {
    course: tr("Straight from Canvas, or an export you already have.", "Direkt från Canvas, eller en export du redan har.", "Rechtstreeks uit Canvas, of een export die je al hebt."),
    exam: tr(`So the plan runs up to it. Leave it, and ${w} reads it from the course.`, `Så att planen går fram till den. Lämna den, så läser ${w} den från kursen.`, `Zodat het plan ernaartoe loopt. Laat het leeg, dan haalt ${w} het uit de cursus.`),
    focus: tr("In your own words: what matters most, what to leave out, how you study.", "Med dina egna ord: vad som är viktigast, vad du kan hoppa över, hur du pluggar.", "In je eigen woorden: wat het belangrijkst is, wat je weg wilt laten, hoe je studeert."),
    files: tr("Papers Canvas doesn't have, and your own notes. Both optional.", "Tentor som inte finns på Canvas, och dina egna anteckningar. Båda valfria.", "Tentamens die Canvas niet heeft, en je eigen aantekeningen. Allebei optioneel."),
    pictures: tr("Most courses need only a light look at their pictures. A course built on diagrams and charts reads better with all of them.", "De flesta kurser behöver bara en snabb titt på bilderna. En kurs byggd på diagram läses bättre med alla.", "De meeste cursussen hebben maar een korte blik op hun afbeeldingen nodig. Een cursus vol diagrammen leest beter met allemaal."),
    model: tr(`${w}'s own defaults are right for most courses. Choose from the list to override them.`, `${w}s egna standardval passar de flesta kurser. Välj i listan för att ändra dem.`, `De standaardinstellingen van ${w} passen bij de meeste cursussen. Kies uit de lijst om ze te veranderen.`),
    overview: tr("Check it over, then build.", "Titta igenom det, och bygg sedan.", "Kijk het na, en maak dan het plan.") }[s];
}

function stepSummary(f, s) {
  const none = tr("None", "Inga", "Geen");
  const plan = (S.plans || []).find(x => x.id === f.plan);
  switch (s) {
    case "course": case "latest": return f.source ? esc(courseName(f.source)) : s === "latest" ? tr("Skipped: no new export", "Hoppades över: ingen ny export", "Overgeslagen: geen nieuwe export") : none;
    case "exam": return f.examDate ? esc(f.examDate) : tr(`${who()} reads it from the course`, `${who()} läser den från kursen`, `${who()} haalt het uit de cursus`);
    case "focus": case "know": case "extra": return f.notes ? esc(f.notes.slice(0, 80)) : f.kind === "summary" ? tr("the whole course, evenly", "hela kursen, jämnt", "de hele cursus, gelijk verdeeld") : none;
    case "aim": return [aimName(f.aim || "good"), esc(f.aimSay.slice(0, 50))].filter(Boolean).join(" · ");
    case "files": return f.ownFiles.length ? esc(f.ownFiles.map(base).join(", ")) : none;
    case "pictures": return f.imageHeavy ? tr("Every picture", "Varje bild", "Elke afbeelding") : tr("A light look", "En snabb titt", "Een korte blik");
    case "model": return esc(modelName(f.model)) + (f.extraChecks ? " · " + tr("Extra checks", "Extra kontroller", "Extra controles") : "");
    case "plan": return plan ? esc(plan.code ? `${plan.name} · ${plan.code}` : plan.name) : tr("none yet", "ingen än", "nog geen");
    case "from": return f.from === "plan" ? tr("The plan", "Planen", "Het plan") : tr("The course export", "Kursexporten", "De cursusexport");
    case "topics": { const all = ((plan && plan.topics) || []).length; return f.allTopics ? tr(`All ${all}`, `Alla ${all}`, `Alle ${all}`) : `${f.topics.length} / ${all}` }
  }
  return "";
}

/** Opus and Fable use much more of the student's usage than the everyday model (Assistant.heavyModel). */
function heavyModel(id) { return /opus|fable/i.test(id || "") }

/** The red line above Build my plan or Update my plan, in Advanced: what's on that uses much more of the student's usage. */
function heavyWarning(f) {
  if (!f.advanced || f.kind === "cards") return "";
  const h = [heavyModel(f.model) ? modelName(f.model) : "", f.extraChecks ? tr("Extra checks", "Extra kontroller", "Extra controles") : ""].filter(Boolean);
  if (!h.length) return "";
  const a = S.conn ? S.conn.account : "Claude", list = esc(h.join(", "));
  return usageWarning(h.length > 1
    ? tr(`${list} are both on. Together they multiply: this can use up several days of your ${a} usage, or all of it.`, `${list} är båda på. Tillsammans multipliceras de: det här kan ta flera dagars ${a}-användning, eller allt.`, `${list} staan allebei aan. Samen vermenigvuldigen ze: dit kan dagen van je ${a}-gebruik kosten, of alles.`)
    : tr(`${list} is on, and uses far more of your ${a} usage than an Easy build. On a big course it can use it all up.`, `${list} är på, och använder mycket mer av din ${a}-användning än ett enkelt bygge. På en stor kurs kan den ta slut.`, `${list} staat aan, en gebruikt veel meer van je ${a}-gebruik dan een eenvoudige build. Bij een grote cursus kan het helemaal op raken.`));
}

/** Ollama only: the model a plan would be built on, or this computer, is small for plans (assistant::ollama_small_warnings,
 *  in the Rust's words and language). Plain, never red: it's allowed, and never blocks anything. */
function ollamaNote(model) {
  const c = S.conn;
  if (!c || !c.local || !c.ollamaSmall) return "";
  const w = c.ollamaSmall[model] || (model ? "" : c.ollamaSmall[""]);
  return w ? `<p class="note small" style="margin-top:12px">${esc(w)}</p>` : "";
}

/** A red warning: something that uses much more of the student's usage. */
function usageWarning(text) { return `<div class="usagewarn">${icon("flame", 14)}<span>${text}</span></div>` }

function modelName(id) {
  const m = ((S.conn && S.conn.models) || []).find(x => x.id === id);
  return m ? m.name : id ? id : tr(`${who()}'s default`, `${who()}s standard`, `standaard van ${who()}`);
}

/** The course: Canvas first; an export already here second, and once there is one it shows (courseCard). */
function exportPicker(f) {
  const host = (S.info.settings || {}).canvasHost || "sse.instructure.com";
  return f.source ? `<button class="filerow" data-act="pickExport" data-drop="export"><span class="fic">${icon("folder", 20)}</span><span class="grow">${esc(courseName(f.source))}</span><span class="chg">${tr("Change", "Byt", "Wijzigen")}</span></button>
      <button class="btn quiet again" data-go="canvas">${icon("update", 12)}${tr("Get it again from Canvas", "Hämta den igen från Canvas", "Haal hem opnieuw uit Canvas")}</button>`
    : `<div class="row" style="flex-wrap:nowrap"><button class="btn primary" data-go="canvas" style="flex:none">${icon("down", 13)}${f.kind === "update" ? tr("Pull the latest version from Canvas", "Hämta den senaste versionen från Canvas", "Haal de nieuwste versie uit Canvas") : tr("Get the course from Canvas", "Hämta kursen från Canvas", "Haal de cursus uit Canvas")}</button>
      <span class="small mut">${host ? tr(`Signs in to ${esc(host)} here, no extension needed.`, `Loggar in på ${esc(host)} här, utan tillägg.`, `Logt hier in bij ${esc(host)}, geen extensie nodig.`) : tr("Signs in to your school's Canvas here, no extension needed.", "Loggar in på skolans Canvas här, utan tillägg.", "Logt hier in bij het Canvas van je school, geen extensie nodig.")}</span></div>
      ${dropZone("pickExport", "export", tr("Or drop an export you already have", "Eller släpp en export du redan har", "Of zet een export neer die je al hebt"),
        tr("The course's .zip or its folder, or click to choose", "Kursens .zip eller dess mapp, eller klicka för att välja", "De .zip van de cursus of de map, of klik om te kiezen"), true)}`;
}

/** Somewhere to put files (DropZone on a Mac): a dashed box with a plus. Click to choose, or drop files on it, or
 *  anywhere in the window when it's the only one showing (dropTo). */
function dropZone(act, kind, title, hint, compact) {
  return `<button class="dropzone${compact ? " compact" : ""}" data-act="${act}" data-drop="${kind}" title="${esc(tr("Click to choose, or drop here", "Klicka för att välja, eller släpp här", "Klik om te kiezen, of zet hier neer"))}">
    <span class="plus">${icon("plus", compact ? 14 : 18)}</span><span class="dzw"><b>${esc(title)}</b><span>${esc(hint)}</span></span></button>`;
}

/* Hours and minutes, as the page writes them: 1 h 20 min, 45 min. */
function hm(m) { m = Math.round(m / 5) * 5; const h = Math.floor(m / 60), r = m % 60, u = tr("h", "h", "u"); return h ? (r ? `${h} ${u} ${r} min` : `${h} ${u}`) : `${r} min` }

/** What to cover (BuildGoal on a Mac): the essentials, the full plan (chosen until they say) or everything, their words, and the time the plan is sized to,
 *  read-only (it's set on the page, for every plan). The time and the share come from the app (goal_preview). */
function aimBody(f) {
  const key = `${f.kind}|${f.plan}|${f.examDate}`;
  if (f.goalKey !== key) {
    f.goalKey = key;
    call("goal_preview", { aim: f.aim, plan: f.kind === "update" ? f.plan : "", examDate: f.kind === "build" ? f.examDate : "" }).then(g => {
      f.goal = g;
      // an update's card starts from the plan's own aim, as saved on the page
      if (f.kind === "update" && f.aimFor !== f.plan) { f.aimFor = f.plan; f.aim = (g.saved && g.saved.aim) || ""; f.aimSay = (g.saved && g.saved.say) || ""; f.aimOpen = !!g.saved }
      render();
    }).catch(() => {});
  }
  const g = f.goal, t = g && g.time;
  const days = t && t.off.length ? [1, 2, 3, 4, 5, 6, 0].filter(d => t.off.includes(d)).map(d => new Date(2024, 0, d === 0 ? 7 : d).toLocaleDateString(LANG === "sv" ? "sv-SE" : LANG === "nl" ? "nl-NL" : "en-GB", { weekday: "short" })).join(", ") : "";
  const timeLine = t ? [tr(`${hm(t.hours * 60)} a day`, `${hm(t.hours * 60)} om dagen`, `${hm(t.hours * 60)} per dag`),
    t.weekend != null && t.weekend !== t.hours ? tr(`${hm(t.weekend * 60)} at weekends`, `${hm(t.weekend * 60)} på helger`, `${hm(t.weekend * 60)} in het weekend`) : "",
    days ? tr("off", "ledigt", "vrij") + " " + days : ""].filter(Boolean).join(" · ") : "";
  const what = { pass: tr("The questions most likely to come up come first, with fewer extras. For when time is short.", "Frågorna som oftast kommer på tentan kommer först, med färre extra. För när tiden är knapp.", "De vragen die het vaakst terugkomen komen eerst, met minder extra's. Voor als de tijd krap is."),
    good: tr("Every past-paper question, the key ones first, and one mock.", "Varje fråga från gamla tentor, de viktiga först, och en provtenta.", "Elke vraag uit oude tentamens, de belangrijke eerst, en één proeftentamen."),
    top: tr("Every question in the course, and a second mock before the exam. Takes the most hours.", "Varje fråga i kursen, och en andra provtenta före tentan. Tar flest timmar.", "Elke vraag uit de cursus, en een tweede proeftentamen voor het tentamen. Kost de meeste uren.") }[f.aim || "good"];
  // an update of a plan built without an aim: one line, and the card only if they ask for it
  if (f.kind === "update" && !f.aimOpen && !f.aim && !f.aimSay)
    return `<div class="row" style="justify-content:space-between"><div style="flex:1"><div class="small">${tr("Nothing chosen for this plan, so it stays the full plan.", "Inget valt för den här planen, så den förblir hela planen.", "Niets gekozen voor dit plan, dus het blijft het hele plan.")}</div>
      ${t ? `<div class="small mut">${esc(tr(`The days are sized to your time: ${timeLine}.`, `Dagarna anpassas efter din tid: ${timeLine}.`, `De dagen worden afgestemd op je tijd: ${timeLine}.`))}</div>` : ""}</div>
      <button class="btn" data-act="openAim">${tr("Choose", "Välj", "Kiezen")}</button></div>`;
  return `<div class="seg" data-aimseg>${["pass", "good", "top"].map(a => `<button data-v="${a}" class="${(f.aim || "good") === a ? "on" : ""}">${aimName(a)}${a === "good" ? " " + tr("(default)", "(standard)", "(standaard)") : ""}</button>`).join("")}</div>
    <p class="small mut">${what}</p>
    <textarea data-bind="aimSay" rows="2" placeholder="${tr("In your own words (optional): the grade you need, what you're already strong in. E.g. I need a B to keep my place · I'm solid on part 2", "Med dina egna ord (valfritt): betyget du behöver, vad du redan kan. T.ex. jag behöver ett B för att behålla min plats · jag kan del 2 bra", "In je eigen woorden (optioneel): het cijfer dat je nodig hebt, waar je al sterk in bent. Bijv. ik heb een 7 nodig om mijn plek te houden · deel 2 ken ik goed")}">${esc(f.aimSay)}</textarea>
    <div class="card" style="margin-top:10px;padding:10px 12px"><b class="sm">${tr("Your time", "Din tid", "Je tijd")}</b>
      ${t ? `<div class="small">${esc(timeLine)}</div>
        <div class="small mut">${g.total == null ? tr("With no exam date yet, the plan's length isn't limited.", "Utan tentadatum än är planens längd inte begränsad.", "Zonder tentamendatum is de lengte van het plan niet beperkt.")
          : g.estimate ? tr(`About ${hm(g.total)} in all for this course before its exam. An estimate: your time, less what your earlier exams still need.`, `Ungefär ${hm(g.total)} totalt för den här kursen före tentan. En uppskattning: din tid, minus vad dina tidigare tentor fortfarande behöver.`, `Ongeveer ${hm(g.total)} in totaal voor deze cursus voor het tentamen. Een schatting: je tijd, min wat je eerdere tentamens nog nodig hebben.`)
          : tr(`About ${hm(g.total)} in all for this course before its exam, after what your nearer exams need.`, `Ungefär ${hm(g.total)} totalt för den här kursen före tentan, efter vad dina närmare tentor behöver.`, `Ongeveer ${hm(g.total)} in totaal voor deze cursus voor het tentamen, na wat je eerdere tentamens nodig hebben.`)}</div>
        <div class="small mut">${tr("To change it: Time a day, on the home screen. It's shared by every plan.", "För att ändra den: Tid om dagen, på startskärmen. Den delas av alla planer.", "Om hem te veranderen: Tijd per dag, op het startscherm. Hij wordt door elk plan gedeeld.")}</div>`
      : `<div class="small mut">${tr("You haven't set your study time, so the plan will be sized to a normal study day. Set it in Simeon: Today → Set a goal.", "Du har inte angett din studietid, så planen anpassas efter en vanlig studiedag. Ange den i Simeon: I dag → Sätt ett mål.", "Je hebt je studietijd niet ingesteld, dus het plan wordt afgestemd op een gewone studiedag. Stel hem in bij Simeon: Vandaag → Stel een doel.")}</div>`}</div>`;
}

function stepBody(f, s) {
  switch (s) {
    case "aim": return aimBody(f);
    case "course": case "latest": return exportPicker(f);
    case "exam": return `<input type="date" data-bind="examDate" value="${esc(f.examDate)}" style="max-width:200px">`;
    case "focus": case "know": case "extra": return `<textarea data-bind="notes" placeholder="${f.kind === "build" ? tr("e.g. the 2024 and 2025 papers matter most · skip Chapter 7, it isn't examined · I'm weak on bonds · only four days to go", "t.ex. tentorna 2024 och 2025 är viktigast · hoppa över kapitel 7, det examineras inte · jag är svag på obligationer · bara fyra dagar kvar", "bijv. de tentamens van 2024 en 2025 tellen het meest · sla hoofdstuk 7 over, dat wordt niet getoetst · ik ben zwak in obligaties · nog maar vier dagen")
      : f.kind === "summary" ? tr("e.g. the topics I keep getting wrong · more on how to answer the essay questions · keep it to four pages", "t.ex. ämnena jag ofta gör fel på · mer om hur man svarar på essäfrågorna · högst fyra sidor", "bijv. de onderwerpen die ik steeds fout doe · meer over hoe je de essayvragen beantwoordt · hooguit vier pagina's") : ""}">${esc(f.notes)}</textarea>`;
    case "files": return `${f.ownFiles.map((p, i) => `<div class="filerow"><span class="fic">${icon(f.ownFolders[p] === false ? "doc" : "folder", 22)}</span><span class="grow">${esc(base(p))}</span><button class="link" data-act="dropOwn" data-i="${i}">${tr("Remove", "Ta bort", "Verwijderen")}</button></div>`).join("")}
      ${dropZone("addOwnFiles", "own", f.ownFiles.length ? tr("Drop more here", "Släpp fler här", "Zet er hier meer neer") : tr("Drop files or folders here", "Släpp filer eller mappar här", "Zet hier bestanden of mappen neer"),
        tr("PDFs, slides, documents, whole folders, or click to choose files", "PDF:er, slides, dokument, hela mappar, eller klicka för att välja filer", "Pdf's, slides, documenten, hele mappen, of klik om bestanden te kiezen"), f.ownFiles.length > 0)}
      <div class="row" style="justify-content:space-between;margin-top:8px"><span class="small mut" style="flex:1">${tr("Papers your lecturer only named, or shared somewhere other than Canvas? Drop them here, files or whole folders: Simeon reads them as part of the course.", "Tentor som läraren bara nämnde, eller delade någon annanstans än Canvas? Släpp dem här, filer eller hela mappar: Simeon läser dem som en del av kursen.", "Tentamens die je docent alleen noemde, of ergens anders dan op Canvas deelde? Zet ze hier neer, bestanden of hele mappen: Simeon leest ze als deel van de cursus.")}</span>
      <button class="underline" style="margin-top:0" data-act="addOwn">${tr("Or choose a folder…", "Eller välj en mapp…", "Of kies een map…")}</button></div>`;
    case "pictures": return `<div class="seg" data-bindseg="imageHeavy"><button data-v="0" class="${f.imageHeavy ? "" : "on"}">${tr("A light look", "En snabb titt", "Een korte blik")}</button><button data-v="1" class="${f.imageHeavy ? "on" : ""}">${tr("Every picture", "Varje bild", "Elke afbeelding")}</button></div>`;
    case "model": if (!S.conn) loadConn();
      return `<select data-bind="model" style="max-width:340px">
        <option value="">${tr("Default", "Standard", "Standaard")}${S.conn && S.conn.everyday ? ` (${esc(modelName(S.conn.everyday))})` : ""}</option>
        ${((S.conn && S.conn.models) || []).map(m => `<option value="${esc(m.id)}" ${m.id === f.model ? "selected" : ""}>${esc(m.name)}${m.about ? " — " + esc(m.about) : ""}${heavyModel(m.id) ? " ⚠ " + tr("heavy on usage", "tung för användningen", "zwaar voor je gebruik") : ""}</option>`).join("")}</select>
        ${heavyModel(f.model) ? usageWarning(tr(`${esc(modelName(f.model))} uses far more of your ${S.conn ? S.conn.account : "Claude"} usage than the everyday model. On a big course, one build can use it all up.`, `${esc(modelName(f.model))} använder mycket mer av din ${S.conn ? S.conn.account : "Claude"}-användning än vardagsmodellen. På en stor kurs kan ett enda bygge ta slut på den.`, `${esc(modelName(f.model))} gebruikt veel meer van je ${S.conn ? S.conn.account : "Claude"}-gebruik dan het alledaagse model. Bij een grote cursus kan één build alles opmaken.`)) : ""}
        <label style="display:flex;gap:8px;align-items:flex-start;margin-top:16px"><input type="checkbox" data-bind="extraChecks" ${f.extraChecks ? "checked" : ""}>
          <span><b class="sm">${tr("Extra checks", "Extra kontroller", "Extra controles")}</b> <span class="heavytag">${tr("Heavy on usage", "Tung för användningen", "Zwaar voor je gebruik")}</span><span class="small mut" style="display:block">${tr(`Once the plan is written, a second helper solves every question again without seeing the answers, and another reviews the plan as a strict examiner would. What they find is fixed and listed in the report. Takes longer, and uses a lot more of your ${S.conn ? S.conn.account : "Claude or ChatGPT"} usage: each helper reads every past paper again from the start, and with Opus they run on Opus too.`, `När planen är skriven löser en andra hjälpare varje fråga igen utan att se svaren, och en till granskar planen som en sträng examinator skulle göra. Det de hittar rättas och listas i rapporten. Tar längre tid och använder mycket mer av din ${S.conn ? S.conn.account : "Claude- eller ChatGPT"}-användning: varje hjälpare läser alla gamla tentor igen från början, och med Opus körs de också på Opus.`, `Als het plan geschreven is, lost een tweede helper elke vraag opnieuw op zonder de antwoorden te zien, en een andere beoordeelt het plan zoals een strenge examinator zou doen. Wat ze vinden wordt verbeterd en in het verslag gezet. Duurt langer, en gebruikt veel meer van je ${S.conn ? S.conn.account : "Claude- of ChatGPT"}-gebruik: elke helper leest alle oude tentamens opnieuw vanaf het begin, en met Opus draaien ze ook op Opus.`)}</span></span></label>`;
    case "plan": {
      const ps = S.plans || [];
      if (!ps.length) return `<p class="mut">${tr("There are no plans yet. Build one first.", "Det finns inga planer än. Bygg en först.", "Er zijn nog geen plannen. Maak er eerst een.")}</p>`;
      return (ps.length === 1 && f.plan === ps[0].id ? `<div class="row" style="font-size:14px">${icon("plans", 15)}${esc(ps[0].name)}</div>`
        : `<select data-planpick>${ps.map(p => `<option value="${esc(p.id)}" ${p.id === f.plan ? "selected" : ""}>${esc(p.name)}${p.code ? " · " + esc(p.code) : ""}</option>`).join("")}</select>`) + versionsBlock(f);
    }
    case "from": return `<div class="seg" data-bindseg="from"><button data-v="plan" class="${f.from === "plan" ? "on" : ""}">${tr("The plan", "Planen", "Het plan")}</button><button data-v="export" class="${f.from === "export" ? "on" : ""}">${tr("The course export", "Kursexporten", "De cursusexport")}</button></div>
      ${f.from === "export" ? `<div style="margin-top:10px">${exportPicker(f)}</div>` : ""}`;
    case "topics": {
      const p = (S.plans || []).find(x => x.id === f.plan), ts = (p && p.topics) || [];
      const on = t => f.allTopics || f.topics.includes(t);
      const n = ts.filter(on).length;
      return `<div class="row small" style="gap:14px;margin-bottom:8px"><span class="mut">${n} ${tr("of", "av", "van")} ${ts.length}</span><a data-act="topicsAll">${tr("All", "Alla", "Alle")}</a><a data-act="topicsNone">${tr("None", "Inga", "Geen")}</a></div>
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px 16px">${ts.map(t => `<label class="check"><input type="checkbox" data-topic="${esc(t)}" ${on(t) ? "checked" : ""}><span>${esc(t)}</span></label>`).join("")}</div>`;
    }
  }
  return "";
}

/** Every version of the plan being updated, and going back to one (Versions.swift, ContentView's versions row). */
function versionsBlock(f) {
  if (f.kind !== "update" || !f.plan) return "";
  if (f.histFor !== f.plan) {
    const p = f.plan;
    Object.assign(f, { histFor: p, hist: null, verOpen: false, verAsk: null, restoreNote: "" });
    call("plan_versions", { plan: p }).then(h => { if (f.histFor === p) { f.hist = h; render() } }).catch(() => {});
    return "";
  }
  const h = f.hist; if (!h) return "";
  const list = h.versions || [], saved = h.saved || [], restorable = list.some(v => saved.includes(v.version) && v.version !== h.current);
  const note = f.restoreNote ? `<p class="small mut" style="margin-top:8px">${esc(f.restoreNote)}</p>` : "";
  if (list.length <= 1 && !restorable) return note;
  const busy = f.restoring || (S.job && S.job.running);
  const rows = list.slice().reverse().map(v => `<div class="row" style="align-items:baseline;gap:8px;margin-top:5px"><span class="grow small">${esc(v.line)}${v.summary ? `<br><span class="mut">${esc(v.summary)}</span>` : ""}</span>${
    v.version === h.current ? `<b class="small">${tr("now", "nu", "nu")}</b>`
    : saved.includes(v.version) ? `<button class="btn quiet small" data-act="verRestore" data-v="${+v.version}" ${busy ? "disabled" : ""}>${f.verAsk === v.version ? tr("Sure? Restore", "Säker? Återställ", "Zeker? Herstellen") : tr("Restore", "Återställ", "Herstellen")}</button>` : ""}</div>`).join("");
  return `<div style="margin-top:10px"><a class="small" data-act="verToggle">${f.verOpen ? tr("Hide versions", "Dölj versioner", "Versies verbergen") : tr(`All versions (${list.length})`, `Alla versioner (${list.length})`, `Alle versies (${list.length})`)}</a>${f.verOpen ? rows : ""}${f.restoring ? `<p class="small mut" style="margin-top:8px">${tr("Restoring…", "Återställer…", "Herstellen…")}</p>` : ""}${note}</div>`;
}

function canNext(f, s) {
  if (s === "course" || s === "latest") return !!f.source;
  if (s === "plan") return !!f.plan;
  if (s === "from") return f.from === "plan" || !!f.source;
  if (s === "topics") return f.allTopics || f.topics.length > 0;
  return true;
}

/** The overview's list of what was chosen, each with Change (recap). */
function recap(f, ss) {
  return `<div class="recap">${ss.slice(0, -1).map((s, i) => `<div class="rrow"><span class="rl">${stepTitle(f, s)}</span><span class="rv">${stepSummary(f, s)}</span>
    <button class="btn quiet" data-step="${i}" ${S.job && S.job.running ? "disabled" : ""}>${tr("Change", "Ändra", "Wijzigen")}</button></div>`).join("")}</div>`;
}

/** Training off (Training.swift on a Mac): asked in the notice below. "Training is off" is the student's word, kept as a
 *  date in settings for each assistant, for that notice and Settings → Connection; never counted, never sent. */
const trainWho = () => (S.conn && S.conn.assistant) === "codex" ? "codex" : "claude";
const trainOff = () => (S.info.settings || {})["trainingOffConfirmed." + trainWho()] || "";
const trainURL = () => trainWho() === "codex" ? "https://chatgpt.com/#settings/DataControls" : "https://claude.ai/settings/data-privacy-controls";

/** Before a job that reads a course (building, updating, flashcards, a summary): what it means, said plainly, in one
 *  sheet (AITerms.swift on a Mac). Asked until it's been understood and, for each assistant, the student has said
 *  training is off. Open the setting and Read the terms leave it open, so the job waits. Ollama has no training. */
const AI_TERMS = "2026-10-16";
const needsTerms = () => (S.info.settings || {}).aiTermsAccepted !== AI_TERMS || !((S.conn && S.conn.local) || trainOff());
/** Where the training switch is, in the assistant's own settings. */
function trainWhere() {
  return trainWho() === "codex" ? tr("Settings → Data controls → Improve the model for everyone", "Inställningar → Datakontroller → Förbättra modellen för alla", "Instellingen → Gegevensbeheer → Het model voor iedereen verbeteren")
    : tr("Settings → Privacy → Help improve Claude", "Inställningar → Integritet → Hjälp till att förbättra Claude", "Instellingen → Privacy → Help Claude te verbeteren");
}
/** What it means, said plainly: the sheet's words, and the walk-through's card (onboarding's AI page). */
function termsList() {
  const codex = trainWho() === "codex", company = codex ? "OpenAI" : "Anthropic", product = codex ? "ChatGPT" : "Claude", who = (S.conn && S.conn.name) || "Claude Code", local = S.conn && S.conn.local;
  const where = trainWhere();
  const li = t => `<li>${t}</li>`;
  return `<ul class="terms">
      ${(S.conn && S.conn.local) ? li(tr("<b>Your course stays on this computer.</b> Ollama runs the model here, so nothing is sent to an AI company.", "<b>Din kurs stannar på den här datorn.</b> Ollama kör modellen här, så inget skickas till ett AI-företag.", "<b>Je cursus blijft op deze computer.</b> Ollama draait het model hier, dus er wordt niets naar een AI-bedrijf gestuurd.")) : ""}
      ${(S.conn && S.conn.local) ? "" : li(tr(`<b>Your course goes to ${company}.</b> To build the plan, ${esc(who)} reads your course and sends it to its company, under your account and their terms.`, `<b>Din kurs går till ${company}.</b> För att bygga planen läser ${esc(who)} din kurs och skickar den till sitt företag, under ditt konto och deras villkor.`, `<b>Je cursus gaat naar ${company}.</b> Om het plan te maken, leest ${esc(who)} je cursus en stuurt hem naar zijn bedrijf, onder je account en hun voorwaarden.`))}
      ${local ? "" : li(tr(`<b>Turn off training first.</b> Unless you do, ${company} may use your ${product} chats to train its models, and that includes this course. It takes a minute, and your plans work the same: <b>${where}</b>: off. Simeon waits until you have. Rather nothing left this computer at all? Choose Ollama under Settings → Connection.`, `<b>Stäng av träning först.</b> Annars kan ${company} använda dina chattar i ${product} för att träna sina modeller, och det gäller även den här kursen. Det tar en minut, och dina planer fungerar likadant: <b>${where}</b>: av. Simeon väntar tills du har gjort det. Vill du att inget alls lämnar den här datorn? Välj Ollama under Inställningar → Anslutning.`, `<b>Zet eerst training uit.</b> Anders mag ${company} je chats in ${product} gebruiken om zijn modellen te trainen, en dat geldt ook voor deze cursus. Het kost een minuut, en je plannen werken hetzelfde: <b>${where}</b>: uit. Simeon wacht tot je dat hebt gedaan. Wil je dat er helemaal niets deze computer verlaat? Kies Ollama onder Instellingen → Verbinding.`))}
      ${li(tr("<b>It isn't yours to share.</b> It belongs to your school and its authors: check that your school allows you to use it with an AI service, and keep it to your own revision.", "<b>Den är inte din att dela.</b> Den tillhör din skola och dess upphovspersoner: ta reda på att din skola tillåter att du använder den med en AI-tjänst, och använd den bara för din egen repetition.", "<b>Hij is niet van jou om te delen.</b> Hij is van je onderwijsinstelling en de makers ervan: ga na of je instelling toestaat dat je hem met een AI-dienst gebruikt, en gebruik hem alleen voor je eigen herhaling."))}
      ${li(tr("<b>AI can be wrong.</b> Every number is checked, but check anything you'll rely on in the exam.", "<b>AI kan ha fel.</b> Varje siffra kontrolleras, men kontrollera allt du ska förlita dig på på tentan.", "<b>AI kan zich vergissen.</b> Elk getal wordt gecontroleerd, maar controleer alles waar je op het tentamen op vertrouwt."))}
      ${li(tr("<b>Your school's rules on AI and academic integrity are yours to follow.</b> Simeon won't do graded work that's still open.", "<b>Din skolas regler om AI och akademisk hederlighet är dina att följa.</b> Simeon gör inte betygsatta uppgifter som fortfarande pågår.", "<b>De regels van je instelling over AI en academische integriteit zijn aan jou om te volgen.</b> Simeon maakt geen beoordeeld werk dat nog openstaat."))}
    </ul>`;
}
function aiTermsSheet() {
  const local = S.conn && S.conn.local;
  return `<div class="scrim"><div class="sheet" role="dialog" aria-label="${tr("Before Simeon reads your course", "Innan Simeon läser din kurs", "Voordat Simeon je cursus leest")}"><div class="sheetbody">
    <h3 style="margin-top:0">${tr("Before Simeon reads your course", "Innan Simeon läser din kurs", "Voordat Simeon je cursus leest")}</h3>
    ${termsList()}</div>
    <div class="sheetfoot"><button class="btn quiet" data-act="aiTermsRead">${tr("Read the terms…", "Läs villkoren…", "Lees de voorwaarden…")}</button><span class="grow"></span>
      <button class="btn" data-act="aiTermsNo">${tr("Cancel", "Avbryt", "Annuleren")}</button>
      ${local ? "" : `<button class="btn" data-act="trainOpen">${tr("Open the setting", "Öppna inställningen", "Open de instelling")}</button>`}
      <button class="btn primary" data-act="aiTermsYes">${local ? tr("I understand", "Jag förstår", "Ik begrijp het") : tr("I understand, and training is off", "Jag förstår, och träning är avstängd", "Ik begrijp het, en training staat uit")}</button></div></div></div>`;
}

function flowView() {
  const kind = S.screen;
  if (!S.flow || S.flow.kind !== kind) S.flow = newFlow(kind);
  const f = S.flow;
  if (kind === "update" && !S.updChange && (S.plans || []).length) return quickUpdateView(f);
  if ((kind === "update" || kind === "cards" || kind === "summary") && !f.plan && (S.plans || []).length) f.plan = S.plans[0].id;
  const ss = steps(f);
  f.at = Math.min(f.at, ss.length - 1); f.reached = Math.min(f.reached, ss.length - 1);
  const title = { build: tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan"), update: tr("Change a plan", "Ändra en plan", "Een plan wijzigen"), cards: tr("Make flashcards", "Gör flashcards", "Flashcards maken"), summary: tr("Make a summary", "Gör en sammanfattning", "Maak een samenvatting") }[kind];
  const sub = { build: tr("A few short steps from your Canvas course to a plan you can follow", "Några korta steg från din Canvas-kurs till en plan du kan följa", "Een paar korte stappen van je Canvas-cursus naar een plan dat je kunt volgen"),
    update: tr("What a plan covers, your own words and files, and anything else to change", "Vad en plan tar upp, dina egna ord och filer, och allt annat att ändra", "Wat een plan behandelt, je eigen woorden en bestanden, en alles wat je verder wilt wijzigen"),
    cards: tr("A deck for one of your plans, to study in Simeon or take to Anki", "En kortlek till en av dina planer, att plugga i Simeon eller ta till Anki", "Een stapel voor een van je plannen, om te leren in Simeon of mee te nemen naar Anki"),
    summary: tr("The whole course on a few pages, for the day before the exam", "Hela kursen på några sidor, för dagen före tentan", "De hele cursus op een paar pagina's, voor de dag voor het tentamen") }[kind];
  if (kind !== "build" && S.plans && !S.plans.length) {
    return `<div class="wrap">${topBar(title, true, sub)}<div class="card" style="text-align:center;padding:28px"><h3>${tr("Build a plan first", "Bygg en plan först", "Maak eerst een plan")}</h3>
      <p class="mut">${tr("There's nothing to update or make cards from yet.", "Det finns inget att uppdatera eller göra kort av än.", "Er is nog niets om bij te werken of kaarten van te maken.")}</p>
      <button class="btn primary" data-go="build">${tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")}</button></div></div>`;
  }
  const busy = S.job && S.job.running;
  const mode = kind === "build" || kind === "update" ? `<div class="row moderow"><div class="seg" data-mode><button data-v="0" class="${f.advanced ? "" : "on"}">${tr("Easy", "Enkel", "Eenvoudig")}</button>${f.advanced || S.advancedOffered ? `<button data-v="1" class="${f.advanced ? "on" : ""}">${tr("Advanced", "Avancerad", "Geavanceerd")}</button>` : ""}</div>
    <span class="small mut">${f.advanced ? tr("Every dial, and the command that gets run.", "Alla inställningar, och kommandot som körs.", "Elke instelling, en de opdracht die wordt uitgevoerd.") : tr("Pick the course, press the button.", "Välj kursen, tryck på knappen.", "Kies de cursus, druk op de knop.")}</span></div>` : "";
  const blocks = ss.map((s, i) => {
    if (i !== f.at && i <= f.reached) return `<div class="card step done"><span class="tick">${icon("check", 12)}</span><span class="t">${stepTitle(f, s)}</span><span class="s">${stepSummary(f, s)}</span>
      <button class="btn quiet" data-step="${i}" ${busy ? "disabled" : ""}>${tr("Change", "Ändra", "Wijzigen")}</button></div>`;
    if (i > f.reached) return `<div class="step later"><span class="n">${i + 1}</span><span class="t">${stepTitle(f, s)}</span></div>`;
    const body = s === "overview" ? `${recap(f, ss)}${heavyWarning(f)}${kind === "build" ? ollamaNote(f.advanced ? f.model : "") : ""}
      ${busy ? `<p class="small" style="color:var(--warn);margin-top:10px">${tr("Simeon is already working on something: wait for it to finish.", "Simeon jobbar redan med något: vänta tills det är klart.", "Simeon is al met iets bezig: wacht tot het klaar is.")}</p>` : ""}
      ${kind === "update" && !updateHasWork(f) ? `<p class="small" style="margin-top:10px">${tr("With no new export, say what to change under Anything to know, or add your own files.", "Utan en ny export, skriv vad som ska ändras under Något att veta, eller lägg till dina egna filer.", "Zonder nieuwe export: zeg onder Nog iets om te weten wat er moet veranderen, of voeg je eigen bestanden toe.")}</p>` : ""}
      <div class="stepact"><button class="btn primary" data-act="start" ${busy || (kind === "update" && !updateHasWork(f)) ? "disabled" : ""}>${{ build: tr("Build my plan", "Bygg min plan", "Maak mijn plan"), update: tr("Update my plan", "Uppdatera min plan", "Werk mijn plan bij"), cards: tr("Make my flashcards", "Gör mina flashcards", "Maak mijn flashcards"), summary: tr("Make my summary", "Gör min sammanfattning", "Maak mijn samenvatting") }[kind]}</button></div>`
      : `${stepBody(f, s)}<div class="stepact">${optionalStep(f, s) ? `<button class="btn quiet" data-act="next">${s === "exam" ? tr(`Let ${who()} find it`, `Låt ${who()} hitta den`, `Laat ${who()} het zoeken`) : tr("Skip", "Hoppa över", "Overslaan")}</button>` : ""}
        <button class="btn primary" data-act="next" ${canNext(f, s) ? "" : "disabled"}>${icon("down", 13)}${tr("Continue", "Fortsätt", "Verder")}</button></div>`;
    return `<div class="card step open"><span class="num">${i + 1}</span><div class="stepbody"><h3>${stepTitle(f, s)}</h3><div class="why">${stepWhy(f, s)}</div>${body}</div></div>`;
  }).join("");
  const forExam = kind === "build" && f.seasonExam && !busy ? `<div class="card row" style="gap:8px;align-items:center"><span>🎓</span><b style="flex:1">${tr(`Let's build ${esc(f.seasonExam)}`, `Nu bygger vi ${esc(f.seasonExam)}`, `Laten we ${esc(f.seasonExam)} maken`)}</b></div>` : "";
  return `<div class="wrap">${topBar(title, true, sub)}${connectNudge()}${kind === "update" ? updateTabs() : ""}${mode}${forExam}<div class="cards flow">${blocks}</div></div>${S.aiTerms ? aiTermsSheet() : ""}`;
}

// ---------- Update, in one press; Change, step by step (the Mac's quickUpdateList)

/** Update or Change: one press that brings a plan up to date with Canvas, or its settings, step by step. */
function updateTabs() {
  return `<div class="row moderow"><div class="seg" data-updtab><button data-v="0" class="${S.updChange ? "" : "on"}">${tr("Update", "Uppdatera", "Bijwerken")}</button><button data-v="1" class="${S.updChange ? "on" : ""}">${tr("Change", "Ändra", "Wijzigen")}</button></div>
    <span class="small mut">${S.updChange ? tr("What it covers, your words and files, step by step.", "Vad den tar upp, dina ord och filer, steg för steg.", "Wat het behandelt, je woorden en bestanden, stap voor stap.")
      : tr("The latest from Canvas, in one press. Your progress stays.", "Det senaste från Canvas, med ett tryck. Dina framsteg finns kvar.", "Het nieuwste uit Canvas, met één druk. Je voortgang blijft.")}</span></div>`;
}

/** Every plan's history (its Canvas course, the export it last came from), for the rows. */
async function loadHists() {
  if (S.histsBusy) return;
  S.histsBusy = true;
  try { S.hists = await call("plan_histories"); S.histsAt = Date.now() } catch (e) { S.hists = S.hists || {} }
  S.histsBusy = false;
  if (S.screen === "update") render();
}
/** When the plan last came from Canvas, said under its name (nothing is looked up: Canvas's sign-in doesn't last). */
function canvasLine(id) {
  const h = (S.hists || {})[id], c = (h && h.canvas) || {};
  if (!h) return "";
  if (!c.course_id) return tr("Not linked to a Canvas course yet: Update asks which one, once.", "Inte kopplad till en Canvas-kurs än: Uppdatera frågar vilken, en gång.", "Nog niet gekoppeld aan een Canvas-cursus: Bijwerken vraagt eenmalig welke.");
  if (!c.made) return "";
  const day = esc(shortDay(c.made));
  return tr(`Last from Canvas on ${day}`, `Senast från Canvas ${day}`, `Laatst uit Canvas op ${day}`);
}

/** Update: a row per plan, the Canvas line under its name, Update and Change beside it. */
function quickUpdateView(f) {
  if (!S.histsAt || Date.now() - S.histsAt > 60000) loadHists();
  const busy = !!(S.job && S.job.running) || !!S.updWait || S.canvas.phase === "exporting";
  const ready = S.conn && S.conn.path && S.conn.signedIn !== false;
  const plans = (S.plans || []).slice();
  const i = plans.findIndex(p => p.id === f.plan); if (i > 0) plans.unshift(plans.splice(i, 1)[0]);
  const rows = plans.map(p => {
    const waiting = S.updWait === p.id, open = f.noteOpen === p.id;
    const say = waiting ? (S.canvas.phase === "signin" ? tr("Sign in in the Canvas window: it carries on by itself.", "Logga in i Canvas-fönstret: det fortsätter av sig självt.", "Log in in het Canvas-venster: het gaat vanzelf verder.")
      : S.canvas.phase === "exporting" ? esc(S.canvas.text || tr("Getting the latest from Canvas…", "Hämtar det senaste från Canvas…", "Het nieuwste uit Canvas ophalen…")) : tr("Getting the latest from Canvas…", "Hämtar det senaste från Canvas…", "Het nieuwste uit Canvas ophalen…")) : canvasLine(p.id);
    return `<div class="card"><div class="row" style="align-items:center;gap:10px;flex-wrap:nowrap"><div class="grow" style="min-width:0"><b>${esc(p.name)}</b>${p.code ? ` <span class="mut small">· ${esc(p.code)}</span>` : ""}
        <div class="small mut" style="margin-top:3px">${say}</div></div>
      <button class="btn" data-act="changePlan" data-plan="${esc(p.id)}" ${busy ? "disabled" : ""}>${tr("Change", "Ändra", "Wijzigen")}</button>
      <button class="btn primary" data-act="quickUpdate" data-plan="${esc(p.id)}" ${busy || !ready ? "disabled" : ""}>${icon("update", 13)}${waiting ? tr("Getting it…", "Hämtar…", "Ophalen…") : tr("Update", "Uppdatera", "Bijwerken")}</button></div>
      ${open ? `<div style="margin-top:10px"><textarea data-bind="notes" placeholder="${tr("Anything the course doesn't say, e.g. \"the exam moved to 14 January\"", "Något som kursen inte säger, t.ex. \"tentan flyttades till 14 januari\"", "Alles wat de cursus niet zegt, bijv. \"het tentamen is verschoven naar 14 januari\"")}">${esc(f.notes)}</textarea>
        <div style="margin-top:8px">${stepBody(f, "files")}</div></div>`
      : `<a class="small" data-act="updNote" data-plan="${esc(p.id)}" style="display:inline-block;margin-top:8px">+ ${tr("Anything to know? (optional)", "Något att veta? (valfritt)", "Nog iets om te weten? (optioneel)")}</a>`}</div>`;
  }).join("");
  const err = S.updErr ? `<p class="small" style="color:var(--bad)">${esc(S.updErr)}</p>` : "";
  return `<div class="wrap">${topBar(tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken"), true, tr("What's new on Canvas, added to a plan you already have, in one press", "Det som är nytt på Canvas, tillagt i en plan du redan har, med ett tryck", "Wat er nieuw is op Canvas, met één druk toegevoegd aan een plan dat je al hebt"))}${connectNudge()}${updateTabs()}
    <div class="cards">${rows}</div>${err}</div>${S.aiTerms ? aiTermsSheet() : ""}`;
}

/** Update's one press: the plan's own course pulled from Canvas (its window only to sign in, or to ask which course a plan
 *  with no record of one is), then the update starts by itself. What to cover stays as it is. */
async function quickUpdate(id) {
  const f = S.flow;
  if (f.noteOpen !== id) { f.notes = ""; f.ownFiles = []; f.ownFolders = {}; f.noteOpen = "" }
  Object.assign(f, { plan: id, source: "", aim: "", aimSay: "", aimAsked: "" });
  try { const g = await call("goal_preview", { aim: "", plan: id, examDate: "" }); if (g && g.saved) { f.aim = g.saved.aim || ""; f.aimSay = g.saved.say || "" } } catch (e) {}
  S.updErr = ""; S.updWait = id;
  const h = (S.hists || {})[id], c = (h && h.canvas) || {};
  const host = c.host || (S.info.settings || {}).canvasHost || "sse.instructure.com";
  if (!c.course_id) { S.canvas = { host, phase: "", courses: [], pick: "", text: "", path: "" }; return go("canvas") }
  S.canvas = { host, phase: "opening", courses: [], pick: String(c.course_id), auto: true, text: "", path: "" };
  render();
  try { S.canvas.host = await simeon.call("canvas_open", { host }) } catch (e) { S.updWait = ""; S.updErr = String(e); S.canvas.phase = "failed"; render() }
}

/** The export Update waited for is in: on with the update (the AI terms are still asked first). */
function updateOnArrival() {
  const f = S.flow && S.flow.kind === "update" ? S.flow : null;
  const id = S.updWait; S.updWait = "";
  if (!f || f.plan !== id) return render();
  f.source = S.canvas.path;
  S.canvas = { host: S.canvas.host, phase: "", courses: [], pick: "", text: "", path: "" };
  S.updChange = false; S.screen = "update";
  const ready = S.conn && S.conn.path && S.conn.signedIn !== false;
  if (!ready || (S.job && S.job.running)) return render();
  if (needsTerms()) { S.aiTerms = "start"; render() } else startFlow();
}

/** An update with no new export needs something to do: the student's words, their files, or a new aim from the page. */
const updateHasWork = f => !!f.source || !!(f.notes || "").trim() || (f.ownFiles || []).length > 0 || (f.aimAsked && f.aim === f.aimAsked);

/** Asked before Throw it away or Start over: what goes (ContentView.askThrowAway). True to go ahead. */
async function askThrowAway(update, startOver) {
  const go = startOver ? tr("Start over", "Börja om", "Opnieuw beginnen") : tr("Throw it away", "Släng den", "Weggooien");
  const n = await call("ask_choice", {
    title: startOver ? tr("Start over?", "Börja om?", "Opnieuw beginnen?") : tr("Throw it away?", "Släng den?", "Weggooien?"),
    message: update
      ? tr("The plan goes back to how it was before this update, and the update's work so far is thrown away.",
           "Planen blir som den var före den här uppdateringen, och uppdateringens arbete hittills slängs.",
           "Het plan wordt weer zoals het was vóór deze update, en het werk van de update tot nu toe wordt weggegooid.")
      : tr("Its work so far, and the half-written plan, go to the Bin.",
           "Arbetet hittills och den halvskrivna planen hamnar i papperskorgen.",
           "Het werk tot nu toe en het half geschreven plan gaan naar de prullenmand."),
    buttons: [go, tr("Cancel", "Avbryt", "Annuleren")] });
  return n === 0;
}

/** A new build or update over a half-done one (ContentView.askReplace): "continue", "replace" or "cancel". */
async function askReplace(name, update) {
  const n = await call("ask_choice", {
    title: update ? tr(`An update of ${name} is half-done`, `En uppdatering av ${name} är halvklar`, `Een update van ${name} is half af`)
                  : tr(`A plan is half-built: ${name}`, `En plan är halvbyggd: ${name}`, `Een plan is half af: ${name}`),
    message: update
      ? tr(`Starting this one throws it away: ${name} goes back to how it was before that update.`,
           `Om du börjar den här slängs den: ${name} blir som den var före den uppdateringen.`,
           `Als je deze begint, wordt die weggegooid: ${name} wordt weer zoals het was vóór die update.`)
      : tr("Building a new one throws it away: its work so far, and the half-written plan, go to the Bin.",
           "Om du bygger en ny slängs den: arbetet hittills och den halvskrivna planen hamnar i papperskorgen.",
           "Als je een nieuw plan maakt, wordt dit weggegooid: het werk tot nu toe en het half geschreven plan gaan naar de prullenmand."),
    buttons: [update ? tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken") : tr("Continue building", "Fortsätt bygga", "Verder maken"),
              tr("Throw it away", "Släng den", "Weggooien"), tr("Cancel", "Avbryt", "Annuleren")] });
  return ["continue", "replace", "cancel"][n] || "cancel";
}

async function startFlow() {
  const f = S.flow;
  // a new build or update over a half-done one: asked, not thrown away unseen (review X1-3, X1-4)
  if (f.kind === "build" || f.kind === "update") {
    const update = f.kind === "update";
    let j = S.job;
    try { j = await call("job_state") } catch (e) {}
    const pending = j && (update ? j.canContinueUpdate : j.canContinue);
    if (pending) {
      let name = update ? planName(j.pendingUpdate) : "";
      if (!update) {   // the course it was building, by its export's name (BuildCheckpoint.courseName)
        let c = null; try { c = await call("checkpoint") } catch (e) {}
        const n = ((c && c.req && c.req.source) || "").split(/[\\/]/).pop().replace(/\.[^.]*$/, "");
        name = n.startsWith("Simeon - ") ? n.slice(9) : n;
      }
      const what = await askReplace(name, update);
      if (what === "cancel") return;
      if (what === "continue") {
        try { S.job = await call("start_job", { req: { kind: update ? "plan_update" : "build", resume: true } }); S.flow = null; go("home") } catch (e) {}
        return;
      }
    }
  }
  const req = { kind: f.kind === "update" ? "plan_update" : f.kind, source: (f.kind === "cards" || f.kind === "summary") && f.from === "plan" ? "" : f.source, plan: f.plan, examDate: f.examDate, notes: f.notes,
    notesFile: f.notesFile, ownFiles: f.ownFiles, imageHeavy: f.imageHeavy, extraChecks: !!(f.advanced && f.extraChecks), model: f.advanced ? f.model : "", effort: "", topics: f.allTopics ? [] : f.topics, resume: false,
    aim: f.aim, aimSay: f.aimSay };
  try {
    S.job = await call("start_job", { req });
    S.flow = null;
    go("home");
  } catch (e) { /* toast already said */ }
}

// ---------- getting a course from Canvas (CanvasExport.swift)

/* How far the export has got, from the step mapper.js says it's at (extension/mapper.js, generateMap's
   sendProgress): the course's pages and topics are the first fifth, its files most of the rest. */
function exportShare(e) {
  const d = +(e && e.done) || 0, t = +(e && e.total) || 0, part = t ? d / t : 0;
  return { zip: .97, save: .97, external: .9 + .05 * part, files: .25 + .65 * part, nofiles: .25, notes: .22, resolve: .18,
           replies: .15, topics: .12, pages: .08, modules: .06, load: .04 }[e && e.step] || .02;
}

/* What mapper.js says it's doing (its `step`) or what went wrong (its `code`), in the student's language; its
   English `text` only for one this doesn't know. The study page's canvasSays (build_app.py) words the same steps. */
/** What didn't come out of Canvas (the export's export_problems, canvas.rs export_problems), in the student's
    language; "" for a whole export. The Mac's CanvasExporter.missing words it the same (review D-2). */
function exportMissing(p) {
  if (!p || typeof p !== "object") return "";
  const names = { modules: ["modules", "moduler", "modules"], assignments: ["assignments", "uppgifter", "opdrachten"], pages: ["pages", "sidor", "pagina's"],
    discussions: ["discussions", "diskussioner", "discussies"], announcements: ["announcements", "meddelanden", "aankondigingen"], files: ["files", "filer", "bestanden"],
    folders: ["folders", "mappar", "mappen"], grading: ["grading", "betygsättning", "beoordeling"], calendar: ["calendar", "kalender", "agenda"], staff: ["teachers", "lärare", "docenten"] };
  const name = l => { l = String(l || ""); const w = names[l] || (l.startsWith("items of module") ? ["module items", "modulinnehåll", "module-items"] : [l, l, l]); return tr(w[0], w[1], w[2]) };
  const num = k => Math.max(0, +p[k] || 0), said = [];
  (Array.isArray(p.lists_cut_short) ? p.lists_cut_short : []).forEach(l => said.push(tr(`the list of ${name(l.list)} stopped at page ${+l.page || 0} (Canvas answered ${+l.status || 0})`, `listan över ${name(l.list)} stannade på sida ${+l.page || 0} (Canvas svarade ${+l.status || 0})`, `de lijst met ${name(l.list)} stopte bij pagina ${+l.page || 0} (Canvas antwoordde ${+l.status || 0})`)));
  (Array.isArray(p.lists_failed) ? p.lists_failed : []).forEach(l => said.push(tr(`the list of ${name(l.list)} couldn't be read`, `listan över ${name(l.list)} gick inte att läsa`, `de lijst met ${name(l.list)} kon niet worden gelezen`)));
  let n = num("pages_failed");
  if (n) said.push(tr(`${n} page${n === 1 ? "" : "s"} couldn't be read`, `${n} ${n === 1 ? "sida" : "sidor"} gick inte att läsa`, n === 1 ? "1 pagina kon niet worden gelezen" : `${n} pagina's konden niet worden gelezen`));
  n = num("files_failed");
  if (n) said.push(tr(`${n} file${n === 1 ? "" : "s"} couldn't be downloaded`, `${n} ${n === 1 ? "fil" : "filer"} gick inte att ladda ner`, n === 1 ? "1 bestand kon niet worden gedownload" : `${n} bestanden konden niet worden gedownload`));
  n = num("external_failed");
  if (n) said.push(tr(`${n} file${n === 1 ? "" : "s"} from outside Canvas couldn't be downloaded`, `${n} ${n === 1 ? "fil" : "filer"} utanför Canvas gick inte att ladda ner`, n === 1 ? "1 bestand van buiten Canvas kon niet worden gedownload" : `${n} bestanden van buiten Canvas konden niet worden gedownload`));
  n = num("pages_instead_of_files");
  if (n) said.push(tr(`${n} download${n === 1 ? "" : "s"} came back as a sign-in or error page, not the file`, `${n} ${n === 1 ? "nedladdning" : "nedladdningar"} blev en inloggnings- eller felsida, inte filen`, `${n} download${n === 1 ? "" : "s"} gaf een inlog- of foutpagina, niet het bestand`));
  if (!said.length) return "";
  return tr(`Part of the course is missing: ${said.join("; ")}. The plan is made from the rest; get the course again later to fill it in.`,
            `En del av kursen saknas: ${said.join("; ")}. Planen görs av resten; hämta kursen igen senare för att fylla i det som saknas.`,
            `Een deel van de cursus ontbreekt: ${said.join("; ")}. Het plan wordt gemaakt van de rest; haal de cursus later opnieuw op om het aan te vullen.`);
}
function exportSays(m, field) {
  m = m || {};
  const n = +m.n || 0, d = +m.done || 0, t = +m.total || 0, f = +m.failed || 0;
  const of = t ? ` (${d}/${t})` : "", bad = f ? tr(` · ${f} failed`, ` · ${f} misslyckades`, ` · ${f} mislukt`) : "";
  const step = {
    course: () => tr("Fetching the course…", "Hämtar kursen…", "De cursus ophalen…"),
    load: () => tr(`Reading “${m.name || ""}”…`, `Läser ”${m.name || ""}”…`, `“${m.name || ""}” lezen…`),
    modules: () => tr(`Fetching what's in ${n} module${n === 1 ? "" : "s"}…`, `Hämtar innehållet i ${n} ${n === 1 ? "modul" : "moduler"}…`, `De inhoud van ${n} module${n === 1 ? "" : "s"} ophalen…`),
    pages: () => tr(`Fetching ${n} page${n === 1 ? "" : "s"}…`, `Hämtar ${n} ${n === 1 ? "sida" : "sidor"}…`, `${n} pagina${n === 1 ? "" : "'s"} ophalen…`),
    topics: () => tr(`Fetching ${n} discussion${n === 1 ? "" : "s"}…`, `Hämtar ${n} ${n === 1 ? "diskussion" : "diskussioner"}…`, `${n} discussie${n === 1 ? "" : "s"} ophalen…`),
    replies: () => tr(`Fetching the replies in ${n} discussion${n === 1 ? "" : "s"}…`, `Hämtar svaren i ${n} ${n === 1 ? "diskussion" : "diskussioner"}…`, `De reacties in ${n} discussie${n === 1 ? "" : "s"} ophalen…`),
    resolve: () => tr(`Finding ${n} more file${n === 1 ? "" : "s"}…`, `Letar upp ${n} ${n === 1 ? "fil" : "filer"} till…`, `Nog ${n} bestand${n === 1 ? "" : "en"} opzoeken…`),
    notes: () => tr("Writing the notes…", "Skriver anteckningarna…", "De aantekeningen schrijven…"),
    nofiles: () => n ? tr(`No files to download: ${n} ${n === 1 ? "is" : "are"} closed to students.`, `Inga filer att ladda ner: ${n} ${n === 1 ? "är stängd" : "är stängda"} för studenter.`, `Geen bestanden om te downloaden: ${n} ${n === 1 ? "is" : "zijn"} afgesloten voor studenten.`)
                     : tr("No files to download in this course.", "Inga filer att ladda ner i den här kursen.", "Geen bestanden om te downloaden in deze cursus."),
    files: () => !d && m.size ? tr(`Downloading ${t} files (~${m.size})…`, `Laddar ner ${t} filer (~${m.size})…`, `${t} bestanden downloaden (~${m.size})…`)
                              : tr(`Downloading files${of}${bad}…`, `Laddar ner filer${of}${bad}…`, `Bestanden downloaden${of}${bad}…`),
    external: () => tr(`Downloading files from outside Canvas${of}${bad}…`, `Laddar ner filer utanför Canvas${of}${bad}…`, `Bestanden van buiten Canvas downloaden${of}${bad}…`),
    zip: () => tr("Packing it up…", "Packar ihop…", "Inpakken…"),
    save: () => tr(`Saving it${m.size ? ` (${m.size})` : ""}…`, `Sparar${m.size ? ` (${m.size})` : ""}…`, `Opslaan${m.size ? ` (${m.size})` : ""}…`),
  }[m.step];
  if (step) return step();
  const code = {
    login: () => m.kind === "error" ? tr("Your Canvas sign-in has run out. Log in to Canvas again, then get the course again.", "Din inloggning på Canvas har gått ut. Logga in på Canvas igen och hämta sedan kursen igen.", "Je inlog bij Canvas is verlopen. Log opnieuw in bij Canvas en haal de cursus dan opnieuw op.")
                                    : tr("Log in to Canvas, then try again.", "Logga in på Canvas och försök sedan igen.", "Log in bij Canvas en probeer het dan opnieuw."),
    course: () => tr(`Canvas wouldn't open this course${m.status ? ` (${m.status})` : ""}.`, `Canvas ville inte öppna den här kursen${m.status ? ` (${m.status})` : ""}.`, `Canvas wilde deze cursus niet openen${m.status ? ` (${m.status})` : ""}.`),
    nocourse: () => tr("Canvas didn't send this course.", "Canvas skickade inte den här kursen.", "Canvas heeft deze cursus niet gestuurd."),
    notcourse: () => tr("That isn't a Canvas course.", "Det är ingen Canvas-kurs.", "Dat is geen Canvas-cursus."),
  }[m.code];
  if (code) return code();
  return String((field === "error" ? m.error : m.text) || "");
}

// how long it's been going, and since Canvas last said anything: a slow step, not a stall
const mins = ms => { const m = Math.floor(ms / 60000), x = Math.floor(ms / 1000) % 60; return m ? `${m} min ${x} s` : `${x} s` };
function exportTime() {
  const c = S.canvas, now = Date.now();
  if (!c.started) return "";
  const quiet = now - (c.heard || c.started);
  return tr("Going for", "Har hållit på i", "Bezig:") + " " + mins(now - c.started) +
    (quiet > 30000 ? " · " + tr("last word from Canvas", "senaste beskedet från Canvas för", "laatste bericht van Canvas") + " " + mins(quiet) + " " + tr("ago", "sedan", "geleden") : "");
}
setInterval(() => { const el = document.getElementById("cTime"); if (el && S.canvas.phase === "exporting") el.textContent = exportTime() }, 1000);

/** "14 Jan" from 2026-01-14, in the app's language. */
function shortDay(iso) {
  const d = new Date(iso + "T12:00:00");
  return isNaN(d) ? iso : d.toLocaleDateString(LANG === "sv" ? "sv-SE" : LANG === "nl" ? "nl-NL" : "en-GB", { day: "numeric", month: "short" });
}
/** The exam on the picked course's Canvas calendar (mapper.js's nextExams), for the build: YYYY-MM-DD or "". */
const pickedExam = () => { const c = S.canvas, x = (c.courses || []).find(x => x.id === c.pick); return x && x.exam && x.exam > new Date().toISOString().slice(0, 10) ? x.exam : "" };

/** Which school's Canvas (SchoolPicker in Onboarding.swift): Stockholm School of Economics to start with, by name;
 *  Change searches Canvas's own public list of schools (school_search: only the name typed goes), and a school picked
 *  fills in its address. Its address can still be typed. */
let schoolAsk = 0;
function schoolPicker(c, first) {
  const sch = S.school || (S.school = { changing: false, typing: false, q: "", found: null });
  const saved = String((S.info.settings || {}).canvasSchool || "Stockholm School of Economics\tsse.instructure.com").split("\t");
  const name = saved.length === 2 && saved[1] === c.host ? saved[0] : "";
  const open = `<button class="btn primary" style="flex:none">${first ? tr("Log in to Canvas", "Logga in på Canvas", "Log in op Canvas") : tr("Open Canvas", "Öppna Canvas", "Canvas openen")}</button>`;
  if (!sch.changing) return `<p class="small mut" style="margin:0 0 6px">${tr("Your school", "Din skola", "Je school")}</p>
    <form class="row" data-form="canvas" style="flex-wrap:nowrap"><input type="hidden" name="host" value="${esc(c.host)}">
      <div class="grow"><b>${esc(name || c.host)}</b>${name ? `<div class="small mut">${esc(c.host)}</div>` : ""}</div>
      <button type="button" class="btn" data-act="schoolChange">${tr("Change", "Ändra", "Wijzigen")}</button>${open}</form>`;
  if (sch.typing) return `<p class="mut">${tr("The address you open Canvas at, like sse.instructure.com.", "Adressen du öppnar Canvas på, som sse.instructure.com.", "Het adres waarop je Canvas opent, zoals sse.instructure.com.")}</p>
    <form class="row" data-form="canvas"><input type="text" name="host" value="${esc(c.host)}" placeholder="sse.instructure.com" style="flex:1;min-width:220px">${open}</form>
    <p class="small"><a data-act="schoolSearch">${tr("Search instead", "Sök i stället", "Toch zoeken")}</a></p>`;
  return `<p class="small mut" style="margin:0 0 6px">${tr("Your school", "Din skola", "Je school")}</p>
    <input type="text" id="schoolQ" value="${esc(sch.q)}" placeholder="${tr("Your school's name, e.g. Lund", "Skolans namn, t.ex. Lund", "Naam van je school, bijv. Utrecht")}" style="width:100%">
    <div id="schoolHits">${schoolHits()}</div>
    <p class="small" style="margin-top:8px"><a data-act="schoolType">${tr("Type its Canvas address", "Skriv dess Canvas-adress", "Typ het Canvas-adres")}</a> · <a data-act="schoolCancel">${tr("Cancel", "Avbryt", "Annuleren")}</a></p>`;
}
function schoolHits() {
  const f = S.school && S.school.found;
  if (f === null || f === undefined) return "";
  if (f === false) return `<p class="small mut">${tr("Canvas's school list didn't answer. Type your school's Canvas address instead.", "Canvas skollista svarade inte. Skriv din skolas Canvas-adress i stället.", "De schoollijst van Canvas gaf geen antwoord. Typ in plaats daarvan het Canvas-adres van je school.")}</p>`;
  return f.map(x => `<button class="obchoice" style="width:100%;margin-top:6px" data-school="${esc(x.domain)}" data-name="${esc(x.name)}"><span><b>${esc(x.name)}</b><span>${esc(x.domain)}</span></span></button>`).join("");
}
function wireSchool() {
  const q = document.getElementById("schoolQ");
  if (q) {
    if (document.activeElement !== q) { q.focus(); q.setSelectionRange(q.value.length, q.value.length) }
    q.oninput = () => {
      S.school.q = q.value; const mine = ++schoolAsk;
      setTimeout(() => {
        if (mine !== schoolAsk) return;
        call("school_search", { name: q.value }).then(r => { if (mine === schoolAsk) { S.school.found = Array.isArray(r) ? r : false; const h = document.getElementById("schoolHits"); if (h) { h.innerHTML = schoolHits(); wireSchool() } } });
      }, 300);
    };
  }
  document.querySelectorAll("[data-school]").forEach(b => b.onclick = async () => {
    const c = S.canvas; c.host = b.dataset.school;
    await call("set_setting", { key: "canvasSchool", value: b.dataset.name + "\t" + c.host });
    S.info = await call("app_info"); S.school = null; render();
  });
}

function canvasView() {
  return `<div class="wrap">${topBar(tr("Get a course from Canvas", "Hämta en kurs från Canvas", "Een cursus van Canvas halen"), true)}<div class="card">${canvasBody(false)}</div></div>`;
}
/** Where Canvas has got to: the school, signing in, which course, the course coming down. `first`: on the walk-through,
 *  where the course chosen is got and built at once (obBuild). */
function canvasBody(first) {
  const c = S.canvas;
  if (!c.host) c.host = (S.info.settings && S.info.settings.canvasHost) || "sse.instructure.com";
  let body;
  if (c.phase === "done") {
    body = `<h3>${tr("Got it", "Klart", "Gelukt")}</h3><p class="mut">${tr("Kept in Documents › Simeon:", "Sparad i Dokument › Simeon:", "Bewaard in Documenten › Simeon:")} <b>${esc(base(c.path))}</b></p>
      ${c.missing ? `<p class="small" style="color:var(--bad)">${esc(c.missing)}</p>` : ""}
      <button class="btn primary" data-act="buildFromCanvas">${tr("Build a plan from it", "Bygg en plan av den", "Maak er een plan van")}</button>`;
  } else if (c.phase === "exporting") {
    const pct = Math.round((c.share || .02) * 100);
    body = `<div class="hello" style="margin:0 0 6px"><canvas class="simeon running"></canvas><h3 style="margin:0">${tr("Getting the course…", "Hämtar kursen…", "De cursus ophalen…")}</h3></div>
      <div class="bar cbar"><i style="width:${pct}%"></i></div>
      <p class="mut" style="margin-top:8px">${esc(c.text || tr("Starting…", "Startar…", "Starten…"))}</p>
      <p class="small mut" id="cTime">${exportTime()}</p>
      <p class="small mut">${tr("It carries on even if you close the Canvas window.", "Det fortsätter även om du stänger Canvas-fönstret.", "Het gaat door, ook als je het Canvas-venster sluit.")}
      ${tr("Every page and file, a few at a time so Canvas isn't rushed. A big course takes a few minutes. You can carry on with anything.", "Varje sida och fil, några i taget så att Canvas inte stressas. En stor kurs tar några minuter. Du kan göra annat under tiden.", "Elke pagina en elk bestand, een paar tegelijk zodat Canvas niet wordt opgejaagd. Een grote cursus duurt een paar minuten. Je kunt gewoon verder met iets anders.")}</p>`;
  } else if (c.phase === "ready") {
    // a dropdown, as the Mac app's Picker: however many courses, the button stays beside it
    body = `${first ? "" : `<h3>${tr("Which course?", "Vilken kurs?", "Welke cursus?")}</h3>`}
      <div class="row" style="flex-wrap:nowrap"><select data-course aria-label="${tr("Which course?", "Vilken kurs?", "Welke cursus?")}" style="flex:1;min-width:0">${c.courses.map(x => `<option value="${esc(x.id)}" ${x.id === c.pick ? "selected" : ""}>${esc(x.name)}${x.term ? ` · ${esc(x.term)}` : ""}${x.exam ? " · " + tr("exam", "tenta", "tentamen") + " " + esc(shortDay(x.exam)) : ""}</option>`).join("")}</select>
      <button class="btn primary" data-act="${first ? "obBuild" : "canvasExport"}" style="flex:none" ${c.pick ? "" : "disabled"}>${first ? tr("Build my plan", "Bygg min plan", "Maak mijn plan") : tr("Get this course", "Hämta den här kursen", "Deze cursus ophalen")}</button></div>
      ${first ? `<p class="small" style="margin:10px 0 0"><a data-act="obSchool">${tr("Another school", "En annan skola", "Een andere school")}</a></p>` : ""}
      ${c.courses[0] && c.courses[0].id === c.pick && c.courses[0].exam ? `<p class="small mut" style="margin-top:10px">${tr(`Picked: the course with the nearest exam on Canvas, ${esc(shortDay(c.courses[0].exam))}. The plan runs up to it.`, `Vald: kursen med närmast tenta på Canvas, ${esc(shortDay(c.courses[0].exam))}. Planen går fram till den.`, `Gekozen: de cursus met het eerstvolgende tentamen op Canvas, ${esc(shortDay(c.courses[0].exam))}. Het plan loopt tot dan.`)}</p>` : ""}`;
  } else {
    body = schoolPicker(c, first);
    body += `
      ${c.phase === "opening" ? `<p class="small mut" style="margin-top:12px">${tr("Opening Canvas…", "Öppnar Canvas…", "Canvas openen…")}</p>` : ""}
      ${c.phase === "signin" ? `<p class="small" style="margin-top:12px">${tr("Sign in in the Canvas window, then come back and press", "Logga in i Canvas-fönstret, kom sedan tillbaka och tryck på", "Log in in het Canvas-venster, kom dan terug en kies")} <a data-act="canvasCourses">${tr("Show my courses", "Visa mina kurser", "Mijn cursussen tonen")}</a>.</p>` : ""}
      ${c.phase === "failed" ? `<p class="small" style="color:var(--bad);margin-top:12px">${esc(c.text)}</p>` : ""}`;
  }
  return body;
}

// ---------- the walk-through: one screen, two steps (Onboarding.swift)

/** Step 1's state: installed and signed in, and then the terms understood with training off. */
const obReady = () => !!(S.conn && S.conn.path && S.conn.signedIn !== false);
const obConnected = () => obReady() && !needsTerms() && !S.obChange;

/** One of the two: its number (a tick once done), its title and line, and what there is to do under them while it's open. */
function obStep(n, done, open, title, line, body) {
  return `<section class="obstep${done ? " done" : ""}${open ? "" : " later"}" aria-label="${tr(`Step ${n} of 2`, `Steg ${n} av 2`, `Stap ${n} van 2`)}">
    <div class="obhead"><span class="obnum2">${done ? icon("check", 12) : n}</span><div class="grow"><b>${title}</b><span>${line}</span></div>
      ${done ? `<button class="btn quiet" data-act="obChange">${tr("Change", "Ändra", "Wijzigen")}</button>` : ""}</div>
    ${open && !done ? `<div class="obdo">${body}</div>` : ""}</section>`;
}

/** Step 1: the three as choices, whether it's ready, the one button that installs and signs in, then training off. */
function obConnect() {
  const c = S.conn, who = (S.info.settings || {}).assistant || "claude", ready = obReady();
  const say = !c ? tr("Checking…", "Kontrollerar…", "Controleren…")
    : ready && c.local ? tr("Ollama is ready, on this computer.", "Ollama är redo, på den här datorn.", "Ollama is klaar, op deze computer.")
    : ready ? tr(`${c.name} is ready, on your ${c.account} account.`, `${c.name} är redo, på ditt ${c.account}-konto.`, `${c.name} is klaar, op je ${c.account}-account.`)
    : c.local ? tr("Ollama isn't set up yet.", "Ollama är inte installerat än.", "Ollama is nog niet ingesteld.")
    : !c.path ? tr(`${c.name} isn't on this computer yet.`, `${c.name} finns inte på den här datorn än.`, `${c.name} staat nog niet op deze computer.`)
    : tr(`${c.name} is here. Sign in once, and it's ready.`, `${c.name} finns här. Logga in en gång, så är det klart.`, `${c.name} is er. Log één keer in, dan is hij klaar.`);
  // the app's own icon, its name the tooltip and what a screen reader says (Onboarding.swift's tiles)
  const choice = (v, h, line) => `<button data-v="${v}" class="obchoice obtile${who === v ? " on" : ""}" aria-pressed="${who === v}" title="${h}" aria-label="${h}, ${line}"><img src="assistants/${v === "codex" ? "chatgpt" : v}.png" alt=""><span>${line}</span></button>`;
  return `${!ready || S.obChange ? `<div class="obchoices obtiles" data-seg="assistant">
      ${choice("claude", "Claude Code", tr("A Claude plan", "Ett Claude-abonnemang", "Een Claude-abonnement"))}
      ${choice("codex", "ChatGPT Codex", tr("A ChatGPT plan", "Ett ChatGPT-abonnemang", "Een ChatGPT-abonnement"))}
      ${choice("ollama", "Ollama", tr("Neither: free, on this computer", "Inget: gratis, på den här datorn", "Geen van beide: gratis, op deze computer"))}</div>` : ""}
    <div class="row" style="flex-wrap:nowrap"><span class="status ${!c ? "" : ready ? "good" : "warn"}"><i></i></span><span class="grow" style="font-size:13.5px">${say}</span>
      ${ready && !S.obChange ? `<button class="btn quiet" data-act="obChange">${tr("Change", "Ändra", "Wijzigen")}</button>`
        : `<button class="btn quiet" data-act="recheck" title="${tr("Recheck", "Kontrollera igen", "Opnieuw controleren")}">${icon("update", 13)}</button>`}</div>
    ${c && !ready ? (c.local || c.path ? installGuide(c) : `<div class="row" style="margin-top:10px;flex-wrap:nowrap">${connectButton(c, "btn primary")}<span class="small mut">${S.inst && S.inst.stage ? "" : tr("About a minute, nothing to type. I'll notice when you're signed in.", "Ungefär en minut, inget att skriva. Jag märker när du är inloggad.", "Ongeveer een minuut, niets te typen. Ik merk het als je bent ingelogd.")}</span></div>
      <details class="small mut" style="margin-top:10px"><summary>${tr("Other ways", "Andra sätt", "Andere manieren")}</summary>${installGuide(c)}</details>`) : ""}
    ${ready && needsTerms() && !S.obChange ? obTermsCard(c) : ""}`;
}

/** Signed in: what it means, and turning training off, here rather than as a sheet at the first build (Onboarding.swift's
 *  termsCard). The switch was opened in the browser they signed in with (watchSignIn); Open the setting opens it again. */
function obTermsCard(c) {
  const codex = trainWho() === "codex", company = codex ? "OpenAI" : "Anthropic";
  return `<div class="note obterms"><b>${c.local ? tr("One thing before I read your course", "En sak innan jag läser din kurs", "Eén ding voordat ik je cursus lees") : tr("Last thing: turn off training", "Sista saken: stäng av träning", "Laatste ding: zet training uit")}</b>
    <p>${c.local ? tr("Your course stays on this computer: nothing is sent to an AI company.", "Din kurs stannar på den här datorn: inget skickas till ett AI-företag.", "Je cursus blijft op deze computer: er wordt niets naar een AI-bedrijf gestuurd.")
      : tr(`Your course goes to ${company}, under your account. So that it isn't used to train their models, turn this off: <b>${trainWhere()}</b>.`, `Din kurs går till ${company}, under ditt konto. För att den inte ska användas för att träna deras modeller, stäng av det här: <b>${trainWhere()}</b>.`, `Je cursus gaat naar ${company}, onder je account. Zet dit uit, zodat hij niet wordt gebruikt om hun modellen te trainen: <b>${trainWhere()}</b>.`)}</p>
    <p class="mut">${tr("The course isn't yours to share, AI can be wrong, and your school's rules on AI are yours to follow.", "Kursen är inte din att dela, AI kan ha fel, och din skolas regler om AI är dina att följa.", "De cursus is niet van jou om te delen, AI kan zich vergissen, en de regels van je school over AI zijn aan jou om te volgen.")}</p>
    <details class="mut"><summary>${tr("All of it", "Allt i sin helhet", "Alles")}</summary>${termsList()}
      <p><a data-act="aiTermsRead">${tr("Read the terms…", "Läs villkoren…", "Lees de voorwaarden…")}</a></p></details>
    <div class="row"><button class="btn primary" data-act="obTermsYes">${c.local ? tr("I understand", "Jag förstår", "Ik begrijp het") : tr("I understand, and training is off", "Jag förstår, och träning är avstängd", "Ik begrijp het, en training staat uit")}</button>
      ${c.local ? "" : `<button class="btn" data-act="trainOpen">${tr("Open the setting", "Öppna inställningen", "Open de instelling")}</button>`}</div></div>`;
}

/** The walk-through's start: an assistant already installed and signed in is picked, so step 1 is done once training
 *  is off too; else Codex, when only ChatGPT's app is here (ready_assistant). Asked once. */
let obLooked = false;
function obPickFirst() {
  if (obLooked) return;
  obLooked = true;
  call("ready_assistant").then(async r => {
    if (!r || (!r.ready && !r.pick)) return;
    if (r.pick && r.pick !== ((S.info.settings || {}).assistant || "claude")) {
      await call("set_setting", { key: "assistant", value: r.pick }); S.info = await call("app_info");
    }
    S.conn = await call("connection", { fresh: true }).catch(() => S.conn);
    render();
  }).catch(() => {});
}

function welcome() {
  obPickFirst();
  const c = S.conn, on = obConnected();
  return `<div class="ob one">
    <div class="obtop"><button class="btn quiet" data-act="obDone">${tr("Skip", "Hoppa över", "Overslaan")}</button></div>
    <div class="obpage"><div class="obinner">
      <div class="hello obhi"><canvas class="simeon bob"></canvas><div><h1>${tr("Hi, I'm Simeon.", "Hej, jag är Simeon.", "Hoi, ik ben Simeon.")}</h1>
        <p>${tr("Two steps, and I'll turn your course into a plan up to the exam.", "Två steg, så gör jag om din kurs till en plan fram till tentan.", "Twee stappen, en ik maak van je cursus een plan tot het tentamen.")}</p></div></div>
      ${obStep(1, on, true, on ? tr(`${esc(c.name)} is connected`, `${esc(c.name)} är anslutet`, `${esc(c.name)} is verbonden`) : tr("Connect your AI", "Anslut din AI", "Verbind je AI"),
        on ? (c.local ? tr("Your course stays on this computer.", "Din kurs stannar på den här datorn.", "Je cursus blijft op deze computer.") : tr("Training is off.", "Träning är avstängd.", "Training staat uit."))
           : tr("I use it to read your course, on your own account.", "Jag använder den för att läsa din kurs, på ditt eget konto.", "Ik gebruik hem om je cursus te lezen, op je eigen account."), on ? "" : obConnect())}
      ${obStep(2, false, on, tr("Log in to Canvas and choose your course", "Logga in på Canvas och välj din kurs", "Log in op Canvas en kies je cursus"),
        tr("Then I start building your plan. You can leave me to it.", "Sedan börjar jag bygga din plan. Du kan göra annat under tiden.", "Daarna begin ik aan je plan. Je kunt intussen iets anders doen."), on ? canvasBody(true) : "")}
    </div></div></div>`;
}

// ---------- the student's own plans, back from a recovery code

function importView() {
  const m = S.imp || {};
  const title = tr("Restore your plans", "Återställ dina planer", "Je plannen terugzetten");
  let body;
  if (m.phase === "loading" || m.phase === "adding") {
    body = `<p class="mut">${m.phase === "adding" ? tr("Adding it, and rebuilding Simeon…", "Lägger till den och bygger om Simeon…", "Toevoegen en Simeon opnieuw maken…") : tr("Reading the plan…", "Läser planen…", "Het plan lezen…")}</p>`;
  } else if (m.phase === "failed") {
    body = `<p style="color:var(--bad)">${esc(m.error)}</p><button class="btn" data-act="impCancel">${tr("Close", "Stäng", "Sluiten")}</button>`;
  } else if (m.phase === "done") {
    body = `<h3>${tr(`${m.count} plan${m.count === 1 ? "" : "s"} back`, `${m.count} ${m.count === 1 ? "plan" : "planer"} tillbaka`, `${m.count} ${m.count === 1 ? "plan" : "plannen"} terug`)}</h3>
      <p class="mut">${tr("Your progress comes across the next time you open Simeon in your browser.", "Dina framsteg följer med nästa gång du öppnar Simeon i webbläsaren.", "Je voortgang komt mee de volgende keer dat je Simeon in je browser opent.")}</p>
      <button class="btn primary" data-act="impOpen">${tr("Open my study plan", "Öppna min studieplan", "Open mijn studieplan")}</button>`;
  } else {
    body = `<p>${tr("These plans were kept with your recovery code:", "De här planerna sparades med din återställningskod:", "Deze plannen zijn bewaard met je herstelcode:")}</p>
      <ul>${(m.names || []).map(n => `<li>${esc(n)}</li>`).join("")}</ul>
      <div class="row"><button class="btn primary" data-act="impRestore">${tr("Put them back", "Lägg tillbaka dem", "Zet ze terug")}</button><button class="btn quiet" data-act="impCancel">${tr("Not now", "Inte nu", "Niet nu")}</button></div>`;
  }
  return `<div class="wrap">${topBar(title, true)}<div class="card">${body}</div></div>`;
}

// ---------- the bar along the bottom

function clockFraction(j) {
  if (!j.started || !j.estimate) return 0;
  const el = (Date.now() - j.started) / 1000;
  return 0.95 * (1 - Math.exp(-2.25 * el / j.estimate));        // JobClock.fraction
}
function remaining(j) {
  const el = (Date.now() - j.started) / 1000, left = j.estimate - el;
  // well past the estimate, said, not "Nearly there" for an hour (JobClock.remaining, review X1-8)
  if (left < -10 * 60) { const m = Math.floor(el / 60); return tr(`Taking longer than usual: ${m} minutes so far`, `Tar längre tid än vanligt: ${m} minuter hittills`, `Duurt langer dan gewoonlijk: al ${m} minuten`) }
  if (left < 45) return tr("Nearly there…", "Snart klart…", "Bijna klaar…");
  const m = Math.round(left / 60);
  return m <= 1 ? tr("About a minute left", "Ungefär en minut kvar", "Nog ongeveer een minuut") : tr(`About ${m} minutes left`, `Ungefär ${m} minuter kvar`, `Nog ongeveer ${m} minuten`);
}
let showLog = false, logOffered = false;   // the running log is for someone who goes looking: Alt-click on the bar, for the session

/** A build or an update pauses instead of stopping (BackgroundWork.Kind.pauses): no question, since nothing is lost. */
const pauses = j => j.kind === "build" || j.kind === "plan_update";
/** Where a paused job got to: the step it was in begins again, the ones before are kept (ContentView.pausedLine). */
function pausedLine(j) {
  const at = j.stepLabel ? ` (${esc(j.stepLabel)})` : "";
  return j.step > 0
    ? tr(`You paused it at step ${j.step} of ${j.of}${at}. Everything so far is kept: continue whenever you like, and it carries on from there.`, `Du pausade den vid steg ${j.step} av ${j.of}${at}. Allt hittills är sparat: fortsätt när du vill, så fortsätter den därifrån.`, `Je hebt het gepauzeerd bij stap ${j.step} van ${j.of}${at}. Alles tot nu toe is bewaard: ga verder wanneer je wilt, dan gaat het daar verder.`)
    : tr("You paused it before the first step was done. Continue whenever you like.", "Du pausade den innan första steget var klart. Fortsätt när du vill.", "Je hebt het gepauzeerd voordat de eerste stap klaar was. Ga verder wanneer je wilt.");
}

/** Stop is easy to press by mistake, so it asks first, in the bar itself. */
let askStop = false;
function stopQuestion(j) {
  const q = { build: tr("Stop building your plan?", "Sluta bygga din plan?", "Stoppen met je plan maken?"), plan_update: tr("Stop updating your plan?", "Sluta uppdatera din plan?", "Stoppen met je plan bijwerken?"), cards: tr("Stop making your flashcards?", "Sluta göra dina flashcards?", "Stoppen met je flashcards maken?"), summary: tr("Stop making your summary?", "Sluta göra din sammanfattning?", "Stoppen met je samenvatting maken?") }[j.kind] || tr("Stop what Simeon's doing?", "Stoppa det Simeon gör?", "Stoppen met waar Simeon mee bezig is?");
  const m = j.kind === "build"
    ? tr("What he's done so far is kept: Continue building carries on from there.", "Det han har gjort hittills sparas: Fortsätt bygga fortsätter därifrån.", "Wat hij al gedaan heeft blijft bewaard: Verder maken gaat daar verder.")
    : j.kind === "plan_update"
    ? tr("What he's done so far is kept: Continue updating carries on from there.", "Det han har gjort hittills sparas: Fortsätt uppdatera fortsätter därifrån.", "Wat hij al gedaan heeft blijft bewaard: Verder bijwerken gaat daar verder.")
    : tr("What he's done so far won't be kept: next time he starts again.", "Det han har gjort hittills sparas inte: nästa gång börjar han om.", "Wat hij al gedaan heeft wordt niet bewaard: de volgende keer begint hij opnieuw.");
  return `<div class="stopask"><b>${q}</b><div class="mut">${m}</div>
    <div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="keepGoing">${tr("Keep going", "Fortsätt", "Doorgaan")}</button><button class="btn danger" data-act="stop">${tr("Stop", "Stoppa", "Stoppen")}</button></div></div>`;
}

function renderJob() {
  const bar = $("#jobbar"), j = S.job;
  const show = j && (j.running || j.report || j.error || j.paused);
  bar.classList.toggle("on", !!show);
  if (!j || !j.running) askStop = false;
  if (!show) { bar.innerHTML = ""; return }
  const doing = { build: tr("Simeon is building your plan", "Simeon bygger din plan", "Simeon maakt je plan"), plan_update: tr("Simeon is updating your plan", "Simeon uppdaterar din plan", "Simeon werkt je plan bij"), cards: tr("Simeon is making your flashcards", "Simeon gör dina flashcards", "Simeon maakt je flashcards"), summary: tr("Simeon is summarising your course", "Simeon sammanfattar din kurs", "Simeon vat je cursus samen") }[j.kind] || "";
  let body;
  if (j.running) {
    const pct = Math.max(1, Math.round(100 * clockFraction(j)));
    body = `<div class="jhead" data-act="log" role="button" tabindex="0"><canvas class="simeon"></canvas><div class="grow">
        <div class="row" style="flex-wrap:nowrap;gap:8px"><div class="label grow">${j.checking ? esc(j.stepLabel) : doing}</div><div class="left">${j.checking ? "" : remaining(j)}</div></div>
        <div class="bar"><i style="width:${pct}%"></i></div></div>
        <span class="chev">${icon(showLog ? "chevdown" : "chevup", 11)}</span></div>
      ${S.lowBat ? `<div class="warn small" style="padding:0 14px 6px">${tr("Your battery is low: plug in your computer.", "Batteriet är lågt: koppla in laddaren.", "Je batterij is bijna leeg: sluit je computer aan.")}</div>` : ""}
      <div class="small row" style="padding:0 14px 8px;gap:14px">${pauses(j) && !j.checking ? `<a data-act="pause" title="${tr("Stop for now and keep everything: carry on later from where he got to.", "Stanna för nu och behåll allt: fortsätt senare där han kom till.", "Stop voor nu en bewaar alles: ga later verder waar hij gebleven was.")}">${icon("pause", 10)} ${tr("Pause", "Pausa", "Pauzeren")}</a>` : ""}<a data-act="game">${$("#gamebar").hidden ? tr("Play Simeon runs while you wait", "Spela Simeon springer medan du väntar", "Speel Simeon rent terwijl je wacht") : tr("Close the game", "Stäng spelet", "Spel sluiten")}</a></div>
      ${showLog ? `<div class="more">
        ${j.stepLabel ? `<div class="mut">${tr(`Step ${j.step} of ${j.of}`, `Steg ${j.step} av ${j.of}`, `Stap ${j.step} van ${j.of}`)}: ${esc(j.stepLabel)}</div>` : ""}
        <div>${tr("You can carry on with whatever else you were doing: he tells you when he's done.", "Du kan fortsätta med det du höll på med: han säger till när han är klar.", "Je kunt gewoon doorgaan met wat je aan het doen was: hij laat het weten als hij klaar is.")}</div>
        <div class="warn">${tr("He's keeping your computer awake while he works. Just don't close the lid.", "Han håller datorn vaken medan han jobbar. Stäng bara inte locket.", "Hij houdt je computer wakker terwijl hij werkt. Klap alleen het deksel niet dicht.")}</div>
        ${logOffered ? `<div class="log mono">${esc((j.log || []).slice(-80).join("\n"))}</div>` : ""}
        ${pauses(j) ? "" : askStop ? stopQuestion(j) : `<div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="askStop">${tr("Stop", "Stoppa", "Stoppen")}</button></div>`}</div>` : ""}`;
  } else if (j.paused) {
    body = `<div class="jhead"><canvas class="simeon"></canvas><div class="label grow">${j.kind === "plan_update" ? tr("Your update is paused", "Din uppdatering är pausad", "Je update is gepauzeerd") : tr("Your plan is paused", "Din plan är pausad", "Je plan is gepauzeerd")}</div>
      <button class="x" data-act="closebar" title="${tr("Close", "Stäng", "Sluiten")}">${icon("x", 11)}</button></div>
      <div class="mut small" style="padding:0 14px">${pausedLine(j)}</div>
      <div class="row" style="justify-content:flex-end">
      ${j.canContinue && j.kind === "build" ? `<button class="btn primary" data-act="continue">${tr("Continue building", "Fortsätt bygga", "Verder maken")}</button>` : ""}
      ${j.canContinueUpdate && j.kind === "plan_update" ? `<button class="btn primary" data-act="continueUpdate">${tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken")}</button>` : ""}</div>`;
  } else if (j.error) {
    body = `<div class="jhead"><canvas class="simeon"></canvas><div class="label grow">${tr("Simeon had to stop", "Simeon fick stanna", "Simeon moest stoppen")}</div>
      <button class="x" data-act="closebar" title="${tr("Close", "Stäng", "Sluiten")}">${icon("x", 11)}</button></div>
      <div class="err">${esc(j.error)}</div>
      <div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="log">${showLog ? tr("Hide details", "Dölj detaljer", "Details verbergen") : tr("Details", "Detaljer", "Details")}</button>
      ${j.signedOut ? connectButton({ path: true }, "btn") : ""}
      ${j.canContinue ? `<button class="btn primary" data-act="continue">${tr("Continue building", "Fortsätt bygga", "Verder maken")}</button>` : ""}
      ${j.canContinueUpdate && j.kind === "plan_update" ? `<button class="btn primary" data-act="continueUpdate">${tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken")}</button>` : ""}</div>
      ${showLog ? `<div class="log mono" style="margin-top:8px">${esc((j.log || []).slice(-80).join("\n"))}</div>` : ""}`;
  } else if (j.checkThings > 0 && pauses(j)) {
    // built, but Simeon's own check found things (verify-plan): never "ready"; kept, to study from, and Continue fixes them
    const n = j.checkThings, name = j.assistant === "codex" ? "ChatGPT Codex" : j.assistant === "ollama" ? "Ollama" : "Claude Code";
    const title = n === 1 ? tr("Built, 1 thing not checked", "Byggd, 1 sak inte kontrollerad", "Gemaakt, 1 ding niet gecontroleerd")
      : tr(`Built, ${n} things not checked`, `Byggd, ${n} saker inte kontrollerade`, `Gemaakt, ${n} dingen niet gecontroleerd`);
    const probs = j.checkProblems || [], more = probs.length - 8;
    const lines = reportLines(j.report);
    body = `<div class="jhead"><canvas class="simeon"></canvas><div class="label grow">${title}</div><button class="x" data-act="closebar" title="${tr("Close", "Stäng", "Sluiten")}">${icon("x", 11)}</button></div>
      <div class="small" style="padding:0 14px">${tr(`Simeon's own checks found things the plan doesn't have right yet. The plan is kept and you can study from it; Continue asks ${esc(name)} to fix them.`, `Simeons egna kontroller hittade saker som planen inte har rätt än. Planen sparas och du kan plugga med den; Fortsätt ber ${esc(name)} att rätta dem.`, `Simeons eigen controles vonden dingen die het plan nog niet goed heeft. Het plan blijft bewaard en je kunt ermee leren; met Verder laat je ${esc(name)} ze verbeteren.`)}</div>
      ${probs.length ? `<ul class="small" style="margin:6px 14px 6px 32px;padding:0">${probs.slice(0, 8).map(p => `<li>${esc(p)}</li>`).join("")}${more > 0 ? `<li class="mut">${tr(`and ${more} more`, `och ${more} till`, `en nog ${more}`)}</li>` : ""}</ul>` : ""}
      ${showLog ? `<div class="report">${reportHTML(lines.slice(0, 40))}</div>` : ""}
      <div class="row" style="justify-content:flex-end"><button class="btn quiet" data-act="log">${showLog ? tr("Hide details", "Dölj detaljer", "Details verbergen") : tr("Details", "Detaljer", "Details")}</button>
      ${j.plan ? `<button class="btn" data-act="openPlan">${tr("Open my study plan", "Öppna min studieplan", "Open mijn studieplan")}</button>` : ""}
      ${j.canContinue && j.kind === "build" ? `<button class="btn primary" data-act="continue">${tr("Continue building", "Fortsätt bygga", "Verder maken")}</button>` : ""}
      ${j.canContinueUpdate && j.kind === "plan_update" ? `<button class="btn primary" data-act="continueUpdate">${tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken")}</button>` : ""}</div>`;
  } else {
    const done = { build: tr("Your plan is ready", "Din plan är klar", "Je plan is klaar"), plan_update: tr("Your plan is up to date", "Din plan är uppdaterad", "Je plan is bijgewerkt"), cards: tr("Your flashcards are ready", "Dina flashcards är klara", "Je flashcards zijn klaar"), summary: tr("Your summary is ready", "Din sammanfattning är klar", "Je samenvatting is klaar") }[j.kind];
    const lines = reportLines(j.report);
    body = `<div class="jhead"><canvas class="simeon"></canvas><div class="label grow">${done}</div><button class="x" data-act="closebar" title="${tr("Close", "Stäng", "Sluiten")}">${icon("x", 11)}</button></div>
      <div class="report">${reportHTML(lines.slice(0, showLog ? 40 : 5))}${lines.length > 5 && !showLog ? ` <a data-act="log">${tr("More", "Mer", "Meer")}</a>` : ""}</div>
      ${missingHTML()}
      <div class="row" style="justify-content:flex-end"><button class="btn primary" data-act="openPlan">${j.kind === "cards" ? tr("Open my flashcards", "Öppna mina flashcards", "Open mijn flashcards") : j.kind === "summary" ? tr("Open my summary", "Öppna min sammanfattning", "Open mijn samenvatting") : tr("Open my study plan", "Öppna min studieplan", "Open mijn studieplan")}</button></div>`;
  }
  bar.innerHTML = body;
  bar.querySelectorAll("canvas.simeon").forEach(c => { c.classList.toggle("running", !!j.running); drawSimeon(c, j.running ? "runA" : "idleA") });
  bar.querySelectorAll("[data-act]").forEach(b => b.onclick = e => { e.stopPropagation(); if (e.altKey) logOffered = true; act(b.dataset.act, b) });
}
setInterval(() => { if (S.job && S.job.running) renderJob() }, 5000);

/** What the course names that the export didn't have (missing.json), after a build or an update. */
let missing = { plan: "", items: null };
function missingHTML() {
  const j = S.job;
  if (!j || !j.plan || j.kind === "cards" || j.kind === "summary") return "";
  if (missing.plan !== j.plan) {
    missing = { plan: j.plan, items: null };
    simeon.call("plan_missing", { id: j.plan }).then(m => { missing.items = (m && m.items) || []; renderJob() }).catch(() => {});
    return "";
  }
  const items = (missing.items || []).filter(i => i.what);
  if (!items.length) return "";
  const why = w => ({ failed: tr("wouldn't download", "gick inte att ladda ner", "wilde niet downloaden"), elsewhere: tr("on another site", "på en annan webbplats", "op een andere site") }[w]
    || tr("named, with no file", "nämnd, utan fil", "genoemd, zonder bestand"));
  return `<div class="small" style="margin:6px 0 10px"><span>${tr("What the course names that Simeon couldn't get:", "Det kursen nämner som Simeon inte kunde få tag på:", "Wat de cursus noemt maar Simeon niet kon krijgen:")}</span>
    <ul style="margin:4px 0 4px 18px;padding:0">${items.slice(0, 6).map(i => `<li>${esc(i.what)} <span class="mut">(${why(i.why)})</span></li>`).join("")}</ul>
    <span class="mut">${tr("Found them? Update the plan with them under Your own files.", "Hittat dem? Uppdatera planen med dem under Dina egna filer.", "Gevonden? Werk het plan ermee bij onder Je eigen bestanden.")}</span></div>`;
}

// ---------- Settings

/** Settings' sections, down the sidebar, as the Mac app's (SettingsTab): [id, icon, name, the line under its title]. */
function settingsSections() {
  const pc = S.info.platform === "windows";
  return [
    ["time", "calendar", tr("Your time", "Din tid", "Je tijd"), tr("Your hours, the days you study, the days you can't, and what each plan covers.", "Dina timmar, dagarna du pluggar, dagarna du inte kan, och vad varje plan täcker.", "Je uren, de dagen dat je studeert, de dagen dat je niet kunt, en wat elk plan behandelt.")],
    ["general", "gear", tr("General", "Allmänt", "Algemeen"), tr("You, your language, and how Simeon starts and stays up to date.", "Du, ditt språk, och hur Simeon startar och håller sig uppdaterad.", "Jij, je taal, en hoe Simeon opstart en up-to-date blijft.")],
    ["appearance", "palette", tr("How Simeon looks", "Hur Simeon ser ut", "Hoe Simeon eruitziet"), tr("Here and on your study page.", "Här och på din studiesida.", "Hier en op je studiepagina.")],
    ["desktop", "sidebar", pc ? "miniSimeon" : tr("miniSimeon & menu bar", "miniSimeon & menyraden", "miniSimeon & menubalk"), tr("Where Simeon waits when his window is closed.", "Där Simeon väntar när hans fönster är stängt.", "Waar Simeon wacht als zijn venster dicht is.")],
    ["connection", "sparkles", tr("AI connection", "AI-anslutning", "AI-verbinding"), tr("The AI that builds your plans and answers Ask Simeon: your own subscription.", "AI:n som bygger dina planer och svarar i Fråga Simeon: ditt eget abonnemang.", "De AI die je plannen maakt en Vraag het Simeon beantwoordt: je eigen abonnement.")],
    ["canvas", "globe", "Canvas", tr("Where your courses come from.", "Var dina kurser kommer ifrån.", "Waar je cursussen vandaan komen.")],
    ["reminders", "calendar", tr("Reminders & backups", "Påminnelser & backup", "Herinneringen & back-ups"), tr("So you don't miss a day, or lose a plan.", "Så att du inte missar en dag, eller tappar en plan.", "Zodat je geen dag mist, of een plan kwijtraakt.")],
    ["privacy", "lock", tr("Privacy", "Integritet", "Privacy"), tr("What Simeon sends: never your name, your course or your plans.", "Vad Simeon skickar: aldrig ditt namn, din kurs eller dina planer.", "Wat Simeon verstuurt: nooit je naam, je cursus of je plannen.")],
    ["advanced", "sliders", tr("Advanced", "Avancerat", "Geavanceerd"), tr("Only for running Simeon from a copy of your own.", "Bara för att köra Simeon från en egen kopia.", "Alleen om Simeon vanuit een eigen kopie te draaien.")],
  ];
}

/** One section's settings, as HTML: what's on screen, and what Settings' search reads (settingFinds). */
function settingsBody(tab) {
  const st = S.info.settings || {}, p = S.info.prefs || {};
  const on = k => st[k] !== false;
  let body = "";
  if (tab === "time") {
    body = timeSettings();
  } else if (tab === "general") {
    body = `<div class="field"><span class="lab">${tr("Your photo", "Ditt foto", "Je foto")}</span><div class="row">
        ${S.photo ? `<img src="${S.photo}" alt="" style="width:56px;height:56px;border-radius:50%;object-fit:cover">` : ""}
        <label class="btn">${S.photo ? tr("Change…", "Ändra…", "Wijzigen…") : tr("Choose a photo…", "Välj ett foto…", "Kies een foto…")}<input type="file" accept="image/*" data-photo hidden></label>
        ${S.photo ? `<button class="btn quiet" data-act="dropPhoto">${tr("Remove", "Ta bort", "Verwijderen")}</button>` : ""}</div>
        <div class="small mut">${tr("Kept on this computer. With your iPad or phone set up, your name and a small copy of the photo go to it too, encrypted.", "Sparas på den här datorn. Med din iPad eller mobil inställd följer ditt namn och en liten kopia av fotot med dit, krypterade.", "Op deze computer bewaard. Met je iPad of telefoon ingesteld gaan je naam en een kleine kopie van de foto daar ook heen, versleuteld.")}</div></div>
      <div class="field"><span class="lab">${tr("Your name, for Simeon's hello", "Ditt namn, för Simeons hälsning", "Je naam, voor de begroeting van Simeon")}</span>
      <input type="text" data-setting="profileName" value="${esc(S.info.name || "")}" maxlength="40" style="max-width:300px"></div>
      <div class="field"><span class="lab">${tr("Language", "Språk", "Taal")}</span><div class="seg" data-seg="language">
        ${[["auto", tr("Auto", "Auto", "Auto")], ["en", "English"], ["sv", "Svenska"], ["nl", "Nederlands"]].map(([v, l]) => `<button data-v="${v}" class="${(st.language || "auto") === v ? "on" : ""}">${l}</button>`).join("")}</div></div>
      <label class="check field"><input type="checkbox" data-homechat ${st.homeChatOn ? "checked" : ""}><span>${tr("Chat with Simeon on the home screen", "Chatta med Simeon på startskärmen", "Chatten met Simeon op het startscherm")}</span></label>
      <label class="check field"><input type="checkbox" data-login ${S.login ? "checked" : ""}><span>${tr("Open Simeon when you log in", "Öppna Simeon när du loggar in", "Simeon openen als je inlogt")}</span></label>
      <div class="field"><span class="lab">${tr("Updates", "Uppdateringar", "Updates")}</span><div class="row" style="flex-wrap:nowrap">
        <span class="grow small" data-upd>${S.upd ? updLine() : ""}</span>
        <button class="btn small" data-act="updCheck">${tr("Check for Updates…", "Sök efter uppdateringar…", "Controleren op updates…")}</button>
        ${S.upd && S.upd.newest ? `<button class="btn primary small" data-act="updInstall">${tr("Restart and update", "Starta om och uppdatera", "Herstarten en bijwerken")}</button>` : ""}</div></div>`;
  } else if (tab === "reminders") {
    body = `<div class="card field"><h3>${tr("Study reminders", "Studiepåminnelser", "Studieherinneringen")}</h3>${remindSettings()}</div>
      <div class="card field"><h3>${tr("Backups", "Säkerhetskopior", "Back-ups")}</h3><div class="small mut field">${tr("Everything you mark on your study page is copied to this computer too, whenever Simeon is open, with a copy for each of the last two weeks.", "Allt du rättar på din studiesida kopieras till den här datorn också, när Simeon är öppen, med en kopia för var och en av de senaste två veckorna.", "Alles wat je op je studiepagina nakijkt, wordt ook naar deze computer gekopieerd als Simeon open is, met een kopie voor elke dag van de laatste twee weken.")}</div>
      ${putBack()}</div>`;
  } else if (tab === "privacy") {
    body = `${(S.info.counts || {}).can ? `<label class="check field"><input type="checkbox" data-counts ${(S.info.counts || {}).on ? "checked" : ""}><span>${tr("Send Sam anonymous counts, to make Simeon better", "Skicka anonyma summor till Sam, för att göra Simeon bättre", "Anonieme totalen naar Sam sturen, om Simeon te verbeteren")}<br><span class="small mut">${countsWhat()}</span></span></label>` : ""}
      <div class="field row small"><a data-act="countsHelp">${tr("What's sent", "Vad som skickas", "Wat er wordt gestuurd")}</a><a data-act="privacy">${tr("Privacy and terms", "Integritet och villkor", "Privacy en voorwaarden")}</a></div>`;
  } else if (tab === "canvas") {
    body = `<div class="field"><span class="lab">${tr("Your school's Canvas", "Din skolas Canvas", "De Canvas van je onderwijsinstelling")}</span>
      <div class="row"><span class="mono grow">${esc(st.canvasHost || "sse.instructure.com")}</span><button class="btn small" data-go="canvas">${tr("Change…", "Ändra…", "Wijzigen…")}</button></div>
      <div class="small mut">${tr("The address you open Canvas at, like sse.instructure.com. It's kept when you sign in to Canvas.", "Adressen du öppnar Canvas på, som sse.instructure.com. Den sparas när du loggar in på Canvas.", "Het adres waarop je Canvas opent, zoals sse.instructure.com. Het wordt bewaard als je inlogt bij Canvas.")}</div></div>
      <div class="card field"><b>${tr("No Canvas? Use a folder", "Ingen Canvas? Använd en mapp", "Geen Canvas? Gebruik een map")}</b>
        <div class="small mut" style="margin-top:4px">${tr("Put everything for the course in one folder: slides, notes, past papers and their solutions. Then choose that folder when you build a plan, and Simeon reads it all.", "Lägg allt för kursen i en mapp: bilder, anteckningar, gamla tentor och deras lösningar. Välj sedan den mappen när du bygger en plan, så läser Simeon allt.", "Zet alles voor de cursus in één map: slides, aantekeningen, oude tentamens en hun uitwerkingen. Kies die map dan als je een plan maakt, en Simeon leest alles.")}</div></div>`;
  } else if (tab === "desktop") {
    body = miniSettings();
  } else if (tab === "appearance") {
    const accents = { orange: "#C96442", blue: "#2F6BD6", green: "#2F8A52", purple: "#6D4FD8", pink: "#C93D7F", graphite: "#5C5A55" };
    body = `<div class="field"><span class="lab">${tr("Theme", "Tema", "Thema")}</span><div class="seg" data-pref="theme">
        ${[["auto", tr("Auto", "Auto", "Auto")], ["light", tr("Light", "Ljust", "Licht")], ["dark", tr("Dark", "Mörkt", "Donker")], ["midnight", tr("Midnight", "Midnatt", "Middernacht")]].map(([v, l]) => `<button data-v="${v}" class="${(p.theme || "auto") === v ? "on" : ""}">${l}</button>`).join("")}</div></div>
      <div class="field"><span class="lab">${tr("Accent", "Accentfärg", "Accentkleur")}</span><div class="swatches" data-pref="accent">
        ${Object.entries(accents).map(([k, c]) => `<button data-v="${k}" class="${(p.accent || "orange") === k ? "on" : ""}" style="background:${c}" aria-label="${k}"></button>`).join("")}</div></div>
      <div class="field"><span class="lab">${tr("Font", "Typsnitt", "Lettertype")}</span><div class="seg" data-pref="font">
        ${[["simeon", "Simeon"], ["system", tr("Plain", "Enkel", "Eenvoudig")], ["easy", tr("Easy to read", "Lättläst", "Makkelijk leesbaar")], ["serif", "Serif"]].map(([v, l]) => `<button data-v="${v}" class="${(p.font || "simeon") === v ? "on" : ""}">${l}</button>`).join("")}</div></div>
      <div class="field"><span class="lab">${tr("Text size", "Textstorlek", "Tekstgrootte")}</span><div class="seg" data-pref="size">
        ${[["s", "A−"], ["m", "A"], ["l", "A+"], ["xl", "A++"]].map(([v, l]) => `<button data-v="${v}" class="${(p.size || "m") === v ? "on" : ""}">${l}</button>`).join("")}</div></div>
      <p class="small mut">${tr("The study page takes these too, and you can change them there.", "Studiesidan tar också dessa, och du kan ändra dem där.", "De studiepagina neemt deze ook over, en je kunt ze daar wijzigen.")}</p>`;
  } else if (tab === "connection") {
    const c = S.conn;
    const status = !c ? `<span class="mut">${tr("Checking…", "Kontrollerar…", "Controleren…")}</span>`
      : !c.path ? `<span class="status bad"><i></i>${tr("Not installed", "Inte installerat", "Niet geïnstalleerd")}</span>`
      : c.signedIn === false && c.local ? `<span class="status warn"><i></i>${tr("Ollama isn't running, or has no model that fits", "Ollama är inte igång, eller har ingen modell som får plats", "Ollama draait niet, of heeft geen model dat past")}</span>`
      : c.signedIn === false ? `<span class="status warn"><i></i>${tr("Installed, not signed in", "Installerat, inte inloggat", "Geïnstalleerd, niet ingelogd")}</span>`
      : `<span class="status good"><i></i>${tr("Ready", "Redo", "Klaar")}${c.version ? " · " + esc(c.version) : ""}</span>`;
    const who = st.assistant || "claude";
    body = `<div class="field"><span class="lab">${tr("Simeon works through", "Simeon arbetar genom", "Simeon werkt via")}</span><div class="seg" data-seg="assistant">
        <button data-v="claude" class="${who === "claude" ? "on" : ""}">Claude Code</button><button data-v="codex" class="${who === "codex" ? "on" : ""}">ChatGPT Codex</button><button data-v="ollama" class="${who === "ollama" ? "on" : ""}">Ollama</button></div></div>
      <div class="card" style="margin-top:14px"><div class="row"><div style="flex:1">${status}${c && c.path ? `<div class="small mut mono" style="margin-top:4px">${esc(c.path)}</div>` : ""}</div>
        <button class="iconbtn" data-act="recheck" title="${tr("Recheck", "Kontrollera igen", "Opnieuw controleren")}" aria-label="${tr("Recheck", "Kontrollera igen", "Opnieuw controleren")}">↻</button></div>
      ${c && (!c.path || c.signedIn === false) ? installGuide(c) : ""}</div>
      ${who === "ollama" ? `<p class="small mut" style="margin-top:8px"><b>${tr("Most private:", "Mest privat:", "Meest privé:")}</b> ${tr("your course stays on this computer.", "din kurs stannar på den här datorn.", "je cursus blijft op deze computer.")}</p>${ollamaNote((S.info.settings || {}).model || "")}`
        : `<div class="row" style="margin-top:12px"><span class="status ${trainOff() ? "good" : ""}" style="flex:1"><i></i>${trainOff() ? tr(`Training: you turned it off on ${esc(trainOff())}`, `Träning: du stängde av den ${esc(trainOff())}`, `Training: je hebt het uitgezet op ${esc(trainOff())}`) : tr("Training: not turned off yet", "Träning: inte avstängd än", "Training: nog niet uitgezet")}</span>
          <button class="btn quiet" data-act="trainHow">${tr("How…", "Hur…", "Hoe…")}</button></div>`}
      ${checksCard()}
      <label class="check field"><input type="checkbox" data-toggle="askEnabled" ${on("askEnabled") ? "checked" : ""}><span>${tr("Ask Simeon: answer questions from the study page", "Fråga Simeon: svara på frågor från studiesidan", "Vraag Simeon: vragen van de studiepagina beantwoorden")}<br>
        <span class="small mut">${tr(`It listens on 127.0.0.1:${S.info.port}, for Simeon's own pages only.`, `Den lyssnar på 127.0.0.1:${S.info.port}, bara för Simeons egna sidor.`, `Het luistert op 127.0.0.1:${S.info.port}, alleen voor de eigen pagina's van Simeon.`)}${S.info.answered ? tr(` ${S.info.answered} answered since it opened.`, ` ${S.info.answered} besvarade sedan start.`, ` ${S.info.answered} beantwoord sinds het openen.`) : ""}</span></span></label>
      ${S.aiTerms ? aiTermsSheet() : ""}`;
  } else {
    body = `<div class="field"><span class="lab">${tr("Simeon's folder", "Simeons mapp", "De map van Simeon")}</span><div class="row"><span class="mono" style="flex:1">${esc(S.info.root || "")}</span>
        <button class="btn" data-act="chooseRoot">${tr("Change…", "Ändra…", "Wijzigen…")}</button></div></div>
      <div class="field"><span class="lab">${tr("Simeon's own Python", "Simeons egen Python", "De eigen Python van Simeon")}</span>
        <button class="btn" data-act="prepare">${tr("Set it up again", "Installera den igen", "Opnieuw instellen")}</button></div>`;
  }
  return body;
}

// ---------- Settings' search: a line over the sidebar, with a list that drops from it, as the study page's (setFind) and the Mac app's (SettingsFinder)
// No list of settings to keep up: it reads every section's own HTML, so what it finds is what's there, in the language it's in.

const SF = { q: "", open: false, at: -1, list: [] };
const sfFold = t => String(t || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/\s+/g, " ").trim();
const SF_LABEL = ".lab, label.check > span, .card h3, .card > .row > b.grow";
/** A label's own words: a tick box's text comes before the line under it. */
const sfLabel = el => (el.matches("label.check > span") ? el.firstChild.textContent : el.textContent).trim();
/** What a find lights up: its tick box or field. */
const sfSpot = el => el.closest("label.check, .field, .card") || el;
/** Words a student might use that a setting doesn't: [its label, the words]. */
function sfAlso() {
  return [
    [tr("Theme", "Tema", "Thema"), tr("dark mode night appearance", "mörkt läge natt utseende", "donkere modus nacht weergave")],
    [tr("Accent", "Accentfärg", "Accentkleur"), tr("colour color", "färg", "kleur")],
    [tr("Text size", "Textstorlek", "Tekstgrootte"), tr("bigger smaller zoom", "större mindre zooma", "groter kleiner zoomen")],
    [tr("Chat with Simeon on the home screen", "Chatta med Simeon på startskärmen", "Chatten met Simeon op het startscherm"), tr("ask talk what do you want to do", "fråga prata vad vill du göra", "vragen praten wat wil je doen")],
    [tr("Open Simeon when you log in", "Öppna Simeon när du loggar in", "Simeon openen als je inlogt"), tr("startup start automatically", "start automatiskt", "opstarten automatisch")],
    [tr("Simeon works through", "Simeon arbetar genom", "Simeon werkt via"), tr("assistant claude codex chatgpt ollama subscription ai", "assistent claude codex chatgpt ollama abonnemang ai", "assistent claude codex chatgpt ollama abonnement ai")],
    [tr("Backups", "Säkerhetskopior", "Back-ups"), tr("backup restore save", "backup återställ spara", "backup herstellen opslaan")],
    [tr("Time a day", "Tid om dagen", "Tijd per dag"), tr("goal hours schedule", "mål timmar schema", "doel uren schema")],
    [tr("Days you can't study", "Dagar du inte kan plugga", "Dagen dat je niet kunt studeren"), tr("holiday vacation away off", "semester lov ledig borta", "vakantie vrij weg")],
    [tr("Remind me to study", "Påminn mig om att plugga", "Herinner me aan studeren"), tr("notifications alerts", "notiser aviseringar", "meldingen notificaties")],
    [tr("Put a day back", "Lägg tillbaka en dag", "Een dag terugzetten"), tr("restore undo yesterday", "återställ ångra igår", "herstellen ongedaan gisteren")],
  ];
}
function settingFinds() {
  const also = {}; sfAlso().forEach(([l, w]) => { also[sfFold(l)] = w });
  const out = [], box = document.createElement("template");
  settingsSections().forEach(([tab, ic, secName, line]) => {
    const seen = {}, add = (label, hint) => { const k = sfFold(label); if (!k || seen[k]) return; seen[k] = 1;
      out.push({ tab, icon: ic, secName, label, hint: `${hint} ${also[k] || ""}` }) };
    add(secName, line);
    box.innerHTML = settingsBody(tab);
    box.content.querySelectorAll(SF_LABEL).forEach(el => {
      const spot = sfSpot(el), under = el.querySelector(".small");
      add(sfLabel(el), `${under ? under.textContent : ""} ${spot.matches(".field") ? [...spot.querySelectorAll(".seg button, .swatches button")].map(b => b.title || b.getAttribute("aria-label") || b.textContent).join(" ") : ""}`);
    });
  });
  return out;
}
function sfMatch(items, q) {
  const f = sfFold(q), words = f.split(" ").filter(Boolean);
  if (!words.length) return [];
  const startsWord = (t, w) => t.startsWith(w) || t.includes(" " + w) || t.includes("-" + w);
  return items.map(it => {
    const l = sfFold(it.label), rest = sfFold(it.hint + " " + it.secName);
    if (!words.every(w => l.includes(w) || startsWord(rest, w))) return null;
    return { it, rank: l.startsWith(f) ? 0 : startsWord(l, f) ? 1 : l.includes(f) ? 2 : words.every(w => l.includes(w)) ? 3 : 4 };
  }).filter(Boolean).sort((a, b) => a.rank - b.rank).map(x => x.it);
}
function sfRecents() { try { const r = JSON.parse(localStorage.getItem("simeon_settings_recent") || "[]"); return Array.isArray(r) ? r : [] } catch (e) { return [] } }
function sfPaint() {
  const d = app.querySelector("[data-sfdrop]"), inp = app.querySelector("[data-sfin]"), x = app.querySelector("[data-sfx]");
  if (!d) return;
  if (x) x.hidden = !SF.q;
  if (inp) inp.setAttribute("aria-expanded", SF.open ? "true" : "false");
  SF.list = [];
  let h = "";
  if (SF.open) {
    const items = settingFinds(), row = it => { const i = SF.list.push(it) - 1;
      return `<button role="option" data-sfpick="${i}" id="sf${i}" class="${i === SF.at ? "at" : ""}" aria-selected="${i === SF.at}">${icon(it.icon, 15)}<span>${esc(it.label)}${it.label === it.secName ? "" : `<small>${esc(it.secName)}</small>`}</span></button>` };
    if (SF.q.trim()) {
      h = sfMatch(items, SF.q).slice(0, 12).map(row).join("") || `<p>${tr(`Nothing found for “${esc(SF.q.trim())}”.`, `Inget hittades för ”${esc(SF.q.trim())}”.`, `Niets gevonden voor “${esc(SF.q.trim())}”.`)}</p>`;
    } else {
      const by = l => items.find(it => sfFold(it.label) === sfFold(l)), recent = sfRecents().map(by).filter(Boolean).slice(0, 4);
      const sug = [tr("Your hours", "Dina timmar", "Je uren"), tr("Theme", "Tema", "Thema"), tr("Language", "Språk", "Taal"), tr("Simeon works through", "Simeon arbetar genom", "Simeon werkt via"),
        tr("miniSimeon, on the side of your screen", "miniSimeon, vid kanten av skärmen", "miniSimeon, aan de rand van je scherm")].map(by).filter(it => it && !recent.includes(it));
      if (sug.length) h += `<h6>${tr("Suggestions", "Förslag", "Suggesties")}</h6>${sug.map(row).join("")}`;
      if (recent.length) h += `<h6>${tr("Recents", "Senaste", "Recent")}</h6>${recent.map(row).join("")}`;
    }
  }
  d.innerHTML = h;
  d.hidden = !h;
  d.querySelectorAll("[data-sfpick]").forEach(b => b.onclick = () => sfPick(+b.dataset.sfpick));
  if (inp) { if (SF.list[SF.at]) inp.setAttribute("aria-activedescendant", "sf" + SF.at); else inp.removeAttribute("aria-activedescendant") }
  const at = d.querySelector(".at"); if (at) at.scrollIntoView({ block: "nearest" });
}
function sfType(v) { SF.q = v; SF.at = v.trim() ? 0 : -1; sfPaint() }
function sfPick(i) {
  const it = SF.list[i]; if (!it) return;
  try { localStorage.setItem("simeon_settings_recent", JSON.stringify([it.label].concat(sfRecents().filter(l => sfFold(l) !== sfFold(it.label))).slice(0, 4))) } catch (e) {}
  SF.q = ""; SF.at = -1; SF.open = false;
  S.tab = it.tab; render();
  const body = app.querySelector(".sheetbody"), el = body && [...body.querySelectorAll(SF_LABEL)].find(e => sfFold(sfLabel(e)) === sfFold(it.label));
  if (!el) return;
  const spot = sfSpot(el);
  spot.scrollIntoView({ block: "center" });
  spot.classList.add("sfhit"); setTimeout(() => spot.classList.remove("sfhit"), 1800);
}
function sfWire() {
  const inp = app.querySelector("[data-sfin]"), x = app.querySelector("[data-sfx]"), d = app.querySelector("[data-sfdrop]");
  if (!inp) { SF.q = ""; SF.open = false; SF.at = -1; return }
  inp.oninput = () => sfType(inp.value);
  inp.onfocus = () => { SF.open = true; sfPaint() };
  inp.onblur = () => { SF.open = false; SF.at = SF.q.trim() ? 0 : -1; sfPaint() };
  inp.onkeydown = e => {
    const n = SF.list.length;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") { e.preventDefault(); if (n) { SF.at = e.key === "ArrowDown" ? (SF.at + 1) % n : (SF.at <= 0 ? n : SF.at) - 1; sfPaint() } }
    else if (e.key === "Enter") { e.preventDefault(); if (SF.at >= 0) sfPick(SF.at) }
    else if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); if (SF.q) { inp.value = ""; sfType("") } else inp.blur() }
  };
  if (x) { x.onmousedown = e => e.preventDefault(); x.onclick = () => { inp.value = ""; sfType(""); inp.focus() } }
  if (d) d.onmousedown = e => e.preventDefault();
}

function settings() {
  const sections = settingsSections();
  if (!sections.some(x => x[0] === S.tab)) S.tab = "general";
  const body = settingsBody(S.tab);
  // a sheet over the home screen, as the Mac app's (settingsSheet): its sections down a sidebar, the open one's name and line over it
  const [, , title, line] = sections.find(x => x[0] === S.tab);
  return `${home()}<div class="scrim" data-scrim><div class="sheet settings" role="dialog" aria-label="${tr("Settings", "Inställningar", "Instellingen")}">
    <div class="settingsmain"><div class="sidecol"><div class="sffind" role="search">${icon("search", 14)}<input type="text" data-sfin role="combobox" autocomplete="off" spellcheck="false" placeholder="${tr("Search", "Sök", "Zoeken")}" aria-label="${tr("Search Settings", "Sök i Inställningar", "Zoeken in Instellingen")}" aria-expanded="false" value="${esc(SF.q)}"><button class="sfx" data-sfx aria-label="${tr("Clear", "Rensa", "Wissen")}" ${SF.q ? "" : "hidden"}>×</button><div class="sfdrop" data-sfdrop role="listbox" hidden></div></div><nav class="sheetside" role="tablist" aria-orientation="vertical">${sections.map(([k, ic, l]) => `<button role="tab" data-tab="${k}" aria-selected="${S.tab === k}" class="${S.tab === k ? "on" : ""}">${icon(ic, 15)}<span>${l}</span></button>`).join("")}</nav></div>
    <div class="sheetbody"><h2 class="sectiontitle">${title}</h2><p class="small mut sectionline">${line}</p>${body}</div></div>
    <div class="sheetfoot"><button class="btn primary" data-act="closeSettings">${tr("Done", "Klar", "Klaar")}</button></div></div></div>`;
}

// ---------- miniSimeon, on the side of your screen (minisimeon.js; the Mac's EdgeTabSettings)

const MINI_SWATCH = { black: "#000000", white: "#FFFFFF", offwhite: "#FAF9F5", grey: "#30302E", auto: "var(--panel)",
  orange: "#C3522C", blue: "#2F6BD6", green: "#2F8A52", purple: "#6D4FD8", pink: "#C93D7F", graphite: "#4D4B47" };

/** Everything about miniSimeon, in Settings → miniSimeon (miniSimeon & menu bar on a Mac): whether it's there, its colour, size and side, what's on it,
 *  what the card shows, how it opens, and when it's there. (Opening Simeon at login is under General.) */
function miniSettings() {
  const st = S.info.settings || {}, M = k => MiniLogic.setting(st, k), on = M("edgeOn");
  if (S.miniMore == null) S.miniMore = MiniLogic.MORE_COLOURS.includes(M("edgeColour"));   // open when one of them is chosen
  const names = {
    auto: tr("Auto: Simeon's own, light or dark", "Auto: Simeons egen, ljus eller mörk", "Auto: die van Simeon, licht of donker"),
    black: tr("Pitch black", "Kolsvart", "Pikzwart"), white: tr("White", "Vit", "Wit"),
    offwhite: tr("Off white", "Benvit", "Gebroken wit"), grey: tr("Dark grey", "Mörkgrå", "Donkergrijs"),
    orange: tr("Simeon orange", "Simeon-orange", "Simeon-oranje"), blue: tr("Blue", "Blå", "Blauw"),
    green: tr("Green", "Grön", "Groen"), purple: tr("Purple", "Lila", "Paars"),
    pink: tr("Pink", "Rosa", "Roze"), graphite: tr("Graphite", "Grafit", "Grafiet") };
  const check = (k, label, sub) => `<label class="check"><input type="checkbox" data-toggle="${k}" ${M(k) ? "checked" : ""}><span>${label}${sub ? `<br><span class="small mut">${sub}</span>` : ""}</span></label>`;
  const seg = (k, opts) => `<div class="seg" data-seg="${k}">${opts.map(([v, l]) => `<button data-v="${v}" class="${M(k) === v ? "on" : ""}">${l}</button>`).join("")}</div>`;
  const cap = t => `<span class="lab">${t}</span>`;
  const swatch = k => `<button data-minicolour="${k}" class="${M("edgeColour") === k ? "on" : ""} ${k === "auto" ? "auto" : ""}" style="background:${MINI_SWATCH[k]}" title="${esc(names[k])}" aria-label="${esc(names[k])}"></button>`;
  const windows = S.info.platform === "windows";
  const head = `<div class="minihead" data-minisection>
      <label class="check grow"><input type="checkbox" data-toggle="edgeOn" ${on ? "checked" : ""}><span>${tr("miniSimeon, on the side of your screen", "miniSimeon, vid kanten av skärmen", "miniSimeon, aan de rand van je scherm")}<br>
        <span class="small mut">${tr("A small tab on the edge of your screen, over every app. Click it for today: your goal and each plan, one click from its day. Drag it anywhere along either edge. With it on, closing Simeon's window keeps him running, as miniSimeon.",
          "En liten flik vid kanten av skärmen, över alla appar. Klicka på den för dagen: ditt mål och varje plan, ett klick från sin dag. Dra den var som helst längs någon av kanterna. När den är på fortsätter Simeon att köra, som miniSimeon, när du stänger hans fönster.",
          "Een klein tabje aan de rand van je scherm, boven elke app. Klik erop voor vandaag: je doel en elk plan, één klik van zijn dag. Sleep het waar je wilt langs een van de randen. Staat het aan, dan blijft Simeon draaien, als miniSimeon, als je zijn venster sluit.")}</span></span></label>
      ${miniPreview(st)}</div>`;
  if (!on) return `<div class="minisec">${head}</div>`;
  return `<div class="minisec">${head}
    <div class="field">${cap(tr("Colour", "Färg", "Kleur"))}<div class="swatches miniswatches">
      ${MiniLogic.MAIN_COLOURS.map(swatch).join("")}
      <span class="more ${S.miniMore ? "open" : ""}">${MiniLogic.MORE_COLOURS.map(swatch).join("")}</span>
      <button class="moretoggle" data-act="miniMore" title="${S.miniMore ? tr("Fewer colours", "Färre färger", "Minder kleuren") : tr("More colours", "Fler färger", "Meer kleuren")}">${S.miniMore ? "" : `<span>${tr("More", "Fler", "Meer")}</span>`}${icon(S.miniMore ? "chevleft" : "chevright", 11)}</button></div></div>
    <div class="row" style="gap:16px;align-items:flex-start">
      <div class="field">${cap(tr("Size", "Storlek", "Grootte"))}${seg("edgeSize", [["s", tr("Small", "Liten", "Klein")], ["m", tr("Medium", "Mellan", "Middel")], ["l", tr("Large", "Stor", "Groot")]])}</div>
      <div class="field">${cap(tr("Side", "Sida", "Kant"))}${seg("edgeSide", [["left", tr("Left", "Vänster", "Links")], ["right", tr("Right", "Höger", "Rechts")]])}</div></div>
    <div class="field">${cap(tr("On miniSimeon", "På miniSimeon", "Op miniSimeon"))}
      ${seg("edgeShows", [["simeon", "Simeon"], ["ring", tr("Today's ring", "Dagens ring", "De ring van vandaag")], ["left", tr("Questions left", "Frågor kvar", "Vragen te gaan")], ["exam", tr("Days to the exam", "Dagar till tentan", "Dagen tot het tentamen")]])}
      <div style="margin-top:6px">${check("edgeDot", tr("A dot while today isn't done", "En prick tills dagen är klar", "Een stip zolang vandaag niet klaar is"))}</div></div>
    <div class="field">${cap(tr("When you're not using it", "När du inte använder den", "Als je het niet gebruikt"))}
      <div class="row" style="flex-wrap:nowrap;gap:10px"><input type="range" min="35" max="100" step="1" value="${Math.round(M("edgeOpacity") * 100)}" data-miniopacity style="flex:1;max-width:320px">
        <span class="small mut" data-miniopacitysays style="width:44px;text-align:right">${Math.round(M("edgeOpacity") * 100)} %</span></div>
      <div class="small mut">${tr("How much it shows when the pointer isn't on it. It's always clear once you point at it.",
        "Hur mycket den syns när pekaren inte är på den. Den syns alltid tydligt när du pekar på den.",
        "Hoe goed het te zien is als de aanwijzer er niet op staat. Wijs je ernaar, dan is het altijd goed te zien.")}</div></div>
    <div class="field minichecks">${cap(tr("When it opens", "När den öppnas", "Als het opengaat"))}
      ${check("edgeHello", tr("The hello and your streak", "Hälsningen och din svit", "De begroeting en je reeks"))}
      ${check("edgeGoal", tr("Your time today", "Din tid i dag", "Je tijd vandaag"))}
      ${check("edgePlans", tr("Your plans", "Dina planer", "Je plannen"))}
      ${M("edgePlans") ? `<div class="minisub">
        ${check("edgeOnlyLeft", tr("Only the ones with work left today", "Bara de som har arbete kvar i dag", "Alleen die met werk voor vandaag"))}
        ${check("edgeCountdown", tr("Days to each exam", "Dagar till varje tenta", "Dagen tot elk tentamen"))}
        ${check("edgeBars", tr("A bar for each day's progress", "En stapel för varje dags framsteg", "Een balk voor de voortgang van elke dag"))}</div>` : ""}
      ${check("edgeButtons", tr("Open Simeon and Ask Simeon", "Öppna Simeon och Fråga Simeon", "Open Simeon en Vraag het Simeon"))}</div>
    <div class="field minichecks">${cap(tr("How it opens", "Hur den öppnas", "Hoe het opengaat"))}
      ${seg("edgeMotion", [["bouncy", tr("Bouncy", "Studsig", "Verend")], ["smooth", tr("Smooth", "Mjuk", "Soepel")]])}
      ${check("edgeHover", tr("Open when the pointer rests on it", "Öppna när pekaren vilar på den", "Openen als de aanwijzer erop rust"))}
      <div class="small mut">${windows
        ? tr("With animation effects off in Windows' Accessibility settings, it fades instead.", "Med animeringseffekter av i Windows hjälpmedelsinställningar tonar den in i stället.", "Met animatie-effecten uit in de toegankelijkheidsinstellingen van Windows vervaagt het in plaats daarvan.")
        : tr("With Reduce Motion on in your Mac's Accessibility settings, it fades instead.", "Med Minska rörelse på i Macens Hjälpmedel tonar den in i stället.", "Met Beperk beweging aan in de toegankelijkheidsinstellingen van je Mac vervaagt het in plaats daarvan.")}</div></div>
    <div class="field minichecks">${cap(tr("When it's there", "När den finns där", "Wanneer het er is"))}
      ${check("edgeFullScreen", tr("Over full-screen apps too", "Även över appar i helskärm", "Ook boven apps op volledig scherm"))}
      ${check("edgeNudge", tr("Peek out in the afternoon if you haven't studied", "Titta fram på eftermiddagen om du inte har pluggat", "'s Middags even tevoorschijn komen als je nog niet hebt gestudeerd"))}</div>
    <div class="row"><button class="btn" data-act="miniPeek">${tr("Show me", "Visa mig", "Laat zien")}</button>
      <button class="btn" data-act="miniReset">${tr("Put it all back as it came", "Återställ allt som det var", "Alles terug zoals het was")}</button></div></div>`;
}

/** miniSimeon as it will look, shut, against the screen's edge. */
function miniPreview(st) {
  const M = k => MiniLogic.setting(st, k), sz = MiniLogic.size(M("edgeSize")), right = M("edgeSide") !== "left", shows = M("edgeShows");
  const c = M("edgeColour"), light = ["white", "offwhite", "auto"].includes(c), accent = !["black", "white", "offwhite", "grey", "auto"].includes(c);
  const text = accent ? "#FFFFFF" : c === "auto" ? "var(--ink)" : light ? "#1F1E1D" : "#F5F2EA";
  const sec = accent ? "rgba(255,255,255,.8)" : c === "auto" ? "var(--mut)" : light ? "#6B675F" : "#9A968E";
  const track = accent ? "rgba(255,255,255,.25)" : c === "auto" ? "var(--line)" : light ? "rgba(0,0,0,.09)" : "rgba(255,255,255,.16)";
  const ring = accent ? "#FFFFFF" : "var(--acc)";
  const t = S.today, date = isoOf(new Date()), w = sz.tab.w, h = sz.tab.h, d = Math.min(w, h) - 10, r = h / 2;
  let face = "";
  if (shows === "ring") {
    const p = t ? MiniLogic.progress(t, date) : 0, rad = (d - 3) / 2, circ = 2 * Math.PI * rad;
    face = `<svg width="${d}" height="${d}" style="position:absolute;left:${(w - d) / 2}px;top:${(h - d) / 2}px;transform:rotate(-90deg)"><circle cx="${d / 2}" cy="${d / 2}" r="${rad}" fill="none" stroke="${track}" stroke-width="3"/>${p > 0 ? `<circle cx="${d / 2}" cy="${d / 2}" r="${rad}" fill="none" stroke="${ring}" stroke-width="3" stroke-linecap="round" stroke-dasharray="${(circ * p).toFixed(2)} ${circ.toFixed(2)}"/>` : ""}</svg>`;
  } else if (shows === "left" || shows === "exam") {
    const n = !t ? null : shows === "left" ? MiniLogic.left(t, date) : MiniLogic.examIn(t, date);
    const capn = shows === "left" ? tr("to do", "kvar", "te doen") : n == null ? "" : n === 1 ? tr("day", "dag", "dag") : tr("days", "dagar", "dagen");
    face = `<div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;line-height:1.05;color:${text}">
      <b style="font-weight:500;font-size:${h * 0.32}px">${n == null ? "–" : n}</b>${capn ? `<span style="font-size:${Math.max(8.5, h * 0.15)}px;color:${sec}">${capn}</span>` : ""}</div>`;
  }
  if (M("edgeDot") && MiniLogic.dot(t, date)) face += `<i style="position:absolute;width:5px;height:5px;border-radius:50%;background:${ring};left:${w / 2 - 2.5}px;top:${h / 2 + (shows === "ring" ? d / 2 - 7 : h * 0.3) - 2.5}px"></i>`;
  const him = ["simeon", "ring"].includes(shows)
    ? `<canvas class="simeon" style="position:absolute;width:${26 * sz.pixel}px;height:${16 * sz.pixel}px;left:${(w - 26 * sz.pixel) / 2}px;top:${(h - 16 * sz.pixel) / 2 + (shows === "ring" ? 1 : 0)}px;transform:scale(${right ? 1 : -1}, 1) scale(${shows === "ring" ? 0.78 : 1})"></canvas>` : "";
  const edge = light ? `box-shadow:inset 0 0 0 .5px ${track},0 2px 8px rgba(0,0,0,.16)` : "box-shadow:0 2px 8px rgba(0,0,0,.16)";
  return `<div class="minipreview ${right ? "right" : "left"} ${M("edgeOn") ? "" : "off"}" aria-hidden="true">
    <div style="position:relative;width:${w}px;height:${h}px;background:${MINI_SWATCH[c]};border-radius:${right ? `${r}px 0 0 ${r}px` : `0 ${r}px ${r}px 0`};${edge}">${face}${him}</div></div>`;
}

/** "Simeon 2026.1015.2. Up to date." and the like, under Settings → General. */
function updLine() {
  const u = S.upd;
  const v = tr(`Simeon ${u.version}.`, `Simeon ${u.version}.`, `Simeon ${u.version}.`);
  if (!u.enabled) return `${v} ${tr("A copy built from the repo doesn't update itself.", "En kopia byggd från repot uppdaterar sig inte själv.", "Een kopie uit de repo werkt zichzelf niet bij.")}`;
  if (u.newest) return `${v} ${tr(`${u.newest} is ready: it goes in when Simeon quits.`, `${u.newest} är klar: den installeras när Simeon avslutas.`, `${u.newest} staat klaar: hij wordt geïnstalleerd als Simeon stopt.`)}`;
  if (u.error) return `${v} ${tr("Couldn't check just now.", "Kunde inte kolla just nu.", "Kon nu niet controleren.")}`;
  return `${v} ${u.checked ? tr("Up to date.", "Uppdaterad.", "Bijgewerkt.") : tr("Updates by itself.", "Uppdaterar sig själv.", "Werkt zichzelf bij.")}`;
}

/** Ollama, not ready yet (Codex missing, Ollama not running, or no model that fits): the steps, one button that does
 *  them all (the setup script), and what to expect, honestly (OllamaGuide in the Mac app). */
function ollamaGuide(c) {
  const roomy = !!c.roomy;
  return `<p class="small" style="margin:8px 0 6px"><b>${tr("Ollama runs the AI on this computer", "Ollama kör AI:n på den här datorn", "Ollama draait de AI op deze computer")}</b>: ${tr("free, no account, and your course never leaves it.", "gratis, inget konto, och din kurs lämnar den aldrig.", "gratis, geen account, en je cursus verlaat hem nooit.")}</p>
    <ol class="steps small">
      <li>${tr("Press <b>Set up Ollama</b>. Simeon installs Codex, which builds your plans on it. Nothing to type.", "Tryck på <b>Installera Ollama</b>. Simeon installerar Codex, som bygger dina planer med det. Inget att skriva.", "Kies <b>Ollama instellen</b>. Simeon installeert Codex, dat er je plannen mee maakt. Niets te typen.")}</li>
      <li>${tr("Ollama is installed if it isn't yet, and opened.", "Ollama installeras om det inte redan finns, och öppnas.", "Ollama wordt geïnstalleerd als het er nog niet is, en geopend.")}</li>
      <li>${roomy ? tr("The model downloads once: gpt-oss:20b, about 13 GB.", "Modellen laddas ner en gång: gpt-oss:20b, ungefär 13 GB.", "Het model wordt één keer gedownload: gpt-oss:20b, ongeveer 13 GB.")
        : tr("A small model downloads once: llama3.2:3b, 2 GB, as this computer's memory is too small for a bigger one.", "En liten modell laddas ner en gång: llama3.2:3b, 2 GB, eftersom datorns minne är för litet för en större.", "Een klein model wordt één keer gedownload: llama3.2:3b, 2 GB, omdat het geheugen van deze computer te klein is voor een groter.")}</li>
      <li>${tr("Simeon sees it's ready by himself.", "Simeon ser själv att det är klart.", "Simeon ziet vanzelf dat het klaar is.")}</li></ol>
    ${connectButton(c, "btn primary")}
    <p class="small mut" style="margin-top:12px">${roomy
      ? tr("What to expect: plans take much longer and come out rougher than with Claude or ChatGPT, and the computer works hard while it builds. Marking a photo needs a model that can see pictures.", "Vad du kan vänta dig: planerna tar mycket längre tid och blir grövre än med Claude eller ChatGPT, och datorn jobbar hårt medan den bygger. Att rätta ett foto kräver en modell som kan se bilder.", "Wat je kunt verwachten: plannen duren veel langer en worden ruwer dan met Claude of ChatGPT, en de computer werkt hard terwijl hij bouwt. Een foto nakijken vraagt een model dat afbeeldingen kan zien.")
      : tr("What to expect on this computer: Ask Simeon and the chat work, but a small model gets things wrong more often, and plans come out rough: a larger model on 32 GB of memory or more does much better. Marking a photo and the cheat sheet may not work.", "Vad du kan vänta dig på den här datorn: Fråga Simeon och chatten fungerar, men en liten modell har fel oftare, och planerna blir grova: en större modell med 32 GB minne eller mer klarar det mycket bättre. Att rätta ett foto och fusklappen kanske inte fungerar.", "Wat je op deze computer kunt verwachten: Vraag het Simeon en de chat werken, maar een klein model vergist zich vaker, en plannen worden ruw: een groter model met 32 GB geheugen of meer doet het veel beter. Een foto nakijken en het spiekbriefje werken misschien niet.")}</p>`;
}

/** Check everything (checks.rs): each check with what it found, and for one that failed, what to do and a
 *  button that does it. A real question is asked, so it takes up to a couple of minutes. */
function checksCard() {
  const k = S.checks;
  const btn = { install: [tr("Install and sign in", "Installera och logga in", "Installeren en inloggen"), "install"],
    signin: [tr("Sign in", "Logga in", "Inloggen"), "signin"], python: [tr("Set up Python", "Installera Python", "Python instellen"), "setupPython"],
    git: [tr("Install Git", "Installera Git", "Git installeren"), "installGit"], help: [tr("Help", "Hjälp", "Help"), "help"] };
  if (S.conn && S.conn.local) btn.install = [tr("Set up Ollama", "Installera Ollama", "Ollama instellen"), "install"];
  const rows = (k && k.list || []).map(x => {
    const mark = x.ok === true ? `<span class="status good"><i></i></span>` : x.ok === false ? `<span class="status bad"><i></i></span>` : `<span class="status"><i></i></span>`;
    const b = x.action && btn[x.action];
    return `<div class="chk"><div class="row" style="flex-wrap:nowrap;align-items:flex-start">${mark}<div class="grow"><b class="sm">${esc(x.title)}</b>
      ${x.ok === null ? `<div class="small mut">${tr("Not checked: an earlier step needs fixing first.", "Inte kontrollerat: ett tidigare steg behöver fixas först.", "Niet gecontroleerd: een eerdere stap moet eerst opgelost worden.")}</div>` : x.found ? `<div class="small mut">${esc(x.found)}</div>` : ""}
      ${x.fix ? `<div class="small" style="margin-top:4px">${esc(x.fix)}</div>` : ""}
      ${b ? `<button class="btn small" style="margin-top:8px" data-act="${b[1]}">${b[0]}</button>` : ""}</div></div></div>`;
  }).join("");
  const bad = k && k.list ? k.list.filter(x => x.ok === false).length : 0;
  const head = !k ? tr("Something not working? This checks every part, one after another, and says how to fix what isn't.", "Fungerar något inte? Det här kontrollerar varje del, en i taget, och säger hur du fixar det som inte gör det.", "Werkt er iets niet? Dit controleert elk onderdeel, een voor een, en zegt hoe je oplost wat niet werkt.")
    : k.busy ? tr("Checking… it asks a real test question, so it can take a minute or two.", "Kontrollerar… det ställer en riktig testfråga, så det kan ta en minut eller två.", "Controleren… er wordt een echte testvraag gesteld, dus het kan een minuut of twee duren.")
    : bad ? tr(`${bad} thing${bad > 1 ? "s" : ""} to fix. Do them in order, then check again.`, `${bad} sak${bad > 1 ? "er" : ""} att fixa. Gör dem i ordning, och kontrollera sedan igen.`, `${bad} ding${bad > 1 ? "en" : ""} op te lossen. Doe ze op volgorde, en controleer dan opnieuw.`)
    : tr("Everything works.", "Allt fungerar.", "Alles werkt.");
  return `<div class="card" style="margin-top:14px"><div class="row"><b class="grow">${tr("Check everything", "Kontrollera allt", "Alles controleren")}</b>
      <button class="btn${k && !k.busy ? "" : " primary"}" data-act="runChecks" ${k && k.busy ? "disabled" : ""}>${k && !k.busy ? tr("Check again", "Kontrollera igen", "Opnieuw controleren") : tr("Check everything", "Kontrollera allt", "Alles controleren")}</button></div>
    <p class="small mut" style="margin:6px 0 0">${head}</p>${rows ? `<div style="margin-top:10px">${rows}</div>` : ""}</div>`;
}

function installGuide(c) {
  if (c.local) return ollamaGuide(c);
  const term = S.info.platform === "windows" ? "PowerShell" : "Terminal";
  // the Claude or ChatGPT app is here, and taken for Claude Code or Codex: said plainly that they're different
  const app = c.assistant === "codex" ? "ChatGPT" : "Claude";
  const chatApp = c.chatApp ? `<p class="note small" style="margin:0 0 12px">${tr(
    `You have the ${app} app, which is for chatting. Simeon needs ${c.name}, a separate program that comes with the same ${c.account} account at no extra cost. Install and sign in adds it, and the ${app} app stays as it is.`,
    `Du har ${app}-appen, som är till för att chatta. Simeon behöver ${c.name}, ett separat program som ingår i samma ${c.account}-konto utan extra kostnad. Installera och logga in lägger till det, och ${app}-appen är kvar som den är.`,
    `Je hebt de ${app}-app, die is om te chatten. Simeon heeft ${c.name} nodig, een apart programma dat zonder extra kosten bij hetzelfde ${c.account}-account hoort. Installeren en inloggen voegt het toe, en de ${app}-app blijft zoals hij is.`)}</p>` : "";
  return `${chatApp}<ol class="steps small">
      <li>${tr(`Press <b>Install and sign in</b>. Simeon installs ${c.name} (about a minute, nothing to type).`, `Tryck på <b>Installera och logga in</b>. Simeon installerar ${c.name} (ungefär en minut, inget att skriva).`, `Kies <b>Installeren en inloggen</b>. Simeon installeert ${c.name} (ongeveer een minuut, niets te typen).`)}</li>
      <li>${tr("Your browser opens.", "Webbläsaren öppnas.", "Je browser opent.")} ${esc(c.signInHint)}</li>
      <li>${tr("Simeon notices by himself once you're signed in.", "Simeon märker själv när du är inloggad.", "Simeon merkt vanzelf wanneer je bent ingelogd.")}</li></ol>
    ${connectButton(c, "btn primary")}
    <p class="small mut" style="margin-top:12px">${tr(`Or do it yourself: open ${term}, paste this and press Enter.`, `Eller gör det själv: öppna ${term}, klistra in det här och tryck Enter.`, `Of doe het zelf: open ${term}, plak dit en druk op Enter.`)}</p>
    <div class="copy"><span class="mono">${esc(c.installCommand)}</span><button class="btn small" data-act="copy">${tr("Copy", "Kopiera", "Kopiëren")}</button></div>`;
}

/** A picture the student chose, as a square 320 px PNG (the middle of it), as the Mac app keeps it.
 *  Read as a data: URL (the window's CSP allows data: pictures, not blob: ones). */
function setPhoto(file) {
  const failed = () => toast(tr("That picture couldn't be read. Try a JPEG or PNG.", "Bilden gick inte att läsa. Prova en JPEG eller PNG.", "Die afbeelding kon niet gelezen worden. Probeer een JPEG of PNG."));
  const reader = new FileReader();
  reader.onerror = failed;
  reader.onload = () => {
    const img = new Image();
    img.onerror = failed;
    img.onload = async () => {
      const side = Math.min(img.naturalWidth, img.naturalHeight), c = document.createElement("canvas");
      if (!side) return failed();
      c.width = c.height = 320;
      c.getContext("2d").drawImage(img, (img.naturalWidth - side) / 2, (img.naturalHeight - side) / 2, side, side, 0, 0, 320, 320);
      const data = c.toDataURL("image/png");
      try { await call("set_photo", { pngBase64: data }) } catch (e) { return toast(String(e)) }
      S.photo = data; render();
    };
    img.src = reader.result;
  };
  reader.readAsDataURL(file);
}

// ---------- what everything does

function wire() {
  app.querySelectorAll("[data-go]").forEach(b => b.onclick = () => go(b.dataset.go, b.dataset.tab ? { tab: b.dataset.tab } : null));
  app.querySelectorAll("[data-act]").forEach(b => b.onclick = e => { e.preventDefault(); act(b.dataset.act, b) });
  // Build for an exam with no plan yet: its date and name on Build (as simeon://build?exam=&name= from the page), and which
  // exam it was for to the page (season_share's build), with the plans there are now, so the new plan takes its place
  app.querySelectorAll("[data-seasonbuild]").forEach(b => b.onclick = e => {
    e.stopPropagation();
    const r = seasonRowsList().find(x => x.id === b.dataset.seasonbuild); if (!r) return;
    const f = S.flow = newFlow("build"); f.examDate = r.date || ""; f.seasonExam = String(r.name || "").trim().slice(0, 80);
    if (!r.plan) seasonSet({ build: { id: r.id, at: new Date().toISOString(), had: (S.plans || []).map(p => p.id) } });
    S.seasonSheet = false; go("build");
  });
  app.querySelectorAll("[data-ssdate]").forEach(el => el.onchange = async () => {
    const v = el.value, id = el.dataset.ssdate; if (!v || v < isoOf(new Date())) return;
    if (el.dataset.planRow) seasonSet({ dates: { [id]: v } });
    else { const ex = await seasonBase(); seasonSet({ exams: ex.map(e => e.id === id ? Object.assign({}, e, { date: v }) : e) }) }
  });
  app.querySelectorAll("[data-ssfinish]").forEach(b => b.onclick = async () => {
    const r = seasonRowsList().find(x => x.id === b.dataset.ssfinish); if (!r) return;
    S.seasonSaid = tr(`${r.name} is finished. It's under Past exams.`, `${r.name} är avslutad. Den finns under Tidigare tentor.`, `${r.name} is afgerond. Hij staat onder Eerdere tentamens.`);
    await seasonSet({ done: { [r.id]: new Date().toISOString() } });
  });
  app.querySelectorAll("[data-bring]").forEach(b => b.onclick = () => { S.bringing = b.dataset.bring; render() });
  // Settings → Your time: each change sends the whole of it
  const tmNum = v => Math.min(14, Math.max(0.25, Math.round((+v || 0) * 4) / 4));
  app.querySelectorAll("[data-tmhours]").forEach(el => el.onchange = () => timeChange(n => { n.hours = tmNum(el.value) }));
  app.querySelectorAll("[data-tmweekendh]").forEach(el => el.onchange = () => timeChange(n => { n.weekend = tmNum(el.value) }));
  app.querySelectorAll("[data-tmweekend] button").forEach(b => b.onclick = () => timeChange(n => { n.weekend = b.dataset.v === "1" ? (n.hours || 2) : null }));
  app.querySelectorAll("[data-tmday]").forEach(b => b.onclick = () => timeChange(n => {
    const d = +b.dataset.tmday;
    if (n.off.includes(d)) n.off = n.off.filter(x => x !== d); else if (n.off.length < 6) n.off.push(d);
    n.off.sort(); if (n.off.includes(0) && n.off.includes(6)) n.weekend = null;
  }));
  app.querySelectorAll("[data-tmawayx]").forEach(b => b.onclick = () => { const [a, z] = b.dataset.tmawayx.split("|"); timeChange(n => { n.away = n.away.filter(d => d < a || d > z) }) });
  const af = app.querySelector("[data-form=away]");
  if (af) af.onsubmit = e => {
    e.preventDefault();
    const t = isoOf(new Date()); let a = af.from.value, z = af.to.value || a; if (!a) return; if (z < a) [a, z] = [z, a]; if (a < t) a = t;
    const add = []; for (let d = new Date(a + "T12:00:00"), i = 0; isoOf(d) <= z && i < 120; d.setDate(d.getDate() + 1), i++) add.push(isoOf(d));
    timeChange(n => { n.away = [...new Set(n.away.concat(add))].sort() });
  };
  app.querySelectorAll("[data-tmaim] button").forEach(b => b.onclick = () => timeChange(n => { n.aims[b.parentElement.dataset.tmaim] = b.dataset.v }));
  app.querySelectorAll("[data-tmstart]").forEach(el => el.onchange = () => timeChange(n => {
    const d = new Date(); d.setDate(d.getDate() + 7); n.starts[el.dataset.tmstart] = el.checked ? isoOf(d) : "" }));
  app.querySelectorAll("[data-tmstartday]").forEach(el => el.onchange = () => { if (el.value) timeChange(n => { n.starts[el.dataset.tmstartday] = el.value }) });
  // Study reminders
  app.querySelectorAll("[data-rem]").forEach(el => el.onchange = () => remindSet(r => { r[el.dataset.rem] = el.checked }));
  app.querySelectorAll("[data-remsay]").forEach(el => el.onchange = () => remindSet(r => { r.say[el.dataset.remsay] = el.checked }));
  app.querySelectorAll("[data-remvia] button").forEach(b => b.onclick = () => remindSet(r => { r.via = b.dataset.v }));
  app.querySelectorAll("[data-remtime]").forEach(el => el.onchange = () => { if (/^\d{2}:\d{2}$/.test(el.value)) remindSet(r => { const t = (r.times || ["18:00"]).slice(); t[+el.dataset.remtime] = el.value; r.times = [...new Set(t)].sort() }) });
  app.querySelectorAll("[data-remtimex]").forEach(b => b.onclick = () => remindSet(r => { r.times = (r.times || []).filter((_, i) => i !== +b.dataset.remtimex) }));
  app.querySelectorAll("[data-rempause]").forEach(el => el.onchange = () => { if (el.value) remindSet(r => { r.pause = el.value }) });
  app.querySelectorAll("[data-ssrename]").forEach(b => b.onclick = () => { S.ssNaming = b.dataset.ssrename; S.ssAsk = ""; render(); const i = app.querySelector("[data-ssname]"); if (i) { i.focus(); i.select() } });
  // (another row's name pressed while one is being written: the first is kept too)
  app.querySelectorAll("[data-ssname]").forEach(el => {
    const keep = async () => {
      const id = el.dataset.ssname; if (el.kept) return;
      el.kept = true; if (S.ssNaming === id) S.ssNaming = "";
      const n = el.value.trim().slice(0, 80), r = seasonRowsList().find(x => x.id === id);
      if (!r || !n || n === r.name) return setTimeout(render, 0);
      if (r.plan) seasonSet({ plans: { names: { [id]: n } } });
      else { const ex = await seasonBase(); seasonSet({ exams: ex.map(e => e.id === id ? Object.assign({}, e, { name: n }) : e) }) }
    };
    el.onblur = () => setTimeout(keep, 180);      // whatever was pressed instead gets its click before this draws again
    el.onkeydown = e => { if (e.key === "Enter") { e.preventDefault(); keep() } else if (e.key === "Escape") { e.stopPropagation(); el.kept = true; S.ssNaming = ""; render() } };
  });
  app.querySelectorAll("[data-ssask]").forEach(b => b.onclick = () => { S.ssAsk = S.ssAsk === b.dataset.ssask ? "" : b.dataset.ssask; render() });
  app.querySelectorAll("[data-sshide]").forEach(b => b.onclick = () => {
    const r = seasonRowsList().find(x => x.id === b.dataset.sshide); if (!r) return;
    S.ssAsk = ""; S.seasonSaid = ""; S.ssHid = { id: r.id, name: r.name };
    seasonSet({ plans: { hide: { [r.id]: true } } });
  });
  app.querySelectorAll("[data-ssdelete]").forEach(b => b.onclick = async () => {
    const id = b.dataset.ssdelete, r = seasonRowsList().concat((S.today && S.today.seasonPast) || []).find(x => x.id === id); if (!r || S.ssDeleting) return;
    S.ssDeleting = id; S.ssHid = null; S.seasonSaid = ""; render();
    try {
      await call("delete_plan", { plan: id, pageAt: +(S.today && S.today.seasonAt) || 0 });
      S.seasonSaid = tr(`${r.name} is deleted`, `${r.name} är raderad`, `${r.name} is verwijderd`);
    } catch (e) { S.seasonSaid = String(e) }
    S.ssDeleting = ""; S.ssAsk = "";
    S.seasonShare = await call("season_share").catch(() => S.seasonShare); todayHere(); render();
  });
  app.querySelectorAll("[data-ssaddplan]").forEach(b => b.onclick = () => { const p = seasonAddable().find(x => x.id === b.dataset.ssaddplan); if (p) seasonAddPlan(p) });
  app.querySelectorAll("[data-ssx]").forEach(b => b.onclick = async () => { const ex = await seasonBase(); seasonSet({ exams: ex.filter(e => e.id !== b.dataset.ssx) }) });
  const sf = app.querySelector("[data-form=season]");
  if (sf) sf.onsubmit = async e => {
    e.preventDefault();
    const name = sf.name.value.trim(), date = sf.date.value && sf.date.value >= isoOf(new Date()) ? sf.date.value : "";
    if (!name) { S.seasonSaid = tr("Write the exam's name first", "Skriv tentans namn först", "Schrijf eerst de naam van het tentamen"); render(); return }
    const p = seasonMatch(name, seasonRowsList().filter(r => r.plan)), mine = !p && seasonMatch(name, seasonAddable());
    if (p) { S.seasonSaid = tr(`That's ${p.name}, already on the list`, `Det är ${p.name}, som redan finns på listan`, `Dat is ${p.name}, al op de lijst`); if (date && date !== p.date) await seasonSet({ dates: { [p.id]: date } }); else render(); }
    else if (mine) await seasonAddPlan(mine, date);      // a plan there is, by its name
    else {
      S.seasonSaid = "";
      const id = "x" + Date.now().toString(36) + Math.random().toString(36).slice(2, 5);
      await seasonSet({ exams: (await seasonBase()).concat([{ id, name: name.slice(0, 80), date, at: isoOf(new Date()) }]) });
    }
    const n = app.querySelector("[data-form=season] [name=name]"); if (n) n.focus();
  };
  app.querySelectorAll("[data-open]").forEach(b => b.onclick = e => { e.stopPropagation(); call("open_study", { plan: b.dataset.open, page: b.dataset.page || "dash" }) });
  app.querySelectorAll("[data-tab]:not([data-go])").forEach(b => b.onclick = () => { S.tab = b.dataset.tab; render() });
  app.querySelectorAll("[data-step]").forEach(b => b.onclick = () => { if (+b.dataset.step <= S.flow.reached) { S.flow.at = +b.dataset.step; render() } });
  // Advanced is hidden until Alt-click (⌥ on a Mac) on the switch, for the session: the model and the heavy options (the usage guard)
  app.querySelectorAll("[data-updtab] button").forEach(b => b.onclick = () => { S.updChange = b.dataset.v === "1"; if (S.updChange && S.flow && S.flow.plan) S.flow.at = S.flow.reached = Math.max(S.flow.reached, 1); render() });
  app.querySelectorAll("[data-mode] button").forEach(b => b.onclick = e => { if (e.altKey) S.advancedOffered = true; S.flow.advanced = e.altKey || b.dataset.v === "1"; render() });
  // What to cover: one of three
  app.querySelectorAll("[data-aimseg] button").forEach(b => b.onclick = () => { S.flow.aim = b.dataset.v; render() });
  app.querySelectorAll("[data-bindseg] button").forEach(b => b.onclick = () => {
    const k = b.parentElement.dataset.bindseg; S.flow[k] = k === "imageHeavy" ? b.dataset.v === "1" : b.dataset.v; render() });
  const pp = app.querySelector("[data-planpick]");
  if (pp) pp.onchange = () => { S.flow.plan = pp.value; S.flow.topics = []; S.flow.allTopics = true; render() };
  app.querySelectorAll("[data-bind]").forEach(el => {
    const k = el.dataset.bind;
    el.oninput = el.onchange = () => {
      S.flow[k] = el.type === "checkbox" ? el.checked : el.value;
      if (el.type === "checkbox" || el.tagName === "SELECT") render();
    };
  });
  app.querySelectorAll("[data-plan]").forEach(el => el.onchange = () => { S.flow.plan = el.dataset.plan; render() });
  app.querySelectorAll("[data-topic]").forEach(el => el.onchange = () => {
    const t = el.dataset.topic, f = S.flow;
    if (f.allTopics) { const p = (S.plans || []).find(x => x.id === f.plan); f.topics = ((p && p.topics) || []).slice(); f.allTopics = false }
    f.topics = el.checked ? [...new Set([...f.topics, t])] : f.topics.filter(x => x !== t);
    render();
  });
  app.querySelectorAll("[data-seg] button").forEach(b => b.onclick = async () => {
    const key = b.parentElement.dataset.seg;
    await call("set_setting", { key, value: b.dataset.v });
    S.info = await call("app_info");
    if (key === "language") LANG = S.info.lang;
    if (key === "assistant") { S.obChange = false; S.conn = null; render(); S.conn = await call("connection", { fresh: true }) }
    applyLook(); render();
  });
  app.querySelectorAll("[data-pref] button").forEach(b => b.onclick = async () => {
    await call("set_pref", { key: b.parentElement.dataset.pref, value: b.dataset.v });
    S.info = await call("app_info"); applyLook(); render();
  });
  app.querySelectorAll("[data-toggle]").forEach(el => el.onchange = async () => {
    await call("set_setting", { key: el.dataset.toggle, value: el.checked });
    S.info = await call("app_info");
    if (el.dataset.toggle.startsWith("edge")) render();
  });
  app.querySelectorAll("[data-minicolour]").forEach(b => b.onclick = async () => {
    await call("set_setting", { key: "edgeColour", value: b.dataset.minicolour });
    S.info = await call("app_info"); render();
  });
  const tt = app.querySelector("[data-tstotal]");
  if (tt) {
    tt.oninput = () => { app.querySelector("[data-tstotalsays]").textContent = hm(+tt.value * 60); const b = app.querySelector("[data-bignum]"); if (b) b.textContent = quarters(+tt.value) };
    tt.onchange = async () => {
      const rows = ((S.today && S.today.season) || []).filter(r => r.plan), n = timeNow(rows), own = {};
      rows.forEach(r => { own[r.id] = Math.max(0, n.own[r.id]) });
      await call("set_time_share", { hours: +tt.value, own }).catch(() => {});
      S.timeShare = await call("time_share").catch(() => S.timeShare); render();
    };
  }
  app.querySelectorAll("[data-tsown]").forEach(el => {
    el.oninput = () => { el.classList.remove("auto"); const o = app.querySelector(`[data-tsownsays="${CSS.escape(el.dataset.tsown)}"]`); if (o) o.textContent = +el.value ? hm(+el.value) : tr("Paused", "Pausad", "Gepauzeerd") };
    el.onchange = () => timeSend(el.dataset.tsown, +el.value);
  });
  app.querySelectorAll("[data-tsauto]").forEach(b => b.onclick = e => { e.stopPropagation(); timeSend(b.dataset.tsauto, 0, true) });
  const tsb = app.querySelector("[data-tsshow]");
  if (tsb) tsb.onclick = e => { e.stopPropagation(); S.timeShow = !S.timeShow; render() };
  const tso = app.querySelector("[data-tsopen]");
  if (tso) tso.ontoggle = () => { S.timeOpen = tso.open };
  const mo = app.querySelector("[data-miniopacity]");
  if (mo) {
    mo.oninput = () => { app.querySelector("[data-miniopacitysays]").textContent = mo.value + " %" };
    mo.onchange = async () => { await call("set_setting", { key: "edgeOpacity", value: +mo.value / 100 }); S.info = await call("app_info") };
  }
  const hc = app.querySelector("[data-homechat]");
  if (hc) hc.onchange = async () => { S.askHere = false; await call("set_setting", { key: "homeChatOn", value: hc.checked }); S.info = await call("app_info"); render() };
  const li = app.querySelector("[data-login]");
  if (li) li.onchange = async () => { await call("set_login_item", { on: li.checked }).catch(() => {}); S.login = await call("login_item").catch(() => false); render() };
  app.querySelectorAll("[data-setting]").forEach(el => el.onchange = async () => {
    await call("set_setting", { key: el.dataset.setting, value: el.value.trim() });
    S.info = await call("app_info");
  });
  app.querySelectorAll("select[data-course]").forEach(el => el.onchange = () => { S.canvas.pick = el.value; render() });
  wireSchool();
  const cf = app.querySelector("[data-form=canvas]");
  if (cf) cf.onsubmit = async e => {
    e.preventDefault();
    const c = S.canvas; c.host = cf.host.value.trim(); c.courses = []; c.text = "";
    try { c.host = await simeon.call("canvas_open", { host: c.host }); c.phase = "opening" } catch (err) { c.phase = "failed"; c.text = String(err) }
    render();
  };
  const scrim = app.querySelector("[data-scrim]");
  if (scrim) scrim.onclick = e => { if (e.target === scrim) go("home") };
  const cn = app.querySelector("[data-counts]");
  if (cn) cn.onchange = async () => { await call("counts_choose", { yes: cn.checked }); S.info = await call("app_info") };
  const ph = app.querySelector("[data-photo]");
  if (ph) ph.onchange = () => { const f = ph.files && ph.files[0]; if (f) setPhoto(f) };
  const chat = app.querySelector("[data-form=chat]");
  if (chat) chat.q.oninput = () => chat.classList.toggle("ready", chat.q.value.trim().length >= 2);
  if (chat) chat.onsubmit = async e => {
    e.preventDefault();
    const q = chat.q.value.trim(); if (!q) return;
    S.chat = { q, a: "", busy: true }; render();
    try { S.chat.a = await call("home_ask", { question: q, plans: S.plans || [] }) }
    catch (err) { S.chat.a = String(err) }
    S.chat.busy = false; render();
  };
  app.querySelectorAll("canvas.simeon").forEach(c => drawSimeon(c));
}

/** The connection (and with it the models), when a screen needs it and it isn't there yet. */
let connLoading = false;
function loadConn() {
  if (connLoading) return;
  connLoading = true;
  call("connection", { fresh: false }).then(c => { S.conn = c; render() }).catch(() => {}).finally(() => { connLoading = false });
}

/** Install and sign in, or Sign in. Pressed, it's grey while PowerShell (Terminal) opens and the
 *  student works in it, so it can't open a second window; it comes back after two minutes, or at
 *  once when the sign-in is seen (watchSignIn), in case that window was closed. */
let opening = 0;
function connectButton(c, cls) {
  const term = S.info.platform === "windows" ? "PowerShell" : "Terminal";
  if (S.inst && S.inst.stage) return installProgress(c);
  if (Date.now() < opening) return `<button class="${cls}" disabled>${tr(`Opened in ${term}…`, `Öppnat i ${term}…`, `Geopend in ${term}…`)}</button>`;
  if (c.local) return `<button class="${cls}" data-act="install">${tr("Set up Ollama", "Installera Ollama", "Ollama instellen")}</button>`;
  return `<button class="${cls}" data-act="${c.path ? "signin" : "install"}">${c.path ? tr("Sign in", "Logga in", "Inloggen") : tr("Install and sign in", "Installera och logga in", "Installeren en inloggen")}</button>`;
}
/** Install and sign in, with no terminal (install.rs; InstallRun.swift in the Mac app): asked every
 *  second while it runs, and shown where the button was. The page is drawn again only when what's shown
 *  changes, so a code being typed isn't lost. */
let instPoll = null, instShown = "", instLog = false, instReopened = false;
function pollInstall() {
  clearInterval(instPoll);
  const look = () => call("install_status").then(st => {
    S.inst = st && st.stage ? st : null;
    if (!S.inst) { clearInterval(instPoll); instPoll = null }
    const key = S.inst ? [S.inst.stage, S.inst.line, S.inst.url, S.inst.problem, instLog ? S.inst.log : ""].join("\u0001") : "";
    if (key !== instShown) { instShown = key; render(); renderJob() }
  }).catch(() => {});
  look();
  instPoll = setInterval(look, 1000);
}
function installProgress(c) {
  const st = S.inst, name = c.name || who();
  const spin = `<span class="spin" style="display:inline-block;width:12px;height:12px;border:2px solid currentColor;border-right-color:transparent;border-radius:50%;animation:spin 0.8s linear infinite;opacity:.6;flex:none"></span>`;
  let body = "";
  if (st.stage === "installing") {
    body = `<div class="row" style="flex-wrap:nowrap;gap:8px">${spin}<b>${c.local ? tr("Setting up Ollama… the model is the long part.", "Installerar Ollama… modellen tar längst tid.", "Ollama instellen… het model duurt het langst.") : tr(`Installing ${name}… about a minute.`, `Installerar ${name}… ungefär en minut.`, `${name} installeren… ongeveer een minuut.`)}</b></div>
      ${st.line ? `<div class="mono small mut" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:6px">${esc(st.line)}</div>` : ""}`;
  } else if (st.stage === "signingIn") {
    body = `<div class="row" style="flex-wrap:nowrap;gap:8px;align-items:flex-start">${spin}<span>${tr("Now sign in, in your browser.", "Logga nu in i webbläsaren.", "Log nu in, in je browser.")} ${esc(c.signInHint || "")}</span></div>
      ${st.line ? `<div class="small mut" style="margin-top:6px">${esc(st.line)}</div>` : ""}
      <div class="row" style="margin-top:8px">${st.url ? `<button class="btn" data-act="instOpen">${tr("Open the sign-in page again", "Öppna inloggningssidan igen", "De inlogpagina opnieuw openen")}</button>` : ""}
        <button class="btn quiet" data-act="instStop">${tr("Stop", "Avbryt", "Stoppen")}</button></div>
      ${st.who === "claude" && instReopened ? `<p class="small mut" style="margin:10px 0 6px">${tr("Did the page give you a code? Paste it here.", "Gav sidan dig en kod? Klistra in den här.", "Gaf de pagina je een code? Plak hem hier.")}</p>
        <div class="row" style="flex-wrap:nowrap"><input id="inst-code" class="grow" placeholder="${tr("Code", "Kod", "Code")}"><button class="btn primary" data-act="instCode">${tr("Sign in", "Logga in", "Inloggen")}</button></div>` : ""}`;
  } else {
    body = `<div class="err" style="margin:0">${esc(st.problem)}</div>
      <div class="row" style="margin-top:8px"><button class="btn primary" data-act="instRetry">${tr("Try again", "Försök igen", "Opnieuw proberen")}</button>
        <button class="btn" data-act="instTerminal">${tr(`Do it in ${S.info.platform === "windows" ? "PowerShell" : "Terminal"}`, `Gör det i ${S.info.platform === "windows" ? "PowerShell" : "Terminal"}`, `Doe het in ${S.info.platform === "windows" ? "PowerShell" : "Terminal"}`)}</button>
        ${st.log ? `<button class="btn quiet" data-act="instLog">${instLog ? tr("Hide", "Dölj", "Verbergen") : tr("What happened", "Vad som hände", "Wat er gebeurde")}</button>` : ""}</div>
      ${instLog ? `<div class="log mono" style="margin-top:8px;max-height:140px;overflow:auto">${esc(st.log)}</div>` : ""}`;
  }
  return `<div class="note small instp" style="margin:8px 0;text-align:left;flex:1 1 100%">${body}</div>`;
}

function startOpening() {
  opening = Date.now() + 120000;
  render(); renderJob();
  setTimeout(() => { if (opening && Date.now() >= opening) { opening = 0; render(); renderJob() } }, 120500);
}

/** After Install and sign in, or Sign in: Simeon looks every few seconds (and as soon as his window
 *  comes back to the front) until the assistant is installed and signed in, so there's no Recheck to
 *  press. A build that stopped because it was signed out then carries on by itself. */
let signInWatch = null;
function watchSignIn() {
  clearInterval(signInWatch);
  const until = Date.now() + 15 * 60 * 1000;
  let busy = false;
  const look = async () => {
    if (busy) return;
    if (Date.now() > until) { clearInterval(signInWatch); removeEventListener("focus", look); return }
    busy = true;
    let c = null;
    try { c = await call("connection", { fresh: true }) } catch (e) {}
    busy = false;
    if (!c || !c.path || c.signedIn !== true || signInWatch === null) return;
    clearInterval(signInWatch); signInWatch = null; removeEventListener("focus", look);
    S.conn = c; opening = 0;
    if (S.inst) { S.inst = null; call("install_do", { what: "stop" }).catch(() => {}) }
    // signed in during the walk-through: the training switch opens in the browser they're in
    if (S.screen === "welcome" && needsTerms() && !c.local) call("open_url", { url: trainURL() });
    render(); renderJob();
    call("come_forward").catch(() => {});
    toast(tr(`Signed in to ${c.name}`, `Inloggad i ${c.name}`, `Ingelogd bij ${c.name}`));
    if (S.job && S.job.signedOut && S.job.canContinue && !S.job.running) act("continue");
    else if (S.job && S.job.signedOut && S.job.canContinueUpdate && S.job.kind === "plan_update" && !S.job.running) act("continueUpdate");
  };
  signInWatch = setInterval(look, 5000);
  addEventListener("focus", look);
}

async function act(a, el) {
  const f = S.flow;
  switch (a) {
    case "next": { const n = steps(f).length; f.at = f.reached > f.at ? f.reached : Math.min(f.at + 1, n - 1); f.reached = Math.max(f.reached, f.at); render(); break }
    case "topicsAll": f.allTopics = true; f.topics = []; render(); break;
    case "topicsNone": { f.allTopics = false; f.topics = []; render(); break }
    case "start": if (needsTerms()) { S.aiTerms = "start"; render() } else startFlow(); break;
    case "quickUpdate": quickUpdate(el.dataset.plan); break;
    case "changePlan": f.plan = el.dataset.plan; S.updChange = true; f.at = f.reached = 1; render(); break;
    case "updNote": if (f.noteOpen !== el.dataset.plan) { f.notes = ""; f.ownFiles = []; f.ownFolders = {} } f.noteOpen = f.plan = el.dataset.plan; render(); break;
    case "aiTermsYes": {
      const then = S.aiTerms;
      await call("set_setting", { key: "aiTermsAccepted", value: AI_TERMS });
      if (!(S.conn && S.conn.local)) await call("set_setting", { key: "trainingOffConfirmed." + trainWho(), value: new Date().toISOString().slice(0, 10) });
      S.aiTerms = false; S.info = await call("app_info");
      if (then === "start") startFlow(); else render();
      break;
    }
    case "trainHow": S.aiTerms = "settings"; render(); break;
    case "trainOpen": call("open_url", { url: trainURL() }); break;
    case "aiTermsNo": S.aiTerms = false; render(); break;
    case "ssAskNo": S.ssAsk = ""; render(); break;
    case "ssUnhide": { const h = S.ssHid; S.ssHid = null; if (h) await seasonSet({ plans: { hide: { [h.id]: false } } }); break }
    case "seasonSheet": S.seasonSheet = true; S.seasonSaid = ""; S.ssHid = null; S.ssAsk = S.ssNaming = ""; S.more = false; render(); { const n = app.querySelector("[data-form=season] [name=name]"); if (n && !seasonRowsList().length && !seasonAddable().length) n.focus() } break;
    case "seasonDone": S.seasonSheet = false; render(); break;
    case "seasonMore": S.seasonSheet = false; render(); call("open_study", { plan: "season", page: "edit" }); break;
    case "bringYes": {
      const id = S.bringing, p = ((S.today && S.today.seasonPast) || []).find(x => x.id === id), d = app.querySelector("[data-bringdate]"), c = app.querySelector("[data-bringclean]");
      if (!p) break;
      const date = d && d.value >= isoOf(new Date()) ? d.value : "";
      S.bringing = "";
      S.seasonSaid = tr(`${p.name} comes back the next time your study page opens.`, `${p.name} kommer tillbaka nästa gång din studiesida öppnas.`, `${p.name} komt terug zodra je studiepagina weer opent.`);
      await seasonSet({ bring: { id, date, clean: !c || c.checked } }); break;
    }
    case "aiTermsRead": call("open_url", { url: "https://getsimeon.com" + (LANG === "en" ? "" : "/" + LANG) + "/privacy" }); break;
    case "pickExport": { const p = await call("pick_file", { kind: "export" }); if (p) { f.source = p; render() } break }
    case "addOwn": { const p = await call("pick_folder"); if (p) addOwn([p], [true]); break }
    case "addOwnFiles": { const ps = await call("pick_files"); if (ps && ps.length) addOwn(ps, ps.map(() => false)); break }
    case "shareSimeon": navigator.clipboard.writeText("https://getsimeon.com" + (LANG === "en" ? "/" : "/" + LANG) + "?s=app").then(() => toast(tr("Link copied: send it to a friend", "Länken kopierad: skicka den till en kompis", "Link gekopieerd: stuur hem naar een vriend"))); break;
    case "support": call("open_url", { url: "https://buymeacoffee.com/getsimeon" }); break;
    case "bug": call("open_url", { url: "mailto:bug@getsimeon.com?subject=" + encodeURIComponent("Simeon bug (" + (S.info.release || "dev") + ", " + S.info.platform + ")") }); break;
    case "closeSettings": go("home"); break;
    case "updCheck": {
      const el2 = app.querySelector("[data-upd]"); if (el2) el2.textContent = tr("Checking…", "Kontrollerar…", "Controleren…");
      try { await simeon.call("update_check") } catch (e) {}
      S.upd = await call("update_status"); render(); break;
    }
    case "updInstall": call("update_install"); break;
    case "game": toggleGame(); break;
    case "changelog": S.changelog = clEntries(await call("changelog")); go("changelog"); break;
    case "showFolder": call("show_folder"); break;
    case "email": call("open_url", { url: "mailto:hello@getsimeon.com" }); break;
    case "verToggle": S.flow.verOpen = !S.flow.verOpen; render(); break;
    case "verRestore": {
      const fl = S.flow, v = +el.dataset.v;
      if (fl.verAsk !== v) { fl.verAsk = v; render(); break }
      Object.assign(fl, { verAsk: null, restoring: true, restoreNote: "" }); render();
      try {
        await simeon.call("plan_restore", { plan: fl.plan, version: v });
        fl.restoreNote = tr(`Back to version ${v}. Simeon's page is rebuilt: reload it to see.`, `Tillbaka på version ${v}. Simeons sida är ombyggd: ladda om den för att se.`, `Terug naar versie ${v}. De pagina van Simeon is opnieuw gemaakt: herlaad hem om het te zien.`);
        fl.hist = await call("plan_versions", { plan: fl.plan });
        S.plans = await call("list_plans");
      } catch (e) { toast(String(e)) }
      fl.restoring = false; render(); break;
    }
    case "countsYes": case "countsNo": await call("counts_choose", { yes: a === "countsYes" }); S.info = await call("app_info"); render(); break;
    case "countsHelp": call("open_url", { url: "https://getsimeon.com" + (LANG === "en" ? "" : "/" + LANG) + "/help#counts" }); break;
    case "dropPhoto": await call("set_photo", { pngBase64: "" }); S.photo = null; render(); break;
    case "dropOwn": f.ownFiles.splice(+el.dataset.i, 1); render(); break;
    case "openAim": f.aimOpen = true; render(); break;
    case "study": call("open_study", {}); break;
    case "timeOwn": timeChange(n => { n.hours = Math.max(1.5, (S.today && S.today.time && S.today.time.hours) || 3) }); break;
    case "remTimeAdd": remindSet(r => { r.times = [...new Set((r.times || []).concat(["12:00"]))].sort().slice(0, 8) }); break;
    case "remPause": { const d = new Date(); d.setDate(d.getDate() + 7); remindSet(r => { r.pause = isoOf(d) }); break }
    case "remResume": remindSet(r => { r.pause = "" }); break;
    case "putBackAsk": { const sel = app.querySelector("[data-putbackday]"); if (sel && sel.value) { S.putBackDay = sel.value; render() } break }
    case "putBackNo": S.putBackDay = ""; render(); break;
    case "putBackYes": { const d = S.putBackDay; S.putBackDay = ""; await call("restore_ask", { day: d }).catch(() => {}); S.restore = await call("restore_state").catch(() => S.restore); render(); call("open_study", {}); break }
    case "putBackCancel": await call("restore_ask", { day: null }).catch(() => {}); S.restore = await call("restore_state").catch(() => S.restore); render(); break;
    case "pastOpen": S.pastOpen = !S.pastOpen; render(); break;
    case "bringNo": S.bringing = ""; render(); break;
    case "miniMore": S.miniMore = !S.miniMore; render(); break;
    case "miniPeek": call("mini_peek").catch(() => {}); break;
    case "miniReset": await call("mini_reset"); S.info = await call("app_info"); render(); break;
    case "setupGo": setupGo(); break;
    case "setupPython": call("setup_install_python"); break;
    case "pythonOrg": call("open_url", { url: "https://www.python.org/downloads/windows/" }); break;
    case "tour": S.obChange = false; go("welcome"); break;
    case "impCancel": if (S.imp && /incoming-/.test(S.imp.file)) call("import_dismiss", { file: S.imp.file }); S.imp = null; go("home"); break;
    case "impRestore": {
      const m = S.imp; m.phase = "adding"; render();
      try { m.count = await simeon.call("import_restore", { file: m.file }); m.phase = "done" }
      catch (e) { m.phase = "failed"; m.error = String(e) }
      S.plans = await call("list_plans").catch(() => S.plans); render(); break;
    }
    case "impOpen": call("open_study", { plan: S.imp.id || null, page: "dash" }); S.imp = null; go("home"); break;
    case "obChange": S.obChange = true; render(); break;
    case "obSchool": S.canvas = { host: S.canvas.host, phase: "", courses: [], pick: "", text: "", path: "" }; render(); break;
    case "obTermsYes":
      await call("set_setting", { key: "aiTermsAccepted", value: AI_TERMS });
      if (!(S.conn && S.conn.local)) await call("set_setting", { key: "trainingOffConfirmed." + trainWho(), value: new Date().toISOString().slice(0, 10) });
      S.info = await call("app_info"); render(); break;
    case "more": S.more = !S.more; render(); break;
    case "demo": call("open_url", { url: "https://getsimeon.com/demo" }); break;
    case "obDone": case "obBuild":
      await call("set_setting", { key: "onboarded", value: true }); S.info = await call("app_info"); S.obChange = false;
      if (a === "obDone") { go("home"); break }
      // Build my plan: the course chosen on its way, and the plan built as soon as it's in
      S.buildOnArrival = true; go("canvas"); return act("canvasExport");
    case "canvasCourses": loadCourses(); break;
    case "schoolChange": S.school = { changing: true, typing: false, q: "", found: null }; render(); break;
    case "schoolType": S.school.typing = true; render(); break;
    case "schoolSearch": S.school.typing = false; render(); break;
    case "schoolCancel": S.school = null; render(); break;
    case "canvasExport": {
      const c = S.canvas; c.phase = "exporting"; c.text = ""; c.share = 0; c.started = c.heard = Date.now(); render();
      simeon.call("canvas_ask", { msg: { type: "SIMEON_EXPORT", courseId: c.pick, includeFiles: true } }).catch(() => {});
      break;
    }
    case "buildFromCanvas": S.flow = newFlow("build"); S.flow.source = S.canvas.path; S.flow.examDate = S.canvas.exam || ""; S.flow.at = S.flow.reached = 1; S.canvas = { host: S.canvas.host, phase: "", courses: [], pick: "", text: "", path: "" }; go("build"); break;
    case "openPlan": { const j = S.job; call("open_study", { plan: j.plan || null, page: j.kind === "cards" || j.kind === "summary" ? j.kind : "dash" }); break }
    case "askStop": askStop = true; renderJob(); break;
    case "keepGoing": askStop = false; renderJob(); break;
    case "stop": askStop = false; call("cancel_job"); break;
    case "pause": call("pause_job"); break;
    case "continue": try { S.job = await call("start_job", { req: { kind: "build", resume: true } }); renderJob() } catch (e) {} break;
    case "forget": if (await askThrowAway(false, true)) { await call("forget_build"); S.job = await call("job_state"); render() } break;
    case "continueUpdate": try { S.job = await call("start_job", { req: { kind: "plan_update", resume: true } }); renderJob() } catch (e) {} break;
    case "forgetUpdate": if (await askThrowAway(true, false)) { try { await call("forget_update") } catch (e) {} S.job = await call("job_state"); render() } break;
    case "log": showLog = !showLog; renderJob(); break;
    case "closebar": S.job = { ...S.job, report: null, error: null, paused: false }; showLog = false; renderJob(); break;
    case "install": case "signin": {
      instReopened = false; instLog = false;
      call(a === "install" ? "install_assistant" : "sign_in").then(pollInstall).catch(e => { opening = 0; render(); renderJob(); toast(String(e)) });
      watchSignIn(); break;
    }
    case "instOpen": if (S.inst && S.inst.url) { call("open_url", { url: S.inst.url }); instReopened = true; render(); renderJob() } break;
    case "instCode": { const i = document.getElementById("inst-code"); if (i && i.value.trim()) { call("install_do", { what: "code", code: i.value.trim() }); i.value = "" } break }
    case "instStop": call("install_do", { what: "stop" }).then(pollInstall); break;
    case "instRetry": instLog = false; call("install_do", { what: "retry" }).then(pollInstall); watchSignIn(); break;
    case "instTerminal": call("install_do", { what: "terminal" }).then(pollInstall).catch(e => toast(String(e))); break;
    case "instLog": instLog = !instLog; instShown = ""; render(); renderJob(); break;
    case "runChecks": S.checks = { busy: true, list: [] }; render();
      try { S.checks = { busy: false, list: await call("connection_checks") || [] } } catch (e) { S.checks = null; toast(String(e)) }
      S.conn = await call("connection", { fresh: true }); render(); break;
    case "installGit": call("install_git").catch(e => toast(String(e))); break;
    case "recheck": S.conn = null; render(); S.conn = await call("connection", { fresh: true }); render(); break;
    case "copy": navigator.clipboard.writeText(S.conn.installCommand).then(() => toast(tr("Copied", "Kopierat", "Gekopieerd"))); break;
    case "toSetup": go("setup"); break;
    case "chooseRoot": { const p = await call("pick_folder"); if (p) { await call("set_setting", { key: "simeonRoot", value: p }); S.info = await call("app_info"); load() } break }
    case "prepare": toast(tr("Setting up Python… this can take a few minutes.", "Installerar Python… det kan ta några minuter.", "Python instellen… dit kan een paar minuten duren."));
      call("prepare_engine").then(() => toast(tr("Ready", "Redo", "Klaar"))); break;
    case "help": call("open_url", { url: "https://getsimeon.com" + (LANG === "en" ? "" : "/" + LANG) + "/help" }); break;
    case "privacy": call("open_url", { url: "https://getsimeon.com" + (LANG === "en" ? "" : "/" + LANG) + "/privacy" }); break;
    case "site": call("open_url", { url: "https://getsimeon.com" }); break;
  }
}

load();
