#!/usr/bin/env bash
# Generates the JSON schemas Iris checks its configuration against (IrisConfigCheck, `Iris --check-config`), with Sen's
# own generator (`sen generate json`, cli_gen):
#   project/schemas/iris_config.json  <- project/types/stl/iris/config/configuration.stl (iris.config.Configuration:
#                                              config.yaml and the files it includes)
#   project/schemas/sen_config.json   <- the schemas of Sen's components (the release's schemas/) and of the iris
#                                              and ig_interface packages (their classes, for extensions.yaml's objects),
#                                              combined: boot.yaml, the Sen kernel configuration
# Run it when an STL file or the Sen release changes; CI runs it and fails if the committed schemas differ.
# Usage: SEN_RELEASE_DIR=/path/to/sen-release tools/gen_schemas.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${SEN_RELEASE_DIR:?set SEN_RELEASE_DIR to the Sen release}"
GEN="$SEN_RELEASE_DIR/bin/cli_gen"
[ -x "$GEN" ] || GEN="$SEN_RELEASE_DIR/bin/cli_gen.exe"
OUT="$ROOT/project/schemas"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"
cd "$ROOT/project/types/stl"

"$GEN" json component stl iris/config/configuration.stl -i . -n iris -o "$TMP/iris_config.json" >/dev/null

# Sen 0.7.2 writes a combined schema that is not valid JSON when no input is a package schema (config_schema.j2 closes
# "properties" inside its "classes" block); the iris package schema is one, and its classes are wanted anyway.
"$GEN" json package stl iris/*.stl iris/sensors/*.stl ig_interface/*.stl -i . -o "$TMP/iris.json" >/dev/null
"$GEN" json schema "$SEN_RELEASE_DIR"/schemas/*.json "$TMP/iris.json" -o "$TMP/sen_config.json" >/dev/null

# Stable output: LF line ends, no trailing spaces, and checked to be JSON
PY=""
for c in python3 python; do if "$c" -c "" >/dev/null 2>&1; then PY="$c"; break; fi; done
[ -n "$PY" ] || { echo "gen_schemas.sh: no Python" >&2; exit 1; }
for f in iris_config sen_config; do
  "$PY" -c '
import json, sys
text = open(sys.argv[1], encoding="utf-8").read().replace("\r\n", "\n")
json.loads(text)
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write("\n".join(l.rstrip() for l in text.split("\n")))
' "$TMP/$f.json" "$OUT/$f.json"
  echo "$OUT/$f.json"
done
