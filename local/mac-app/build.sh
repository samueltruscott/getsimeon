#!/bin/bash
# Build "Simeon.app" using only the installed Swift toolchain.
# Usage: ./build.sh            (debug)
#        ./build.sh release    (release/optimised)
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-debug}"
APP_NAME="Simeon"                            # what the app calls itself
FILE_NAME="Simeon"
MENU_NAME="Simeon"
BIN_NAME="CourseContext"

# SIMEON_ARCH=x86_64 builds the Intel version (Simeon-Intel.zip): the app, and its Python from .python-x86_64
ARCH_ARGS=()
PYDIR=".python"
if [ -n "${SIMEON_ARCH:-}" ] && [ "$SIMEON_ARCH" != "$(uname -m)" ]; then
  ARCH_ARGS=(--arch "$SIMEON_ARCH"); PYDIR=".python-$SIMEON_ARCH"
fi
echo "== swift build ($CONFIG${SIMEON_ARCH:+, $SIMEON_ARCH})"
swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}

BIN_PATH="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)/$BIN_NAME"
APP_DIR="build/$FILE_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RES_DIR="$APP_DIR/Contents/Resources"

echo "== assembling $APP_DIR"
rm -rf "$APP_DIR"
# The app used to be called "Simeon - Study on Auto-pilot". A copy left behind still
# opens, with old code and its own permission grants — so take it with the rename.
rm -rf "build/Simeon - Study on Auto-pilot.app"
mkdir -p "$MACOS_DIR" "$RES_DIR" "$RES_DIR/en.lproj" "$RES_DIR/sv.lproj"
# the app's name in each language (the same), which is also what makes each one count
for l in en sv; do printf '"CFBundleDisplayName" = "%s";\n' "$APP_NAME" > "$RES_DIR/$l.lproj/InfoPlist.strings"; done
cp "$BIN_PATH" "$MACOS_DIR/$FILE_NAME"
# simeon-mcp, the MCP server the student's own Claude or Codex starts (MCP/main.swift): beside the app, so it updates with it
cp "$(dirname "$BIN_PATH")/SimeonMCP" "$MACOS_DIR/simeon-mcp"
# …and the skill that tells an assistant how to study with it (MCP/SKILL.md), for Settings to put in ~/.agents/skills
# (Codex) and ~/.claude/skills (Claude Code)
mkdir -p "$RES_DIR/simeon-skill" && cp MCP/SKILL.md "$RES_DIR/simeon-skill/SKILL.md"

# App icon (written by ../../src/make_icon.py)
ICON_LINE=""
if [ -f "Resources/AppIcon.icns" ]; then
  cp "Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"
  ICON_LINE="    <key>CFBundleIconFile</key>      <string>AppIcon</string>"
fi
# his Dock icon in a Christmas hat, which the app shows itself while it runs in December (ChristmasHat.swift)
for f in Resources/AppIcon-hat-light.png Resources/AppIcon-hat-dark.png; do [ -f "$f" ] && cp "$f" "$RES_DIR/"; done
# …and on macOS 26 and later, the one that follows light and dark by itself. It takes Xcode's actool;
# without it the app keeps the icon above, and make_distributable won't release a copy like that.
if [ -d "Resources/AppIcon.icon" ]; then
  CAR_DIR="$(mktemp -d)"
  if xcrun actool "Resources/AppIcon.icon" --compile "$CAR_DIR" --platform macosx --minimum-deployment-target 14.0 \
       --app-icon AppIcon --output-partial-info-plist "$CAR_DIR/partial.plist" >/dev/null 2>&1 && [ -f "$CAR_DIR/Assets.car" ]; then
    cp "$CAR_DIR/Assets.car" "$RES_DIR/Assets.car"
    ICON_LINE="$ICON_LINE
    <key>CFBundleIconName</key>      <string>AppIcon</string>"
  else
    echo "(no actool from Xcode 26 or later — the icon won't follow light and dark)"
  fi
  rm -rf "$CAR_DIR"
fi

# The Canvas export runs the Chrome extension's own mapper.js in a web view, so the
# app carries a copy of it, JSZip, and the bridge that stands in for chrome.* — one
# source of truth in extension/, copied in at build time. A copy handed out has no extension/
# (it isn't released): make_distributable puts those two files in Resources/canvas/ instead.
for f in "Resources/canvas-bridge.js" "../../extension/lib/jszip.min.js" "../../extension/mapper.js"; do
  [ -f "$f" ] || f="Resources/canvas/$(basename "$f")"
  if [ -f "$f" ]; then cp "$f" "$RES_DIR/"; else echo "(missing $f — Canvas export will not work)"; fi
done

# The assistants' app icons, for the walk-through's What AI do you have access to? (Onboarding.swift)
if [ -d "Resources/assistants" ]; then ditto "Resources/assistants" "$RES_DIR/assistants"; fi

# Simeon runs, the game from getsimeon.com, to play while a plan is built (WhileYouWait.swift):
# game/run.html, made by game/make_run.py, so redrawing Simeon there changes it here too.
if [ -f "../../game/run.html" ]; then cp "../../game/run.html" "$RES_DIR/run-game.html"; else echo "(missing game/run.html — no game while a plan builds)"; fi

# The engine's own Python, so the app runs the engine on a Mac with no Python set up
# (see bundle-python.sh). At launch the app points local/.venv at it, unless that is a
# venv of your own. SIMEON_NO_PYTHON=1 builds without it.
if [ -z "${SIMEON_NO_PYTHON:-}" ] && ./bundle-python.sh; then
  ditto "$PYDIR/python" "$RES_DIR/python"
fi

# Which Simeon this is, for Finder and About: a release build's tag (RELEASE, written by
# make_distributable.py); built from the repo, 0.
SHORT_VERSION="$( { sed -n '1s/^v//p' ../../RELEASE 2>/dev/null || true; } | tr -cd '0-9.')"
SHORT_VERSION="${SHORT_VERSION:-0}"
BUILD_VERSION="$SHORT_VERSION"            # numbers only, as macOS expects; About adds the commit

# Concrete Info.plist (the Resources/Info.plist uses xcodebuild $() vars).
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>      <string>$FILE_NAME</string>
    <!-- unchanged through the rename: it is the preferences domain, and renaming it
         would lose every setting the app has saved. -->
    <key>CFBundleIdentifier</key>      <string>com.sam.simeon.folderbuilder</string>
    <key>CFBundleName</key>           <string>$MENU_NAME</string>
    <key>CFBundleDisplayName</key>    <string>$APP_NAME</string>
$ICON_LINE
    <!-- English and Swedish (Sources/Language.swift): declared, with an .lproj each, so
         macOS's own parts of the app — the menu bar, open panels, alerts — follow too. -->
    <key>CFBundleDevelopmentRegion</key> <string>en</string>
    <key>CFBundleLocalizations</key>  <array><string>en</string><string>sv</string></array>
    <key>CFBundlePackageType</key>    <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>$SHORT_VERSION</string>
    <key>CFBundleVersion</key>        <string>$BUILD_VERSION</string>
    <key>LSMinimumSystemVersion</key> <string>14.0</string>
    <key>LSApplicationCategoryType</key> <string>public.app-category.education</string>
    <!-- simeon://build and simeon://cards — how Simeon's own page in the browser opens this app. -->
    <key>CFBundleURLTypes</key>
    <array>
      <dict>
        <key>CFBundleURLName</key>    <string>com.sam.simeon.folderbuilder</string>
        <key>CFBundleURLSchemes</key> <array><string>simeon</string></array>
      </dict>
    </array>
    <key>NSHighResolutionCapable</key> <true/>
    <!-- In your calendar (CalendarSync.swift): asked once, when the student turns it on on the page. -->
    <key>NSCalendarsFullAccessUsageDescription</key> <string>Simeon keeps a calendar of its own, called Simeon, the same as your study plan. It doesn't read or change your other calendars.</string>
</dict>
</plist>
PLIST

# Sign it. With a real identity if there is one: macOS remembers the Documents
# permission against the app's signature, and an ad-hoc signature has none, so every
# rebuild looks like a brand new app and it asks all over again. ./make-signing-cert.sh
# makes a self-signed one, once, and then this stops. Ad-hoc is the fallback — the app
# still runs on Apple Silicon, it just keeps asking.
#
# A release is signed with "Simeon Release Signing" (./make-signing-cert.sh "Simeon Release Signing", once, on the
# Mac releases are made on), the same one every time, so on the students' Macs every update is the same app and
# Calendar, Documents and the rest are asked once, not after each update. A release won't build without it
# (SIMEON_RELEASE_SIGNING=1, set by make_distributable). On a Mac that has it, test builds use it too, so the test
# build and the installed copy are one app to macOS and don't keep taking the permission from each other.
REL_ID="Simeon Release Signing"
IDS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if [ -n "${SIMEON_RELEASE_SIGNING:-}" ] && ! grep -q "\"$REL_ID\"" <<<"$IDS"; then
  echo "✗ A release has to be signed as \"$REL_ID\", and it isn't on this Mac."
  echo "  Once, on the Mac releases are made on:  local/mac-app/make-signing-cert.sh \"$REL_ID\""
  echo "  (Never a second one: a new certificate makes every student's Mac ask for Calendar and the rest again.)"
  exit 1
fi
if grep -q "\"$REL_ID\"" <<<"$IDS"; then DEF_ID="$REL_ID"; else DEF_ID="Simeon Local Signing"; fi
SIGN_ID="${SIMEON_SIGN_ID:-$DEF_ID}"
[ -n "${SIMEON_RELEASE_SIGNING:-}" ] && SIGN_ID="$REL_ID"
if grep -q "\"$SIGN_ID\"" <<<"$IDS"; then
  echo "== signing as \"$SIGN_ID\""
  IDENT="$SIGN_ID"
else
  echo "== signing ad-hoc (run ./make-signing-cert.sh to stop the Documents prompt)"
  IDENT="-"
fi
# the engine's Python first: every program and library in it, then the app around them
if [ -d "$RES_DIR/python" ]; then
  find "$RES_DIR/python" -type f \( -name "*.so" -o -name "*.dylib" -o -perm -u+x \) -print0 \
    | while IFS= read -r -d "" f; do
        if file -b "$f" | grep -q "Mach-O"; then codesign --force --sign "$IDENT" "$f" 2>/dev/null; fi
      done
fi
# …and simeon-mcp, a program of its own inside it
codesign --force --sign "$IDENT" "$MACOS_DIR/simeon-mcp" || echo "(codesign of simeon-mcp failed)"

# Simeon.mcpb: simeon-mcp as a Claude Desktop extension, for Claude's list of connectors with his icon (mcpb/make_mcpb.py)
# Made from the signed simeon-mcp, and carried in the app too (Resources), for Settings to open.
python3 mcpb/make_mcpb.py "$MACOS_DIR/simeon-mcp" "build/Simeon.mcpb" && cp build/Simeon.mcpb "$RES_DIR/Simeon.mcpb" || echo "(Simeon.mcpb not made)"
# …and the skill as a zip of its folder, the way Claude's chat takes one (Settings → Capabilities → Skills)
# (a folder named for the skill, SKILL.md in it)
SKILL_TMP="$(mktemp -d)" && mkdir "$SKILL_TMP/simeon" && cp MCP/SKILL.md "$SKILL_TMP/simeon/" && rm -f build/simeon-skill.zip \
  && (cd "$SKILL_TMP" && zip -qrX "$OLDPWD/build/simeon-skill.zip" simeon) && cp build/simeon-skill.zip "$RES_DIR/simeon-skill.zip" \
  && echo "== build/simeon-skill.zip" || echo "(simeon-skill.zip not made)"
rm -rf "$SKILL_TMP"

codesign --force --sign "$IDENT" \
  --entitlements CourseContext.entitlements \
  "$APP_DIR" || { echo "(codesign failed)"; [ -z "${SIMEON_RELEASE_SIGNING:-}" ] || exit 1; }
# a release's signature has to be the release certificate's, checked, or students' Macs would ask again after this update
if [ -n "${SIMEON_RELEASE_SIGNING:-}" ]; then
  codesign --verify --deep --strict "$APP_DIR" || { echo "✗ the release's signature doesn't check"; exit 1; }
  # read in full before grep: under pipefail, grep -q stopping at its match would break codesign's pipe and fail the check
  grep -q "Authority=$REL_ID" <<<"$(codesign -dvv "$APP_DIR" 2>&1)" || { echo "✗ the release isn't signed as \"$REL_ID\""; exit 1; }
fi


echo "== done: $APP_DIR"
