#!/usr/bin/env bash
# Crosses the seam between the tileset generator and Iris: fetches the newest tileset that spain_tileset_generator's own
# checks built from real data on its main version (a district of Madrid, the artifact "workspace-latina"), and lets Iris
# load it without a window: the format number and the surface materials must be ones this Iris knows, tiles must load and
# the speed test must find its streets in them. A renamed property or a new format shows here within a day, not when
# somebody looks at a picture.
# Usage: real_tileset.sh <export-dir>        or  IRIS_RUN="godot --headless --path project" real_tileset.sh
#        IRIS_REAL_TILESET=<tileset.json>    uses that tileset instead of fetching one
# Needs gh with a token (GH_TOKEN). When the tileset cannot be fetched (no artifact left, no access) it warns and passes.
set -uo pipefail
if [ -n "${IRIS_RUN:-}" ]; then
  read -r -a RUN <<< "$IRIS_RUN"
else
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) RUN=("$1/Iris.console.exe" --headless) ;;
    *) RUN=("$1/Iris.x86_64" --headless) ;;
  esac
fi
REPO="${IRIS_TILESET_REPO:-Sanmopre/spain_tileset_generator}"
WORK="$(mktemp -d)"
TILESET="${IRIS_REAL_TILESET:-}"
if [ -z "$TILESET" ]; then
  ID="$(gh api "repos/$REPO/actions/artifacts?name=workspace-latina&per_page=30" \
    --jq '[.artifacts[] | select(.expired | not) | select(.workflow_run.head_branch == "main")][0].id' 2> /dev/null)"
  if [ -z "$ID" ] || [ "$ID" = null ]; then
    echo "::warning::no tileset of $REPO to fetch (no artifact workspace-latina of main): not checked"
    exit 0
  fi
  if ! gh api "repos/$REPO/actions/artifacts/$ID/zip" > "$WORK/ws.zip" 2> "$WORK/fetch.log" || ! unzip -q "$WORK/ws.zip" -d "$WORK/ws"; then
    cat "$WORK/fetch.log"
    echo "::warning::the tileset of $REPO (artifact $ID) could not be fetched: not checked"
    exit 0
  fi
  TILESET="$(find "$WORK/ws" -path '*tiles/world/tileset.json' | head -1)"
  [ -n "$TILESET" ] || TILESET="$(find "$WORK/ws" -name tileset.json | awk '{ print length($0), $0 }' | sort -n | head -1 | cut -d' ' -f2-)"
  echo "tileset of $REPO, artifact $ID: $TILESET"
fi
if [ ! -s "$TILESET" ]; then
  echo "::error::no tileset.json in what $REPO built"
  exit 1
fi
OUT="$WORK/speed"; mkdir -p "$OUT"
T="$TILESET"
command -v cygpath > /dev/null && { OUT="$(cygpath -w "$OUT")"; T="$(cygpath -m "$TILESET")"; }
LOG="$WORK/iris.log"
timeout 900 "${RUN[@]}" -- --speed-test="$OUT" --tileset="$T" --quick > "$LOG" 2>&1
CODE=$?
grep -v "^Warning: property" "$LOG" | tail -150
echo "exit code: $CODE"
fail=0
if grep -q "IrisConfig: warning: the tileset" "$LOG"; then
  echo "::error::Iris does not know this tileset's format or surface materials (see 'IrisConfig: warning' above): bring IrisTilesetFormat and SurfaceMaterials up to the generator"
  fail=1
fi
if ! grep -q "^IrisConfig: tileset format " "$LOG"; then
  echo "::error::Iris did not read the tileset"
  fail=1
fi
if [ "$CODE" != 0 ] || ! grep -q "^street 1 " "$LOG" || grep -q "SCRIPT ERROR" "$LOG"; then
  echo "::error::Iris could not load the generator's tileset and find its streets (exit code $CODE)"
  fail=1
fi
rm -rf "$WORK"
exit $fail
