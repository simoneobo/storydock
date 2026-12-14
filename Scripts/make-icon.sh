#!/bin/bash
# Regenerates Resources/AppIcon.iconset (PNGs) and Resources/AppIcon.icns from the master SVG.
# Uses only macOS tools: qlmanage (SVG -> 1024px PNG), sips (resize), iconutil (iconset -> icns).
# The master branding/storydock-icon.svg is never modified.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SVG="$ROOT/branding/storydock-icon.svg"
ICONSET="$ROOT/Resources/AppIcon.iconset"
ICNS="$ROOT/Resources/AppIcon.icns"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

qlmanage -t -s 1024 -o "$TMP" "$SVG" >/dev/null 2>&1
MASTER="$TMP/storydock-icon.svg.png"
[ -s "$MASTER" ] || { echo "qlmanage did not produce $MASTER" >&2; exit 1; }

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
# name:pixels
for spec in icon_16x16:16 icon_16x16@2x:32 icon_32x32:32 icon_32x32@2x:64 \
            icon_128x128:128 icon_128x128@2x:256 icon_256x256:256 icon_256x256@2x:512 \
            icon_512x512:512 icon_512x512@2x:1024; do
  name="${spec%%:*}"; px="${spec##*:}"
  sips -z "$px" "$px" "$MASTER" --out "$ICONSET/$name.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$ICNS"
echo "Wrote $ICNS"
