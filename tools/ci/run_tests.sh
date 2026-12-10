#!/usr/bin/env bash
# Runs Iris tests from project/tests headless, without a tileset, and fails if any of them fails or prints a script
# error. Only tests that need neither a GPU nor terrain belong here.
# Usage: run_tests.sh <test name>...        (GODOT = the Godot executable)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GODOT="${GODOT:-godot}"
# The project's configuration with no tileset (tileset: "") and no models folder (tests write their own models)
CONFIG="$(mktemp -d)"
cp "$ROOT/project/config/"*.yaml "$CONFIG/"
sed -i 's|^tileset:.*|tileset: ""|; s|^modelsPath:.*|modelsPath: ""|' "$CONFIG/sen_configuration.yaml"
command -v cygpath > /dev/null && CONFIG="$(cygpath -m "$CONFIG")"
export IRIS_CONFIG="$CONFIG"
# The editor finds Sen's libraries (ether, loaded by boot.yaml) by PATH on Windows; exports have them next to the exe
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) export PATH="$ROOT/project/addons/godot_sen/bin:$PATH" ;; esac
failed=()
for t in "$@"; do
  echo "::group::$t"
  LOG="$(mktemp)"
  timeout 600 "$GODOT" --headless --path "$ROOT/project" -s "res://tests/$t.gd" > "$LOG" 2>&1
  code=$?
  cat "$LOG"
  echo "exit code: $code"
  echo "::endgroup::"
  if [ "$code" != 0 ] || grep -q "SCRIPT ERROR" "$LOG"; then
    echo "::error::$t failed (exit code $code)"
    failed+=("$t")
  fi
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "failed: ${failed[*]}"
  exit 1
fi
echo "all ${#@} tests passed"
