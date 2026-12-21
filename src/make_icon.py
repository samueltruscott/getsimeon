# -*- coding: utf-8 -*-
"""Build Simeon's icons: the app icons (1024 PNG + macOS .icns, white and grey), the
browser-tab favicon, the iOS home-screen icon, the link-preview image, and the
Chrome extension's icons."""
import json, sys, os, struct, base64, io
from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMES = json.load(open(os.path.join(HERE, "simeon_frames.json")))
PAL = {"B": (175, 94, 45), "D": (140, 67, 23), "L": (214, 175, 151),
       "M": (209, 164, 136), "E": (54, 54, 54), "K": (0, 0, 0)}
GRID = FRAMES["idleA"]
sys.path.insert(0, HERE)
import squirrel  # noqa: E402  (his Christmas hat)
HAT_PAL = {k: tuple(int(v[i:i + 2], 16) for i in (1, 3, 5)) for k, v in squirrel.HAT["palette"].items()}
GW, GH = len(GRID[0]), len(GRID)          # 26 x 16

# His acorn (7x8, the one he chases in the app), set down in front of his nose,
# on the ground his feet stand on.
ACORN = json.load(open(os.path.join(HERE, "props.json")))["acorn"]
ACORN_PAL = {"S": (92, 58, 21), "D": (140, 67, 23), "C": (217, 160, 91)}
GAP = 2
WITH_ACORN = [(ACORN[y - (GH - len(ACORN))] if y >= GH - len(ACORN) else "." * len(ACORN[0]))
              + "." * GAP + GRID[y] for y in range(GH)]


def sprite(scale, grid=GRID, pal=PAL):
    """Nearest-neighbour render of a pixel grid (Simeon by default) at an exact integer scale."""
    im = Image.new("RGBA", (len(grid[0]) * scale, len(grid) * scale), (0, 0, 0, 0))
    px = im.load()
    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            c = pal.get(ch)
            if not c:
                continue
            for dy in range(scale):
                for dx in range(scale):
                    px[x * scale + dx, y * scale + dy] = c + (255,)
    return im


def icon(size, tile_frac=0.94, sprite_frac=0.88, edge=True):
    """White rounded tile with Simeon centred. Transparent outside the tile."""
    S = 4                                   # supersample for a clean rounded edge
    W = size * S
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    tile = int(W * tile_frac)
    off = (W - tile) // 2
    radius = int(tile * 0.2237)             # macOS squircle-ish
    d.rounded_rectangle([off, off, off + tile, off + tile], radius=radius,
                        fill=(255, 255, 255, 255),
                        outline=(232, 230, 224, 255) if edge else None,
                        width=max(2, W // 220) if edge else 0)

    # largest integer sprite scale that fits the target width
    target_w = tile * sprite_frac
    scale = max(1, int(target_w // GW))
    sp = sprite(scale)
    if sp.width > target_w:                 # never overflow the tile
        scale = max(1, scale - 1)
        sp = sprite(scale)
    im.alpha_composite(sp, ((W - sp.width) // 2, (W - sp.height) // 2))

    return im.resize((size, size), Image.LANCZOS)


def grey_icon(size, grid=GRID, pal=PAL, top=(58, 58, 60), bottom=(30, 30, 32)):
    """Dark-grey Dock tile with Simeon centred, on Apple's macOS icon grid.

    Apple's template puts an 824px body inside a 1024px canvas with a soft
    shadow baked in; following it is what makes the icon sit at the same size
    as every other app in the Dock. The tile is lit from above — a slightly
    lighter top, a darker bottom, and a thin bright rim along the top edge.
    """
    S = 4
    W = size * S
    body = int(W * 824 / 1024)
    off = (W - body) // 2
    radius = int(body * 0.2237)

    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # soft drop shadow, as in Apple's template
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [off, off + W // 90, off + body, off + body + W // 90],
        radius=radius, fill=(0, 0, 0, 105))
    im.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(W // 55)))

    # the tile: vertical gradient, clipped to the squircle
    grad = Image.new("RGBA", (1, body))
    for y in range(body):
        t = y / (body - 1)
        grad.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,))
    grad = grad.resize((body, body))
    mask = Image.new("L", (body, body), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, body - 1, body - 1], radius=radius, fill=255)
    tile = Image.new("RGBA", (body, body), (0, 0, 0, 0))
    tile.paste(grad, (0, 0), mask)

    # thin light rim along the top edge, fading out by the middle
    rim = Image.new("RGBA", (body, body), (0, 0, 0, 0))
    rw = max(2, W // 300)
    ImageDraw.Draw(rim).rounded_rectangle([0, 0, body - 1, body - 1], radius=radius,
                                          outline=(255, 255, 255, 46), width=rw)
    fade = Image.new("L", (1, body))
    for y in range(body):
        fade.putpixel((0, y), max(0, int(255 * (1 - y / (body * 0.55)))))
    rim.putalpha(Image.composite(rim.getchannel("A"), Image.new("L", (body, body), 0),
                                 fade.resize((body, body))))
    tile.alpha_composite(rim)

    # a faint dark hairline so the tile holds its edge on a dark Dock
    edge = Image.new("RGBA", (body, body), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle([0, 0, body - 1, body - 1], radius=radius,
                                           outline=(0, 0, 0, 90), width=max(1, W // 700))
    tile.alpha_composite(edge)
    im.alpha_composite(tile, (off, off))

    # Simeon at the largest whole-pixel scale that fits ~78% of the body
    target_w = body * 0.78
    scale = max(1, int(target_w // len(grid[0])))
    sp = sprite(scale, grid, pal)
    im.alpha_composite(sp, ((W - sp.width) // 2, (W - sp.height) // 2))

    return im.resize((size, size), Image.LANCZOS)


def mac_icon(size):
    """The Mac app's icon where macOS can't use AppIcon.icon (before macOS 26), and in the
    disk image: the same tile, as dark as the icon below's dark appearance."""
    return grey_icon(size, top=(32, 32, 32), bottom=(15, 15, 15))


def write_mac_icon(folder):
    """The Mac app's icon for macOS 26 and later, which follows the Mac's light or dark mode
    by itself: an Icon Composer document (open it in Xcode's Icon Composer) that build.sh
    compiles. Simeon is a layer of his own over the two tiles, on macOS's own shadow; no
    translucency or highlight, so he stays as drawn."""
    os.makedirs(os.path.join(folder, "Assets"), exist_ok=True)
    W = 1024
    sp = sprite(int(W * 0.8) // GW)
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    im.alpha_composite(sp, ((W - sp.width) // 2, (W - sp.height) // 2))
    im.save(os.path.join(folder, "Assets", "simeon.png"), optimize=True)

    def lit(top, bottom):
        grey = lambda v: f"srgb:{v:.5f},{v:.5f},{v:.5f},1.00000"
        return {"linear-gradient": [grey(top), grey(bottom)],
                "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}
    doc = {"fill-specializations": [{"value": lit(1, 0.96)},
                                    {"appearance": "dark", "value": lit(0.125, 0.059)}],
           "groups": [{"layers": [{"glass": True, "image-name": "simeon.png", "name": "simeon"}],
                       "shadow": {"kind": "neutral", "opacity": 0.5},
                       "specular": False,
                       "translucency": {"enabled": False, "value": 0.5}}],
           "supported-platforms": {"squares": "shared"}}
    with open(os.path.join(folder, "icon.json"), "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


def favicon(size=32):
    """The tab icon: all of Simeon, at his own pixel size, on a clear background.

    32 px because that is what a Retina tab draws (16 pt), so it is shown exactly as
    drawn. Chrome smooths any favicon it has to shrink, which blurs pixel art, but it
    scales small ones up by whole pixels — so starting small is what keeps him sharp."""
    sp = sprite(size // GW)
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    im.alpha_composite(sp, ((size - sp.width) // 2, (size - sp.height) // 2))
    return im


def lit_tile(size, top, bottom):
    """A square tile in one grey, lighter at the top. A Bayer pattern keeps so few greys
    from banding, and is the same on every build."""
    BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    im = Image.new("RGB", (size, size))
    px = im.load()
    for y in range(size):
        v = top + (bottom - top) * y / (size - 1)
        for x in range(size):
            g = min(255, int(v + (BAYER[y % 4][x % 4] + 0.5) / 16))
            px[x, y] = (g, g, g)
    return im


def touch_sprite(size):
    """Simeon for a home-screen icon, in half-pixel steps, so he fills as much of the tile
    as iOS's own icons do: 5 px a square is too small, 6 too big."""
    sp = sprite(int(size * 0.8 * 2) // GW)
    return sp.resize((sp.width // 2, sp.height // 2), Image.BOX)


def touch_icon(size=180):
    """The iOS home-screen icon. Opaque, because iOS fills transparency with black, and
    square, because iOS rounds the corners itself. Simeon on white, lit from above, standing
    a little off the tile on a soft shadow, as iOS's own icons do; he stays as drawn."""
    im = lit_tile(size, 255, 249)
    sp = touch_sprite(size)
    x, y = (size - sp.width) // 2, (size - sp.height) // 2
    for blur, drop, strength in ((0.008, 0.008, 0.2), (0.03, 0.028, 0.2)):
        shadow = Image.new("L", (size, size), 0)
        shadow.paste(sp.getchannel("A"), (x, y + round(size * drop)))
        shadow = shadow.filter(ImageFilter.GaussianBlur(size * blur)).point(lambda a: int(a * strength))
        im.paste((40, 30, 24), (0, 0), shadow)
    im.paste(sp, (x, y), sp)
    return im


def touch_icon_dark(size=180):
    """The iOS home-screen icon for a phone in dark mode: near-black, lit from above like
    iOS's own dark icons, with a thin light rim along the top. Opaque and square like
    touch_icon, so the rim follows the corners iOS will cut (its 22.37% radius)."""
    im = lit_tile(size, 32, 15)

    S = 4
    W = size * S
    rim = Image.new("L", (W, W), 0)
    ImageDraw.Draw(rim).rounded_rectangle([0, 0, W - 1, W - 1], radius=int(W * 0.2237),
                                          outline=255, width=max(S, int(W * 0.012)))
    rim = rim.filter(ImageFilter.GaussianBlur(W * 0.006)).resize((size, size), Image.LANCZOS)
    # strong at the top, gone by the middle, and only a trace along the bottom
    fade = Image.new("L", (1, size))
    for y in range(size):
        t = y / (size - 1)
        fade.putpixel((0, y), int(255 * max(0.3 * (1 - t / 0.5) ** 2 if t < 0.5 else 0, 0.14 * max(0, (t - 0.5) * 2))))
    alpha = ImageChops.multiply(rim, fade.resize((size, size)))
    im.paste((255, 255, 255), (0, 0), alpha)

    sp = touch_sprite(size)
    im.paste(sp, ((size - sp.width) // 2, (size - sp.height) // 2), sp)
    return im


def mono_icon(size):
    """Android's themed icon: Simeon in one colour, which the launcher replaces (only the
    alpha counts), his eye cut out so he keeps it. Within the middle 66% that launchers
    don't crop, at a whole number of pixels."""
    grid = [row.replace("E", ".") for row in GRID]
    sp = sprite(max(1, int(size * 0.66) // GW), grid, {k: (255, 255, 255) for k in PAL})
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    im.alpha_composite(sp, ((size - sp.width) // 2, (size - sp.height) // 2))
    return im


def app_icons(size=80):
    """The app's two icons, small, for the study page's Open the Simeon app button: the white
    tile (light theme) and the Mac app's dark tile cut to its body (dark theme)."""
    light = icon(size)
    grey = mac_icon(1024)
    k = (1024 - 824) // 2                   # Apple's grid: an 824px body in the 1024px canvas
    dark = grey.crop((k, k, 1024 - k, 1024 - k)).resize((size, size), Image.LANCZOS)
    return light, dark


def write_b64(im, name):
    buf = io.BytesIO(); im.save(buf, "PNG", optimize=True)
    b64 = base64.b64encode(buf.getvalue()).decode()
    open(os.path.join(HERE, name), "w").write(b64)
    return len(b64)


def build_icns(master, path):
    """Minimal .icns writer — a container of PNG entries keyed by type code."""
    entries = [(b"icp4", 16), (b"icp5", 32), (b"icp6", 64),
               (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024),
               (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
    blobs = []
    for code, sz in entries:
        buf = io.BytesIO()
        (master if sz == master.width else master.resize((sz, sz), Image.LANCZOS)).save(buf, "PNG")
        data = buf.getvalue()
        blobs.append(code + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(blobs)
    with open(path, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)
    return len(entries), os.path.getsize(path)


def write_sprite_swift(local):
    """The Mac app's Simeon, pixel for pixel: SimeonSprite.swift, from simeon_frames.json (still)
    and simeon_run.json (the run cycle, five frames in a 31×19 box)."""
    run = json.load(open(os.path.join(HERE, "simeon_run.json")))
    names = ["idleA", "idleB", "runA", "runB"]
    grids = "\n".join(
        "        .%s: [\n%s\n        ],"
        % (name, "\n".join(f'            "{r}",' for r in FRAMES[name]))
        for name in names)
    grids += "\n" + "\n".join(
        "        .run%d: [\n%s\n        ]," % (k + 1, "\n".join(f'            "{r}",' for r in g))
        for k, g in enumerate(run["frames"]))
    cases = ", ".join(names + [f"run{k + 1}" for k in range(len(run["frames"]))])
    hat = squirrel.hatted()
    hat_grids = "\n".join(
        "        .%s: [\n%s\n        ]," % (name, "\n".join(f'            "{r}",' for r in hat["frames"][name]))
        for name in names)
    hat_grids += "\n" + "\n".join(
        "        .run%d: [\n%s\n        ]," % (k + 1, "\n".join(f'            "{r}",' for r in g))
        for k, g in enumerate(hat["run"]))
    pal = ", ".join(f'"{k}": 0x{r:02X}{g:02X}{b:02X}' for k, (r, g, b) in {**PAL, **HAT_PAL}.items())
    open(os.path.join(local, "Sources", "SimeonSprite.swift"), "w").write(f'''import SwiftUI

/// Simeon himself, pixel for pixel: his still frames, and his run cycle (five frames in a bigger
/// box, from brand/sprites/simeon-run.gif).
/// Written by src/make_icon.py from src/simeon_frames.json and src/simeon_run.json — don't edit.
enum SimeonFrame: String, CaseIterable {{
    case {cases}
    /// The run cycle, frame n (any n: it goes round).
    static func run(_ n: Int) -> SimeonFrame {{
        let all: [SimeonFrame] = [{", ".join(f".run{k + 1}" for k in range(len(run["frames"])))}]
        return all[((n % all.count) + all.count) % all.count]
    }}
}}

struct SimeonSprite: View {{
    var pixel: CGFloat = 4
    var frame: SimeonFrame = .idleA
    /// The grids are drawn facing left; mirrored, as on the study app's home screen.
    var facingRight: Bool = true
    /// Drawn in the run's box, so standing and running take the same space and share the same
    /// feet: for anything that runs. Off, a still frame is its own size, as before.
    var boxed: Bool = false

    static let pixelsWide = {GW}, pixelsTall = {GH}
    /// The run's box, and where a still frame sits in it.
    static let boxWide = {run["w"]}, boxTall = {run["h"]}, boxX = {run["ox"]}, boxY = {run["oy"]}

    static let grids: [SimeonFrame: [String]] = [
{{GRIDS}}
    ]
    /// The same frames in his Christmas hat (src/simeon_hat.json), worn from hatFrom to hatTo (month × 100 + day).
    static let hatGrids: [SimeonFrame: [String]] = [
{{HATGRIDS}}
    ]
    static let hatFrom = {hat["from"]}, hatTo = {hat["to"]}
    /// Whether he wears the hat on this day, by the Mac's own calendar.
    static func hatOn(_ date: Date = Date()) -> Bool {{
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        let md = (c.month ?? 0) * 100 + (c.day ?? 0)
        return md >= hatFrom && md <= hatTo
    }}
    /// His frames for today: in the hat in December.
    static var today: [SimeonFrame: [String]] {{ hatOn() ? hatGrids : grids }}
    static let palette: [Character: UInt32] = [{pal}]

    var body: some View {{
        let rows = Self.today[frame] ?? Self.grids[.idleA]!
        let isRun = frame.rawValue.hasPrefix("run") && rows[0].count == Self.boxWide
        let w = boxed ? Self.boxWide : rows[0].count
        let h = boxed ? Self.boxTall : rows.count
        let dx = boxed && !isRun ? Self.boxX : 0, dy = boxed && !isRun ? Self.boxY : 0
        Canvas {{ ctx, _ in
            for (y, row) in rows.enumerated() {{
                for (x, ch) in row.enumerated() {{
                    guard let hex = Self.palette[ch] else {{ continue }}
                    let color = Color(red: Double((hex >> 16) & 0xFF) / 255,
                                      green: Double((hex >> 8) & 0xFF) / 255,
                                      blue: Double(hex & 0xFF) / 255)
                    let bx = x + dx
                    let fx = (facingRight ? CGFloat(w - 1 - bx) : CGFloat(bx)) * pixel
                    ctx.fill(Path(CGRect(x: fx, y: CGFloat(y + dy) * pixel, width: pixel, height: pixel)),
                             with: .color(color))
                }}
            }}
        }}
        .frame(width: CGFloat(w) * pixel, height: CGFloat(h) * pixel)
        .accessibilityHidden(true)
    }}
}}
'''.replace("{GRIDS}", grids).replace("{HATGRIDS}", hat_grids))


def write_hat_icons(res):
    """His Dock icon in the Christmas hat, which the Mac app shows while it runs in December
    (ChristmasHat.swift): the two tiles of AppIcon.icon, light and dark."""
    grid, pal = squirrel.hatted()["frames"]["idleA"], {**PAL, **HAT_PAL}
    for name, top, bottom in (("light", (255, 255, 255), (245, 245, 245)), ("dark", (32, 32, 32), (15, 15, 15))):
        grey_icon(512, grid, pal, top=top, bottom=bottom).save(os.path.join(res, f"AppIcon-hat-{name}.png"), optimize=True)


if __name__ == "__main__" and sys.argv[1:] == ["--hat"]:
    write_hat_icons(os.path.join(HERE, "..", "local", "mac-app", "Resources"))
    sys.exit(0)

if __name__ == "__main__" and sys.argv[1:] == ["--sprite"]:
    write_sprite_swift(os.path.join(HERE, "..", "local", "mac-app"))
    sys.exit(0)

if __name__ == "__main__":
    OUT = os.path.join(HERE, "..", "assets")

    master = icon(1024)
    master.save(os.path.join(OUT, "Simeon_icon.png"))

    n, size = build_icns(master, os.path.join(OUT, "Simeon.icns"))
    print(f"Simeon_icon.png  1024x1024")
    print(f"Simeon.icns      {n} sizes, {size:,} bytes")

    # the grey Dock-style variant — this is the one the .app uses
    grey = grey_icon(1024)
    grey.save(os.path.join(OUT, "Simeon_icon_grey.png"))
    n, size = build_icns(grey, os.path.join(OUT, "Simeon_grey.icns"))
    print(f"Simeon_icon_grey.png  1024x1024")
    print(f"Simeon_grey.icns {n} sizes, {size:,} bytes")

    # the browser-tab icon — all of him, on a clear background
    fav = favicon(32)
    assert all(fav.getpixel(c)[3] == 0 for c in [(0, 0), (31, 0), (0, 31), (31, 31)])
    fav.save(os.path.join(OUT, "Simeon_favicon.png"))
    print(f"favicon.txt      {write_b64(fav, 'favicon.txt'):,} chars of base64 (32x32, clear)")

    # the app's icon on the study page's Open the Simeon app button, one for each theme
    al, ad = app_icons()
    print(f"appicon-*.txt    {write_b64(al, 'appicon-light.txt'):,} + {write_b64(ad, 'appicon-dark.txt'):,} chars of base64 (80x80)")

    # the iOS home-screen icon — a separate image, since it must not be transparent
    tl = touch_icon(180)
    tl.save(os.path.join(OUT, "Simeon_touch.png"), optimize=True)
    print(f"touchicon.txt    {write_b64(tl, 'touchicon.txt'):,} chars of base64 (180x180)")
    # and for a phone in dark mode, which the phone page offers as it's added (and the brand kit copies)
    td = touch_icon_dark(180)
    td.save(os.path.join(OUT, "Simeon_touch_dark.png"), optimize=True)
    print(f"touchicon-dark.txt {write_b64(td, 'touchicon-dark.txt'):,} chars of base64 (180x180)")

    # Android's themed icon, named in site/phone.webmanifest
    SITE = os.path.join(HERE, "..", "site")
    for sz in (192, 512):
        mono_icon(sz).save(os.path.join(SITE, f"icon-mono-{sz}.png"), optimize=True)
    print("site/icon-mono-* 192, 512 (one colour, for Android's themed icons)")

    # The Simeon Chrome extension. The toolbar draws 16 pt, so it gets the tab icon —
    # 32 px, exact on Retina — and a 16 px copy for 1x screens. The extensions page
    # and install prompt use 48 and 128: the grey Dock tile, like Simeon.app.
    EXT = os.path.join(HERE, "..", "extension", "icons")
    os.makedirs(EXT, exist_ok=True)
    fav.save(os.path.join(EXT, "icon32.png"))
    fav.resize((16, 16), Image.BOX).save(os.path.join(EXT, "icon16.png"))
    for sz in (48, 128):
        grey_icon(sz).save(os.path.join(EXT, f"icon{sz}.png"))
    print("extension/icons  16, 32 (clear), 48, 128 (grey tile)")

    # The Mac app in ../local: all of Simeon on the dark Dock tile, the same icon as
    # Simeon.app — both are Simeon. The variant with the acorn at his feet, which used to
    # tell the two apart, is still written beside it and can be swapped back in by name.
    # The app's own Simeon comes from SimeonSprite.swift, written below from these frames.
    LOCAL = os.path.join(HERE, "..", "local", "mac-app")
    RES = os.path.join(LOCAL, "Resources")
    mac = mac_icon(1024)
    mac.save(os.path.join(RES, "AppIcon.png"))
    build_icns(mac, os.path.join(RES, "AppIcon.icns"))
    write_mac_icon(os.path.join(RES, "AppIcon.icon"))
    write_hat_icons(RES)
    acorn = grey_icon(1024, WITH_ACORN, {**PAL, **ACORN_PAL})
    acorn.save(os.path.join(RES, "AppIcon-acorn.png"))
    build_icns(acorn, os.path.join(RES, "AppIcon-acorn.icns"))
    write_sprite_swift(LOCAL)
    print("local/mac-app    AppIcon.icon (light and dark), AppIcon.icns + .png (dark tile), AppIcon-acorn.* kept, SimeonSprite.swift")
    # Simeon in Claude Desktop's list of connectors (the .mcpb, mcpb/make_mcpb.py): the white tile, which reads at
    # the menu's 20 pt on its dark background where the grey one disappears
    icon(512).save(os.path.join(RES, "MCPIcon.png"), optimize=True)
    print("local/mac-app    MCPIcon.png (white tile, 512) for Simeon.mcpb")

    # The link-preview image that WhatsApp, iMessage, Slack and the rest fetch.
    # It has to live at a real URL and be fully opaque — transparency renders as
    # black in most chat apps, which would eat the rounded corners.
    og = Image.new("RGB", (600, 600), (38, 38, 36))     # the app's own background
    tile = icon(600)
    og.paste(tile, (0, 0), tile)
    og_path = os.path.join(HERE, "..", "og.png")
    og.save(og_path, optimize=True)
    print(f"og.png           600x600, {os.path.getsize(og_path):,} bytes")
