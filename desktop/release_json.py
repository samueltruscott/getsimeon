"""The Windows half of a release: the app's version from the release tag, and latest.json, which tells
installed copies there's a newer one (src-tauri/src/updates.rs). The GitHub check runs it; by hand:

    python3 desktop/release_json.py version v2026.10.15.2          → 2026.1015.2
    python3 desktop/release_json.py latest v2026.10.15.2 <setup.exe> [notes]   → latest.json beside it

latest.json, Simeon_<tag without its v>_x64-setup.exe (named with the tag's dots: the version inside is the
updater's) and its .sig all go on the release in
github.com/samueltruscott/getsimeon, beside Simeon.zip and Simeon.dmg.
"""
import datetime
import json
import re
import sys
from pathlib import Path

REPO = "https://github.com/samueltruscott/getsimeon/releases/download"


def version(tag: str) -> str:
    """A release tag as a version the updater can put in order: v2026.10.15.2 is 2026.1015.2.

    >>> version("v2026.10.15"), version("v2026.10.15.2"), version("v2027.01.03")
    ('2026.1015.0', '2026.1015.2', '2027.103.0')
    """
    m = re.fullmatch(r"v?(\d{4})\.(\d{2})\.(\d{2})(?:\.(\d+))?", tag.strip())
    if not m:
        raise SystemExit(f"not a release tag: {tag}")
    y, mo, d, n = m.groups()
    return f"{int(y)}.{int(mo)}{d}.{int(n or 0)}"


def latest(tag: str, exe: str, notes: str = "") -> Path:
    exe_p = Path(exe)
    sig = Path(str(exe_p) + ".sig").read_text().strip()
    doc = {
        "version": version(tag),
        "notes": notes,
        "pub_date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "platforms": {"windows-x86_64": {"signature": sig, "url": f"{REPO}/{tag}/{exe_p.name}"}},
    }
    out = exe_p.parent / "latest.json"
    out.write_text(json.dumps(doc, indent=2) + "\n")
    return out


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "version":
        print(version(a[1]))
    elif len(a) >= 3 and a[0] == "latest":
        print(latest(a[1], a[2], a[3] if len(a) > 3 else ""))
    else:
        print(__doc__)
        sys.exit(2)
