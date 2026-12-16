# -*- coding: utf-8 -*-
"""Build Simeon.app — a minimal macOS launcher bundle that opens Simeon.html in Chrome.

The HTML lives inside the bundle, so the .app is self-contained and can be moved
or pinned anywhere without breaking.
"""
import os, shutil, stat, plistlib

ROOT = os.path.normpath(os.path.join(
    os.path.dirname(os.path.abspath(__file__)), ".."))
APP = os.path.join(ROOT, "Simeon.app")
# Which artwork the Dock shows. Both are built by make_icon.py into assets/:
# "Simeon_grey.icns" (dark Dock tile) or "Simeon.icns" (white tile).
ICON_SOURCE = "Simeon_grey.icns"
CONTENTS = os.path.join(APP, "Contents")
MACOS = os.path.join(CONTENTS, "MacOS")
RES = os.path.join(CONTENTS, "Resources")

LAUNCHER = r'''#!/bin/bash
# Simeon — opens the trainer in Chrome, falling back to the default browser.
set -e
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../Resources" && pwd)"
PAGE="$HERE/Simeon.html"

if [ ! -f "$PAGE" ]; then
  osascript -e 'display alert "Simeon" message "Simeon.html is missing from the app bundle."'
  exit 1
fi

if open -a "Google Chrome" "$PAGE" 2>/dev/null; then
  exit 0
fi
# Chrome not installed — use whatever handles HTML
open "$PAGE"
'''

INFO = {
    "CFBundleName": "Simeon",
    "CFBundleDisplayName": "Simeon",
    "CFBundleIdentifier": "com.sam.simeon",
    "CFBundleExecutable": "Simeon",
    "CFBundleIconFile": "Simeon.icns",
    "CFBundlePackageType": "APPL",
    "CFBundleSignature": "????",
    "CFBundleVersion": "1.0",
    "CFBundleShortVersionString": "1.0",
    "CFBundleInfoDictionaryVersion": "6.0",
    "LSMinimumSystemVersion": "10.13",
    "NSHighResolutionCapable": True,
}


def has_network_resources(html):
    """Source citations and link-preview metadata do not load page resources."""
    from html.parser import HTMLParser
    import re
    network = re.compile(r"^\s*(?:https?:)?//")
    css_network = re.compile(r"(?:url\(\s*['\"]?|@import\s+['\"])(?:https?:)?//", re.I)

    class Resources(HTMLParser):
        external = False
        in_style = False

        def handle_starttag(self, tag, attrs):
            attrs = dict(attrs)
            self.in_style = tag == "style" or self.in_style
            values = [attrs.get(k, "") for k in ("src", "poster")]
            if tag == "link":
                values.append(attrs.get("href", ""))
            if tag == "object":
                values.append(attrs.get("data", ""))
            self.external |= any(network.search(v or "") is not None for v in values)
            self.external |= re.search(r"(?:^|[,\s])(?:https?:)?//", attrs.get("srcset", "")) is not None
            self.external |= css_network.search(attrs.get("style", "")) is not None

        def handle_endtag(self, tag):
            if tag == "style":
                self.in_style = False

        def handle_data(self, data):
            if self.in_style and css_network.search(data):
                self.external = True

    parser = Resources()
    parser.feed(html)
    return parser.external


def build():
    if os.path.isdir(APP):
        shutil.rmtree(APP)
    os.makedirs(MACOS)
    os.makedirs(RES)

    exe = os.path.join(MACOS, "Simeon")
    with open(exe, "w") as f:
        f.write(LAUNCHER)
    os.chmod(exe, os.stat(exe).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    with open(os.path.join(CONTENTS, "Info.plist"), "wb") as f:
        plistlib.dump(INFO, f)

    with open(os.path.join(CONTENTS, "PkgInfo"), "w") as f:
        f.write("APPL????")

    shutil.copy2(os.path.join(ROOT, "assets", ICON_SOURCE), os.path.join(RES, "Simeon.icns"))
    shutil.copy2(os.path.join(ROOT, "Simeon.html"), os.path.join(RES, "Simeon.html"))
    return APP


def verify():
    """Everything Finder and LaunchServices need in order to treat this as an app."""
    checks = []

    def ck(label, cond, detail=""):
        checks.append((label, bool(cond), detail))

    ck("bundle is a directory ending in .app", os.path.isdir(APP) and APP.endswith(".app"))
    ck("Contents/ exists", os.path.isdir(CONTENTS))
    ck("Contents/MacOS/ exists", os.path.isdir(MACOS))
    ck("Contents/Resources/ exists", os.path.isdir(RES))

    exe = os.path.join(MACOS, "Simeon")
    ck("executable present", os.path.isfile(exe))
    mode = os.stat(exe).st_mode if os.path.isfile(exe) else 0
    ck("executable bit set", bool(mode & stat.S_IXUSR), oct(stat.S_IMODE(mode)))
    if os.path.isfile(exe):
        first = open(exe).readline().strip()
        ck("has a shebang", first.startswith("#!"), first)

    plist_path = os.path.join(CONTENTS, "Info.plist")
    ck("Info.plist present", os.path.isfile(plist_path))
    if os.path.isfile(plist_path):
        pl = plistlib.load(open(plist_path, "rb"))
        ck("CFBundleExecutable matches the file on disk",
           pl.get("CFBundleExecutable") == "Simeon", pl.get("CFBundleExecutable", ""))
        ck("CFBundleIconFile matches the icns on disk",
           pl.get("CFBundleIconFile") == "Simeon.icns", pl.get("CFBundleIconFile", ""))
        ck("package type is APPL", pl.get("CFBundlePackageType") == "APPL")
        ck("has a bundle identifier", bool(pl.get("CFBundleIdentifier")),
           pl.get("CFBundleIdentifier", ""))
        ck("retina flag set", pl.get("NSHighResolutionCapable") is True)

    icns = os.path.join(RES, "Simeon.icns")
    ck("icon bundled", os.path.isfile(icns))
    if os.path.isfile(icns):
        ck("icon is a real icns", open(icns, "rb").read(4) == b"icns")

    page = os.path.join(RES, "Simeon.html")
    ck("app page bundled", os.path.isfile(page))
    if os.path.isfile(page):
        h = open(page, encoding="utf-8").read()
        ck("page is the real app", "<title>Simeon</title>" in h and "function vHome" in h,
           f"{len(h):,} chars")
        ck("page is self-contained (loads nothing from the network)",
           not has_network_resources(h))

    ck("PkgInfo present", os.path.isfile(os.path.join(CONTENTS, "PkgInfo")))

    bad = [c for c in checks if not c[1]]
    for label, good, detail in checks:
        print(f"  {'OK  ' if good else 'FAIL'} {label}{('  → ' + str(detail)) if detail else ''}")
    return len(bad)


if __name__ == "__main__":
    build()
    print("Simeon.app built\n")
    fails = verify()
    print("\n" + ("bundle structure valid" if fails == 0 else f"{fails} PROBLEM(S)"))
