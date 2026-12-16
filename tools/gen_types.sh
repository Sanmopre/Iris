#!/usr/bin/env bash
# Generates Iris' Sen types from the sources in project/types/ (FOM XML, the ig_interface and iris STL):
#   project/sen_types/fom  <- project/types/fom/{base,rpr,netn,link16} + mapping/{mapping,weather}.xml
#   project/sen_types/ig   <- project/types/stl/ig_interface/*.stl (+ codegen_settings.json)
#   project/sen_types/iris <- project/types/stl/iris/*.stl and iris/sensors/*.stl (Iris' own package: control, display,
#                             status, views, sensors...)
# The generator also copies its inputs into project/sen_types/*/sen_sources/, which exported builds load to publish
# objects (the RequestManager). Those copies are build output (gitignored): run this before exporting.
# Usage: GODOT=/path/to/godot tools/gen_types.sh        (the godot_sen addon must be built and linked)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
GEN=(--headless --path "$ROOT/project" -s res://addons/godot_sen/tools/generate.gd --)

FOM=()
for d in base rpr netn link16; do FOM+=(--fom-dir "res://types/fom/$d"); done
"$GODOT" "${GEN[@]}" "${FOM[@]}" \
  --mapping res://types/fom/mapping/mapping.xml --mapping res://types/fom/mapping/weather.xml \
  --out res://sen_types/fom

STL=()
for f in "$ROOT"/project/types/stl/ig_interface/*.stl; do STL+=(--stl "res://types/stl/ig_interface/$(basename "$f")"); done
"$GODOT" "${GEN[@]}" "${STL[@]}" --include res://types/stl \
  --settings res://types/stl/codegen_settings.json --out res://sen_types/ig

STL=()
for f in "$ROOT"/project/types/stl/iris/*.stl "$ROOT"/project/types/stl/iris/sensors/*.stl; do
  STL+=(--stl "res://${f#"$ROOT"/project/}")
done
"$GODOT" "${GEN[@]}" "${STL[@]}" --include res://types/stl --out res://sen_types/iris
# iris imports ig_interface/basic_types.stl, so the generator writes that package again: keep the one in sen_types/ig
# (one class_name per package) and point the iris registry at it.
rm -f "$ROOT/project/sen_types/iris/basic_types.gd" "$ROOT/project/sen_types/iris/basic_types.gd.uid"
sed -i 's#res://sen_types/iris/basic_types.gd#res://sen_types/ig/basic_types.gd#g' "$ROOT/project/sen_types/iris/sen_type_registry.gd"

for d in fom ig iris; do
  if [ ! -f "$ROOT/project/sen_types/$d/sen_sources/sources.cfg" ]; then
    echo "::error::no bundled sources in project/sen_types/$d" >&2
    exit 1
  fi
done
echo "Sen types generated"
