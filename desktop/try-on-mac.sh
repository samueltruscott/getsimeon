#!/bin/bash
# Try the desktop app on a Mac that has the real Simeon too, without the two touching:
#
#   desktop/try-on-mac.sh            build it and open it
#   desktop/try-on-mac.sh --fresh    start the test copy again from your real Simeon
#
# The real one: ~/Simeon, its backups in ~/Library/Application Support/Simeon, the study page
# on port 8765, progress in the browser under simeon_v1. The test copy has its own of each:
#   ~/Simeon Test                                        its plans (a copy of yours, the first time)
#   ~/Library/Application Support/Simeon Test            its settings and backups
#   port 8775, and simeon_test_v1 in the browser           so its study page talks only to it
# It never sends anonymous counts, and building a plan in it changes nothing in ~/Simeon.
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
TEST="$HOME/Simeon Test"
DATA="$HOME/Library/Application Support/Simeon Test"
PORT=8775

if [ "$1" = "--fresh" ]; then rm -rf "$TEST" "$DATA"; fi
if [ ! -d "$TEST" ]; then
  echo "Making the test copy in $TEST (your plans, copied once)…"
  rsync -a --exclude ".simeon-tmp" "$HOME/Simeon/" "$TEST/"
fi
# the study page as the repo makes it, so the test copy has today's code
cp "$REPO/src/build_app.py" "$TEST/src/build_app.py"
mkdir -p "$DATA"

export SIMEON_ROOT="$TEST" SIMEON_DATA_DIR="$DATA" SIMEON_ASK_PORT=$PORT SIMEON_TEST_COPY=1 SIMEON_NO_COUNT=1
echo "Building the study page for the test copy…"
(cd "$TEST" && python3 src/build_app.py >/dev/null)

echo "Building the app…"
cd "$REPO/desktop/src-tauri"
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
cargo build -q
pkill -f "target/debug/simeon" 2>/dev/null || true
echo "Opening Simeon (test copy). Its study page: $TEST/Simeon.html"
nohup ./target/debug/simeon >/dev/null 2>&1 &
