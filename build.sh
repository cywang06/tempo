#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
SDK="$(xcrun --show-sdk-path)"
# Swift 5.10 command-line tools ship with the compatible macOS 14.5 SDK on this machine.
if swift --version 2>/dev/null | head -1 | grep -q '5.10'; then
  if [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk ]; then
    SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk
  fi
fi
mkdir -p build.noindex/module-cache build.noindex/Tempo.app/Contents/MacOS build.noindex/Tempo.app/Contents/Resources
python3 Scripts/toolchain-overlay.py
swiftc -framework EventKit -vfsoverlay "$PWD/build.noindex/toolchain/overlay.json" -sdk "$SDK" -target "$(uname -m)-apple-macosx14.0" -module-cache-path build.noindex/module-cache \
  -parse-as-library $(find Sources -name '*.swift' | sort) -o build.noindex/Tempo.app/Contents/MacOS/Tempo
cp Info.plist build.noindex/Tempo.app/Contents/Info.plist
cp Resources/AppIcon.icns build.noindex/Tempo.app/Contents/Resources/AppIcon.icns
# File Provider can reattach FinderInfo in Documents between xattr and signing.
# Sign a clean temporary copy outside the synced folder, then copy its contents back.
SIGN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tempo-sign.XXXXXX")
trap 'rm -rf "$SIGN_DIR"' EXIT
ditto --norsrc --noextattr build.noindex/Tempo.app "$SIGN_DIR/Tempo.app"
xattr -cr "$SIGN_DIR/Tempo.app"
codesign --force --sign - "$SIGN_DIR/Tempo.app"
codesign --verify --deep --strict "$SIGN_DIR/Tempo.app"
mkdir -p outputs
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
ARCHIVE="outputs/Tempo-v$VERSION-local-build-$(uuidgen).zip"
(set -o noclobber; : > "$ARCHIVE")
ditto --norsrc --noextattr -c -k --keepParent "$SIGN_DIR/Tempo.app" "$ARCHIVE"
printf 'Created archive %s\n' "$ARCHIVE"
ditto --norsrc --noextattr "$SIGN_DIR/Tempo.app" build.noindex/Tempo.app
if [ "${1:-}" = "--test" ]; then
  swiftc -framework EventKit -vfsoverlay "$PWD/build.noindex/toolchain/overlay.json" -sdk "$SDK" -target "$(uname -m)-apple-macosx14.0" -module-cache-path build.noindex/module-cache \
    -parse-as-library Sources/Models/*.swift Sources/MockData/*.swift Sources/State/*.swift Tests/*.swift -o build.noindex/StateTests
  build.noindex/StateTests
fi
printf 'Built %s/build.noindex/Tempo.app\n' "$PWD"
