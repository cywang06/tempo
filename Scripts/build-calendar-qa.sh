#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Explicitly isolated app; the normal build never enables this compilation flag.
SDK="$(xcrun --show-sdk-path)"
if swift --version 2>/dev/null | head -1 | grep -q '5.10'; then
  SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk
fi
mkdir -p build.noindex/Tempo-Calendar-QA.app/Contents/MacOS build.noindex/Tempo-Calendar-QA.app/Contents/Resources
cp Resources/AppIcon.icns build.noindex/Tempo-Calendar-QA.app/Contents/Resources/AppIcon.icns
python3 Scripts/toolchain-overlay.py
swiftc -framework EventKit -D CALENDAR_VISUAL_QA -vfsoverlay "$PWD/build.noindex/toolchain/overlay.json" -sdk "$SDK" -target "$(uname -m)-apple-macosx14.0" -module-cache-path build.noindex/module-cache -parse-as-library $(find Sources -name '*.swift' | sort) -o build.noindex/Tempo-Calendar-QA.app/Contents/MacOS/Tempo
python3 - <<'PY'
import plistlib
from pathlib import Path
p = plistlib.loads(Path('Info.plist').read_bytes())
p['CFBundleIdentifier'] = 'local.tempo.calendar-visual-qa'
p['CFBundleName'] = p['CFBundleDisplayName'] = 'Tempo Calendar QA'
Path('build.noindex/Tempo-Calendar-QA.app/Contents/Info.plist').write_bytes(plistlib.dumps(p))
PY
printf 'Built isolated build.noindex/Tempo-Calendar-QA.app (use the Calendar QA menu to switch fixtures).\n'
