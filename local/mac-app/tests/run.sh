#!/bin/bash
# The build runner, without either assistant: fake-claude and fake-codex stand in, record
# how they were called and print what the real ones print — JSON events for one, plain
# lines for the other; signed-out.jsonl is what a Claude Code that isn't signed in prints.
# Costs nothing, needs no subscription, needs only the Swift toolchain.
set -euo pipefail
cd "$(dirname "$0")"
# Every line on screen in English and Swedish, with the same values in both.
echo "The app in both languages:"
python3 check_language.py
echo
OUT="$(mktemp -d)"
# The fake builds run in a Simeon folder of the harness's own (simRoot, in $OUT): none makes local/.venv in this checkout,
# which the harness checks. Still, should one ever, it isn't the tests' to leave.
REPO="$(cd ../../.. && pwd)"
HAD_VENV=0; [ -e "$REPO/local/.venv" ] && HAD_VENV=1
# The app's code keeps some settings in UserDefaults.standard: for a test binary, the domain of its own name. Each one
# forgets its domain as it ends (forgetOwnDefaults), and cfprefsd then leaves an empty <name>.plist in ~/Library/Preferences:
# taken away once they've all stopped. The names are only these binaries' (run.plist and harness.plist were left before).
cleanup() {
  [ "$HAD_VENV" = 1 ] || rm -rf "$REPO/local/.venv"
  for n in simeon-test-runner simeon-test-bridge simeon-test-ask simeon-test-inclaude simeon-test-calendar; do
    rm -f "$HOME/Library/Preferences/$n.plist"
  done
}
trap cleanup EXIT
cp fake-claude fake-codex "$OUT/"
cp test_build_runner.swift "$OUT/main.swift"      # top-level code must live in main.swift
swiftc ../Sources/Language.swift ../Sources/ExportProblems.swift ../Sources/SettingsSearch.swift ../Sources/Updates.swift ../Sources/Assistant.swift ../Sources/BuildRunner.swift ../Sources/Names.swift ../Sources/Flashcards.swift \
  ../Sources/EngineRunner.swift ../Sources/Models.swift ../Sources/Versions.swift ../Sources/Reports.swift ../Sources/JobClock.swift ../Sources/DateEntry.swift ../Sources/HomeChat.swift ../Sources/EdgeTabLogic.swift ../Sources/BuildFlow.swift ../Sources/Checkpoint.swift ../Sources/Counts.swift ../Sources/Backups.swift ../Sources/ChatMarks.swift ../Sources/ReleaseSignature.swift ../Sources/PageKey.swift ../Sources/InstallGuide.swift ../Sources/InstallRun.swift ../Sources/Today.swift ../Sources/Theme.swift ../Sources/Glass.swift ../Sources/Snow.swift ../Sources/ShotHook.swift "$OUT/main.swift" -o "$OUT/simeon-test-runner" 2>&1 | grep -v "warning" || true
"$OUT/simeon-test-runner" "$OUT" "$(cd ../../.. && pwd)" "$PWD/signed-out.jsonl"

# The Canvas export's plumbing: the extension's own scripts injected into a web view,
# on a blank page standing in for Canvas. Needs no Canvas account and no network.
echo
mkdir -p "$OUT/b" && cp test_canvas_bridge.swift "$OUT/b/main.swift"
swiftc -target arm64-apple-macos14.0 -o "$OUT/b/simeon-test-bridge" "$OUT/b/main.swift" 2>&1 | grep -v "warning" || true
"$OUT/b/simeon-test-bridge" "$(cd ../../.. && pwd)" "$(cd .. && pwd)/Resources"

# Ask Simeon's bridge: the real server on the loopback port, each stand-in assistant
# behind it in turn, and the requests Simeon's page makes — including the ones another
# site would make.
echo
mkdir -p "$OUT/a" && cp test_ask_server.swift "$OUT/a/main.swift"
swiftc -target arm64-apple-macos14.0 -o "$OUT/a/simeon-test-ask" ../Sources/AskServer.swift ../Sources/PageDevices.swift ../Sources/Desk.swift ../Sources/CourseIndex.swift ../Sources/PageKey.swift ../Sources/Reminders.swift ../Sources/CalendarSync.swift ../Sources/Backups.swift ../Sources/ChatMarks.swift ../Sources/Today.swift ../Sources/Imports.swift \
  ../Sources/Language.swift ../Sources/Assistant.swift ../Sources/BuildRunner.swift ../Sources/Names.swift ../Sources/Checkpoint.swift ../Sources/Flashcards.swift \
  ../Sources/EngineRunner.swift ../Sources/Models.swift ../Sources/Versions.swift ../Sources/Reports.swift ../Sources/Counts.swift ../Sources/InstallGuide.swift ../Sources/InstallRun.swift ../Sources/Theme.swift ../Sources/Glass.swift ../Sources/Snow.swift ../Sources/ShotHook.swift ../Sources/Updates.swift ../Sources/ReleaseSignature.swift ../Sources/JobClock.swift ../Sources/DateEntry.swift ../Sources/HomeChat.swift ../Sources/BuildFlow.swift ../Sources/Checks.swift "$OUT/a/main.swift" 2>&1 | grep -v "warning" || true
# a free high port: the real app may already hold 8765
# backups go to a folder of the test's own, never the real ~/Library/Application Support/Simeon
SIMEON_DATA_DIR="$OUT/data" SIMEON_BACKUP_DIR="$OUT/backups" SIMEON_IMPORT_DIR="$OUT/imports" SIMEON_ASK_PORT=$(( 20000 + RANDOM % 20000 )) "$OUT/a/simeon-test-ask" "$OUT"

# Simeon inside Claude and Codex: the MCP server over stdio, against the template plan and progress of the test's own
echo
swiftc -O ../MCP/main.swift ../MCP/CourseLibrary.swift ../Sources/CourseIndex.swift -o "$OUT/simeon-mcp" 2>&1 | grep -v "warning" || true
python3 test_mcp.py "$OUT/simeon-mcp" "$(cd ../../.. && pwd)"

# …and the Settings switch that puts it into Claude Code and Codex, in a home of the test's own
echo
mkdir -p "$OUT/c" "$OUT/c/home" && cp test_in_claude.swift "$OUT/c/main.swift"
swiftc -target arm64-apple-macos14.0 -o "$OUT/c/simeon-test-inclaude" ../Sources/SimeonInClaude.swift ../Sources/AskServer.swift ../Sources/PageDevices.swift ../Sources/Desk.swift ../Sources/CourseIndex.swift ../Sources/PageKey.swift ../Sources/Reminders.swift ../Sources/CalendarSync.swift ../Sources/Backups.swift ../Sources/ChatMarks.swift ../Sources/Today.swift ../Sources/Imports.swift \
  ../Sources/Language.swift ../Sources/Assistant.swift ../Sources/BuildRunner.swift ../Sources/Names.swift ../Sources/Checkpoint.swift ../Sources/Flashcards.swift \
  ../Sources/EngineRunner.swift ../Sources/Models.swift ../Sources/Versions.swift ../Sources/Reports.swift ../Sources/Counts.swift ../Sources/InstallGuide.swift ../Sources/InstallRun.swift ../Sources/Theme.swift ../Sources/Glass.swift ../Sources/Snow.swift ../Sources/ShotHook.swift ../Sources/Updates.swift ../Sources/ReleaseSignature.swift ../Sources/JobClock.swift ../Sources/DateEntry.swift ../Sources/HomeChat.swift ../Sources/BuildFlow.swift ../Sources/Checks.swift "$OUT/c/main.swift" 2>&1 | grep -v "warning" || true
SIMEON_HOME="$OUT/c/home" SIMEON_DATA_DIR="$OUT/c/data" SIMEON_MCP_SERVER="$OUT/c/home/Simeon.app/Contents/MacOS/simeon-mcp" SIMEON_SKILL_FILE="$(cd .. && pwd)/MCP/SKILL.md" "$OUT/c/simeon-test-inclaude"

# In your calendar: the page's list checked, and what it takes to make a calendar say it (nothing touched that's
# already right, nothing left that isn't wanted). Calendar itself is never opened.
echo
mkdir -p "$OUT/k" && cp test_calendar_sync.swift "$OUT/k/main.swift"
swiftc -target arm64-apple-macos14.0 -o "$OUT/k/simeon-test-calendar" ../Sources/CalendarSync.swift ../Sources/Language.swift "$OUT/k/main.swift" 2>&1 | grep -v "warning" || true
"$OUT/k/simeon-test-calendar"
