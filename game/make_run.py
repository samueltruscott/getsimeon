"""Simeon runs: the Chrome dino game, with Simeon jumping exams, Canvas and the rest.

    python3 game/make_run.py      # → game/run.html

One self-contained page, like the rest of the site. The Mac app carries a copy and shows it while a
plan is built or updated (?app=1: no heading or caption, the app's own colours, no focus taken, and it
tells the app whether a run is on, so the plan being ready doesn't cut a run short). It's on glass, like
the study page: on the website the game sits in a glass card over the backdrop; in the Mac app, &glass=1
(Look.glass) draws nothing behind the game, so the app's own glass card shows through. Windows, with no
glass, sends neither and gets the card's solid colour as before. Simeon is drawn from the same sources
as everywhere else (src/simeon_run.json for his run, src/simeon_frames.json for standing),
so redraw him once and he changes here too.
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "run.html"

TEMPLATE = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Simeon runs</title>
<meta name="description" content="Simeon jumps over exams, Canvas and the rest. Space to jump.">
<meta property="og:title" content="Simeon runs">
<meta property="og:description" content="Simeon jumps over exams, Canvas and the rest. Space to jump.">
<meta property="og:image" content="https://getsimeon.com/game/poster/simeon-runs.jpg">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/site/icon-192.png">
<style>
@font-face{font-family:"Jost";src:url(../site/fonts/jost.woff2) format("woff2");font-weight:400 700;font-display:swap}
:root{
  --ui:"Futura","Century Gothic","CenturyGothic","Avant Garde","URW Gothic","Jost","Questrial",Avenir,"Avenir Next",-apple-system,BlinkMacSystemFont,sans-serif;
  --mono:ui-monospace,"SF Mono",Menlo,monospace;
  --bg:#262624;--ink:#FAF9F5;--muted:#B0ADA4;--line:#3D3D3A;--accent:#D97757;
}
@media (prefers-color-scheme: light){:root{--bg:#FAF9F5;--ink:#1F1E1D;--muted:#6B675F;--line:#E6E2D8;--accent:#C96442}}
*{box-sizing:border-box}
html,body{margin:0;height:100%}
body{background:var(--bg);color:var(--ink);font:400 15px/1.55 var(--ui);
  display:flex;flex-direction:column;align-items:center;justify-content:center;
  padding:24px 16px;-webkit-tap-highlight-color:transparent;user-select:none;-webkit-user-select:none}
main{width:100%;max-width:800px}
h1{font-weight:500;font-size:15px;letter-spacing:-.01em;margin:0 0 10px;color:var(--muted)}
h1 a{color:inherit;text-decoration:none}
h1 a:hover{color:var(--ink)}
canvas{display:block;width:100%;touch-action:manipulation;cursor:pointer;outline:none}
p{margin:14px 0 0;color:var(--muted);font-size:13px}
p b{font-weight:500;color:var(--ink)}
/* on glass, like the study page (build_app.py, "On glass"): the backdrop, the accent glowing from the top left and
   gold from the bottom right, and the game in a card that's a tint of that glass with a lit top edge. render() sets
   the card's tint as the game goes from day to night, so it follows the page's colours. */
@media screen{
body.glass{
  --g-card:rgba(255,255,255,.065); --g-edge:inset 0 1px 0 rgba(255,255,255,.12); --g-drop:0 10px 30px rgba(0,0,0,.2);
  --far:max(100vw,100vh);
  background:radial-gradient(circle calc(var(--far) * .85) at 8% 2%,var(--glow-a),var(--glow-a2) 50%,transparent),
    radial-gradient(circle calc(var(--far) * .7) at 100% 95%,var(--glow-b),transparent),
    radial-gradient(circle calc(var(--far) * .45) at 25% 105%,var(--glow-a3),transparent),var(--bg);
  background-attachment:fixed}
body.glass .stage{background:var(--g-card);border-radius:22px;padding:14px;box-shadow:var(--g-edge),var(--g-drop)}
body.glass h1,body.glass p{padding:0 6px}
}
body.app{padding:0;background:transparent;display:block}
body.app h1,body.app p{display:none}
body.app main{max-width:none}
body.app .stage{background:none;border-radius:0;padding:0;box-shadow:none}
</style>
</head>
<body>
<main>
  <h1><a href="https://getsimeon.com">Simeon</a></h1>
  <div class="stage"><canvas id="cv" tabindex="0" aria-label="Simeon runs: a game"></canvas></div>
  <p id="cap"></p>
</main>
<script>
"use strict";
const RUN = /*RUN*/, STILL = /*STILL*/;

/* ---------- words ---------- */
const Q = new URLSearchParams(location.search);
const LANG = (Q.get("lang") || navigator.language || "en").slice(0, 2);
const APP = Q.has("app");             // inside the Mac app, while a plan is built
if (APP) document.body.classList.add("app");
// on glass: the website always (in a glass card of its own), the Mac app when it's on glass (its card is the glass)
const GLASS = !APP || Q.get("glass") === "1";
if (GLASS) document.body.classList.add("glass");
const tr = (en, sv, nl) => LANG === "sv" ? sv : LANG === "nl" ? nl : en;
const TOUCH = matchMedia("(pointer: coarse)").matches;
document.documentElement.lang = ["sv", "nl"].includes(LANG) ? LANG : "en";
document.title = tr("Simeon runs", "Simeon springer", "Simeon rent");
document.getElementById("cv").setAttribute("aria-label", tr("Simeon runs: a game", "Simeon springer: ett spel", "Simeon rent: een spel"));
document.getElementById("cap").innerHTML = TOUCH
  ? tr("Jump over exams, Canvas and the rest. <b>Tap</b> to jump, hold to jump higher.",
       "Hoppa över tentor, Canvas och resten. <b>Tryck</b> för att hoppa, håll för att hoppa högre.",
       "Spring over tentamens, Canvas en de rest. <b>Tik</b> om te springen, houd vast om hoger te springen.")
  : tr("Jump over exams, Canvas and the rest. <b>Space</b> or <b>↑</b> to jump, <b>↓</b> to drop.",
       "Hoppa över tentor, Canvas och resten. <b>Mellanslag</b> eller <b>↑</b> för att hoppa, <b>↓</b> för att landa.",
       "Spring over tentamens, Canvas en de rest. <b>Spatie</b> of <b>↑</b> om te springen, <b>↓</b> om te landen.");

/* ---------- colours: the product's two palettes ---------- */
const DARK  = {bg:"#262624", ink:"#FAF9F5", muted:"#B0ADA4", line:"#3D3D3A", line2:"#4D4D49", red:"#E0857A", accent:"#D97757"};
const LIGHT = {bg:"#FAF9F5", ink:"#1F1E1D", muted:"#6B675F", line:"#E6E2D8", line2:"#D3CEC2", red:"#A8422F", accent:"#C96442"};
const FUR = {B:"#af5e2d", D:"#8c4317", L:"#d6af97", M:"#d1a488", E:"#363636", K:"#000000"};
const BASE_LIGHT = Q.get("theme") ? Q.get("theme") === "light" : matchMedia("(prefers-color-scheme: light)").matches;
// the app's card colour, so the game sits on the card rather than in a box of its own
if (APP && /^[0-9a-f]{6}$/i.test(Q.get("bg") || "")) (BASE_LIGHT ? LIGHT : DARK).bg = "#" + Q.get("bg");
const hex = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16));
const mix = (a, b, t) => "rgb(" + hex(a).map((v, i) => Math.round(v + (hex(b)[i] - v) * t)).join(",") + ")";
const GLOW = {dark: [.34, .12, .10, .16], light: [.22, .08, .07, .16]};   // the backdrop's glows, as on the study page
const rgba = (c, a) => "rgba(" + hex(c).join(",") + "," + a + ")";
let night = 0, nightTo = 0;           // 0 = the base theme, 1 = the other one (every 700, like Chrome's night)
const STEPS = 8;
function pal() {
  const q = Math.round(night * STEPS) / STEPS, [a, b] = BASE_LIGHT ? [LIGHT, DARK] : [DARK, LIGHT], o = {q};
  for (const k in a) o[k] = mix(a[k], b[k], q);
  o.lit = BASE_LIGHT ? 1 - q : q;     // how light it is now: 1 in the light theme, 0 in the dark
  // on glass the hairlines are translucent, as the study page's are: a solid grey made for one colour behind it
  // all but vanishes on glass that's lighter or darker than that
  if (GLASS) { const ink = a => o.ink.replace("rgb(", "rgba(").replace(")", "," + a + ")"); o.line = ink(.13); o.line2 = ink(.26); }
  return o;
}

/* ---------- sprites ---------- */
const S = 3;                          // every sprite pixel is 3 × 3, whole numbers only
function sprite(rows) {
  const w = Math.max(...rows.map(r => r.length)), h = rows.length;
  rows = rows.map(r => r.padEnd(w, "."));
  const cells = [];
  rows.forEach((r, j) => [...r].forEach((c, i) => { if (c !== ".") cells.push([i, j]); }));
  return {rows, w, h, cells, cache: {}};
}
const mirror = rows => rows.map(r => [...r].reverse().join(""));
const padStill = f => mirror([...Array(RUN.oy)].map(() => "".padEnd(RUN.w, "."))
  .concat(f.map(r => ".".repeat(RUN.ox) + r.padEnd(RUN.w - RUN.ox, "."))));
const SIM_RUN = RUN.frames.map(f => sprite(mirror(f)));
// what can catch him is his body, head and legs, never his tail: brushing a clock with the tip of it
// would leave you unsure whether that one was to jump or to run under. (In his own frames the tail
// is the fur, B, from column 17 back; the legs and belly there still count.)
const TAIL_COL = 17;
SIM_RUN.forEach((s, n) => { s.hit = sprite(mirror(RUN.frames[n].map(r => [...r].map((c, i) => i >= TAIL_COL && c === "B" ? "." : c).join("")))).cells; });
const SIM_IDLE = [sprite(padStill(STILL.idleA)), sprite(padStill(STILL.idleB))];
function draw(ctx, sp, x, y, p) {
  const key = p.q;
  let c = sp.cache[key];
  if (!c) {
    c = sp.cache[key] = document.createElement("canvas");
    c.width = sp.w; c.height = sp.h;
    const g = c.getContext("2d");
    sp.rows.forEach((r, j) => [...r].forEach((ch, i) => {
      // on glass a cut-out is a hole: the glass shows through it, as it does round the game
      const col = FUR[ch] || {P: p.muted, I: GLASS ? null : p.bg, R: p.red, A: p.accent}[ch];
      if (col) { g.fillStyle = col; g.fillRect(i, j, 1, 1); }
    }));
  }
  ctx.drawImage(c, Math.round(x), Math.round(y), sp.w * S, sp.h * S);
}

// P: the obstacle's grey, I: cut out of it, R: red
const EXAM = [
  "PPPPPPPP...",
  "PPPPPPPPI..",
  "PPPPPPPPII.",
  "PIIIIPPPPPP",
  "PPPPPPPPPPP",
  "PIIIIIIIIPP",
  "PPPPPPPPPPP",
  "PIIIIIIIPPP",
  "PPPPPPPPPPP",
  "PIIIIIIIIPP",
  "PPPPPPPPPPP",
  "PIIIIIPPRRP",
  "PPPPPPPRPPR",
  "PPPPPPPRPPR",
  "PPPPPPPPRRP",
];
const LAPTOP = [
  ".PPPPPPPPPPP.RR",
  ".PIIIIIIIIIP.RR",
  ".PIPPPPIIIIP...",
  ".PIIIIIIIIIP...",
  ".PIPPPPPPIIP...",
  ".PIIIIIIIIIP...",
  ".PIPPPPPIIIP...",
  ".PIIIIIIIIIP...",
  ".PPPPPPPPPPP...",
  "PPPPPPPPPPPPP..",
  ".PPPPPPPPPPP...",
];
function books(list) {                // [offset, width, tab?] from the top down
  const out = [];
  for (const [o, w, tab] of list) {
    out.push(" ".repeat(o) + "P".repeat(w) + (tab ? "R" : ""));
    out.push(" ".repeat(o) + "P" + "I".repeat(w - 2) + "P");
    out.push(" ".repeat(o) + "P".repeat(w));
  }
  return out.map(r => r.replace(/ /g, "."));
}
const READINGS = books([[2, 10, 1], [1, 12], [3, 9], [0, 13], [1, 12], [0, 14]]);
const WEEK = EXAM.map(r => r + "." + r);
const CLOCK = [
  "PP.....PP",
  "P.PPPPP.P",
  ".PIIRIIP.",
  "PIIIRIIIP",
  "PIIIRIIIP",
  "PIIIRRRIP",
  "PIIIIIIIP",
  ".PIIIIIP.",
  "..PPPPP..",
  ".P.....P.",
];
const wing = (up, right) => CLOCK.map((r, j) => {
  let w = "...";
  if (up && j === 2) w = "PPP"; if (up && j === 3) w = right ? "PP." : ".PP";
  if (!up && j === 5) w = right ? "PP." : ".PP"; if (!up && j === 6) w = "PPP";
  return w;
});
const clockFrame = up => CLOCK.map((r, j) => wing(up, false)[j] + r + wing(up, true)[j]);
const CHAT = [
  ".PPPPPPPPPPPP..RR",
  "PPPPPPPPPPPPPP.RR",
  "PPPIIPIIPIIPPP",
  "PPPIIPIIPIIPPP",
  "PPPPPPPPPPPPPP",
  ".PPPPPPPPPPPP.",
  "...PPP",
  "..PP",
];

const KINDS = {
  exam:     {frames: [sprite(EXAM)], label: tr("Exam", "Tenta", "Tentamen"),
             caught: tr("The exam came early.", "Tentan kom tidigt.", "Het tentamen kwam te vroeg.")},
  canvas:   {frames: [sprite(LAPTOP)], label: "Canvas",
             caught: tr("Canvas posted another announcement.", "Canvas lade upp ett meddelande till.", "Canvas plaatste nog een aankondiging.")},
  readings: {frames: [sprite(READINGS)], label: tr("Readings", "Kurslitteratur", "Literatuur"),
             caught: tr("Forty readings. He tripped on one.", "Fyrtio texter. Han snubblade på en.", "Veertig artikelen. Hij struikelde over één."), from: 60},
  week:     {frames: [sprite(WEEK)], label: tr("Exam week", "Tentavecka", "Tentamenweek"),
             caught: tr("Two exams in one week.", "Två tentor på en vecka.", "Twee tentamens in één week."), from: 200},
  deadline: {frames: [sprite(clockFrame(true)), sprite(clockFrame(false))], fly: true, label: "Deadline",
             caught: tr("The deadline caught up with him.", "Deadlinen hann ikapp honom.", "De deadline haalde hem in."), from: 300},
  chat:     {frames: [sprite(CHAT)], fly: true, bob: true, label: tr("Group chat", "Gruppchatt", "Groepschat"),
             caught: tr("The group chat. 214 unread.", "Gruppchatten. 214 olästa.", "De groepschat. 214 ongelezen."), from: 450},
};
const FORMULAS = ["∫ f(x) dx", "Σ xᵢ", "p < 0.05", "E = mc²", "dy/dx", "√2", "π r²", "NPV", "x̄ ± 1.96σ", "lim x→0", "ΔG < 0", "a² + b²"];

/* ---------- the canvas ---------- */
const cv = document.getElementById("cv"), ctx = cv.getContext("2d");
let W = 800;
const H = 230, GROUND = 190;
function fit() {
  const css = cv.parentElement.clientWidth;
  W = APP ? 640 : css < 600 ? 520 : 800;   // the app sizes its view to 640 × 230
  const k = css / W * (devicePixelRatio || 1);
  cv.width = Math.round(W * k); cv.height = Math.round(H * k);
  cv.style.height = css * H / W + "px";
  ctx.setTransform(k, 0, 0, k, 0, 0);
  ctx.imageSmoothingEnabled = false;
}
addEventListener("resize", fit); fit();

/* ---------- the game ---------- */
const GRAV = 2600, JUMP = 760, CUT = 320, X0 = 34, SIM_H = RUN.h * S;
let gap = 0, mode = "ready", t0 = 0, last = 0, speed, score, best = 0, obs, clouds, bumps, sim, hitBy, overAt = 0, flashUntil = 0, nextMilestone;
try { best = +localStorage.getItem("simeon_run_best") || 0; } catch (e) {}

function reset() {
  speed = 360; score = 0; obs = []; gap = 200; hitBy = null; nextMilestone = 100; night = nightTo = 0;
  sim = {y: GROUND - SIM_H + 2, vy: 0, ground: true, held: false};
  clouds = [...Array(4)].map((_, i) => cloud(80 + i * 220));
  bumps = [...Array(26)].map(() => ({x: Math.random() * 900, y: GROUND + 4 + Math.random() * 10, w: 1 + Math.floor(Math.random() * 3) * 2}));
}
function cloud(x) {
  return {x, y: 22 + Math.random() * 70, s: FORMULAS[Math.floor(Math.random() * FORMULAS.length)]};
}
reset();

// the app is told whether a run is on: the plan being ready then waits for the run to end. A paused run isn't one: looking
// away pauses it, and a plan that finished meanwhile shows its report (the run waits where it was, nothing is cut short)
let told = null;
function tell() {
  const playing = mode === "run";
  if (playing === told) return;
  told = playing;
  try { window.webkit.messageHandlers.simeon.postMessage({playing}); } catch (e) {}
}
// looking away pauses a run: coming back to a run that went on without you is no fun
let pausedAt = 0;
function pause() { if (mode === "run") { mode = "paused"; pausedAt = performance.now(); sim.held = false; } }
addEventListener("blur", pause);
document.addEventListener("visibilitychange", () => { if (document.hidden) pause(); });

function press() {
  if (mode === "paused") { mode = "run"; last = 0; return; }
  if (mode === "ready") { mode = "run"; t0 = performance.now(); }
  else if (mode === "over") { if (performance.now() - overAt < 450) return; reset(); mode = "run"; return; }
  if (mode === "run" && sim.ground) { sim.vy = -JUMP; sim.ground = false; }
  sim.held = true;
}
function release() { sim.held = false; if (sim.vy < -CUT) sim.vy = -CUT; }
function drop() { if (mode === "run" && !sim.ground) sim.vy = Math.max(sim.vy, 900); }

addEventListener("keydown", e => {
  if (e.code === "Space" || e.code === "ArrowUp" || e.code === "KeyW") { e.preventDefault(); if (!e.repeat) press(); }
  if (e.code === "ArrowDown" || e.code === "KeyS") { e.preventDefault(); drop(); }
});
addEventListener("keyup", e => { if (e.code === "Space" || e.code === "ArrowUp" || e.code === "KeyW") release(); });
addEventListener("pointerdown", e => { if (e.target.closest("a")) return; e.preventDefault(); press(); });
addEventListener("pointerup", release);

function spawn(now) {
  const ok = Object.entries(KINDS).filter(([, k]) => score >= (k.from || 0));
  // the ground ones come up more often than the flying ones
  const pool = ok.flatMap(([n, k]) => Array(k.fly ? 1 : 3).fill(n));
  const name = pool[Math.floor(Math.random() * pool.length)], k = KINDS[name], f = k.frames[0];
  const h = f.h * S;
  let y = GROUND - h + 1;
  // low enough that he must jump, or high enough to clear all of him, tail too: never in between
  if (k.fly) y = GROUND - h - [22, 22, 58, 74][Math.floor(Math.random() * 4)];
  obs.push({name, k, x: W + 10, y, y0: y, w: f.w * S, h, born: now});   // the frame's own time: performance.now() is ahead of it, and a negative age has no frame
}

function hits(spr, sx, sy, o, of) {
  if (sx + spr.w * S < o.x || o.x + o.w < sx || sy + spr.h * S < o.y || o.y + o.h < sy) return false;
  for (const [i, j] of spr.hit || spr.cells) {
    const rx = sx + i * S + 1, ry = sy + j * S + 1, r2 = rx + S - 2, b2 = ry + S - 2;
    const c0 = Math.floor((rx - o.x) / S), c1 = Math.floor((r2 - o.x) / S);
    const w0 = Math.floor((ry - o.y) / S), w1 = Math.floor((b2 - o.y) / S);
    for (let c = c0; c <= c1; c++) for (let w = w0; w <= w1; w++)
      if (w >= 0 && w < of.h && c >= 0 && c < of.w && of.rows[w][c] !== ".") return true;
  }
  return false;
}

function simFrame(now) {
  if (mode === "ready") return SIM_IDLE[Math.floor(now / 170) % 26 === 0 ? 1 : 0];
  if (!sim.ground) return SIM_RUN[0];
  const ms = Math.max(55, RUN.ms * 360 / speed);
  // a frame's time can be a moment before the press that set t0: never a negative frame
  return SIM_RUN[Math.floor(Math.max(0, now - t0) / ms) % SIM_RUN.length];
}

function obsFrame(o, now) {
  const fr = o.k.frames;
  return fr[Math.floor((now - o.born) / 220) % fr.length];
}

function step(dt, now) {
  speed = Math.min(820, speed + 9 * dt);
  score += speed * dt / 40;
  if (score >= nextMilestone) { flashUntil = now + 900; nextMilestone += 100; }
  const wantNight = Math.floor(score / 700) % 2;
  if (wantNight !== nightTo) nightTo = wantNight;

  // Simeon
  if (!sim.ground) {
    sim.vy += GRAV * dt;
    sim.y += sim.vy * dt;
    const floor = GROUND - SIM_H + 2;
    if (sim.y >= floor) { sim.y = floor; sim.vy = 0; sim.ground = true; }
  }

  // the world
  for (const c of clouds) { c.x -= speed * 0.12 * dt; if (c.x < -140) Object.assign(c, cloud(Math.max(W, ...clouds.map(d => d.x)) + 200 + Math.random() * 160)); }
  for (const b of bumps) { b.x -= speed * dt; if (b.x < -10) { b.x = W + Math.random() * 60; } }
  for (const o of obs) {
    o.x -= (speed + (o.k.fly ? 40 : 0)) * dt;
    if (o.k.bob) o.y = o.y0 + Math.round(Math.sin((now - o.born) / 180) * 2) * S;
  }
  obs = obs.filter(o => o.x + o.w > -20);
  gap -= speed * dt;
  if (gap <= 0) { spawn(now); const o = obs[obs.length - 1]; gap = o.w + speed * (0.62 + Math.random() * 0.8) + 60; }

  // caught?
  const sf = simFrame(now);
  for (const o of obs) if (hits(sf, X0, sim.y, o, obsFrame(o, now))) {
    hitBy = o; mode = "over"; overAt = now;
    if (Math.floor(score) > best) { best = Math.floor(score); try { localStorage.setItem("simeon_run_best", best); } catch (e) {} }
    break;
  }
}

let shownQ = null;
const pad5 = n => String(Math.floor(n)).padStart(5, "0");
function render(now) {
  const p = pal();
  if (p.q !== shownQ) {               // the page around the game follows its colours
    shownQ = p.q;
    const root = document.documentElement.style;
    for (const k of ["bg", "ink", "muted", "line"]) root.setProperty("--" + k, p[k]);
    if (GLASS && !APP) {               // the glass card and the glow follow day and night too
      const L = p.lit, g = GLOW.dark.map((d, i) => d + (GLOW.light[i] - d) * L), acc = BASE_LIGHT ? LIGHT.accent : DARK.accent;
      root.setProperty("--g-card", "rgba(255,255,255," + (.065 + (.6 - .065) * L).toFixed(3) + ")");
      root.setProperty("--g-edge", "inset 0 1px 0 rgba(255,255,255," + (.12 + (.95 - .12) * L).toFixed(3) + ")");
      root.setProperty("--g-drop", "0 10px 30px rgba(" + (L > .5 ? "70,45,20,.08" : "0,0,0,.2") + ")");
      ["--glow-a", "--glow-a2", "--glow-a3"].forEach((k, i) => root.setProperty(k, rgba(acc, g[i].toFixed(3))));
      root.setProperty("--glow-b", rgba(BASE_LIGHT ? "#8A6220" : "#D9A55E", g[3].toFixed(3)));
    }
  }
  if (!GLASS) { ctx.fillStyle = p.bg; ctx.fillRect(0, 0, W, H); }
  else {
    ctx.clearRect(0, 0, W, H);        // nothing behind the game: the glass card shows through
    // in the app the card stays the app's colour, so night is a tint over it, deep enough for night's words to read
    if (APP && p.q > 0) {
      ctx.fillStyle = p.bg; ctx.globalAlpha = p.q * .9;
      ctx.beginPath(); ctx.roundRect ? ctx.roundRect(0, 0, W, H, 14) : ctx.rect(0, 0, W, H); ctx.fill();
      ctx.globalAlpha = 1;
    }
  }

  // formulas for clouds
  ctx.fillStyle = p.line2; ctx.textBaseline = "alphabetic"; ctx.textAlign = "left";
  ctx.font = "italic 15px 'Latin Modern Math','STIX Two Math','Cambria Math',Palatino,Georgia,serif";
  for (const c of clouds) ctx.fillText(c.s, Math.round(c.x), Math.round(c.y));

  // the ground
  ctx.fillStyle = p.line2; ctx.fillRect(0, GROUND, W, 1);
  ctx.fillStyle = p.line;
  for (const b of bumps) ctx.fillRect(Math.round(b.x), Math.round(b.y), b.w, 1);

  // what's in the way
  ctx.font = "11px " + getComputedStyle(document.body).getPropertyValue("--mono");
  ctx.textAlign = "center";
  for (const o of obs) {
    draw(ctx, obsFrame(o, now), o.x, o.y, p);
    ctx.fillStyle = p.muted;
    if (o.k.fly) ctx.fillText(o.k.label, Math.round(o.x + o.w / 2), Math.round(o.y - 6));
    else ctx.fillText(o.k.label, Math.round(o.x + o.w / 2), GROUND + 24);
  }

  // Simeon
  draw(ctx, simFrame(mode === "over" ? overAt : mode === "paused" ? pausedAt : now), X0, sim.y, p);

  // the score
  ctx.textAlign = "right"; ctx.font = "13px " + getComputedStyle(document.body).getPropertyValue("--mono");
  const showScore = now > flashUntil || Math.floor((flashUntil - now) / 150) % 2 === 0;
  ctx.fillStyle = p.ink;
  if (mode !== "ready" && showScore) ctx.fillText(pad5(score), W - 16, 26);
  if (best) { ctx.fillStyle = p.muted; ctx.fillText("HI " + pad5(best), mode === "ready" ? W - 16 : W - 76, 26); }

  // words
  const ui = getComputedStyle(document.body).getPropertyValue("--ui");
  ctx.textAlign = "center";
  if (mode === "ready") {
    ctx.fillStyle = p.ink; ctx.font = "500 20px " + ui;
    ctx.fillText(tr("Simeon runs", "Simeon springer", "Simeon rent"), W / 2, 92);
    ctx.fillStyle = p.muted; ctx.font = "14px " + ui;
    ctx.fillText(TOUCH ? tr("Tap to start", "Tryck för att börja", "Tik om te beginnen")
                 : APP ? tr("Click to play, then space to jump", "Klicka för att spela, sedan mellanslag för att hoppa", "Klik om te spelen, dan spatie om te springen")
                       : tr("Press space to start", "Tryck på mellanslag för att börja", "Druk op spatie om te beginnen"), W / 2, 118);
  } else if (mode === "paused") {
    ctx.fillStyle = p.ink; ctx.font = "500 20px " + ui;
    ctx.fillText(tr("Paused", "Pausat", "Gepauzeerd"), W / 2, 92);
    ctx.fillStyle = p.muted; ctx.font = "14px " + ui;
    ctx.fillText(TOUCH ? tr("Tap to carry on", "Tryck för att fortsätta", "Tik om verder te gaan")
                       : tr("Click or space to carry on", "Klicka eller mellanslag för att fortsätta", "Klik of spatie om verder te gaan"), W / 2, 118);
  } else if (mode === "over") {
    ctx.fillStyle = p.ink; ctx.font = "500 20px " + ui;
    ctx.fillText(hitBy.k.caught, W / 2, 92);
    ctx.fillStyle = p.muted; ctx.font = "14px " + ui;
    ctx.fillText(TOUCH ? tr("Tap to try again", "Tryck för att försöka igen", "Tik om het opnieuw te proberen")
                       : tr("Space to try again", "Mellanslag för att försöka igen", "Spatie om het opnieuw te proberen"), W / 2, 118);
  }
}

function frame(now) {
  const dt = Math.min(1 / 30, (now - (last || now)) / 1000);
  last = now;
  if (mode === "run") step(dt, now);
  tell();
  night += Math.sign(nightTo - night) * Math.min(Math.abs(nightTo - night), dt / 0.6);
  render(now);
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);
if (!APP) cv.focus();                 // in the app, only a click takes the keys
</script>
</body>
</html>
"""


def main():
    run = json.loads((ROOT / "src" / "simeon_run.json").read_text())
    still = json.loads((ROOT / "src" / "simeon_frames.json").read_text())
    html = (TEMPLATE.replace("/*RUN*/", json.dumps(run, separators=(",", ":")))
                    .replace("/*STILL*/", json.dumps(still, separators=(",", ":"))))
    OUT.write_text(html)
    print(f"→ {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
