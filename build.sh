#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

if [ ! -f assets/AppIcon.icns ]; then
    echo "Generating app icon…"
    ./Scripts/make-icon.sh
fi

echo "Building Islafy (release)…"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/Islafy"
APP="dist/Islafy.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH" "$APP/Contents/MacOS/Islafy"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [ -f assets/DemoCover.jpg ]; then
    cp assets/DemoCover.jpg "$APP/Contents/Resources/DemoCover.jpg"
fi

# MediaRemoteAdapter (BSD-3-Clause): lets macOS read the system now-playing
# session through the platform-signed /usr/bin/perl helper.
ADAPTER_DIR="ThirdParty/mediaremote-adapter"
if [ ! -f "$ADAPTER_DIR/prebuilt/MediaRemoteAdapter.framework/MediaRemoteAdapter" ]; then
    echo "error: MediaRemoteAdapter.framework is missing" >&2
    echo "Build it with Scripts/build-adapter.sh first." >&2
    exit 1
fi
cp "$ADAPTER_DIR/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/mediaremote-adapter.pl"
cp -R "$ADAPTER_DIR/prebuilt/MediaRemoteAdapter.framework" "$APP/Contents/Resources/"
if [ -f "$ADAPTER_DIR/prebuilt/MediaRemoteAdapterTestClient" ]; then
    cp "$ADAPTER_DIR/prebuilt/MediaRemoteAdapterTestClient" "$APP/Contents/Resources/"
fi
cp "$ADAPTER_DIR/LICENSE" "$APP/Contents/Resources/MediaRemoteAdapter-LICENSE.txt"

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || {
    echo "warning: codesign failed; the app can still run locally" >&2
}

echo "Built $APP"
echo "Run with: open \"$PWD/$APP\""
