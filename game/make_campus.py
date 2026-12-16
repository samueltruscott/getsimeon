"""Campus run: Simeon from behind, running down three lanes of a university path.

    python3 game/make_campus.py      # → game/campus.html

Subway Surfers, the Simeon way: swipe (or the arrow keys) left and right between lanes, up to jump
an exam or a laptop, down to slide under a deadline, and round the readings and the group project.
Acorns to pick up on the way. One self-contained page; his acorn and the trees are src/props.json's,
and his back is drawn here (he's only ever been seen from the side).
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "campus.html"

TEMPLATE = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, user-scalable=no">
<title>Campus run</title>
<meta name="description" content="Simeon runs through campus: swipe between lanes, jump the exams, slide under the deadlines.">
<link rel="icon" href="/site/icon-192.png">
<style>
@font-face{font-family:"Jost";src:url(../site/fonts/jost.woff2) format("woff2");font-weight:400 700;font-display:swap}
:root{--ui:"Futura","Century Gothic","CenturyGothic","Avant Garde","URW Gothic","Jost","Questrial",Avenir,-apple-system,sans-serif;
  --bg:#262624;--ink:#FAF9F5;--muted:#B0ADA4}
*{box-sizing:border-box}
html,body{margin:0;height:100%;background:var(--bg);color:var(--ink);overflow:hidden;overscroll-behavior:none}
body{font:400 15px/1.5 var(--ui);display:flex;flex-direction:column;align-items:center;justify-content:center;
  -webkit-tap-highlight-color:transparent;user-select:none;-webkit-user-select:none;touch-action:none}
canvas{display:block;outline:none}
p{margin:12px 16px 0;color:var(--muted);font-size:13px;text-align:center}
p b{font-weight:500;color:var(--ink)}
a{color:inherit}
</style>
</head>
<body>
<canvas id="cv" tabindex="0" aria-label="Campus run: a game"></canvas>
<p id="cap"></p>
<script>
"use strict";
const PROPS = /*PROPS*/;

/* ---------- words ---------- */
const LANG = (new URLSearchParams(location.search).get("lang") || navigator.language || "en").slice(0, 2);
const tr = (en, sv, nl) => LANG === "sv" ? sv : LANG === "nl" ? nl : en;
const TOUCH = matchMedia("(pointer: coarse)").matches;
document.documentElement.lang = ["sv", "nl"].includes(LANG) ? LANG : "en";
document.getElementById("cap").innerHTML = TOUCH
  ? tr("<b>Swipe</b> left or right, up to jump, down to slide.",
       "<b>Svep</b> åt vänster eller höger, upp för att hoppa, ner för att glida.",
       "<b>Veeg</b> naar links of rechts, omhoog om te springen, omlaag om te glijden.")
  : tr("<b>← →</b> to change lanes, <b>↑</b> to jump, <b>↓</b> to slide.",
       "<b>← →</b> för att byta fil, <b>↑</b> för att hoppa, <b>↓</b> för att glida.",
       "<b>← →</b> om van baan te wisselen, <b>↑</b> om te springen, <b>↓</b> om te glijden.");

/* ---------- colours: the product's dark palette ---------- */
const C = {bg:"#262624", sink:"#1F1E1D", panel:"#30302E", line:"#3D3D3A", line2:"#4D4D49", ink:"#FAF9F5",
           muted:"#B0ADA4", red:"#E0857A", gold:"#D9A55E", accent:"#D97757"};
const PAL = {
  // Simeon's six
  B:"#af5e2d", D:"#8c4317", L:"#d6af97", M:"#d1a488", E:"#363636", K:"#000000",
  // obstacles: grey, cut out, red
  P:C.muted, I:C.bg, R:C.red,
  // his acorn, from the icon
  S:"#5c3a15", A:"#8c4317", N:"#d9a05b",
  // the trees, in the page's muted greens
  G:"#4b6650", H:"#3b5240", T:"#4a2f12", U:"#6a4420",
};

/* ---------- sprites, pre-drawn a pixel a pixel ---------- */
function sprite(rows, map) {
  const w = Math.max(...rows.map(r => r.length)), h = rows.length;
  const c = document.createElement("canvas"); c.width = w; c.height = h;
  const g = c.getContext("2d");
  rows.forEach((r, j) => [...r].forEach((ch, i) => {
    const k = map ? map[ch] || ch : ch;
    if (PAL[k]) { g.fillStyle = PAL[k]; g.fillRect(i, j, 1, 1); }
  }));
  return {c, w, h};
}

// Simeon from behind: his ears, the back of his head, and his bushy tail up the right with its pale fringe.
// Four frames of running (his tail sways a pixel each way), one in the air.
const BACK = [
  "..............DDDDD.....",
  "............DDBBBBBDD...",
  "...........DBBBBBBBBLD..",
  "..........DBBBBDDDBBBLD.",
  "..DD...DD.DBBBBD..DBBLD.",
  ".DBD..DBD.DBBBBD...DBLD.",
  ".DBBDDBBD.DBBBBD....DD..",
  "DBBBBBBBBDBBBBBBD.......",
  "DBBBBBBBBDDBBBDBBD......",
  "DBBBBBBBBD.DBBBDBLD.....",
  ".DBBBBBBD..DBBBBDBLD....",
  "..DDDDDD..DBBBBBDBLD....",
  ".DBBBBBBDDBBBBBDBBLD....",
  "DBBBBBBBBDBBBBBBBLD.....",
  "DBBBBBBBBBBBBBBBLD......",
  "DDBBBBBBBBBBBBBD........",
  "DDBBBBBBBBBBBBD.........",
  ".DDBBBBBBBBBDD..........",
  "..DDDBBBBDDD............",
];
const LEGS = {
  a: ["..DD.....DD.", "..DD.....LL.", "..DD........", ".DDD........"],
  p: ["..DD.....DD.", "..DD.....DD.", "..LL.....LL.", "............"],
  b: ["..DD.....DD.", "..LL.....DD.", ".........DD.", "........DDD."],
  j: [".DD......DD.", ".LL......LL.", "............", "............"],
};
function backFrame(legs, sway = 0) {
  const top = BACK.map((r, i) => i < 7 && sway ? (sway > 0 ? r.slice(0, 11) + "." + r.slice(11, -1) : r.slice(0, 11) + r.slice(12) + ".") : r);
  return sprite(top.concat(LEGS[legs].map(l => l.padEnd(24, "."))));
}
const SIM = {run: [backFrame("a", 1), backFrame("p"), backFrame("b", -1), backFrame("p")], jump: backFrame("j"), stand: backFrame("p")};

const EXAM = ["PPPPPPPP...","PPPPPPPPI..","PPPPPPPPII.","PIIIIPPPPPP","PPPPPPPPPPP","PIIIIIIIIPP","PPPPPPPPPPP",
  "PIIIIIIIPPP","PPPPPPPPPPP","PIIIIIIIIPP","PPPPPPPPPPP","PIIIIIPPRRP","PPPPPPPRPPR","PPPPPPPRPPR","PPPPPPPPRRP"];
const LAPTOP = [".PPPPPPPPPPP.RR",".PIIIIIIIIIP.RR",".PIPPPPIIIIP...",".PIIIIIIIIIP...",".PIPPPPPPIIP...",
  ".PIIIIIIIIIP...",".PIPPPPPIIIP...",".PIIIIIIIIIP...",".PPPPPPPPPPP...","PPPPPPPPPPPPP..",".PPPPPPPPPPP..."];
function books(list) {
  const out = [];
  for (const [o, w, tab] of list) {
    out.push(".".repeat(o) + "P".repeat(w) + (tab ? "R" : ""));
    out.push(".".repeat(o) + "P" + "I".repeat(w - 2) + "P");
    out.push(".".repeat(o) + "P".repeat(w));
  }
  return out;
}
const SPR = {
  exam: sprite(EXAM),
  laptop: sprite(LAPTOP),
  readings: sprite(books([[2, 10, 1], [1, 12], [3, 9], [0, 13], [1, 12], [2, 10], [0, 14], [1, 12, 1], [0, 13], [0, 14]])),
  acorn: sprite(PROPS.acorn, {D: "A", C: "N"}),
  tree: sprite(PROPS.tree, {B: "U"}),
};

/* ---------- the canvas ---------- */
const cv = document.getElementById("cv"), ctx = cv.getContext("2d");
const LW = 540, LH = 860;
function fit() {
  const k = Math.min(innerWidth / LW, (innerHeight - (TOUCH ? 40 : 60)) / LH);
  cv.style.width = LW * k + "px"; cv.style.height = LH * k + "px";
  const d = k * (devicePixelRatio || 1);
  cv.width = Math.round(LW * d); cv.height = Math.round(LH * d);
  ctx.setTransform(d, 0, 0, d, 0, 0); ctx.imageSmoothingEnabled = false;
}
addEventListener("resize", fit); fit();

/* ---------- the camera: a plain perspective, behind and above him ---------- */
const HOR = LH * 0.3, F = LH * 0.55, CAMH = 2.2, PZ = 3, LANE = 1.1, ROAD = 1.8, FAR = 70, NEAR = 0.9;
const sx = (x, z) => LW / 2 + x * F / z;
const sy = (y, z) => HOR + (CAMH - y) * F / z;
const SIM_S = 8, SIM_UNIT = SIM_S * PZ / F;     // his pixels are a whole 8 × 8 on screen
const fog = z => Math.max(0, Math.min(1, (FAR - z) / 18));

/* ---------- what's on the path ---------- */
const UI_FONT = getComputedStyle(document.body).getPropertyValue("--ui");
const KINDS = {
  exam:     {low: true, h: 0.62, unit: 0.042, spr: "exam", label: tr("Exam", "Tenta", "Tentamen"),
             caught: tr("The exam came early.", "Tentan kom tidigt.", "Het tentamen kwam te vroeg.")},
  laptop:   {low: true, h: 0.5, unit: 0.045, spr: "laptop", label: "Canvas",
             caught: tr("Canvas posted another announcement.", "Canvas lade upp ett meddelande till.", "Canvas plaatste nog een aankondiging.")},
  readings: {tall: true, h: 1.6, unit: 0.09, spr: "readings", label: tr("Readings", "Kurslitteratur", "Literatuur"),
             caught: tr("Forty readings. He ran straight into them.", "Fyrtio texter. Han sprang rakt in i dem.", "Veertig artikelen. Hij rende er recht in.")},
  deadline: {over: true, h: 1.3, label: "Deadline",
             caught: tr("He didn't get under the deadline.", "Han kom inte under deadlinen.", "Hij kwam niet onder de deadline door.")},
  project:  {tall: true, h: 1.75, len: 7, label: tr("Group project", "Grupparbete", "Groepsproject"),
             caught: tr("The group project ran him over.", "Grupparbetet körde över honom.", "Het groepsproject reed hem omver.")},
};

let mode = "ready", speed, dist, acorns, best = 0, items, scenery, sim, hitBy, overAt = 0, nextRow, t0 = 0;
try { best = +localStorage.getItem("simeon_campus_best") || 0; } catch (e) {}

function reset() {
  speed = 15; dist = 0; acorns = 0; items = []; hitBy = null; nextRow = 34;
  sim = {lane: 1, x: 0, y: 0, vy: 0, slide: 0};
  scenery = [];
  for (let z = 2; z < FAR + 10; z += 0) z = addScenery(z);
}
// buildings, trees and lamps down both sides, made as the path comes towards him
function addScenery(z) {
  for (const side of [-1, 1]) {
    if (Math.random() < 0.6) {
      const len = 6 + Math.random() * 8, h = 2.4 + Math.random() * 3.2;
      scenery.push({type: "hall", side, z, len, h, x: side * (ROAD + 1.1), lit: Math.random(), tone: Math.floor(Math.random() * 3)});
    } else {
      scenery.push({type: "tree", side, z: z + 1 + Math.random() * 3, x: side * (ROAD + 0.9 + Math.random() * 0.6)});
      scenery.push({type: "tree", side, z: z + 5 + Math.random() * 3, x: side * (ROAD + 1.0 + Math.random() * 0.8)});
    }
    scenery.push({type: "lamp", side, z: z + 0.5, x: side * (ROAD + 0.35)});
  }
  return z + 9 + Math.random() * 6;
}
reset();

// a row across the three lanes: at least one way through, often acorns down it
function addRow(z) {
  const free = Math.floor(Math.random() * 3), d = dist;
  const pick = () => {
    const r = Math.random();
    if (d > 250 && r < 0.18) return "project";
    if (d > 120 && r < 0.36) return "deadline";
    if (r < 0.55) return "readings";
    return r < 0.78 ? "exam" : "laptop";
  };
  for (let lane = 0; lane < 3; lane++) {
    if (lane === free) {
      // the free lane: acorns, or something to jump or slide past
      const r = Math.random();
      if (r < 0.35) items.push({kind: KINDS[r < 0.18 ? "exam" : "laptop"], name: r < 0.18 ? "exam" : "laptop", lane, z});
      else if (r < 0.5 && d > 120) items.push({kind: KINDS.deadline, name: "deadline", lane, z});
      for (let i = 0; i < 5; i++) items.push({acorn: true, lane, z: z - 6 + i * 1.6,
        y: r < 0.35 ? 0.3 + Math.sin(i / 4 * Math.PI) * 1.0 : 0.3});
    } else if (Math.random() < 0.75) {
      const name = pick();
      items.push({kind: KINDS[name], name, lane, z: z + (name === "project" ? Math.random() * 3 : 0)});
    }
  }
}

/* ---------- input: keys and swipes ---------- */
function start() { if (mode === "ready") { mode = "run"; t0 = performance.now(); return true; } return false; }
function again() {
  if (mode === "over" && performance.now() - overAt > 500) { reset(); mode = "run"; t0 = performance.now(); return true; }
  return mode === "over";
}
function move(d) { if (start() || again()) return; sim.lane = Math.max(0, Math.min(2, sim.lane + d)); }
function jump() {
  if (start() || again()) return;
  if (sim.y === 0) { sim.vy = 8; sim.slide = 0; }
}
function slide() {
  if (start() || again()) return;
  if (sim.y > 0) sim.vy = Math.min(sim.vy, -14);    // straight down, then slide
  sim.slide = 0.75;
}
addEventListener("keydown", e => {
  const k = e.code;
  if (["ArrowLeft", "KeyA"].includes(k)) move(-1);
  else if (["ArrowRight", "KeyD"].includes(k)) move(1);
  else if (["ArrowUp", "KeyW", "Space"].includes(k)) { if (!e.repeat) jump(); }
  else if (["ArrowDown", "KeyS"].includes(k)) slide();
  else return;
  e.preventDefault();
});
let touch = null;
addEventListener("pointerdown", e => { if (e.target.closest("a")) return; touch = {x: e.clientX, y: e.clientY, done: false}; });
addEventListener("pointermove", e => {
  if (!touch || touch.done) return;
  const dx = e.clientX - touch.x, dy = e.clientY - touch.y;
  if (Math.hypot(dx, dy) < 28) return;
  touch.done = true;
  if (Math.abs(dx) > Math.abs(dy)) move(dx > 0 ? 1 : -1); else if (dy < 0) jump(); else slide();
});
addEventListener("pointerup", () => { if (touch && !touch.done) { if (!start() && !again() && TOUCH) jump(); } touch = null; });

/* ---------- the game ---------- */
function step(dt, now) {
  speed = Math.min(34, speed + 0.35 * dt);
  const dz = speed * dt;
  dist += dz;

  // him
  sim.x += (( sim.lane - 1) * LANE - sim.x) * Math.min(1, dt * 14);
  if (sim.y > 0 || sim.vy > 0) {
    sim.vy -= 24 * dt; sim.y += sim.vy * dt;
    if (sim.y <= 0) { sim.y = 0; sim.vy = 0; burst(sx(sim.x, PZ), sy(0, PZ) - 6, "#6a6760", 8, .5); }
  }
  if (sim.slide > 0) sim.slide = Math.max(0, sim.slide - dt);

  // the world comes towards him
  for (const s of scenery) s.z -= dz;
  scenery = scenery.filter(s => s.z + (s.len || 0) > NEAR - 1);
  let far = Math.max(...scenery.map(s => s.z));
  while (far < FAR + 6) far = addScenery(far + 0.1);
  for (const it of items) it.z -= dz;
  items = items.filter(it => it.z + ((it.kind && it.kind.len) || 0) > 0.5 && !it.got);
  nextRow -= dz;
  if (nextRow <= 0) { addRow(FAR); nextRow = Math.max(11, 22 - dist / 120) + Math.random() * 6; }

  // what he runs into
  const height = sim.slide > 0 ? 0.45 : 0.95;
  for (const it of items) {
    const ox = (it.lane - 1) * LANE;
    if (Math.abs(ox - sim.x) > 0.62) continue;
    const len = (it.kind && it.kind.len) || 0.35;
    if (it.z > PZ + 0.35 || it.z + len < PZ - 0.2) continue;
    if (it.acorn) { if (Math.abs(it.y - sim.y - 0.4) < 0.75) { it.got = true; acorns++; burst(sx(ox, PZ), sy(it.y + .3, PZ), C.gold, 10); } continue; }
    const k = it.kind;
    let hit = false;
    if (k.low) hit = sim.y < k.h - 0.08;
    else if (k.over) hit = sim.slide <= 0 || sim.y > 0.05;
    else hit = true;
    if (hit) { hitBy = it; mode = "over"; overAt = now;
      const sc = score();
      if (sc > best) { best = sc; try { localStorage.setItem("simeon_campus_best", best); } catch (e) {} }
      break; }
  }
}
const score = () => Math.floor(dist / 2) + acorns * 10;

/* ---------- drawing ---------- */
function quad(pts, fill) {
  ctx.fillStyle = fill; ctx.beginPath();
  pts.forEach(([x, y], i) => i ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
  ctx.closePath(); ctx.fill();
}
function drawSprite(sp, unit, x, y, z, squash = 1) {   // bottom-centre at (x, y, z) in the world
  const px = unit * F / z, w = sp.w * px, h = sp.h * px * squash;
  ctx.drawImage(sp.c, sx(x, z) - w / 2, sy(y, z) - h, w, h);
}
// a soft shadow, or a pool of light, lying flat on the ground
function onGround(x, z, r, rgb, a) {
  if (z - r * 0.3 <= NEAR) return;
  const rx = r * F / z, ry = rx * Math.min(.5, CAMH / z);
  ctx.save(); ctx.translate(sx(x, z), sy(0, z)); ctx.scale(1, ry / rx);
  const g = ctx.createRadialGradient(0, 0, 0, 0, 0, rx);
  g.addColorStop(0, `rgba(${rgb},${a})`); g.addColorStop(1, `rgba(${rgb},0)`);
  ctx.fillStyle = g; ctx.fillRect(-rx, -rx, rx * 2, rx * 2); ctx.restore();
}
const shadow = (x, z, r) => onGround(x, z, r, "0,0,0", .45);
const GOLD = "217,165,94";

// a glow to lay over lamps, lit windows and acorns
const GLOW = (() => {
  const c = document.createElement("canvas"); c.width = c.height = 64;
  const g = c.getContext("2d"), r = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  r.addColorStop(0, `rgba(${GOLD},.9)`); r.addColorStop(.3, `rgba(${GOLD},.35)`); r.addColorStop(1, `rgba(${GOLD},0)`);
  g.fillStyle = r; g.fillRect(0, 0, 64, 64); return c;
})();
const glow = (x, y, r, a = 1) => { ctx.globalAlpha *= a; ctx.drawImage(GLOW, x - r, y - r, r * 2, r * 2); ctx.globalAlpha /= a; };

// the sky, drawn once: dusk over the campus, a moon, the halls and the clock tower on the horizon
const SKY = (() => {
  const c = document.createElement("canvas"); c.width = LW * 2; c.height = Math.ceil(HOR + 2) * 2;
  const g = c.getContext("2d"); g.scale(2, 2);
  let sd = 5; const r = () => (sd = sd * 16807 % 2147483647) / 2147483647;
  const gr = g.createLinearGradient(0, 0, 0, HOR);
  gr.addColorStop(0, "#1a1918"); gr.addColorStop(.7, "#252321"); gr.addColorStop(1, "#33271f");
  g.fillStyle = gr; g.fillRect(0, 0, LW, HOR + 2);
  const rg = g.createRadialGradient(LW / 2, HOR, 4, LW / 2, HOR, 320);
  rg.addColorStop(0, "rgba(217,119,87,.32)"); rg.addColorStop(1, "rgba(217,119,87,0)");
  g.fillStyle = rg; g.fillRect(0, 0, LW, HOR + 2);
  for (let i = 0; i < 80; i++) {
    g.fillStyle = `rgba(250,249,245,${.1 + r() * .45})`;
    const s = r() < .12 ? 2 : 1; g.fillRect(Math.floor(r() * LW), Math.floor(r() * (HOR - 90)), s, s);
  }
  // the moon, in whole pixels
  for (let y = -5; y <= 5; y++) for (let x = -5; x <= 5; x++) if (x * x + y * y <= 26) {
    g.fillStyle = (x === 2 && y === -1) || (x === -1 && y === 2) || (x === -2 && y === -2) ? "#bdb7a8" : "#e2ddcf";
    g.fillRect(150 + x * 3, 92 + y * 3, 3, 3);
  }
  const block = (x, w, h, col, win) => {
    g.fillStyle = col; g.fillRect(Math.round(x), Math.round(HOR - h), Math.round(w), Math.round(h + 2));
    if (win) for (let yy = HOR - h + 6; yy < HOR - 5; yy += 7) for (let xx = x + 5; xx < x + w - 5; xx += 7)
      if (r() < .25) { g.fillStyle = `rgba(${GOLD},${.3 + r() * .45})`; g.fillRect(Math.round(xx), Math.round(yy), 2, 3); }
  };
  for (let x = -10; x < LW; x += 28 + r() * 30) block(x, 40 + r() * 40, 34 + r() * 40, "#2b2927", false);
  for (let x = -10; x < LW; x += 46 + r() * 22) if (Math.abs(x + 20 - LW / 2) > 50) block(x, 38 + r() * 26, 18 + r() * 28, "#363431", true);
  // the clock tower
  g.fillStyle = "#363431"; g.fillRect(LW / 2 - 17, HOR - 112, 34, 114);
  g.fillRect(LW / 2 - 21, HOR - 116, 42, 6);
  g.beginPath(); g.moveTo(LW / 2 - 19, HOR - 116); g.lineTo(LW / 2, HOR - 156); g.lineTo(LW / 2 + 19, HOR - 116); g.fill();
  g.shadowColor = "#e3b56a"; g.shadowBlur = 16; g.fillStyle = "#e3b56a";
  g.beginPath(); g.arc(LW / 2, HOR - 90, 9, 0, 7); g.fill(); g.shadowBlur = 0;
  g.fillStyle = "#363431"; g.fillRect(LW / 2 - 1, HOR - 97, 2, 8); g.fillRect(LW / 2, HOR - 91, 6, 2);
  for (let k = 0; k < 3; k++) { g.fillStyle = `rgba(${GOLD},.5)`; g.fillRect(LW / 2 - 9 + k * 7, HOR - 60, 4, 8); g.fillRect(LW / 2 - 9 + k * 7, HOR - 36, 4, 8); }
  return c;
})();
const VIG = (() => {
  const c = document.createElement("canvas"); c.width = LW; c.height = LH;
  const g = c.getContext("2d"), v = g.createRadialGradient(LW / 2, LH * .55, LH * .28, LW / 2, LH * .55, LH * .78);
  v.addColorStop(0, "rgba(0,0,0,0)"); v.addColorStop(1, "rgba(0,0,0,.5)");
  g.fillStyle = v; g.fillRect(0, 0, LW, LH); return c;
})();
const hash = n => { const s = Math.sin(n * 12.9898) * 43758.5453; return s - Math.floor(s); };

function drawGround() {
  ctx.drawImage(SKY, 0, 0, LW, Math.ceil(HOR + 2));
  // the lawns either side, and tufts of grass going by
  const gg = ctx.createLinearGradient(0, HOR, 0, LH);
  gg.addColorStop(0, "#1b1d1a"); gg.addColorStop(1, "#242a24");
  ctx.fillStyle = gg; ctx.fillRect(0, HOR, LW, LH - HOR);
  for (let z = 1.2 - (dist % 1.2); z < 45; z += 1.2) {
    const n = Math.round((z + dist) / 1.2); if (z <= NEAR) continue;
    ctx.globalAlpha = fog(z) * .9;
    for (const side of [-1, 1]) {
      const x = side * (ROAD + 0.35 + hash(n + side * 7) * 1.0), u = F / z;
      ctx.fillStyle = hash(n * 3 + side) < .5 ? "#2e3a2f" : "#344236";
      ctx.fillRect(sx(x, z), sy(0, z) - .1 * u, Math.max(1, .04 * u), .1 * u);
      ctx.fillRect(sx(x, z) + .06 * u, sy(0, z) - .07 * u, Math.max(1, .04 * u), .07 * u);
    }
  }
  ctx.globalAlpha = 1;
  // the path, lighter as it comes closer
  const rg = ctx.createLinearGradient(0, HOR, 0, LH);
  rg.addColorStop(0, "#292826"); rg.addColorStop(1, "#3b3a37");
  quad([[sx(-ROAD, FAR), sy(0, FAR)], [sx(ROAD, FAR), sy(0, FAR)], [sx(ROAD, NEAR), sy(0, NEAR)], [sx(-ROAD, NEAR), sy(0, NEAR)]], rg);
  // its paving joints, across and between the lanes
  const off = dist % 1.5;
  for (let z = 1.5 - off; z < FAR; z += 1.5) {
    if (z <= NEAR) continue;
    ctx.globalAlpha = fog(z) * .55;
    const t = Math.max(1, .012 * F / z);
    ctx.fillStyle = "#2a2927"; ctx.fillRect(sx(-ROAD, z), sy(0, z), sx(ROAD, z) - sx(-ROAD, z), t);
  }
  const off4 = dist % 4;
  for (let z = 4 - off4; z < FAR; z += 4) {
    const z1 = Math.max(NEAR, z), z2 = z + 1.8; if (z2 <= NEAR) continue;
    ctx.globalAlpha = fog(z);
    for (const lx of [-LANE / 2, LANE / 2])
      quad([[sx(lx - .035, z1), sy(0, z1)], [sx(lx + .035, z1), sy(0, z1)], [sx(lx + .035, z2), sy(0, z2)], [sx(lx - .035, z2), sy(0, z2)]], "#55534e");
  }
  ctx.globalAlpha = 1;
  // the kerbs, raised a little
  for (const s of [-1, 1]) {
    const e = s * ROAD, o = e + s * .16, h = .09;
    quad([[sx(e, FAR), sy(h, FAR)], [sx(o, FAR), sy(h, FAR)], [sx(o, NEAR), sy(h, NEAR)], [sx(e, NEAR), sy(h, NEAR)]], "#5a5852");
    quad([[sx(e, FAR), sy(0, FAR)], [sx(e, FAR), sy(h, FAR)], [sx(e, NEAR), sy(h, NEAR)], [sx(e, NEAR), sy(0, NEAR)]], "#45433f");
  }
  // light from the lamps on the path
  for (const s of scenery) if (s.type === "lamp" && s.z < FAR - 4) {
    ctx.globalAlpha = fog(s.z); onGround(s.x - s.side * 0.9, s.z, 1.5, GOLD, .16);
  }
  ctx.globalAlpha = 1;
}

const HALL = [["#3c3b38", "#4a4844"], ["#403b36", "#4e4842"], ["#373a37", "#454844"]];
function drawHall(s) {
  const z1 = Math.max(NEAR, s.z), z2 = s.z + s.len;
  if (z2 <= NEAR) return;
  const xi = s.side * (ROAD + 1.1), xo = xi + s.side * 3, [wall, end] = HALL[s.tone || 0];
  ctx.globalAlpha = fog(z1);
  const face = (y1, y2, a, b, col) => quad([[sx(xi, a), sy(y1, a)], [sx(xi, a), sy(y2, a)], [sx(xi, b), sy(y2, b)], [sx(xi, b), sy(y1, b)]], col);
  face(0, s.h, z1, z2, wall);
  face(0, .32, z1, z2, "#2a2927");                  // its plinth
  face(s.h - .16, s.h, z1, z2, end);                // its cornice
  // windows down the side, some lit, each with a sill
  const floors = Math.floor((s.h - .5) / .9);
  for (let f = 0; f < floors; f++) {
    const y1 = .55 + f * .9, y2 = y1 + .46;
    for (let k = 0; k < Math.floor(s.len / 1.5); k++) {
      const a = s.z + .4 + k * 1.5, b = a + .78;
      if (a < NEAR) continue;
      const lit = hash(f * 31 + k * 7 + s.lit * 100) < .28;
      face(y1, y2, a, b, lit ? "#b98a4c" : "#232221");
      if (lit) glow(sx(xi, (a + b) / 2), sy((y1 + y2) / 2, (a + b) / 2), .6 * F / a, .35);
      face(y1 - .05, y1, a - .04, b + .04, "#55534e");
    }
  }
  // the end facing him, with its own windows and a door
  if (s.z > NEAR) {
    const L = Math.min(sx(xi, z1), sx(xo, z1)), R = Math.max(sx(xi, z1), sx(xo, z1)), T = sy(s.h, z1), Bt = sy(0, z1), u = F / z1;
    ctx.fillStyle = end; ctx.fillRect(L, T, R - L, Bt - T);
    ctx.fillStyle = "#2a2927"; ctx.fillRect(L, sy(.32, z1), R - L, Bt - sy(.32, z1));
    ctx.fillStyle = "#5a5852"; ctx.fillRect(L, T, R - L, .16 * u);
    for (let f = 0; f < floors; f++) for (let c = 0; c < 2; c++) {
      const x0 = xi + s.side * (.45 + c * 1.35), x1 = x0 + s.side * .75, y1 = .55 + f * .9;
      const lit = hash(f * 17 + c * 5 + s.lit * 50) < .3;
      ctx.fillStyle = lit ? "#b98a4c" : "#232221";
      ctx.fillRect(Math.min(sx(x0, z1), sx(x1, z1)), sy(y1 + .46, z1), Math.abs(sx(x1, z1) - sx(x0, z1)), .46 * u);
    }
  }
  ctx.globalAlpha = 1;
}
function drawLamp(s) {
  if (s.z <= NEAR) return;
  ctx.globalAlpha = fog(s.z);
  const u = F / s.z, x = sx(s.x, s.z), w = Math.max(1, .05 * u), arm = sx(s.x - s.side * .35, s.z);
  ctx.fillStyle = "#5a5852";
  ctx.fillRect(x - w / 2, sy(2.0, s.z), w, sy(0, s.z) - sy(2.0, s.z));
  ctx.fillRect(x - w, sy(.18, s.z), w * 2, .18 * u);
  ctx.fillRect(Math.min(x, arm), sy(2.0, s.z), Math.abs(arm - x), w);
  ctx.fillStyle = "#f3d9a4"; ctx.fillRect(arm - .08 * u, sy(1.98, s.z), .16 * u, .07 * u);
  glow(arm, sy(1.93, s.z), .9 * u, .8);
  ctx.globalAlpha = 1;
}
function drawTree(s) {
  if (s.z <= NEAR) return;
  ctx.globalAlpha = fog(s.z);
  shadow(s.x, s.z, .7);
  drawSprite(SPR.tree, 0.1, s.x, 0, s.z);
  ctx.globalAlpha = 1;
}
function drawItem(it, now) {
  if (it.z <= NEAR) return;
  const x = (it.lane - 1) * LANE, z = it.z, u = F / z;
  ctx.globalAlpha = fog(z);
  if (it.acorn) {
    const y = it.y + Math.sin(now / 220 + it.z) * .07;
    shadow(x, z, .16);
    glow(sx(x, z), sy(y + .24, z), .45 * u, .5);
    drawSprite(SPR.acorn, 0.06, x, y, z);
    if (Math.floor(now / 140 + it.z * 3) % 9 === 0) { ctx.fillStyle = "#fff6dc"; ctx.fillRect(sx(x + .1, z), sy(y + .4, z), Math.max(1, .03 * u), Math.max(1, .03 * u)); }
  } else if (it.kind.spr) {
    shadow(x, z, .5);
    drawSprite(SPR[it.kind.spr], it.kind.unit, x, 0, z);
    label(it.kind.label, x, it.kind.h + 0.16, z);
  } else if (it.name === "deadline") {
    const l = sx(x - .52, z), r = sx(x + .52, z), p = Math.max(1, .06 * u);
    shadow(x, z, .6);
    ctx.fillStyle = "#5a5852";
    ctx.fillRect(l - p / 2, sy(1.34, z), p, sy(0, z) - sy(1.34, z));
    ctx.fillRect(r - p / 2, sy(1.34, z), p, sy(0, z) - sy(1.34, z));
    ctx.fillStyle = C.red; ctx.fillRect(l, sy(1.3, z), r - l, sy(0.62, z) - sy(1.3, z));
    ctx.fillStyle = "#c46a5e"; ctx.fillRect(l, sy(.7, z), r - l, sy(.62, z) - sy(.7, z));
    // warning stripes along its top
    ctx.fillStyle = C.bg;
    for (let k = 0; k < 8; k++) ctx.fillRect(l + (r - l) * (k / 8), sy(1.3, z), (r - l) / 16, .07 * u);
    ctx.font = `500 ${Math.max(6, .2 * u)}px ${UI_FONT}`; ctx.textAlign = "center"; ctx.textBaseline = "middle";
    ctx.fillText("DEADLINE", (l + r) / 2, sy(0.95, z));
    ctx.textBaseline = "alphabetic";
  } else if (it.name === "project") {
    const z1 = Math.max(NEAR + .05, z), z2 = z + it.kind.len, h = it.kind.h, l = x - .5, r = x + .5, u1 = F / z1;
    onGround(x, z - .9, 1.1, GOLD, .22);             // its headlights on the path
    shadow(x, z + 2, 1.6);
    const side = x < 0 ? r : x > 0 ? l : null;
    if (side !== null) {
      quad([[sx(side, z1), sy(0, z1)], [sx(side, z1), sy(h, z1)], [sx(side, z2), sy(h, z2)], [sx(side, z2), sy(0, z2)]], "#3f3e3a");
      for (let k = 0; k < 4; k++) {
        const a = z + .6 + k * 1.6, b = a + 1.1; if (a < NEAR) continue;
        quad([[sx(side, a), sy(.95, a)], [sx(side, a), sy(1.5, a)], [sx(side, b), sy(1.5, b)], [sx(side, b), sy(.95, b)]], "#b98a4c");
      }
    }
    quad([[sx(l, z1), sy(h, z1)], [sx(r, z1), sy(h, z1)], [sx(r, z2), sy(h, z2)], [sx(l, z2), sy(h, z2)]], "#57554f");
    // its front: the tram of a group project, lights on
    ctx.fillStyle = "#8f8c84"; ctx.fillRect(sx(l, z1), sy(h, z1), sx(r, z1) - sx(l, z1), sy(0, z1) - sy(h, z1));
    ctx.fillStyle = "#232221"; ctx.fillRect(sx(l + .1, z1), sy(h - .14, z1), sx(r - .1, z1) - sx(l + .1, z1), sy(.98, z1) - sy(h - .14, z1));
    ctx.fillStyle = "#2a2927"; ctx.fillRect(sx(l, z1), sy(.22, z1), sx(r, z1) - sx(l, z1), sy(0, z1) - sy(.22, z1));
    for (const hx of [l + .17, r - .17]) {
      ctx.fillStyle = "#fff1c8"; ctx.fillRect(sx(hx - .07, z1), sy(.5, z1), .14 * u1, .09 * u1);
      glow(sx(hx, z1), sy(.45, z1), .5 * u1, .9);
    }
    ctx.fillStyle = "#1c1b1a"; ctx.fillRect(sx(l + .18, z1), sy(h - .02, z1) - .2 * u1, sx(r - .18, z1) - sx(l + .18, z1), .17 * u1);
    ctx.fillStyle = "#e3b56a"; ctx.font = `500 ${Math.max(5, .11 * u1)}px ${UI_FONT}`; ctx.textAlign = "center"; ctx.textBaseline = "middle";
    ctx.fillText(it.kind.label, sx(x, z1), sy(h - .02, z1) - .11 * u1);
    ctx.textBaseline = "alphabetic";
  }
  ctx.globalAlpha = 1;
}
function label(text, x, y, z) {
  if (z > 40) return;
  ctx.fillStyle = C.muted; ctx.font = `${Math.max(7, 0.13 * F / z)}px ui-monospace, "SF Mono", Menlo, monospace`;
  ctx.textAlign = "center"; ctx.fillText(text, sx(x, z), sy(y, z));
}

// little squares of dust and acorn sparkle
let parts = [], dustT = 0;
function burst(x, y, col, n, up = 1) {
  for (let i = 0; i < n; i++) parts.push({x, y, vx: (Math.random() - .5) * 200, vy: -(60 + Math.random() * 160) * up,
    g: 520, life: 0, max: .35 + Math.random() * .35, c: col, s: 3 + Math.floor(Math.random() * 2) * 2});
}
function drawParts(dt) {
  parts = parts.filter(p => (p.life += dt) < p.max);
  for (const p of parts) {
    p.x += p.vx * dt; p.y += p.vy * dt; p.vy += p.g * dt;
    ctx.globalAlpha = 1 - p.life / p.max; ctx.fillStyle = p.c;
    ctx.fillRect(Math.round(p.x), Math.round(p.y), p.s, p.s);
  }
  ctx.globalAlpha = 1;
}

function drawSim(now, dt) {
  const z = PZ, cx = sx(sim.x, z);
  // his shadow, smaller as he goes up
  const k = 1 - Math.min(.55, sim.y / 2.5);
  onGround(sim.x, z, .55 * k, "0,0,0", .5);
  let sp = SIM.stand, bob = 0, squash = 1;
  if (mode === "run" || mode === "over") {
    if (sim.y > 0) sp = SIM.jump;
    else {
      const i = Math.floor((now - t0) / Math.max(50, 1700 / speed)) % 4;
      sp = SIM.run[i]; bob = i % 2 ? SIM_S : 0;
    }
    if (sim.slide > 0 && sim.y <= 0) { sp = SIM.jump; squash = .5; bob = 0; }   // 8 × 4: still whole pixels
  }
  if (mode === "over") bob = 0;
  const w = sp.w * SIM_S, h = sp.h * SIM_S * squash;
  // his body, not his tail, sits on the lane
  ctx.drawImage(sp.c, Math.round(cx - w / 2 + 3 * SIM_S), Math.round(sy(sim.y, z) - h - bob), w, h);
  // dust off his feet
  if (mode === "run" && sim.y <= 0 && (dustT += dt) > .045) {
    dustT = 0;
    parts.push({x: cx - 40 + Math.random() * 50, y: sy(0, z) - 6, vx: (Math.random() - .5) * 70, vy: 40 + Math.random() * 70,
      g: 40, life: 0, max: .35, c: "#6a6760", s: 4});
  }
}

// streaks from the horizon as he gets fast
function streaks(now) {
  const a = Math.max(0, Math.min(1, (speed - 20) / 12)) * .18;
  if (!a || mode !== "run") return;
  ctx.strokeStyle = `rgba(250,249,245,${a})`; ctx.lineWidth = 2;
  const cx = LW / 2, cy = HOR + 30;
  for (let i = 0; i < 18; i++) {
    const ang = i / 18 * Math.PI * 2 + .17, t = (now / 1000 * speed / 14 + hash(i) ) % 1;
    const r1 = 300 + t * 420, r2 = r1 + 50 + t * 60;
    ctx.beginPath(); ctx.moveTo(cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1 * .85);
    ctx.lineTo(cx + Math.cos(ang) * r2, cy + Math.sin(ang) * r2 * .85); ctx.stroke();
  }
}

function pill(x, y, w, h) {
  ctx.fillStyle = "rgba(38,38,36,.82)"; ctx.strokeStyle = C.line2; ctx.lineWidth = 1;
  ctx.beginPath(); ctx.roundRect(x + .5, y + .5, w, h, h / 2); ctx.fill(); ctx.stroke();
}

function render(now, dt) {
  drawGround();
  const all = [...scenery.map(s => ({z: s.z, s})), ...items.map(it => ({z: it.z, it}))].sort((a, b) => b.z - a.z);
  let simDrawn = false;
  for (const o of all) {
    if (!simDrawn && o.z < PZ - 0.1 && !(o.it && o.it.kind && o.it.kind.len && o.z + o.it.kind.len > PZ)) { drawSim(now, dt); simDrawn = true; }
    if (o.s) o.s.type === "hall" ? drawHall(o.s) : o.s.type === "lamp" ? drawLamp(o.s) : drawTree(o.s);
    else drawItem(o.it, now);
  }
  if (!simDrawn) drawSim(now, dt);
  drawParts(dt);
  streaks(now);
  ctx.drawImage(VIG, 0, 0, LW, LH);

  // the score, and his acorns
  ctx.textBaseline = "middle";
  if (mode !== "ready") {
    pill(16, 16, 92, 36);
    ctx.drawImage(SPR.acorn.c, 30, 22, 7 * 3, 8 * 3);
    ctx.font = "500 17px ui-monospace, 'SF Mono', Menlo, monospace"; ctx.textAlign = "left"; ctx.fillStyle = C.ink;
    ctx.fillText(acorns, 60, 35);
    pill(LW - 140, 16, 124, 36);
    ctx.fillStyle = C.ink; ctx.textAlign = "right"; ctx.fillText(String(score()).padStart(6, "0"), LW - 32, 35);
  }
  if (best) {
    ctx.font = "13px ui-monospace, 'SF Mono', Menlo, monospace"; ctx.fillStyle = C.muted; ctx.textAlign = "right";
    ctx.fillText("HI " + String(best).padStart(6, "0"), LW - 32, mode === "ready" ? 35 : 66);
  }
  ctx.textBaseline = "alphabetic";

  // words, on a card
  if (mode !== "run") {
    const cw = 420, ch = mode === "over" ? 150 : 124, x = (LW - cw) / 2, y = HOR + 30;
    ctx.fillStyle = "rgba(48,48,46,.94)"; ctx.strokeStyle = C.line2; ctx.lineWidth = 1;
    ctx.beginPath(); ctx.roundRect(x + .5, y + .5, cw, ch, 16); ctx.fill(); ctx.stroke();
    ctx.textAlign = "center"; ctx.fillStyle = C.ink; ctx.font = `500 25px ${UI_FONT}`;
    ctx.fillText(mode === "ready" ? tr("Campus run", "Campusspringet", "Campusrun") : hitBy.kind.caught, LW / 2, y + 50, cw - 36);
    let ly = y + 84;
    if (mode === "over") {
      ctx.fillStyle = C.ink; ctx.font = "15px ui-monospace, 'SF Mono', Menlo, monospace";
      ctx.fillText(`${score()}   ·   ${acorns} ${tr("acorns", "ekollon", "eikels")}`, LW / 2, ly); ly += 32;
    }
    ctx.fillStyle = C.muted; ctx.font = `15px ${UI_FONT}`;
    ctx.fillText(mode === "ready"
      ? (TOUCH ? tr("Swipe to start", "Svep för att börja", "Veeg om te beginnen") : tr("Press space to start", "Tryck på mellanslag för att börja", "Druk op spatie om te beginnen"))
      : (TOUCH ? tr("Swipe to try again", "Svep för att försöka igen", "Veeg om het opnieuw te proberen") : tr("Space to try again", "Mellanslag för att försöka igen", "Spatie om het opnieuw te proberen")),
      LW / 2, ly);
  }
}

let last = 0;
function frame(now) {
  const dt = Math.min(1 / 30, (now - (last || now)) / 1000); last = now;
  if (mode === "run") step(dt, now);
  render(now, dt);
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);
cv.focus();
</script>
</body>
</html>
"""


def main():
    props = json.loads((ROOT / "src" / "props.json").read_text())
    OUT.write_text(TEMPLATE.replace("/*PROPS*/", json.dumps(props, separators=(",", ":"))))
    print(f"→ {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
