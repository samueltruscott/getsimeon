"""Simeon.mcpb: simeon-mcp as a Claude Desktop extension, so Simeon is in Claude's list of connectors, with his icon.

A .mcpb is a zip: manifest.json (MCPB manifest 0.3), the icon and the server. Double-clicked, Claude Desktop shows
what it is and installs it. The tool list in the manifest comes from the built server itself (tools/list), so it
can't drift from MCP/main.swift.

    python3 mcpb/make_mcpb.py <simeon-mcp binary> <out .mcpb>      (build.sh runs it)
"""
import datetime, json, os, re, subprocess, sys, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
BIN, OUT = sys.argv[1], sys.argv[2]
ICON = os.path.join(HERE, "..", "Resources", "MCPIcon.png")       # src/make_icon.py: the white tile


def version():
    """A release's tag (RELEASE, v2026.10.19 or the like) as semver; the repo's copy, today's date."""
    try:
        tag = open(os.path.join(HERE, "..", "..", "..", "RELEASE"), encoding="utf-8").readline().strip().lstrip("v")
    except OSError:
        tag = ""
    nums = [int(n) for n in re.findall(r"\d+", tag)[:3]]
    if len(nums) < 3:
        d = datetime.date.today()
        nums = [d.year, d.month, d.day]
    return ".".join(map(str, nums))


def tools():
    """The server's own list: asked as Claude Desktop will ask it."""
    msgs = [{"jsonrpc": "2.0", "id": 1, "method": "initialize",
             "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "make_mcpb", "version": "1"}}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}]
    out = subprocess.run([BIN], input="".join(json.dumps(m) + "\n" for m in msgs), capture_output=True, text=True,
                         timeout=30, env=dict(os.environ, SIMEON_DATA_DIR="/nonexistent")).stdout
    listed = next(r for r in map(json.loads, out.splitlines()) if r.get("id") == 2)["result"]["tools"]
    return [{"name": t["name"], "description": t["description"]} for t in listed]


manifest = {
    "manifest_version": "0.3",
    "name": "simeon",
    "display_name": "Simeon",
    "version": version(),
    "description": "Your Simeon study plans in Claude: today's work, quizzes from past papers, your weakest topics.",
    "long_description": (
        "Simeon, your study partner, inside Claude. Ask what's on today, be quizzed on your own plan's past-paper "
        "questions (the model answer only comes once you've tried), see your weakest topics, or open a page of "
        "the plan in Simeon.\n\nIt reads the plans and progress the Simeon app keeps on this Mac, and keeps only the marks you agree on: "
        "nothing is sent anywhere but to Claude, which you asked. Needs the Simeon app."),
    "author": {"name": "Simeon", "url": "https://getsimeon.com"},
    "homepage": "https://getsimeon.com",
    "support": "https://getsimeon.com/help",
    "privacy_policies": ["https://getsimeon.com/privacy"],
    "icon": "icon.png",
    "server": {
        "type": "binary",
        "entry_point": "server/simeon-mcp",
        "mcp_config": {"command": "${__dirname}/server/simeon-mcp", "args": [], "env": {}},
    },
    "tools": tools(),
    "keywords": ["study", "revision", "exams", "quiz", "simeon"],
    "compatibility": {"platforms": ["darwin"]},
}

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
with zipfile.ZipFile(OUT + ".tmp", "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("manifest.json", json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    z.write(ICON, "icon.png")
    info = zipfile.ZipInfo.from_file(BIN, "server/simeon-mcp")
    info.external_attr = (0o100755 << 16)            # still a program once unpacked
    info.compress_type = zipfile.ZIP_DEFLATED
    with open(BIN, "rb") as f:
        z.writestr(info, f.read())
os.replace(OUT + ".tmp", OUT)
print(f"Wrote {OUT} ({os.path.getsize(OUT):,} bytes): Simeon {manifest['version']}, {len(manifest['tools'])} tools")
