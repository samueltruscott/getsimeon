#!/bin/bash
# Get the engine's Python ready to go inside Simeon.app, so a Mac with no Python on it
# can run the engine: no venv to make, no Terminal. build.sh copies the result in.
#
# It takes a standalone Python (python-build-standalone: one folder, nothing outside it
# that it needs, so it still works from inside an app bundle), puts the engine's
# libraries from ../requirements.txt into it, and trims what the engine never uses.
# The result is kept in .python/ and only remade when requirements.txt or the Python
# changes.
#
# The Python it starts from, in order:
#   $SIMEON_PYTHON_RUNTIME            a python-build-standalone folder (bin/, lib/)
#   ~/.local/share/uv/python/cpython-3.1x-macos-<arch>-none   what `uv python install 3.13` makes
#
# Usage: ./bundle-python.sh      (build.sh runs it; it does nothing if nothing changed)
set -euo pipefail
cd "$(dirname "$0")"

# For which Mac: this one's (arm64), or SIMEON_ARCH=x86_64 for the Intel version (Simeon-Intel.zip), whose
# Python is a python-build-standalone for Intel (SIMEON_PYTHON_RUNTIME) kept in .python-x86_64. Its packages are
# the Intel builds of the same pins, put in by this Mac's own Python, since an Intel one can't run here.
HOST="$(uname -m)"
TARGET="${SIMEON_ARCH:-$HOST}"
ARCH="$(echo "$TARGET" | sed s/arm64/aarch64/)"      # what python-build-standalone calls it
RUNTIME="${SIMEON_PYTHON_RUNTIME:-}"
if [ -z "$RUNTIME" ]; then
  RUNTIME="$(ls -d "$HOME"/.local/share/uv/python/cpython-3.1[2-9]*-macos-"$ARCH"-none 2>/dev/null | sort -t. -k2,2n -k3,3n | tail -1 || true)"
fi
CROSS=""
[ "$TARGET" != "$HOST" ] && CROSS=1
if [ -z "$RUNTIME" ] || [ ! -x "$RUNTIME/bin/python3" ]; then
  echo "(no standalone Python found — the app will be built without its own engine."
  echo " Get one with \"uv python install 3.13\", or set SIMEON_PYTHON_RUNTIME.)"
  exit 1
fi

OUT=".python"
[ -n "$CROSS" ] && OUT=".python-$TARGET"
REQ="../requirements.txt"
STAMP="$(basename "$RUNTIME") $(shasum "$REQ" "$0" | cut -d' ' -f1 | tr '\n' ' ')"
if [ -f "$OUT/stamp" ] && [ "$(cat "$OUT/stamp")" = "$STAMP" ]; then
  echo "== engine's Python: up to date ($(basename "$RUNTIME"))"
  exit 0
fi

echo "== engine's Python: $(basename "$RUNTIME") + requirements.txt"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$RUNTIME" "$OUT/python"
PY="$OUT/python/bin/python3"
LIB="$(ls -d "$OUT"/python/lib/python3.*)"

# it's ours now, not uv's: let pip install into it
rm -f "$LIB/EXTERNALLY-MANAGED"
if [ -z "$CROSS" ]; then
  "$PY" -m pip install --quiet --disable-pip-version-check --no-warn-script-location -r "$REQ"
else
  # this Mac's Python of the same version fetches the other Mac's wheels (only wheels: nothing is built here)
  VER="$(basename "$LIB" | sed s/python//)"
  HOSTPY="$(ls -d "$HOME"/.local/share/uv/python/cpython-"$VER".*-macos-"$(echo "$HOST" | sed s/arm64/aarch64/)"-none/bin/python3 2>/dev/null | tail -1)"
  [ -x "$HOSTPY" ] || { echo "(no Python $VER for this Mac to fetch the $TARGET packages with: uv python install $VER)"; rm -rf "$OUT"; exit 1; }
  PLATS=""; for v in 10_9 10_12 10_13 10_15 11_0 12_0 13_0 14_0; do PLATS="$PLATS --platform macosx_${v}_${TARGET}"; done
  "$HOSTPY" -m pip install --quiet --disable-pip-version-check --no-warn-script-location --only-binary=:all: $PLATS \
    --python-version "$VER" --implementation cp --target "$LIB/site-packages" -r "$REQ"
  PY="$HOSTPY"     # compiles the bytecode below: the same Python version makes the same .pyc on any Mac
fi

# what the engine never uses: the test suite, Tk, IDLE, headers, pip itself
rm -rf "$LIB/test" "$LIB/idlelib" "$LIB/tkinter" "$LIB/turtledemo" "$LIB/ensurepip" \
       "$LIB/lib-dynload/_tkinter"*.so "$OUT"/python/lib/tcl* "$OUT"/python/lib/tk* \
       "$OUT"/python/lib/itcl* "$OUT"/python/lib/thread* \
       "$OUT/python/include" "$OUT/python/share" \
       "$LIB"/site-packages/pip "$LIB"/site-packages/pip-*.dist-info \
       "$OUT"/python/bin/idle* "$OUT"/python/bin/pip* "$OUT"/python/bin/pydoc* "$OUT"/python/bin/*-config
# (sympy.testing is a module sympy itself imports, not a test suite: it stays)
find "$OUT/python" -type d \( -name tests -o -name testing \) -path "*/site-packages/*" -not -path "*/sympy/testing" -prune -exec rm -rf {} +
find "$OUT/python" -name "__pycache__" -type d -prune -exec rm -rf {} +

# Compiled once, here, and never again: inside a signed app, a file Python writes at run
# time breaks the signature. unchecked-hash means it never compares them with the source,
# and sitecustomize stops it writing caches for anything else it runs.
"$PY" -m compileall -q -j 0 --invalidation-mode unchecked-hash "$LIB" >/dev/null || true
printf '%s\n' "# Simeon: this Python lives inside a signed app — write nothing into it." \
  "import sys" "sys.dont_write_bytecode = True" > "$LIB/site-packages/sitecustomize.py"

if [ -z "$CROSS" ] || arch -"$TARGET" /usr/bin/true 2>/dev/null; then
  RUN="$OUT/python/bin/python3"; [ -n "$CROSS" ] && RUN="arch -$TARGET $RUN"
  $RUN -c "import fitz, pptx, docx, openpyxl, yaml, numpy, frontmatter, ollama, sympy as s; x = s.Symbol('x'); assert s.diff(x**3, x) == 3*x**2 and s.solve(x**2 - 4, x) == [-2, 2]" \
    || { echo "(the engine's libraries don't import — not bundling it)"; rm -rf "$OUT"; exit 1; }
else
  # can't run it here (no Rosetta): at least every compiled library is for the right Mac
  bad=0
  while IFS= read -r f; do
    lipo -archs "$f" 2>/dev/null | grep -qw "$TARGET" || { echo "  not $TARGET: $f"; bad=1; }
  done < <(find "$OUT/python" \( -name "*.so" -o -name "*.dylib" \) -type f)
  lipo -archs "$OUT/python/bin/python3" | grep -qw "$TARGET" || bad=1
  [ "$bad" = "0" ] || { echo "(some libraries aren't $TARGET — not bundling it)"; rm -rf "$OUT"; exit 1; }
  echo "(built for $TARGET without running it: install Rosetta to have it tried here)"
fi
echo "$STAMP" > "$OUT/stamp"
echo "== engine's Python: $(du -sh "$OUT/python" | cut -f1)"
