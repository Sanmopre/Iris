#!/usr/bin/env bash
# Downloads a Sen release archive from airbus/sen, checks it against SHA256SUMS and extracts it.
# Usage: fetch_sen.sh <version> <asset> <dest-dir>
# Prints the release root (the folder holding cmake/ bin/ lib/) on the last line, and writes
# SEN_RELEASE_DIR to $GITHUB_ENV when run in GitHub Actions.
set -euo pipefail
VERSION="$1" ASSET="$2" DEST="$3"
mkdir -p "$DEST"
cd "$DEST"
if [ ! -f "$ASSET" ]; then
  gh release download "$VERSION" -R airbus/sen -p "$ASSET" -p SHA256SUMS --clobber
fi
grep " \*\?$ASSET\$" SHA256SUMS | sha256sum -c -
if [ ! -d extracted ]; then
  mkdir extracted
  case "$ASSET" in
    *.zip) python -m zipfile -e "$ASSET" extracted ;; # (the Windows runner has no unzip)
    *.tar.gz) tar xzf "$ASSET" -C extracted ;;
  esac
fi
CFG="$(find extracted -path '*cmake/sen/sen-config.cmake' | head -1)"
[ -n "$CFG" ] || { echo "no cmake/sen/sen-config.cmake in $ASSET"; exit 1; }
ROOT="$(cd "$(dirname "$CFG")/../.." && (pwd -W 2>/dev/null || pwd))"
[ -n "${GITHUB_ENV:-}" ] && echo "SEN_RELEASE_DIR=$ROOT" >> "$GITHUB_ENV"
echo "$ROOT"
