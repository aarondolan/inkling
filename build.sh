#!/bin/bash
# Build Inkling: bundle src/*.lua -> index.lua + lock.lua, run the offline tests, lint, pack, copy to the reader.
#   bash build.sh   (see README: Building from source)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
XT="${INKLING_WORKSPACE:-$HERE/../..}"                # folder holding touch-licorice-apps and .venv
TOOLS="${INKLING_TOOLS:-$XT/touch-licorice-apps}"
PY="${INKLING_PYTHON:-$XT/.venv/bin/python}"
VOL="/Volumes/NO NAME"

"$PY" "$HERE/bundle.py"
"$PY" "$HERE/tests/test_logic.py" > /tmp/inkling_tests.txt || { cat /tmp/inkling_tests.txt; exit 1; }
tail -1 /tmp/inkling_tests.txt
"$PY" "$HERE/tests/test_media.py" > /tmp/inkling_media.txt || { cat /tmp/inkling_media.txt; exit 1; }
tail -1 /tmp/inkling_media.txt
"$PY" "$HERE/tests/test_smoke.py" > /tmp/inkling_smoke.txt || { cat /tmp/inkling_smoke.txt; exit 1; }
tail -1 /tmp/inkling_smoke.txt
"$PY" "$HERE/tests/test_smoke.py" --numeric > /tmp/inkling_smoke_n.txt || { cat /tmp/inkling_smoke_n.txt; exit 1; }
tail -1 /tmp/inkling_smoke_n.txt
"$PY" "$TOOLS/tools/lualint55.py" "$HERE/index.lua"
"$PY" "$TOOLS/tools/lualint55.py" "$HERE/lock.lua"
"$PY" "$HERE/tests/test_lock.py" > /tmp/inkling_lock.txt || { cat /tmp/inkling_lock.txt; exit 1; }
tail -1 /tmp/inkling_lock.txt
"$PY" "$TOOLS/xtpack.py" "$HERE"
ls -la "$HERE/inkling.xtapp"

# copy to the reader if it is mounted (macOS default volume name; override with INKLING_VOLUME=...)
VOL="${INKLING_VOLUME:-$VOL}"
if [ -d "$VOL" ]; then
  cp "$HERE/inkling.xtapp" "$VOL/"
  echo "copied inkling.xtapp to the reader; eject, then install it from All Files"
else
  echo "built $HERE/inkling.xtapp: copy it to the root of the reader's SD card"
fi
