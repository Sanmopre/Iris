#!/usr/bin/env bash
# Builds the cesium_godot GDExtension (submodule submodules/godot_twin) for this OS, debug and release
# templates, into submodules/godot_twin/godot_digital_twin/addons/cesium_godot/lib.
# The first run builds cesium-native and its vcpkg dependencies (long); later runs reuse them.
set -euo pipefail
cd "$(dirname "$0")/../../submodules/godot_twin"
JOBS="$(nproc 2>/dev/null || echo 4)"
python -m venv .venv
if [ -d .venv/Scripts ]; then BIN=.venv/Scripts; else BIN=.venv/bin; fi
"$BIN/python" -m pip install --quiet --upgrade pip
"$BIN/python" -m pip install --quiet scons cmake ninja pkgconf
export PATH="$PWD/$BIN:$PATH"
if [ "$(uname -s)" = Linux ]; then
  # GCC 12 reports a false use-after-free in cesium-native's ReferenceCounted, and cesium-native builds with -Werror.
  export CXXFLAGS="${CXXFLAGS:-} -Wno-use-after-free -Wno-error=use-after-free"
fi
for target in template_debug template_release; do
  extra=""
  [ "$target" = template_release ] && extra="production=yes"
  "$BIN/python" -m SCons -j"$JOBS" arch=x86_64 compileTarget=extension target="$target" $extra
done
ls -la godot_digital_twin/addons/cesium_godot/lib
