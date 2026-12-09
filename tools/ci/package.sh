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
# The configuration (Sen kernel, publish bus and queries, display, quality...): Iris reads config/ next to the
# executable before the copy inside the .pck
cp -r "$ROOT/project/config" "$STAGE/config"
cat > "$STAGE/iris.cfg.example" <<'CFG'
; Copy to iris.cfg (next to the executable) to set the tileset Iris loads.
; The command line (-- --tileset=<path>) and IRIS_TILESET take precedence.
[tileset]
url="/path/to/tileset.json"
CFG
cp "${SEN_RELEASE_DIR}/LICENSE.txt" "$STAGE/licenses/sen.LICENSE.txt"
[ -d "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" ] && cp -r "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" "$STAGE/licenses/sen-third-party"
cp "$ROOT/submodules/sen_gdscript/LICENSE" "$STAGE/licenses/sen-gdscript.LICENSE.txt"
cp "$ROOT/submodules/sen_gdscript/extern/godot-cpp/LICENSE.md" "$STAGE/licenses/godot-cpp.LICENSE.md"
cp "$ROOT/submodules/godot_twin/LICENSE.txt" "$STAGE/licenses/godot_twin.LICENSE.txt"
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
  tar czf "$ROOT/dist/$NAME.tar.gz" "$NAME"
fi
ls -la "$ROOT/dist"
