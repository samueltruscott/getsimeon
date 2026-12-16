#!/bin/bash
# Every suite that can run on this computer, one line each: pass, FAIL or skipped (with why).
#
#   bash tests/run_all.sh                 everything
#   bash tests/run_all.sh test_goal test_recap cargo    only these (a suite's file name without .js/.py, or
#                                         engine, mac-app, minisimeon, cargo)
#   bash tests/run_all.sh --now 2027-02-01T10:00        as if it were then: SIMEON_TEST_NOW, read by tests/clock.js
#                                         in every node suite (suites that pin their own clock keep it)
#   bash tests/run_all.sh --fast          leaves out the slow ones (the Mac app's Swift tests, cargo test)
#
# The page suites run against a page built here, now, from today's src/ (with this computer's plans) into a
# temporary folder — never a Simeon.html left from before the last change. Every suite gets SIMEON_DATA_DIR,
# SIMEON_BACKUP_DIR and SIMEON_IMPORT_DIR in that folder, so none can touch the student's real Simeon folder.
# A suite that has nothing to check on this computer exits 77 and says why: shown as skipped, not as a pass.
# Exit status: 0 when nothing failed (skips are fine), 1 otherwise. Logs stay in the folder printed at the end.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

NOW="" ; FAST=0 ; ONLY=()
while [ $# -gt 0 ]; do
  case "$1" in
    --now) NOW="$2"; shift 2 ;;
    --now=*) NOW="${1#--now=}"; shift ;;
    --fast) FAST=1; shift ;;
    --with-count) shift ;;      # (test_count.js always runs now: its installs register nothing, SIMEON_NO_REGISTER)
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) ONLY+=("${1%.js}"); shift ;;
  esac
done
ONLY=("${ONLY[@]/%.py/}")

TMP="$(mktemp -d "${TMPDIR:-/tmp}/simeon-run-all-XXXXXX")"
LOGS="$TMP/logs"; mkdir -p "$LOGS" "$TMP/data" "$TMP/backups" "$TMP/imports"
export SIMEON_DATA_DIR="$TMP/data" SIMEON_BACKUP_DIR="$TMP/backups" SIMEON_IMPORT_DIR="$TMP/imports"
export SIMEON_NO_COUNT=1 SIMEON_NO_REGISTER=1   # nothing counted on getsimeon.com, no stand-in Simeon told to macOS
if [ -n "$NOW" ]; then
  export SIMEON_TEST_NOW="$NOW"
  export NODE_OPTIONS="${NODE_OPTIONS:-} --require $ROOT/tests/clock.js"
fi

PASS=0; FAIL=0; SKIP=0; FAILED=()
if [ -t 1 ]; then G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; D=$'\e[2m'; N=$'\e[0m'; else G=""; R=""; Y=""; D=""; N=""; fi

wanted() {   # wanted <name>: on the --only list, or no list
  [ ${#ONLY[@]} -eq 0 ] && return 0
  local o; for o in "${ONLY[@]}"; do [ "$o" = "$1" ] && return 0; done; return 1
}
line() { printf '%-26s %s\n' "$1" "$2"; }
skip() { wanted "$1" || return 0; SKIP=$((SKIP+1)); line "$1" "${Y}skipped${N}  $2"; }

# run <name> <command…>: runs it with its output in the log; 0 pass, 77 skipped, anything else a failure
run() {
  local name="$1"; shift
  wanted "$name" || return 0
  local log="$LOGS/$name.log" t0=$SECONDS st
  "$@" >"$log" 2>&1 </dev/null; st=$?
  local took="$((SECONDS - t0))s"
  if [ $st -eq 0 ]; then
    PASS=$((PASS+1))
    local parts; parts="$(grep -c -E '^ *SKIP  ' "$log")"
    line "$name" "${G}pass${N}     ${D}$took${N}$( [ "$parts" -gt 0 ] && echo "  ${Y}($parts part(s) skipped: see the log)${N}")"
  elif [ $st -eq 77 ] && [ -n "${FIXTURE:-}" ] && [ "${SIMEON_PAGE:-}" != "$FIXTURE" ] && grep -q "require('./page')" "tests/$name.js" 2>/dev/null; then
    # this computer's plans haven't the shape it needs: again on the fixture page (BE401, BE502, BE601, BE601 W from git)
    SIMEON_PAGE="$FIXTURE" run_one_more "$name" "$@"; return
  elif [ $st -eq 77 ]; then
    SKIP=$((SKIP+1))
    local why; why="$(grep -m1 -E '^ *SKIPPED' "$log" | sed -E 's/^ *SKIPPED:? *//')"
    line "$name" "${Y}skipped${N}  ${why:-nothing to check here}"
  else
    FAIL=$((FAIL+1)); FAILED+=("$name")
    local first; first="$(grep -m1 -E 'FAIL|Error|error:|Traceback' "$log" | cut -c1-110)"
    line "$name" "${R}FAIL${N}     ${D}$took (exit $st)${N}  ${first}"
  fi
}

run_one_more() {   # the same suite on the fixture page; its line says so
  local name="$1"; shift
  local log="$LOGS/$name.fixture.log" t0=$SECONDS st
  "$@" >"$log" 2>&1 </dev/null; st=$?
  local took="$((SECONDS - t0))s"
  if [ $st -eq 0 ]; then PASS=$((PASS+1)); line "$name" "${G}pass${N}     ${D}$took, on the fixture plans (none of this computer's had the shape)${N}"
  elif [ $st -eq 77 ]; then SKIP=$((SKIP+1)); line "$name" "${Y}skipped${N}  $(grep -m1 -E '^ *SKIPPED' "$log" | sed -E 's/^ *SKIPPED:? *//'), here or in the fixture plans"
  else FAIL=$((FAIL+1)); FAILED+=("$name"); line "$name" "${R}FAIL${N}     ${D}$took (exit $st), on the fixture plans${N}  $(grep -m1 -E 'FAIL|Error' "$log" | cut -c1-100)"; fi
}

echo "Simeon's tests$( [ -n "$NOW" ] && echo ", as if it were $NOW")"
echo

# ---- the page, from today's src/, with this computer's plans --------------------------------------------------
if python3 src/build_app.py --out "$TMP/Simeon.html" >"$LOGS/build.log" 2>&1; then
  export SIMEON_PAGE="$TMP/Simeon.html"
  line "build (today's src/)" "${G}built${N}    ${D}$(ls src/subjects | grep -cv '^_\|\.py$\|\.md$') plans${N}"
else
  line "build (today's src/)" "${R}FAIL${N}     the page doesn't build: see $LOGS/build.log"
  echo; echo "Logs: $LOGS"; exit 1
fi

# the page the whole-app suites check (today's src/ with BE401, BE502, BE601, BE601 W from git): also where a page
# suite goes when none of this computer's plans has the shape it needs. Not in a copy without the git history.
FIXTURE=""
if git rev-parse --git-dir >/dev/null 2>&1 && python3 tests/app_fixture.py --out "$TMP/fixture" >"$LOGS/fixture.log" 2>&1; then
  FIXTURE="$TMP/fixture/Simeon.html"; export SIMEON_HTML="$FIXTURE"      # the whole-app suites' page, built once
fi

# ---- the node suites ----------------------------------------------------------------------------------------------
for f in tests/test_*.js; do
  n="$(basename "$f" .js)"
  if [ -z "$FIXTURE" ] && grep -q "app_fixture.py" "$f"; then
    skip "$n" "checks the plans of tests/app_fixture.py, taken from git: no git history here, or the fixture didn't build ($LOGS/fixture.log)"
    continue
  fi
  run "$n" node "$f"
done
run minisimeon node desktop/tests/test_minisimeon.js

# ---- the Python suites -------------------------------------------------------------------------------------------
for f in tests/test_*.py; do
  run "$(basename "$f" .py)" python3 "$f"
done

# the engine's, in its own Python (this checkout's venv, or the main checkout's when this is a worktree)
VENV="$ROOT/local/.venv/bin/python"
if ! "$VENV" -c "import yaml, fitz, docx, pptx" >/dev/null 2>&1; then
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$common" ] && VENV="$(dirname "$common")/local/.venv/bin/python"
fi
if "$VENV" -c "import yaml, fitz, docx, pptx" >/dev/null 2>&1; then
  run engine bash -c "cd local && '$VENV' -m unittest discover tests"
else
  skip engine "no local/.venv with the engine's packages (python3 -m venv local/.venv && local/.venv/bin/pip install -r local/requirements.txt)"
fi

# ---- the Mac app (Swift) and Windows (Rust) --------------------------------------------------------------------
if [ $FAST -eq 1 ]; then
  skip mac-app "--fast"; skip cargo "--fast"
else
  if [ "$(uname)" = Darwin ] && command -v swiftc >/dev/null; then
    run mac-app bash local/mac-app/tests/run.sh
  else
    skip mac-app "needs a Mac with the Swift toolchain (xcode-select --install)"
  fi
  if command -v cargo >/dev/null; then
    # one thread: the Rust tests set SIMEON_DATA_DIR for the whole process (review M-6), so side by side they race
    # jobs.rs's a_job_end_to_end uses this repo as the Simeon folder, and a job makes local/.venv when there's none
    # (engine::ensure_venv, pip and all): in a worktree or a fresh clone, that one isn't the tests' to leave
    had_venv=0; [ -e local/.venv ] && had_venv=1
    run cargo bash -c "cd desktop/src-tauri && cargo test --offline -q -- --test-threads=1"
    [ $had_venv -eq 0 ] && rm -rf local/.venv
  else
    skip cargo "no cargo (https://rustup.rs)"
  fi
fi

echo
echo "$PASS passed, $FAIL failed, $SKIP skipped.  Logs: $LOGS"
[ $FAIL -eq 0 ] || { echo "Failed: ${FAILED[*]}"; exit 1; }
