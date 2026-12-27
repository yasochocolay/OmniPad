#!/bin/bash
# Builds OmniView.app for macOS 12 and later. Only needs Apple's Command Line Tools (xcode-select --install).
# Usage: ./build.sh              -> build/OmniView.app for this Mac
#        ./build.sh --universal  -> same, for Apple silicon and Intel
set -euo pipefail
cd "$(dirname "$0")"

[ "$(uname)" = "Darwin" ] || { echo "This app has to be built on a Mac." >&2; exit 1; }

ARCHS=("$(uname -m)")
[ "${1:-}" = "--universal" ] && ARCHS=(arm64 x86_64)

APP="build/OmniView.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINARIES=()
for arch in "${ARCHS[@]}"; do
    echo "=== Compiling ($arch) ==="
    options=(-c release --product OmniView --triple "$arch-apple-macosx12.0" --build-path ".build/$arch")
    swift build "${options[@]}"
    BINARIES+=("$(swift build "${options[@]}" --show-bin-path)/OmniView")
done
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/OmniView"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"   # local signature, no Apple account needed

echo "=== Done: $PWD/$APP ==="
