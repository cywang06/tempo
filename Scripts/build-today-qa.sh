#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --show-sdk-path)"
if swift --version 2>/dev/null | head -1 | grep -q '5.10'; then
  SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk
fi
mkdir -p build.noindex/Tempo-Today-QA.app/Contents/MacOS build.noindex/Tempo-Today-QA.app/Contents/Resources
python3 Scripts/toolchain-overlay.py
python3 - <<'PY'
from pathlib import Path
import json, plistlib, uuid
root = Path('build.noindex').resolve()
data = root / ('today-qa-data-' + uuid.uuid4().hex[:8])
data.mkdir()
source = Path('Sources/TempoApp.swift').read_text()
needle = 'TodoStore.persistent(directory: TodayVisualQA.directory)'
assert source.count(needle) == 1, 'QA storage injection point changed; refuse to build.'
source = source.replace(needle, 'TodoStore.persistent(directory: URL(fileURLWithPath: ' + json.dumps(str(data)) + '))')
(root / 'TodayQAApp.swift').write_text(source)
(root / 'today-qa-storage-path.txt').write_text(str(data))
p = plistlib.loads(Path('Info.plist').read_bytes())
p['CFBundleIdentifier'] = 'local.tempo.today-qa'
p['CFBundleName'] = p['CFBundleDisplayName'] = 'Tempo Today QA'
(root / 'Tempo-Today-QA.app/Contents/Info.plist').write_bytes(plistlib.dumps(p))
print('Isolated Today QA data:', data)
PY
swiftc -framework EventKit -D TODAY_VISUAL_QA -D CALENDAR_IMPORT_QA -vfsoverlay "$PWD/build.noindex/toolchain/overlay.json" -sdk "$SDK" -target "$(uname -m)-apple-macosx14.0" -module-cache-path build.noindex/module-cache -parse-as-library $(find Sources -name '*.swift' ! -name TempoApp.swift | sort) build.noindex/TodayQAApp.swift -o build.noindex/Tempo-Today-QA.app/Contents/MacOS/Tempo
cp Resources/AppIcon.icns build.noindex/Tempo-Today-QA.app/Contents/Resources/AppIcon.icns
printf 'Built build.noindex/Tempo-Today-QA.app (isolated persistent timer and schedule data).\n'
