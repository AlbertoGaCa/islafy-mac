#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

swift Scripts/make-icon.swift assets/icon-1024.png

ICONSET="assets/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

sips -z 16 16     assets/icon-1024.png --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -z 32 32     assets/icon-1024.png --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     assets/icon-1024.png --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -z 64 64     assets/icon-1024.png --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   assets/icon-1024.png --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -z 256 256   assets/icon-1024.png --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256   assets/icon-1024.png --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -z 512 512   assets/icon-1024.png --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512   assets/icon-1024.png --out "$ICONSET/icon_512x512.png"    >/dev/null
cp assets/icon-1024.png "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o assets/AppIcon.icns
rm -rf "$ICONSET"
echo "assets/AppIcon.icns"
