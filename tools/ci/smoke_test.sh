#!/usr/bin/env bash
# Starts an exported Iris for a few seconds without a window and fails if a GDExtension did not load, or Iris'
# Sen objects (request_manager, control, display, status) are not published. First checks the bundled configuration
# with `Iris --check-config` (the schemas must be in the export, and the configuration must fit them).
# Usage: smoke_test.sh <export-dir> [extra Iris arguments]
set -uo pipefail
DIR="$1"; shift
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) EXE="$DIR/Iris.console.exe" ;;
  *) EXE="$DIR/Iris.x86_64" ;;
esac
ls -la "$DIR"
CHECK="$(mktemp)"
timeout 120 "$EXE" --headless --check-config > "$CHECK" 2>&1
CHECK_CODE=$?
cat "$CHECK"
if [ "$CHECK_CODE" != 0 ] || ! grep -q "Iris --check-config: 0 error(s)" "$CHECK"; then
  echo "::error::Iris --check-config failed on the bundled configuration (exit code $CHECK_CODE)"
  exit 1
fi
LOG="$(mktemp)"
timeout 120 "$EXE" --headless --quit-after 300 "$@" > "$LOG" 2>&1
CODE=$?
cat "$LOG"
echo "exit code: $CODE"
if grep -Eiq "Can't open dynamic library|GDExtension dynamic library not found|Failed to load GDExtension|Error loading extension|initialization function .* not found|Error opening file|could not start the Sen kernel" "$LOG"; then
  echo "::error::a GDExtension did not load"
  exit 1
fi
if ! grep -q "Godot Engine v" "$LOG"; then
  echo "::error::Iris did not start"
  exit 1
fi
# Sen types bundled in the export (sen_types/*/sen_sources): needed to publish Iris' own objects
if grep -Eiq "unknown class|could not load Sen types|no bundled type sources" "$LOG"; then
  echo "::error::the Sen types did not load in the export"
  exit 1
fi
# Iris' own objects on the publish bus of the bundled config (config/sen_configuration.yaml: iris.control)
for obj in request_manager control display status; do
  if ! grep -q "published $obj on iris.control" "$LOG"; then
    echo "::error::$obj was not published on iris.control"
    exit 1
  fi
done
if grep -q "SCRIPT ERROR" "$LOG"; then
  echo "::error::script errors in the export"
  exit 1
fi
# The speed test (--speed-test), on a tileset of one tile: finds its streets, measures and writes its results. Without a
# window the numbers mean nothing
SPEED="$(mktemp -d)"
python "$(dirname "$0")/mini_tileset.py" "$SPEED/tiles" || exit 1
OUT="$SPEED"
command -v cygpath > /dev/null && OUT="$(cygpath -w "$SPEED")"
timeout 300 "$EXE" --headless -- --speed-test="$OUT" --tileset="$OUT/tiles/tileset.json" --quick > "$LOG" 2>&1
SPEED_CODE=$?
cat "$LOG"
if [ "$SPEED_CODE" != 0 ] || ! grep -q "^street 1 " "$LOG" || ! ls "$SPEED"/*.zip > /dev/null 2>&1 || grep -q "SCRIPT ERROR" "$LOG"; then
  echo "::error::the speed test failed (exit code $SPEED_CODE)"
  exit 1
fi
# The performance test (--performance-test), the same way: with its host, its report, and the comparison of a run with itself
timeout 400 "$EXE" --headless -- --performance-test="$OUT/performance" --tileset="$OUT/tiles/tileset.json" --quick > "$LOG" 2>&1
PERFORMANCE_CODE=$?
cat "$LOG"
RUN="$(ls "$SPEED"/performance/*/run.json 2> /dev/null | tail -1)"
if [ "$PERFORMANCE_CODE" != 0 ] || [ -z "$RUN" ] || [ ! -s "$(dirname "$RUN")/report.html" ] || ! grep -q "^sen/60 aircraft " "$LOG" || grep -q "SCRIPT ERROR" "$LOG" \
    || ! python "$(dirname "$0")/../performance/compare.py" "$RUN" "$RUN"; then
  echo "::error::the performance test failed (exit code $PERFORMANCE_CODE)"
  exit 1
fi
if [ "$CODE" = 124 ]; then
  echo "::warning::Iris did not quit within 120 s (killed); libraries loaded fine"
fi
exit 0
