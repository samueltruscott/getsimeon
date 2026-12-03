/* Simeon runs (game/run.html): a run keeps going, whatever comes along. No browser: the page's own script, a stand-in
   canvas, and a clock that runs a moment ahead of each frame's time, as a real browser's does. */
const fs = require("fs"), path = require("path"), vm = require("vm");

let failed = 0;
const ok = (cond, what) => { console.log((cond ? "ok   " : "FAIL ") + what); if (!cond) failed++; };

const html = fs.readFileSync(path.join(__dirname, "..", "game", "run.html"), "utf8");
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

function game() {
  const ctx2d = new Proxy({}, {get: (t, k) => k in t ? t[k] : () => {}, set: (t, k, v) => { t[k] = v; return true; }});
  const canvas = () => ({getContext: () => ctx2d, style: {}, focus() {}, parentElement: {clientWidth: 640}});
  const cv = canvas();
  let queued = null, clock = 0;
  const box = {
    location: {search: "?app=1"}, navigator: {language: "en"}, devicePixelRatio: 2,
    URLSearchParams, console,
    localStorage: {getItem: () => null, setItem() {}},
    matchMedia: () => ({matches: false}),
    addEventListener() {},
    getComputedStyle: () => ({getPropertyValue: () => "serif"}),
    performance: {now: () => clock + 0.4},
    requestAnimationFrame: f => { queued = f; },
    document: {
      getElementById: id => id === "cv" ? cv : {innerHTML: ""},
      createElement: canvas, addEventListener() {},
      documentElement: {style: {setProperty() {}}}, body: {classList: {add() {}}},
    },
  };
  vm.createContext(box);
  vm.runInContext(script, box);
  const run = code => vm.runInContext(code, box);
  // one frame, as the browser would: it only comes if the last one asked for it
  const tick = () => { const f = queued; queued = null; if (f) { clock += 1000 / 60; f(clock); } return !!f; };
  return {box, run, tick, alive: () => !!queued};
}

// each kind in turn, the moment it comes on: two of its frames, and the frame it's born on above all
for (const name of ["exam", "canvas", "readings", "week", "deadline", "chat"]) {
  const g = game();
  g.run(`press(); score = KINDS.${name}.from || 0; gap = 0;`);
  let threw = null;
  try {
    g.run(`for (const k in KINDS) if (k !== "${name}") delete KINDS[k];`);
    for (let i = 0; i < 40; i++) { g.tick(); g.run(`gap = 1e9; obs.forEach(o => o.x = Math.max(o.x, 300));`); }
  } catch (e) { threw = e; }
  ok(!threw, `${name}: drawn from the frame it comes on${threw ? " (" + threw.message + ")" : ""}`);
  ok(g.alive(), `${name}: the game goes on`);
  ok(g.run(`obs.length`) > 0, `${name}: it's there`);
}

// a long run, past every kind and through night and day: nothing in the way ever stops it
{
  const g = game();
  g.run(`press()`);
  let threw = null, frames = 0;
  try {
    while (g.run(`score`) < 3000 && frames < 60 * 60 * 10) {
      g.tick(); frames++;
      g.run(`obs.forEach(o => { if (o.x < 200) o.x = -1000; });`);   // never caught
    }
  } catch (e) { threw = e; }
  ok(!threw, `a run to 3000${threw ? " (" + threw.message + ")" : ""}`);
  ok(g.run(`score`) >= 3000 && g.run(`mode`) === "run" && g.alive(), `still running at ${Math.floor(g.run("score"))}`);
}

// caught, on the deadline: the words come up, and space starts again
{
  const g = game();
  g.run(`press(); score = 300; for (const k in KINDS) if (k !== "deadline") delete KINDS[k]; gap = 0;`);
  for (let i = 0; i < 400 && g.run(`mode`) === "run"; i++) g.tick();
  ok(g.run(`mode`) === "over" && g.run(`hitBy.name`) === "deadline", "the deadline can catch him");
  g.tick();
  ok(g.alive(), "the game goes on after he's caught");
}

if (failed) { console.log(`\n${failed} failed`); process.exit(1); }
console.log("\nSimeon runs: all good");
