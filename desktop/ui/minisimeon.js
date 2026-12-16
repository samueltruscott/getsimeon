// miniSimeon, on the side of your screen: a small tab on the screen's edge with Simeon in it, over every app (the Mac's
// EdgeTab.swift; its window is made by minisimeon.rs). A click springs it open into a card of today: the hello, your
// goal, a row per plan, one click into any of them. A click elsewhere, Escape or its › puts it away. Dragged, it
// follows the pointer and snaps to the nearer edge of the screen it's let go on.
//
// The open is smooth because the window never animates: it grows at once, clear, to the card's size (mini_frame),
// and only the shape inside springs from the tab to the card, Simeon moving into its header and each part rising
// after the last; shut, the window goes back to the tab's size, so it never covers clicks meant for the app behind.
// Reduced motion: a fade. What doesn't draw is minisimeon-logic.js (MiniLogic), tested by tests/test_minisimeon.js.
// Opened in a plain browser, the viewport stands in for the screen (?colour=white&shows=left&side=left&open=1…).
"use strict";

const L = MiniLogic;
const $ = s => document.querySelector(s);
const root = $("#root"), winEl = $("#win"), surf = $("#surf"), surf2 = $("#surf2"), cardEl = $("#card"), face = $("#face"), sprite = $("#sprite"), hit = $("#hit");

const M = {
  st: null, set: {}, today: null, date: "", scr: { name: "", w: 1280, h: 760 },
  g: null, win: { x: 0, y: 0, w: 1, h: 1 },
  open: false, t: 0, push: 0, anim: null, pushAnim: null, seq: 0,
  hover: false, dragging: false, dropping: false, down: null, peek: false, run: 0, blink: false, byHover: false, menu: false,
};
const S = k => L.setting(M.set, k);
const still = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
/** The next frame, or a moment, if frames have stopped (a hidden window draws none). */
const nextFrame = () => new Promise(r => { const t = setTimeout(r, 40); requestAnimationFrame(() => { clearTimeout(t); r() }) });
const iso = d => new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);

// ---------- words, in English, Swedish and Dutch

let LANG = "en";
function tr(en, sv, nl) { return LANG === "sv" ? sv : LANG === "nl" ? nl : en }
function esc(s) { return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])) }

// ---------- the core, or in a browser a stand-in where the viewport is the screen

const Q = new URLSearchParams(location.search);
const preview = !simeon.real;
const P = { set: {}, x: 0, y: 0, from: null };
if (preview) {
  document.body.classList.add("preview");
  for (const [q, k] of [["colour", "edgeColour"], ["shows", "edgeShows"], ["side", "edgeSide"], ["size", "edgeSize"], ["motion", "edgeMotion"]]) if (Q.get(q)) P.set[k] = Q.get(q);
  for (const [q, k] of [["dot", "edgeDot"], ["hover", "edgeHover"]]) if (Q.get(q)) P.set[k] = Q.get(q) === "1";
}
async function native(cmd, a) {
  if (!preview) return simeon.call(cmd, a);
  const box = () => Object.assign(winEl.style, { left: P.x + "px", top: P.y + "px", width: P.w + "px", height: P.h + "px" });
  switch (cmd) {
    case "mini_state": return { today: await simeon.call("today"), settings: P.set, lang: Q.get("lang") || (navigator.language || "en").slice(0, 2),
      prefs: { theme: Q.get("theme") || "auto", accent: Q.get("accent") || "orange" }, name: "Alex", platform: "preview" };
    case "mini_screen": return { name: "Preview", w: innerWidth, h: innerHeight };
    case "mini_frame": Object.assign(P, { x: a.x, y: a.y, w: a.w, h: a.h }); box(); return;
    case "mini_drag": if (!P.from) P.from = [P.x, P.y]; P.x = P.from[0] + a.dx; P.y = P.from[1] + a.dy; box(); return;
    case "mini_drop": P.from = null; return { name: "Preview", w: innerWidth, h: innerHeight, x: P.x + a.tx, y: P.y + a.ty, wx: P.x, wy: P.y };
    case "mini_set": P.set[a.key] = a.value; return;
    case "open_study": console.log("open_study", a); return;
    default: console.log(cmd, a || ""); return;
  }
}

// ---------- springs: from where a thing is, carrying its speed, done within 1.5 s whatever happens

function spring(from, to, v0, response, damping, frame, done) {
  const k = (2 * Math.PI / response) ** 2, c = 4 * Math.PI * damping / response;
  let x = from, v = v0, last = performance.now(), id = 0, over = false;
  const finish = () => { if (over) return; over = true; cancelAnimationFrame(id); clearTimeout(cap); x = to; v = 0; frame(x); done && done() };
  const cap = setTimeout(finish, 1500);
  const step = now => {
    const dt = Math.min(0.034, (now - last) / 1000); last = now;
    for (let i = 0; i < 4; i++) { const a = -k * (x - to) - c * v; v += a * dt / 4; x += v * dt / 4 }
    if (Math.abs(x - to) < 0.002 && Math.abs(v) < 0.02) return finish();
    frame(x); id = requestAnimationFrame(step);
  };
  id = requestAnimationFrame(step);
  return { stop() { over = true; cancelAnimationFrame(id); clearTimeout(cap) }, get v() { return v } };
}
/** A plain fade's timing, for reduced motion. */
function ease(from, to, secs, frame, done) {
  const t0 = performance.now(); let id = 0, over = false;
  const finish = () => { if (over) return; over = true; cancelAnimationFrame(id); clearTimeout(cap); frame(to); done && done() };
  const cap = setTimeout(finish, secs * 1000 + 300);
  const step = now => { const p = Math.min(1, (now - t0) / (secs * 1000)); if (p >= 1) return finish(); frame(lerp(from, to, p * p * (3 - 2 * p))); id = requestAnimationFrame(step) };
  id = requestAnimationFrame(step);
  return { stop() { over = true; cancelAnimationFrame(id); clearTimeout(cap) }, v: 0 };
}

// ---------- the look

function applyLook() {
  const p = (M.st && M.st.prefs) || {}, el = document.documentElement;
  const theme = p.theme || "auto";
  el.dataset.theme = theme; el.dataset.accent = p.accent || "orange"; el.dataset.font = p.font || "simeon";
  const dark = theme === "dark" || theme === "midnight" || (theme === "auto" && matchMedia("(prefers-color-scheme: dark)").matches);
  if (dark) el.dataset.dark = ""; else delete el.dataset.dark;
  el.lang = LANG;
  root.dataset.colour = S("edgeColour");
}

function drawSprite(frame) {
  const sp = window.SIMEON_SPRITE; if (!sp) return;
  const rows = sp.frames[frame] || sp.frames.idleA, g = sprite.getContext("2d");
  g.clearRect(0, 0, 26, 16);
  rows.forEach((r, y) => [...r].forEach((c, x) => { if (sp.pal[c]) { g.fillStyle = sp.pal[c]; g.fillRect(x, y, 1, 1) } }));
}
const spriteFrame = () => M.peek ? (M.run % 2 ? "runA" : "runB") : M.blink ? "idleB" : "idleA";

// ---------- where it goes

function geometry(cardH) {
  const size = L.size(S("edgeSize"));
  if (cardH != null) size.card.h = Math.min(size.card.h, cardH);
  return L.geometry({ visible: { x: 0, y: 0, w: M.scr.w, h: M.scr.h }, right: S("edgeSide") !== "left", place: S("edgePlace"), size });
}

/** The window to `win`, at once: hidden for the moment it takes, so no frame shows the shapes anywhere else. */
async function setWindow(win) {
  root.style.visibility = "hidden";
  try { await native("mini_frame", win) } catch (e) { console.log(e) }
  if (!preview) {
    const t0 = performance.now();
    while (performance.now() - t0 < 300 && (Math.abs(innerWidth - win.w) > 1.5 || Math.abs(innerHeight - win.h) > 1.5)) await nextFrame();
  }
  M.win = win;
  layout();
  await nextFrame();
  root.style.visibility = "";
}

async function placeShut() {
  M.scr = await native("mini_screen").catch(() => M.scr) || M.scr;
  M.g = geometry();
  drawFace();
  await setWindow(L.windowAround(M.g, M.g.tab));
}

const shows = () => S("edgeShows");
const simeonShows = () => ["simeon", "ring"].includes(shows());

/** Everything in its place for the moment: the shape between the tab (t 0) and the card (t 1). */
function layout() {
  const g = M.g; if (!g) return;
  const right = g.right, calm = still();
  const tab = L.local(g.tab, M.win), card = L.local(g.card, M.win);
  const push = M.push;
  const tabP = { x: right ? tab.x - push : tab.x, y: tab.y, w: tab.w + push, h: tab.h };
  const t = M.t, tc = clamp(t, 0, 1), ts = clamp(t, -0.04, 1.03);
  const shape = calm ? tabP : { x: lerp(tabP.x, card.x, ts), y: lerp(tabP.y, card.y, ts), w: lerp(tabP.w, card.w, ts), h: lerp(tabP.h, card.h, ts) };
  const r = calm ? tab.h / 2 : lerp(tab.h / 2, 18, tc), loose = M.dragging;
  const edge = getComputedStyle(root).getPropertyValue("--edge").trim() === "1";
  const radius = rr => loose ? `${rr}px` : right ? `${rr}px 0 0 ${rr}px` : `0 ${rr}px ${rr}px 0`;
  const shadow = s => `0 ${lerp(2, 4, s)}px ${lerp(8, 18, s)}px rgba(0,0,0,${lerp(0.16, 0.22, s).toFixed(3)})`;
  const put = (el, b) => Object.assign(el.style, { left: b.x + "px", top: b.y + "px", width: b.w + "px", height: b.h + "px" });
  put(surf, shape);
  surf.style.borderRadius = radius(r);
  surf.style.setProperty("--shadow", shadow(calm ? 0 : tc));
  surf.style.boxShadow = edge ? "" : shadow(calm ? 0 : tc);
  surf.classList.toggle("edge", edge);
  surf.style.opacity = calm ? String(1 - tc) : "1";
  surf2.style.display = calm ? "block" : "none";
  if (calm) {
    put(surf2, card); surf2.style.borderRadius = radius(18); surf2.style.opacity = String(tc);
    surf2.classList.toggle("edge", edge); surf2.style.setProperty("--shadow", shadow(1)); surf2.style.boxShadow = edge ? "" : shadow(1);
  }
  // the card, seen only through the shape
  put(cardEl, card);
  cardEl.style.opacity = String(tc);
  const cl = calm ? card : shape;
  cardEl.style.clipPath = `inset(${Math.max(0, cl.y - card.y)}px ${Math.max(0, card.x + card.w - cl.x - cl.w)}px ${Math.max(0, card.y + card.h - cl.y - cl.h)}px ${Math.max(0, cl.x - card.x)}px round 18px)`;
  // the tab's face, and Simeon: on the tab shut, in the card's header open
  put(face, shape);
  face.style.opacity = String(1 - tc);
  const px = L.size(S("edgeSize")).pixel, sw = 26 * px, sh = 16 * px;
  Object.assign(sprite.style, { width: sw + "px", height: sh + "px" });
  const shut = { x: shape.x + shape.w / 2, y: shape.y + shape.h / 2 + (shows() === "ring" ? 1 : 0), s: shows() === "ring" ? 0.78 : 1 };
  const openAt = { x: card.x + 18 + sw * 1.5 / 2, y: card.y + 20 + sh * 1.5 / 2, s: 1.5 };
  const k = calm ? (tc > 0.5 ? 1 : 0) : t;
  const sx = lerp(shut.x, openAt.x, k), sy = lerp(shut.y, openAt.y, k), ss = lerp(shut.s, openAt.s, calm ? k : ts);
  const facingRight = k > 0.5 || !right;    // the frames face left
  Object.assign(sprite.style, { left: (sx - sw / 2) + "px", top: (sy - sh / 2) + "px", transform: `scale(${facingRight ? -ss : ss}, ${ss})`,
    opacity: simeonShows() ? "1" : String(tc) });
  // the tab's place for the pointer, while it's shut
  put(hit, tabP);
  hit.style.display = M.open ? "none" : "block";
  root.style.transformOrigin = right ? "100% 50%" : "0 50%";
  root.style.opacity = String(M.open || M.hover || M.dragging || M.peek || M.t > 0 ? 1 : S("edgeOpacity"));
}

// ---------- what's on the tab

function drawFace() {
  const s = M.today, date = M.date, sh = shows(), g = M.g; if (!g) return;
  const w = g.tab.w, h = g.tab.h, d = Math.min(w, h) - 10;
  let html = "";
  if (sh === "ring") {
    const p = s ? L.progress(s, date) : 0, rad = (d - 3) / 2, circ = 2 * Math.PI * rad;
    html = `<svg width="${d}" height="${d}" viewBox="0 0 ${d} ${d}" aria-hidden="true"><circle cx="${d / 2}" cy="${d / 2}" r="${rad}" fill="none" stroke="var(--track)" stroke-width="3"/>
      ${p > 0 ? `<circle cx="${d / 2}" cy="${d / 2}" r="${rad}" fill="none" stroke="var(--ring)" stroke-width="3" stroke-linecap="round" stroke-dasharray="${(circ * p).toFixed(2)} ${circ.toFixed(2)}"/>` : ""}</svg>`;
  } else if (sh === "left") {
    const n = s ? L.left(s, date) : 0;
    html = s && n === 0 ? `<svg class="tick" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m5 12.5 4.5 4.5L19 7.5"/></svg>`
      : number(s ? String(n) : "–", tr("to do", "kvar", "te doen"), h);
  } else if (sh === "exam") {
    const n = s ? L.examIn(s, date) : null;
    html = number(n == null ? "–" : String(n), n == null ? "" : n === 1 ? tr("day", "dag", "dag") : tr("days", "dagar", "dagen"), h);
  }
  if (S("edgeDot") && L.dot(s, date)) {
    // just under Simeon's feet, inside his ring when it's there: part of the tab, not hanging off it
    html += `<i class="dot" style="left:50%;top:calc(50% + ${sh === "ring" ? d / 2 - 7 : h * 0.3}px)"></i>`;
  }
  face.innerHTML = html;
  hit.title = tooltip();
  hit.setAttribute("aria-description", tooltip());
}
function number(n, caption, h) {
  return `<div class="num"><b style="font-size:${h * 0.32}px">${esc(n)}</b>${caption ? `<span style="font-size:${Math.max(8.5, h * 0.15)}px">${esc(caption)}</span>` : ""}</div>`;
}
function tooltip() {
  const s = M.today;
  if (!s) return tr("Open Simeon once, and today shows here", "Öppna Simeon en gång, så syns dagen här", "Open Simeon één keer, dan staat vandaag hier");
  const n = L.doneCount(s, M.date);
  if (n.of === 0) return tr("Every plan done", "Alla planer klara", "Alle plannen klaar");
  return tr(`${n.done} of ${n.of} done today`, `${n.done} av ${n.of} klara i dag`, `${n.done} van ${n.of} klaar vandaag`);
}

// ---------- the open card

function hello(name, hour) {
  const n = (name || "").trim();
  if (hour < 5 || hour >= 23) return n ? tr(`Up late, ${n}?`, `Uppe sent, ${n}?`, `Laat op, ${n}?`) : tr("Up late?", "Uppe sent?", "Laat op?");
  const g = hour < 12 ? tr("Good morning", "God morgon", "Goedemorgen") : hour < 18 ? tr("Good afternoon", "God eftermiddag", "Goedemiddag") : tr("Good evening", "God kväll", "Goedenavond");
  return n ? `${g}, ${n}!` : `${g}!`;
}
const unitName = u => u === "Block" ? tr("Block", "Block", "Blok") : u === "Week" ? tr("Week", "Vecka", "Week") : u === "Session" ? tr("Session", "Pass", "Sessie") : tr("Day", "Dag", "Dag");
function countdown(exam) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(exam || "")) return null;
  const n = Math.round((Date.UTC(+exam.slice(0, 4), +exam.slice(5, 7) - 1, +exam.slice(8, 10)) - Date.UTC(+M.date.slice(0, 4), +M.date.slice(5, 7) - 1, +M.date.slice(8, 10))) / 864e5);
  if (n < 0) return null;
  return n === 0 ? tr("Exam today", "Tentan i dag", "Tentamen vandaag") : n === 1 ? tr("Exam tomorrow", "Tentan i morgon", "Tentamen morgen") : tr(`${n} days to go`, `${n} dagar kvar`, `nog ${n} dagen`);
}
function planIconSvg(name) {
  const m = { book: "book", cap: "cap", coins: "coins", chart: "chart", trend: "chart", calc: "plus", flask: "bulb", atom: "sparkles",
    code: "back", globe: "globe", scales: "book", briefcase: "plans", building: "book", people: "people", heart: "heartfill",
    leaf: "leaf", bulb: "bulb", pencil: "book", music: "star", palette: "sparkles", star: "star" };
  return icon(m[name] || "book", 12);
}
const rowsNow = () => M.today ? L.plans(M.today, S("edgeOnlyLeft"), M.date) : [];

function drawCard() {
  const s = M.today, date = M.date, rows = rowsNow(), px = L.size(S("edgeSize")).pixel;
  let i = 0;
  const rise = () => `class="rise" style="--i:${i++}"`;
  // the header: Simeon's in it (drawn over it), the hello and the streak, and › to put it away
  let sub = "";
  if (S("edgeHello") && s) {
    const parts = [], st = L.streak(s.dates, date, s.rule), n = L.doneCount(s, date);
    if (st > 1) parts.push(tr(`${st} days in a row`, `${st} dagar i rad`, `${st} dagen op rij`));
    if (n.of > 0) parts.push(tr(`${n.done} of ${n.of} done today`, `${n.done} av ${n.of} klara i dag`, `${n.done} van ${n.of} klaar vandaag`));
    sub = parts.join(" · ");
  }
  const title = S("edgeHello") ? hello(M.st && M.st.name, new Date().getHours()) : "Simeon";
  let html = `<div class="head rise" style="--i:${i++}"><span class="room" style="width:${26 * px * 1.5}px"></span>
    <div class="words"><div class="t">${esc(title)}</div>${sub ? `<div class="s">${esc(sub)}</div>` : ""}</div>
    <button class="ib" data-act="close" title="${tr("Put it away", "Lägg undan", "Wegleggen")}" aria-label="${tr("Put it away", "Lägg undan", "Wegleggen")}">${icon(S("edgeSide") === "left" ? "chevleft" : "chevright", 13)}</button></div>`;
  const goal = s && s.goal;
  if (S("edgeGoal") && goal) {
    const total = Math.max(goal.goal, goal.done, 1), r = 17.5, c = 2 * Math.PI * r;
    let from = 0;
    const arcs = (goal.parts || []).map(p => {
      const a = Math.min(1, from / total), b = Math.min(1, (from + p.m) / total); from += p.m;
      return b > a ? `<circle cx="20" cy="20" r="${r}" fill="none" stroke="${esc(p.colour || "var(--ring)")}" stroke-width="5" stroke-dasharray="0 ${(c * a).toFixed(2)} ${(c * (b - a)).toFixed(2)} ${c.toFixed(2)}"/>` : "";
    }).join("");
    html += `<div class="goal" ${rise()}><svg width="40" height="40" viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="${r}" fill="none" stroke="var(--track)" stroke-width="5"/>${arcs}</svg>
      <div><div class="t">${goal.goal === 0 ? tr("A day off", "En ledig dag", "Een vrije dag") : tr(`${L.hm(goal.done)} of ${L.hm(goal.goal)}`, `${L.hm(goal.done)} av ${L.hm(goal.goal)}`, `${L.hm(goal.done)} van ${L.hm(goal.goal)}`)}</div>
      <div class="s">${tr("Your time today", "Din tid i dag", "Je tijd vandaag")}</div></div></div>`;
  }
  if (S("edgePlans")) {
    html += `<div class="list">`;
    if (!s) html += `<div class="note" ${rise()}>${tr("Open your study plans once, and today's work shows here.", "Öppna dina studieplaner en gång, så syns dagens arbete här.", "Open je studieplannen één keer, dan staat het werk van vandaag hier.")}</div>`;
    else if (!rows.length) html += `<div class="note" ${rise()}>${S("edgeOnlyLeft") ? tr("Nothing left for today.", "Inget kvar för i dag.", "Niets meer voor vandaag.") : tr("No plans yet.", "Inga planer än.", "Nog geen plannen.")}</div>`;
    for (const p of rows) {
      const d = L.day(s, p, date), done = L.doneToday(s, p, date), marked = date === s.date ? d.done : 0;
      const prog = done ? 1 : d.total > 0 ? marked / d.total : 0;
      const colour = /^#[0-9a-fA-F]{3,8}$/.test(p.colour || "") ? p.colour : "var(--fill)";
      const rt = p.finished ? tr("All done", "Allt klart", "Alles klaar") : done ? tr("Done", "Klar", "Klaar") : d.total > 0 ? `${marked}/${d.total}` : "";
      const cd = S("edgeCountdown") && countdown(p.exam);
      const line = p.finished ? tr("Every day done", "Alla dagar klara", "Alle dagen klaar") : `${unitName(p.unit)} ${d.day}${cd ? " · " + cd : ""}`;
      html += `<button class="row" ${rise()} data-plan="${esc(p.id)}" data-day="${esc(d.day)}" title="${tr("Open today's work", "Öppna dagens arbete", "Open het werk van vandaag")}">
        <span class="bub" style="background:${colour}">${done ? icon("check", 12) : planIconSvg(p.icon)}</span>
        <span class="mid"><span class="top"><span class="n">${esc(p.name)}</span><span class="r">${esc(rt)}</span></span>
        <span class="l" style="display:block">${esc(line)}</span>
        ${S("edgeBars") ? `<span class="bar" style="display:block"><i style="width:${(prog * 100).toFixed(1)}%;background:${colour}"></i></span>` : ""}</span></button>`;
    }
    html += `</div>`;
  } else html += `<div style="flex:1"></div>`;
  if (S("edgeButtons")) {
    const side = S("edgeSide") === "left";
    html += `<div class="btns" ${rise()}><button class="pill" data-act="page">${tr("Open Simeon", "Öppna Simeon", "Open Simeon")}</button>
      <button class="pill" data-act="ask">${tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon")}</button>
      <button class="pill more" data-act="menu" title="${tr("More", "Mer", "Meer")}" aria-label="${tr("More", "Mer", "Meer")}" aria-haspopup="menu" aria-expanded="${M.menu}">${icon("ellipsis", 16)}</button></div>
      ${M.menu ? `<div class="menu" role="menu">
        <button role="menuitem" data-act="main">${tr("Simeon's window", "Simeons fönster", "Het venster van Simeon")}</button>
        <button role="menuitem" data-act="settings">${tr("Settings for miniSimeon…", "Inställningar för miniSimeon…", "Instellingen voor miniSimeon…")}</button>
        <button role="menuitem" data-act="side">${side ? tr("Move to the right", "Flytta till höger", "Naar rechts") : tr("Move to the left", "Flytta till vänster", "Naar links")}</button>
        <button role="menuitem" data-act="hide">${tr("Hide miniSimeon", "Göm miniSimeon", "Verberg miniSimeon")}</button>
        <hr><button role="menuitem" data-act="quit">${tr("Quit Simeon", "Avsluta Simeon", "Stop Simeon")}</button></div>` : ""}`;
  }
  cardEl.innerHTML = html;
}

cardEl.addEventListener("click", async e => {
  const row = e.target.closest("[data-plan]");
  if (row) { native("open_study", { plan: row.dataset.plan, page: "day/" + row.dataset.day }).catch(() => {}); return close(false) }
  const b = e.target.closest("[data-act]"); if (!b) { if (M.menu) { M.menu = false; drawCard() } return }
  const act = b.dataset.act;
  if (act !== "menu" && M.menu) M.menu = false;
  switch (act) {
    case "close": close(true); break;
    case "page": native("open_study", {}).catch(() => {}); close(false); break;
    case "ask": {
      const rows = rowsNow(), first = (rows.find(p => !p.finished) || rows[0] || {}).id;
      native("open_study", first ? { plan: first, page: "board" } : {}).catch(() => {}); close(false); break;
    }
    case "menu": M.menu = !M.menu; drawCard(); if (M.menu) { const f = cardEl.querySelector(".menu button"); f && f.focus() } break;
    case "main": close(false); native("mini_main", { settings: false }); break;
    case "settings": close(false); native("mini_main", { settings: true }); break;
    case "side": close(true); await native("mini_set", { key: "edgeSide", value: S("edgeSide") === "left" ? "right" : "left" }); if (preview) onSettings(); break;
    case "hide": close(false); native("mini_main", { settings: false }); native("mini_set", { key: "edgeOn", value: false }); break;
    case "quit": native("mini_quit"); break;
  }
});

// ---------- open and shut

async function reload() {
  M.st = await native("mini_state").catch(() => M.st) || M.st || { settings: {} };
  M.set = M.st.settings || {};
  M.today = M.st.today && M.st.today.plans ? M.st.today : null;
  M.date = iso(new Date());
  LANG = M.st.lang || "en";
  applyLook();
}

async function open(byHover) {
  if (M.open || M.dragging || M.dropping) return;
  const seq = ++M.seq;
  M.open = true; M.byHover = !!byHover; M.menu = false;
  clearTimeout(M.hoverTimer);
  if (M.anim) M.anim.stop();
  await reload();
  if (seq !== M.seq) return;
  const rows = rowsNow().length;
  const h = L.cardHeight({ rows, goal: S("edgeGoal") && !!(M.today && M.today.goal), plans: S("edgePlans"), buttons: S("edgeButtons") });
  // with the buttons, room for ⋯'s menu, which opens inside the card (the window ends at the card)
  M.g = geometry(S("edgeButtons") ? Math.max(h, 214) : h);
  drawFace(); drawCard();
  await setWindow(L.windowAround(M.g, L.union(M.g.card, M.g.tab)));
  if (seq !== M.seq) return;
  native("mini_focus", { on: true, giveBack: false }).catch(() => {});
  requestAnimationFrame(() => cardEl.classList.add("on"));
  const v = M.anim ? M.anim.v : 0, f = x => { M.t = x; layout() };
  M.anim = still() ? ease(M.t, 1, 0.18, f) : S("edgeMotion") === "smooth" ? spring(M.t, 1, v, 0.4, 1, f) : spring(M.t, 1, v, 0.46, 0.78, f);
}

/** `giveBack`: the keyboard back to the app you were in (not when a click in another app shut it: that app has it). */
function close(giveBack) {
  if (!M.open) return;
  const seq = ++M.seq;
  M.open = false; M.menu = false;
  clearTimeout(M.hoverTimer);
  cardEl.classList.remove("on");
  if (M.anim) M.anim.stop();
  layout();
  const f = x => { M.t = x; layout() };
  const done = async () => {
    if (seq !== M.seq || M.open) return;
    M.g = geometry();
    await setWindow(L.windowAround(M.g, M.g.tab));
    native("mini_focus", { on: false, giveBack: !!giveBack }).catch(() => {});
  };
  M.anim = still() ? ease(M.t, 0, 0.15, f, done) : spring(M.t, 0, M.anim ? M.anim.v : 0, 0.32, 0.95, f, done);
}

addEventListener("keydown", e => { if (e.key === "Escape") { if (M.menu) { M.menu = false; drawCard() } else close(true) } });
// a click in another app takes the keyboard from it: that's a click elsewhere
addEventListener("blur", () => { if (M.open && M.t > 0.2) close(false) });
if (preview) document.addEventListener("pointerdown", e => { if (M.open && !winEl.contains(e.target) || M.open && e.target === document.body) close(false) });

// ---------- the pointer

function pushTo(v, response, damping) {
  if (M.pushAnim) M.pushAnim.stop();
  const f = x => { M.push = x; layout() };
  M.pushAnim = still() ? ease(M.push, v, 0.15, f) : spring(M.push, v, M.pushAnim ? M.pushAnim.v : 0, response || 0.3, damping || 0.8, f);
}

hit.addEventListener("pointerenter", () => {
  M.hover = true; if (M.dragging) return;
  if (!M.peek) pushTo(4);
  layout();
  if (S("edgeHover") && !M.open) { clearTimeout(M.hoverTimer); M.hoverTimer = setTimeout(() => { if (M.hover && !M.open) open(true) }, 350) }
});
hit.addEventListener("pointerleave", () => {
  M.hover = false; clearTimeout(M.hoverTimer);
  if (!M.peek && !M.dragging) pushTo(0);
  layout();
});
// the pointer leaving a card the pointer opened: it goes, unless the pointer comes back
cardEl.addEventListener("pointerenter", () => { if (M.byHover) clearTimeout(M.hoverTimer) });
cardEl.addEventListener("pointerleave", () => { if (M.byHover && M.open) { clearTimeout(M.hoverTimer); M.hoverTimer = setTimeout(() => close(true), 600) } });

// a press: a click opens it; moved more than a few points, it's a drag, and the tab follows
hit.addEventListener("pointerdown", e => {
  if (e.button !== 0 || M.open) return;
  hit.setPointerCapture(e.pointerId);
  M.down = { x: e.screenX, y: e.screenY };
  root.classList.add("pressed");
});
let dragSend = null, dragBusy = false;
async function sendDrag() {
  if (dragBusy) return;
  dragBusy = true;
  while (dragSend) { const d = dragSend; dragSend = null; await native("mini_drag", d).catch(() => {}) }
  dragBusy = false;
}
hit.addEventListener("pointermove", e => {
  if (!M.down) return;
  const dx = e.screenX - M.down.x, dy = e.screenY - M.down.y;
  if (!M.dragging) {
    if (Math.hypot(dx, dy) < 4) return;
    M.dragging = true; clearTimeout(M.hoverTimer); root.classList.remove("pressed");
    pushTo(0); layout();
  }
  dragSend = { dx, dy }; sendDrag();
});
hit.addEventListener("pointerup", async () => {
  if (!M.down) return;
  M.down = null; root.classList.remove("pressed");
  if (!M.dragging) return open(false);
  M.dropping = true;
  while (dragBusy) await new Promise(r => setTimeout(r, 10));
  const tab = L.local(M.g.tab, M.win);
  try {
    const r = await native("mini_drop", { tx: tab.x + tab.w / 2, ty: tab.y + tab.h / 2 });
    const snap = L.snap({ x: r.x, y: r.y }, { x: 0, y: 0, w: r.w, h: r.h });
    M.set = Object.assign({}, M.set, { edgeSide: snap.right ? "right" : "left", edgePlace: snap.place, edgeScreen: r.name });
    M.scr = { name: r.name, w: r.w, h: r.h };
    await native("mini_set", { key: "edgeScreen", value: r.name });
    await native("mini_set", { key: "edgePlace", value: snap.place });
    await native("mini_set", { key: "edgeSide", value: M.set.edgeSide });
    M.dragging = false;
    M.g = geometry();
    const to = L.windowAround(M.g, M.g.tab), from = { x: r.wx, y: r.wy };
    M.win = Object.assign({}, to, from);
    drawFace(); layout();
    // to the edge: the window glides there, the shape already squared against it
    const t0 = performance.now(), secs = still() ? 0.12 : 0.3;
    for (;;) {
      const p = Math.min(1, (performance.now() - t0) / (secs * 1000)), e2 = 1 - Math.pow(1 - p, 3);
      const w = { x: lerp(from.x, to.x, e2), y: lerp(from.y, to.y, e2), w: to.w, h: to.h };
      await native("mini_frame", w).catch(() => {});
      M.win = w;
      if (p >= 1) break;
      await nextFrame();
    }
  } catch (err) { console.log(err); M.dragging = false }
  M.dropping = false;
  await placeShut();
});
hit.addEventListener("pointercancel", () => { M.down = null; root.classList.remove("pressed") });
hit.addEventListener("keydown", e => { if (e.key === "Enter" || e.key === " ") open(false) });

// ---------- the afternoon's peek, and the blink

function peek() {
  if (M.open || M.peek) return;
  M.peek = true; layout();
  pushTo(10, 0.4, 0.6);
  let n = 0;
  clearInterval(M.peekTimer);
  M.peekTimer = setInterval(() => {
    n++; M.run = n; drawSprite(spriteFrame());
    if (n >= 40) { clearInterval(M.peekTimer); M.peek = false; drawSprite(spriteFrame()); pushTo(M.hover ? 4 : 0, 0.45, 0.9); layout() }
  }, 100);
}
setInterval(() => {
  if (M.peek) return;
  M.blink = true; drawSprite(spriteFrame());
  setTimeout(() => { M.blink = false; drawSprite(spriteFrame()) }, 160);
}, 4500);

async function checkNudge() {
  if (!S("edgeNudge") || M.open || M.peek) return;
  if (!L.nudgeDue(M.today, M.date, new Date().getHours(), M.set.edgeNudged || null)) return;
  M.set.edgeNudged = M.date;
  await native("mini_set", { key: "edgeNudged", value: M.date }).catch(() => {});
  peek();
}

// ---------- the core says

async function onSettings() {
  await reload();
  if (M.open) { drawCard(); drawFace(); layout() }
  else if (!M.dragging && !M.dropping) await placeShut();
}
simeon.on("mini-settings", onSettings);
simeon.on("prefs", async () => { await reload(); drawFace(); layout() });
simeon.on("today", async () => { await reload(); drawFace(); if (M.open) drawCard(); layout() });
simeon.on("mini-peek", peek);
simeon.on("mini-open", () => open(false));
simeon.on("mini-away", a => root.classList.toggle("away", !!(a && a.away)));
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { applyLook(); layout() });
// a new day, the afternoon's peek, and the screen changing under it (a monitor plugged in, the taskbar moved)
setInterval(async () => {
  const before = JSON.stringify(M.scr);
  await reload(); drawFace(); if (M.open) drawCard();
  if (!M.open && !M.dragging && !M.dropping) {
    const now = await native("mini_screen").catch(() => null);
    if (now && JSON.stringify(now) !== before) await placeShut(); else layout();
  }
  checkNudge();
}, 60000);
addEventListener("resize", () => { if (preview && !M.open && !M.dragging && !M.dropping) placeShut() });

(async () => {
  await reload();
  drawSprite("idleA");
  await placeShut();
  checkNudge();
  if (preview && Q.get("open") === "1") setTimeout(() => open(false), 300);
})();
