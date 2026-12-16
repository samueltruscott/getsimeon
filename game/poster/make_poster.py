"""The Simeon runs poster: Simeon mid-jump over an exam, on the product's dark page.

    python3 game/poster/make_poster.py     # → poster.html, simeon-runs-poster.png (3200 × 1800), simeon-runs.jpg (1600 × 900)

Minimal, like the game: one ground line, the obstacles in grey, one orange word. Simeon is drawn
from src/simeon_run.json, as everywhere else, and his motion blur is copies of him, never an
effect on him. The PNG is rendered with headless Chrome, the JPG (the page's link preview) with sips.
"""
import json
import pathlib
import subprocess

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

TEMPLATE = r"""<!doctype html>
<html><head><meta charset="utf-8"><title>Simeon runs poster</title>
<style>
html,body{margin:0;background:#262624}
#p{position:relative;width:1600px;height:900px;overflow:hidden;background:#262624;color:#FAF9F5;
  font-family:"Futura","Century Gothic","Jost",sans-serif}
canvas{position:absolute;inset:0;width:1600px;height:900px}
h1{position:absolute;left:96px;top:84px;margin:0;font-weight:500;font-size:92px;letter-spacing:-.03em;line-height:1.02}
h1 em{font-style:normal;color:#D97757}
.sub{position:absolute;left:100px;top:196px;font-size:28px;color:#B0ADA4}
.url{position:absolute;right:96px;bottom:70px;font:400 22px ui-monospace,"SF Mono",Menlo,monospace;color:#B0ADA4}
.key{position:absolute;left:100px;bottom:66px;font:400 20px ui-monospace,"SF Mono",Menlo,monospace;color:#B0ADA4;
  display:flex;align-items:center;gap:14px}
.key b{font-weight:400;color:#FAF9F5;border:1px solid #4D4D49;border-radius:8px;padding:7px 26px;background:#30302E}
</style></head>
<body><div id="p">
<canvas id="cv" width="3200" height="1800"></canvas>
<h1>Simeon <em>runs</em></h1>
<div class="sub">Jump over exams, Canvas and the rest.</div>
<div class="key"><b>space</b> to jump</div>
<div class="url">getsimeon.com/run</div>
</div>
<script>
const RUN = /*RUN*/;
const FUR = {B:"#af5e2d", D:"#8c4317", L:"#d6af97", M:"#d1a488", E:"#363636", K:"#000000"};
const UI = {P:"#B0ADA4", I:"#262624", R:"#E0857A"};
const cv = document.getElementById("cv"), g = cv.getContext("2d");
g.scale(2, 2);
const S = 12, GROUND = 690;

function draw(rows, x, y, col, s = S) {
  rows.forEach((r, j) => [...r].forEach((ch, i) => {
    const c = col[ch]; if (!c) return;
    g.fillStyle = c; g.fillRect(Math.round(x + i * s), Math.round(y + j * s), s, s);
  }));
}
const mirror = f => f.map(r => [...r].reverse().join(""));

// the same obstacles as the game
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
const READINGS = books([[2, 10, 1], [1, 12], [3, 9], [0, 13], [1, 12], [0, 14]]);

// the ground, and the specks on it
g.fillStyle = "#4D4D49"; g.fillRect(0, GROUND, 1600, 2);
let seed = 11; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
for (let i = 0; i < 70; i++) {
  g.fillStyle = "#3D3D3A";
  g.fillRect(Math.round(rnd() * 1600), GROUND + 12 + Math.round(rnd() * 34), 4 + Math.round(rnd() * 3) * 6, 2);
}

// what's in the way, with its name under it
function obstacle(rows, x, label) {
  const h = rows.length * S, w = Math.max(...rows.map(r => r.length)) * S;
  draw(rows, x, GROUND - h, UI);
  g.fillStyle = "#B0ADA4"; g.font = "20px ui-monospace, 'SF Mono', Menlo, monospace"; g.textAlign = "center";
  g.fillText(label, x + w / 2, GROUND + 74);
}
obstacle(READINGS, 150, "Readings");
obstacle(EXAM, 760, "Exam");
obstacle(LAPTOP, 1330, "Canvas");

// Simeon's jump: a parabola from where he took off to where he'll land
const frame = mirror(RUN.frames[2]), FW = RUN.w * S, FH = RUN.h * S;
const x0 = 420, x1 = 1020, peak = 248, base = GROUND - FH + 6;
const at = t => {
  const x = x0 + (x1 - x0) * t;
  return [x, base - (base - peak) * 4 * t * (1 - t)];
};
const T = 0.52;                                         // where he is now: just past the top, over the exam

// motion blur: copies of him along the arc behind, fading and softening
// (drawn once to its own canvas, so the blur is one image, not three hundred squares)
const him = document.createElement("canvas");
him.width = FW; him.height = FH;
frame.forEach((r, j) => [...r].forEach((ch, i) => {
  if (FUR[ch]) { const h = him.getContext("2d"); h.fillStyle = FUR[ch]; h.fillRect(i * S, j * S, S, S); }
}));
for (let k = 9; k >= 1; k--) {
  const t = T - k * 0.028, [x, y] = at(t);
  g.save();
  g.globalAlpha = 0.05 + (1 - k / 9) * 0.22;
  g.filter = `blur(${2 + k * 1.4}px)`;
  g.drawImage(him, Math.round(x), Math.round(y));
  g.restore();
}
// speed lines off his back
const [sx, sy] = at(T);
for (let i = 0; i < 9; i++) {
  const y = sy + 40 + i * 20 + Math.round(rnd() * 6), len = 120 + rnd() * 220, x = sx + 40 - len - rnd() * 40;
  const lg = g.createLinearGradient(x, 0, x + len, 0);
  lg.addColorStop(0, "rgba(176,173,164,0)"); lg.addColorStop(1, "rgba(176,173,164,.35)");
  g.fillStyle = lg; g.fillRect(Math.round(x), Math.round(y), Math.round(len), 3);
}
// the dotted arc ahead of him, to where he lands
g.fillStyle = "#4D4D49";
for (let t = T + 0.07; t <= 1.0; t += 0.045) {
  const [x, y] = at(t);
  g.fillRect(Math.round(x + FW * 0.55), Math.round(y + FH - 10), 6, 6);
}
// and him, sharp
draw(frame, sx, sy, FUR);
// his shadow on the ground, small because he's high
g.fillStyle = "rgba(0,0,0,.25)";
g.beginPath(); g.ellipse(sx + FW * 0.52, GROUND + 4, 110, 6, 0, 0, Math.PI * 2); g.fill();
</script>
</body></html>
"""


def main():
    run = json.loads((ROOT / "src" / "simeon_run.json").read_text())
    html = HERE / "poster.html"
    html.write_text(TEMPLATE.replace("/*RUN*/", json.dumps(run, separators=(",", ":"))))
    png = HERE / "simeon-runs-poster.png"
    subprocess.run([CHROME, "--headless=new", "--hide-scrollbars", "--window-size=1600,900",
                    "--force-device-scale-factor=2", "--virtual-time-budget=3000",
                    f"--screenshot={png}", html.as_uri()], check=True, capture_output=True)
    jpg = HERE / "simeon-runs.jpg"
    subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "88", "-Z", "1600", str(png), "--out", str(jpg)],
                   check=True, capture_output=True)
    print(f"→ {png.relative_to(ROOT)}, {jpg.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
