"""Work around duplicate SwiftBridging maps in mixed command-line tool installs.
The VFS overlay only affects this compiler invocation; no system files are edited.
"""
import json
from pathlib import Path
import subprocess

compiler = Path(subprocess.check_output(['xcrun', '--find', 'swiftc'], text=True).strip()).resolve()
include = compiler.parent.parent / 'include/swift'
old = include / 'module.modulemap'
new = include / 'bridging.modulemap'
out = Path('build.noindex/toolchain').resolve()
out.mkdir(parents=True, exist_ok=True)
roots = []
if old.exists() and new.exists() and 'module SwiftBridging' in old.read_text() and 'module SwiftBridging' in new.read_text():
    empty = out / 'empty.modulemap'
    empty.write_text('// Duplicate SwiftBridging definition suppressed for this build.\n')
    roots.append({'type': 'file', 'name': str(old), 'external-contents': str(empty)})
(out / 'overlay.json').write_text(json.dumps({'version': 0, 'roots': roots}))
