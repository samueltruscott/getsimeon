// Simeon's Christmas hat: worn 1 to 31 December, by the computer's own calendar, and off again on 1 January.
// The line every page runs (squirrel.hat_js) is run here on chosen days; and the hat fits on every frame.
const { execFileSync } = require("child_process");
const path = require("path");
const vm = require("vm");

const ROOT = path.join(__dirname, "..");
const py = code => execFileSync("python3", ["-c", "import sys; sys.path.insert(0, 'src'); import squirrel\n" + code], { cwd: ROOT }).toString();
const js = py("print(squirrel.hat_js(favicon=True))");
const plain = JSON.parse(py("import json; print(json.dumps({'f': squirrel.FRAMES, 'r': squirrel.RUN}))"));

let fails = 0;
const check = (ok, what) => { console.log((ok ? "  PASS  " : "  FAIL  ") + what); if (!ok) fails++; };

function on(iso) {
  const Real = Date;
  class Fixed extends Real { constructor(...a) { super(...(a.length ? a : [iso])); } static now() { return new Real(iso).getTime(); } }
  const box = { Date: Fixed, document: { createElement: () => { throw new Error("no canvas"); }, querySelector: () => null },
    SQ_FRAMES: JSON.parse(JSON.stringify(plain.f)), SQ_PAL: { B: "#af5e2d" }, SQ_RUN: JSON.parse(JSON.stringify(plain.r)) };
  vm.runInNewContext(js, box);
  return { hat: box.SQ_FRAMES.idleA.join("").includes("H"), run: box.SQ_RUN.frames.every(g => g.join("").includes("H")),
           pal: !!box.SQ_PAL.H, box };
}

for (const [iso, want] of [["2026-11-30T23:59:00", false], ["2026-12-01T00:00:00", true], ["2026-12-21T12:00:00", true],
                           ["2026-12-31T23:59:00", true], ["2027-01-01T00:00:00", false], ["2027-07-01T12:00:00", false]]) {
  const r = on(iso);
  check(r.hat === want && r.run === want && r.pal === want, `${iso.slice(0, 16)}: ${want ? "in the hat, standing and running" : "no hat"}`);
}

// the hat changes only the top of his head, and keeps every frame its size
const hatted = JSON.parse(py("import json; print(json.dumps(squirrel.hatted()))"));
const same = (a, b) => a.length === b.length && a.every((r, i) => r.length === b[i].length);
check(Object.keys(plain.f).every(k => same(plain.f[k], hatted.frames[k])), "every still frame keeps its size");
check(plain.r.frames.every((g, i) => same(g, hatted.run[i])), "every run frame keeps its size");
check(Object.keys(plain.f).every(k => plain.f[k].slice(9).join() === hatted.frames[k].slice(9).join()),
      "below his eye, he's as he was");

console.log(fails ? `\n${fails} HAT TEST(S) FAILED` : "\nALL HAT TESTS PASSED");
process.exit(fails ? 1 : 0);
