#!/bin/sh
# Builds build/Edgekeeper.app as a universal app (Apple silicon + Intel).
# Builds each architecture separately and merges them with lipo, because
# `swift build --arch arm64 --arch x86_64` needs the full Xcode app.
set -eu
cd "$(dirname "$0")/.."

APP=build/Edgekeeper.app
BIN=.build/Edgekeeper-universal

swift build -c release --triple arm64-apple-macosx13.0
swift build -c release --triple x86_64-apple-macosx13.0
lipo -create -output "$BIN" \
    .build/arm64-apple-macosx/release/Edgekeeper \
    .build/x86_64-apple-macosx/release/Edgekeeper

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Edgekeeper"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature: enough to run on your own Macs, not for distribution.
codesign --force --sign - "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Edgekeeper"))"
