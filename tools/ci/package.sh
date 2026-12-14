#!/usr/bin/env bash
# Packages an exported Iris into dist/: Iris-<version>-windows-x64.zip or Iris-<version>-linux-x64.tar.gz.
# Usage: package.sh <export-dir> <windows|linux>       (needs SEN_RELEASE_DIR for the licence files)
set -euo pipefail
DIR="$1" PLATFORM="$2"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ "${GITHUB_REF_TYPE:-}" = tag ]; then VERSION="$GITHUB_REF_NAME"; else VERSION="$(git -C "$ROOT" rev-parse --short HEAD)"; fi
NAME="Iris-$VERSION-$PLATFORM-x64"
STAGE="$ROOT/build/package/$NAME"
rm -rf "$STAGE"; mkdir -p "$STAGE/licenses"
cp -r "$DIR"/. "$STAGE/"
# The default configuration (Sen kernel, publish bus and queries, tileset, display, quality...): Iris reads
# config/ next to the executable before the copy inside the .pck
cp -r "$ROOT/project/config" "$STAGE/config"
cp "${SEN_RELEASE_DIR}/LICENSE.txt" "$STAGE/licenses/sen.LICENSE.txt"
[ -d "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" ] && cp -r "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" "$STAGE/licenses/sen-third-party"
cp "$ROOT/submodules/sen_gdscript/LICENSE" "$STAGE/licenses/sen-gdscript.LICENSE.txt"
cp "$ROOT/submodules/sen_gdscript/extern/godot-cpp/LICENSE.md" "$STAGE/licenses/godot-cpp.LICENSE.md"
cp "$ROOT/submodules/godot_twin/LICENSE.txt" "$STAGE/licenses/godot_twin.LICENSE.txt"
# The FOM modules whose types Iris.pck carries (SISO and NATO attribution)
cp "$ROOT/project/types/fom/rpr/source.txt" "$STAGE/licenses/RPR-FOM.NOTICE.txt"
cp "$ROOT/project/types/fom/link16/source.txt" "$STAGE/licenses/Link16-FOM.NOTICE.txt"
cp "$ROOT/project/types/fom/netn/source.txt" "$STAGE/licenses/NETN-FOM.NOTICE.txt"
# Road traffic (godot_twin's optional twin_traffic module), when it was built: SUMO (EPL-2.0) and the car models (CC BY)
TRAFFIC="$ROOT/submodules/godot_twin/godot_digital_twin/addons/twin_traffic"
if [ -d "$TRAFFIC/LICENSES/sumo" ]; then
  cp "$TRAFFIC/LICENSES/sumo/LICENSE" "$STAGE/licenses/sumo.LICENSE.txt"
  [ -f "$TRAFFIC/LICENSES/sumo/NOTICE.md" ] && cp "$TRAFFIC/LICENSES/sumo/NOTICE.md" "$STAGE/licenses/sumo.NOTICE.md"
  cp "$TRAFFIC/assets/cars/LICENSE" "$STAGE/licenses/traffic-cars.LICENSE.txt"
fi
# Video streaming (the optional godot_streaming module), when it was built: its licence and FFmpeg's (LGPL-2.1+)
STREAMING="$ROOT/submodules/godot_streaming/project/addons/godot_streaming/bin"
if [ -f "$STREAMING/ffmpeg.LICENSE.txt" ]; then
  cp "$STREAMING/godot_streaming.LICENSE.txt" "$STAGE/licenses/godot_streaming.LICENSE.txt"
  cp "$STREAMING/THIRD_PARTY_NOTICES.txt" "$STAGE/licenses/godot_streaming.THIRD_PARTY_NOTICES.txt"
  cp "$STREAMING/ffmpeg.LICENSE.txt" "$STAGE/licenses/ffmpeg.LICENSE.txt"
  cp "$STREAMING/ffmpeg.VERSION.txt" "$STAGE/licenses/ffmpeg.VERSION.txt"
fi
mkdir -p "$ROOT/dist"
cd "$ROOT/build/package"
if [ "$PLATFORM" = windows ]; then
  python - "$NAME" "$ROOT/dist/$NAME.zip" <<'PY'
import os, sys, zipfile
name, out = sys.argv[1:]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(name):
        for f in files:
            full = os.path.join(base, f)
            z.write(full, full.replace(os.sep, "/"))
PY
else
  chmod +x "$NAME/Iris.x86_64" "$NAME"/*.sh 2>/dev/null || true
  [ -f "$NAME/netconvert" ] && chmod +x "$NAME/netconvert"  # road traffic: run by the extension
  tar czf "$ROOT/dist/$NAME.tar.gz" "$NAME"
fi
ls -la "$ROOT/dist"
