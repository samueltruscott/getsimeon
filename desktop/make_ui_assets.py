"""The window's copy of Simeon's sprite: his idle frames and colours, from the files the study page
is drawn from (src/simeon_frames.json, src/squirrel.py's PALETTE). Run again when either changes.

    python3 desktop/make_ui_assets.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src"))
import squirrel  # noqa: E402  (his Christmas hat, worn 1 to 31 December)
frames = json.loads((ROOT / "src/simeon_frames.json").read_text())
pal = eval(re.search(r"PALETTE = (\{.*?\})", (ROOT / "src/squirrel.py").read_text(), re.S).group(1))
out = {"frames": {k: frames[k] for k in ("idleA", "idleB", "runA", "runB")}, "pal": pal}
(ROOT / "desktop/ui/simeon-sprite.js").write_text(
    "// Simeon's frames and colours, from src/simeon_frames.json and src/squirrel.py (made by desktop/make_ui_assets.py)\n"
    "window.SIMEON_SPRITE = " + json.dumps(out) + ";\n"
    + squirrel.hat_js("SIMEON_SPRITE.frames", "SIMEON_SPRITE.pal", run=None) + "\n")
print("desktop/ui/simeon-sprite.js")
# Simeon runs, to play while a plan is built: nothing loaded from the web, so it plays offline too
(ROOT / "desktop/ui/run-game.html").write_text((ROOT / "game/run.html").read_text(encoding="utf-8"), encoding="utf-8")
print("desktop/ui/run-game.html")
