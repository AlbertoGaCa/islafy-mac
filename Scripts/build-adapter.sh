#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

DIR="ThirdParty/mediaremote-adapter"

if ! command -v cmake >/dev/null 2>&1; then
    echo "cmake is required to rebuild MediaRemoteAdapter." >&2
    echo "A prebuilt copy is included in $DIR/prebuilt." >&2
    exit 1
fi

cmake -S "$DIR" -B "$DIR/build" -DCMAKE_BUILD_TYPE=Release
cmake --build "$DIR/build" --parallel

mkdir -p "$DIR/prebuilt"
rm -rf "$DIR/prebuilt/MediaRemoteAdapter.framework"
cp -R "$DIR/build/MediaRemoteAdapter.framework" "$DIR/prebuilt/"
cp "$DIR/build/MediaRemoteAdapterTestClient" "$DIR/prebuilt/"
echo "Updated $DIR/prebuilt"
