"""Simeon's run cycle, as pixel grids: brand/sprites/simeon-run-sheet.png (five 52×52 frames,
one above the other, on white) → src/simeon_run.json.

The frames are cut to the one box they all fit (31×19), so his feet stay on the same line from
frame to frame; "ox"/"oy" say where his still frames (src/simeon_frames.json, 26×16) sit in that
box, so standing and running share the same feet too. Letters are the palette's, as in
simeon_frames.json. Run it again if the sheet changes.
"""
import json, os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SHEET = os.path.join(HERE, "..", "brand", "sprites", "simeon-run-sheet.png")
OUT = os.path.join(HERE, "simeon_run.json")
LETTER = {(175, 94, 45): "B", (140, 67, 23): "D", (214, 175, 151): "L",
          (209, 164, 136): "M", (54, 54, 54): "E", (0, 0, 0): "K"}

im = Image.open(SHEET).convert("RGB")
size = im.size[0]
frames = [im.crop((0, k * size, size, (k + 1) * size)) for k in range(im.size[1] // size)]
cells = [[(x, y) for y in range(size) for x in range(size) if f.getpixel((x, y)) != (255, 255, 255)] for f in frames]
x0 = min(x for c in cells for x, _ in c); x1 = max(x for c in cells for x, _ in c)
y0 = min(y for c in cells for _, y in c); y1 = max(y for c in cells for _, y in c)
grids = [["".join(LETTER.get(f.getpixel((x, y)), ".") for x in range(x0, x1 + 1)) for y in range(y0, y1 + 1)]
         for f in frames]

# the first frame is his standing pose: find where idleA sits in it
idle = json.load(open(os.path.join(HERE, "simeon_frames.json")))["idleA"]
w, h = len(grids[0][0]), len(grids[0])
best = None
for oy in range(h - len(idle) + 1):
    for ox in range(w - len(idle[0]) + 1):
        hit = sum(grids[0][oy + y][ox + x] == idle[y][x] for y in range(len(idle)) for x in range(len(idle[0])))
        if best is None or hit > best[0]: best = (hit, ox, oy)
json.dump({"w": w, "h": h, "ox": best[1], "oy": best[2], "ms": 100, "frames": grids}, open(OUT, "w"), indent=1)
print(f"src/simeon_run.json: {len(grids)} frames, {w}×{h}, still frames at ({best[1]}, {best[2]})")
