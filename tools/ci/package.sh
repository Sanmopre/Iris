#!/usr/bin/env bash
# Packages an exported Iris into dist/: Iris-<version>-windows-x64.zip or Iris-<version>-linux-x64.tar.gz, and the
# installer when its tool is there: Iris-<version>-windows-x64-setup.exe (Inno Setup 6 or 7, tools/installer/iris.iss) or
# iris_<version>_amd64.deb (dpkg-deb, tools/installer/build_deb.sh).
# Windows: the Microsoft C++ runtime goes next to Iris.exe (app-local: msvcp140, vcruntime140...), from VC_CRT_DIR or
# the newest Visual Studio's VC\Redist, so Iris runs on a PC without the redistributable.
# Usage: package.sh <export-dir> <windows|linux>       (needs SEN_RELEASE_DIR for the licence files)
set -euo pipefail
DIR="$1" PLATFORM="$2"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ "${GITHUB_REF_TYPE:-}" = tag ]; then VERSION="$GITHUB_REF_NAME"; else VERSION="$(git -C "$ROOT" rev-parse --short HEAD)"; fi
NAME="Iris-$VERSION-$PLATFORM-x64"
STAGE="$ROOT/build/package/$NAME"
rm -rf "$STAGE"; mkdir -p "$STAGE/licenses"
cp -r "$DIR"/. "$STAGE/"
echo "$VERSION" > "$STAGE/version.txt"  # for the reports of the performance test
# The default configuration (Sen kernel, publish bus and queries, tileset, display, quality...): Iris reads
# config/ next to the executable before the copy inside the .pck
cp -r "$ROOT/project/config" "$STAGE/config"
cp "${SEN_RELEASE_DIR}/LICENSE.txt" "$STAGE/licenses/sen.LICENSE.txt"
[ -d "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" ] && cp -r "${SEN_RELEASE_DIR}/foss_licenses/C++ (Conan)" "$STAGE/licenses/sen-third-party"
cp "$ROOT/LICENSE" "$STAGE/licenses/iris.LICENSE.txt"
cp "$ROOT/NOTICE" "$STAGE/licenses/iris.NOTICE.txt"
cp "$ROOT/submodules/sen_gdscript/LICENSE" "$STAGE/licenses/sen-gdscript.LICENSE.txt"
cp "$ROOT/submodules/sen_gdscript/extern/godot-cpp/LICENSE.md" "$STAGE/licenses/godot-cpp.LICENSE.md"
cp "$ROOT/submodules/godot_twin/LICENSE.txt" "$STAGE/licenses/godot_twin.LICENSE.txt"
cp "$ROOT/project/assets/geoid/CREDITS.txt" "$STAGE/licenses/geoid.CREDITS.txt"
cp "$ROOT/project/addons/iris_world/atmosphere/data/CREDITS.md" "$STAGE/licenses/night-sky.CREDITS.md"
cp "$ROOT/project/addons/iris_world/water/ocean/CREDITS.md" "$STAGE/licenses/tides.CREDITS.md"
cp "$ROOT/project/addons/iris_world/clouds/LICENSE_SunshineClouds2.txt" "$STAGE/licenses/SunshineClouds2.LICENSE.txt"
cp "$ROOT/project/addons/iris_world/water/ocean/fft/LICENSE" "$STAGE/licenses/GodotOceanWaves.LICENSE.txt"
# The style of the interface, and its font (OFL)
cp "$ROOT/submodules/talos-style/LICENSE" "$STAGE/licenses/talos-style.LICENSE.txt"
cp "$ROOT/submodules/talos-style/web/manrope.LICENSE.txt" "$STAGE/licenses/manrope.LICENSE.txt"
# The FOM modules whose types Iris.pck carries (SISO and NATO attribution)
cp "$ROOT/project/types/fom/rpr/source.txt" "$STAGE/licenses/RPR-FOM.NOTICE.txt"
cp "$ROOT/project/types/fom/link16/source.txt" "$STAGE/licenses/Link16-FOM.NOTICE.txt"
cp "$ROOT/project/types/fom/netn/source.txt" "$STAGE/licenses/NETN-FOM.NOTICE.txt"
# Video streaming (the optional godot_streaming module), when it was built: its licence and FFmpeg's (LGPL-2.1+)
STREAMING="$ROOT/submodules/godot_streaming/project/addons/godot_streaming/bin"
if [ -f "$STREAMING/ffmpeg.LICENSE.txt" ]; then
  cp "$STREAMING/godot_streaming.LICENSE.txt" "$STAGE/licenses/godot_streaming.LICENSE.txt"
  cp "$STREAMING/THIRD_PARTY_NOTICES.txt" "$STAGE/licenses/godot_streaming.THIRD_PARTY_NOTICES.txt"
  cp "$STREAMING/ffmpeg.LICENSE.txt" "$STAGE/licenses/ffmpeg.LICENSE.txt"
  cp "$STREAMING/ffmpeg.VERSION.txt" "$STAGE/licenses/ffmpeg.VERSION.txt"
fi
# The Interface Control Document (tools/gen_docs.sh)
if [ -f "$ROOT/docs/Iris_Sen_ICD.pdf" ]; then
  mkdir -p "$STAGE/docs"
  cp "$ROOT/docs/Iris_Sen_ICD.pdf" "$STAGE/docs/"
fi
if [ "$PLATFORM" = windows ]; then
  cp "$ROOT/tools/speed_test/speed_test.bat" "$ROOT/tools/performance/performance_test.bat" "$STAGE/"
  CRT="${VC_CRT_DIR:-}"
  if [ -z "$CRT" ]; then
    # The newest VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT of any Visual Studio
    CRT="$(ls -d /c/Program\ Files*/Microsoft\ Visual\ Studio/*/*/VC/Redist/MSVC/14.*/x64/Microsoft.VC14*.CRT 2>/dev/null \
      | sort -t/ -k10,10V | tail -1 || true)"
  fi
  if [ -n "$CRT" ] && ls "$CRT"/msvcp140.dll > /dev/null 2>&1; then
    cp "$CRT"/*.dll "$STAGE/"
    echo "C++ runtime from $CRT"
  else
    echo "::warning::no Microsoft C++ runtime found (set VC_CRT_DIR): Iris needs the VC++ redistributable installed"
  fi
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
  ISCC="${ISCC:-}"
  [ -n "$ISCC" ] || ISCC="$(command -v iscc || ls /c/Program\ Files*/Inno\ Setup\ */ISCC.exe "$LOCALAPPDATA"/Programs/Inno\ Setup\ */ISCC.exe 2>/dev/null | head -1 || true)"
  if [ -n "$ISCC" ]; then
    WIN_STAGE="$STAGE"; WIN_DIST="$ROOT/dist"; WIN_ISS="$ROOT/tools/installer/iris.iss"
    if command -v cygpath > /dev/null; then
      WIN_STAGE="$(cygpath -w "$STAGE")"; WIN_DIST="$(cygpath -w "$ROOT/dist")"; WIN_ISS="$(cygpath -w "$WIN_ISS")"
    fi
    "$ISCC" -Q "-DAppVersion=$VERSION" "-DSourceDir=$WIN_STAGE" "-DOutputDir=$WIN_DIST" "$WIN_ISS"
  else
    echo "::warning::Inno Setup (ISCC) not found: no Windows installer"
  fi
else
  chmod +x "$NAME/Iris.x86_64" "$NAME"/*.sh 2>/dev/null || true
  tar czf "$ROOT/dist/$NAME.tar.gz" "$NAME"
  if command -v dpkg-deb > /dev/null; then
    "$ROOT/tools/installer/build_deb.sh" "$STAGE" "$VERSION" "$ROOT/dist"
  else
    echo "::warning::dpkg-deb not found: no .deb"
  fi
fi
ls -la "$ROOT/dist"
