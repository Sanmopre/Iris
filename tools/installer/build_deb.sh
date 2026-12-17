#!/usr/bin/env bash
# Builds the Debian / Ubuntu package of Iris from the staged package (tools/ci/package.sh):
#   /opt/iris/                 the export, licences, docs; /opt/iris/config -> /etc/iris
#   /etc/iris/*.yaml           the configuration (conffiles: an upgrade keeps the site's changes and asks about them)
#   /usr/bin/iris              starts Iris (any arguments: iris --headless --check-config)
#   /usr/share/applications/   Iris, and "Iris: check the configuration" (in a terminal)
#   /usr/share/icons/hicolor/scalable/apps/iris.svg
# Logs and crash reports: ~/.local/share/godot/app_userdata/Iris/logs of each user.
# Usage: build_deb.sh <staged package> <version> <output dir>      (needs dpkg-deb)
set -euo pipefail
STAGE="$1" VERSION="$2" DIST="$3"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# A Debian version starts with a digit: a tag (0.1.0, v0.1.0) as it is, a commit as 0.0.0~g<commit>
DEB_VERSION="${VERSION#v}"
[[ "$DEB_VERSION" =~ ^[0-9] ]] || DEB_VERSION="0.0.0~g$DEB_VERSION"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PKG="$WORK/iris"
mkdir -p "$PKG/DEBIAN" "$PKG/opt/iris" "$PKG/etc/iris" "$PKG/usr/bin" "$PKG/usr/share/applications" \
  "$PKG/usr/share/icons/hicolor/scalable/apps" "$PKG/usr/share/doc/iris"

cp -r "$STAGE"/. "$PKG/opt/iris/"
rm -rf "$PKG/opt/iris/config"
cp -r "$STAGE/config"/. "$PKG/etc/iris/"
ln -s /etc/iris "$PKG/opt/iris/config"
chmod 755 "$PKG/opt/iris/Iris.x86_64"
find "$PKG/opt/iris" -name "*.so*" -exec chmod 644 {} +

cat > "$PKG/usr/bin/iris" <<'SH'
#!/bin/sh
# Iris, the image generator (configuration: /etc/iris; logs: ~/.local/share/godot/app_userdata/Iris/logs)
exec /opt/iris/Iris.x86_64 "$@"
SH
chmod 755 "$PKG/usr/bin/iris"

cp "$ROOT/project/icon.svg" "$PKG/usr/share/icons/hicolor/scalable/apps/iris.svg"
cat > "$PKG/usr/share/applications/iris.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Iris
Comment=Image generator driven over Sen
Exec=/opt/iris/Iris.x86_64
Icon=iris
Terminal=false
Categories=Graphics;3DGraphics;
DESKTOP
cat > "$PKG/usr/share/applications/iris-check-config.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Iris: check the configuration
Comment=Checks /etc/iris against the interface's schemas
Exec=sh -c "/opt/iris/Iris.x86_64 --headless --check-config; echo; echo 'Press Enter to close'; read x"
Icon=iris
Terminal=true
Categories=Graphics;3DGraphics;
DESKTOP

cat > "$PKG/usr/share/doc/iris/copyright" <<'COPYRIGHT'
Iris: https://github.com/Sanmopre/Iris
The licences of Iris and of everything it includes (Godot, Sen, godot_twin, FFmpeg, the FOM modules...) are in
/opt/iris/licenses.
COPYRIGHT

( cd "$PKG/etc/iris" && find . -type f | sed 's#^\.#/etc/iris#' | sort ) > "$PKG/DEBIAN/conffiles"
SIZE="$(du -sk "$PKG" | cut -f1)"
cat > "$PKG/DEBIAN/control" <<CONTROL
Package: iris
Version: $DEB_VERSION
Architecture: amd64
Maintainer: Iris project <iris@invalid>
Installed-Size: $SIZE
Depends: libc6 (>= 2.35), libvulkan1, libgl1, libx11-6, libxcursor1, libxext6, libxi6, libxinerama1, libxrandr2
Recommends: libasound2 | libasound2t64, libpulse0, mesa-vulkan-drivers
Section: graphics
Priority: optional
Homepage: https://www.santiagomoliner.com/Iris/
Description: Image generator driven over Sen
 Iris renders the world, entities, views and sensors that a simulation publishes over the Sen middleware, and answers
 its terrain queries. Configuration in /etc/iris (check it with: iris --headless --check-config).
CONTROL

mkdir -p "$DIST"
OUT="$DIST/iris_${DEB_VERSION}_amd64.deb"
dpkg-deb --build --root-owner-group "$PKG" "$OUT"
echo "$OUT"
