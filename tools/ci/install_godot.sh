#!/usr/bin/env bash
# Installs the Godot editor and this OS's x86_64 export templates for GODOT_VERSION into <dest>,
# and writes GODOT (the editor binary) to $GITHUB_ENV.
# Usage: install_godot.sh <version> <dest>      e.g. install_godot.sh 4.8 "$RUNNER_TEMP/godot"
set -euo pipefail
VERSION="$1" DEST="$2"
TAG="$VERSION-stable"
mkdir -p "$DEST"
cd "$DEST"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    EDITOR_ZIP="Godot_v${TAG}_win64.exe.zip"; EDITOR="Godot_v${TAG}_win64_console.exe"
    TEMPLATES="windows_debug_x86_64.exe windows_release_x86_64.exe windows_debug_x86_64_console.exe windows_release_x86_64_console.exe"
    TPL_DIR="$APPDATA/Godot/export_templates/${VERSION}.stable" ;;
  *)
    EDITOR_ZIP="Godot_v${TAG}_linux.x86_64.zip"; EDITOR="Godot_v${TAG}_linux.x86_64"
    TEMPLATES="linux_debug.x86_64 linux_release.x86_64"
    TPL_DIR="$HOME/.local/share/godot/export_templates/${VERSION}.stable" ;;
esac
if [ ! -f "$EDITOR" ]; then
  gh release download "$TAG" -R godotengine/godot-builds -p "$EDITOR_ZIP" --clobber
  python -m zipfile -e "$EDITOR_ZIP" . # (Git's shell on Windows runners has no unzip)
  rm -f "$EDITOR_ZIP"
  chmod +x "$EDITOR" || true
fi
if [ ! -d templates ]; then
  # The .tpz holds every platform (1.3 GB): keep only what this OS exports.
  gh release download "$TAG" -R godotengine/godot-builds -p "Godot_v${TAG}_export_templates.tpz" --clobber
  python - "Godot_v${TAG}_export_templates.tpz" templates version.txt $TEMPLATES <<'PY'
import sys, zipfile, os
tpz, out, *names = sys.argv[1:]
os.makedirs(out, exist_ok=True)
with zipfile.ZipFile(tpz) as z:
    for n in names:
        member = "templates/" + n
        if member in z.namelist():
            with z.open(member) as src, open(os.path.join(out, n), "wb") as dst:
                dst.write(src.read())
        else:
            print("not in the templates archive:", member)
PY
  rm -f "Godot_v${TAG}_export_templates.tpz"
fi
mkdir -p "$TPL_DIR"
cp templates/* "$TPL_DIR/"
chmod +x "$TPL_DIR"/* || true
ls -la "$TPL_DIR"
GODOT_BIN="$PWD/$EDITOR"
[ -n "${GITHUB_ENV:-}" ] && echo "GODOT=$GODOT_BIN" >> "$GITHUB_ENV"
"$GODOT_BIN" --version
