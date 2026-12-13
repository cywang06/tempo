#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

mode="${1:---qa}"
if [[ "${2:-}" == --print-plan ]]; then
  python3 Scripts/qa-build-policy.py "$mode"
  exit
fi
# Values are shell-quoted by this repository-owned policy module.
eval "$(python3 Scripts/qa-build-policy.py "$mode" --shell)"
build_dir="$PWD/build.noindex/$qa_variant"
settings=("TEMPO_HOST_ID=$qa_bundle_id" "TEMPO_DISPLAY_NAME=$qa_display_name" "TEMPO_WIDGET_SCHEME=$qa_scheme"
  "SWIFT_ACTIVE_COMPILATION_CONDITIONS=\$(inherited) $qa_flags")
if [[ -n "$qa_destination" ]]; then
  python3 Scripts/qa-build-policy.py "$mode" --check-running

fi

if [[ -n "${TEMPO_WIDGET_TEAM:-}" || -n "${TEMPO_WIDGET_SIGN_IDENTITY:-}" || "$qa_configuration" == Release ]]; then
  : "${TEMPO_WIDGET_TEAM:?Set the Apple developer team identifier}"
  : "${TEMPO_WIDGET_SIGN_IDENTITY:?Set an installed Apple signing identity}"
  if [[ ! "$TEMPO_WIDGET_TEAM" =~ ^[A-Z0-9]{10}$ ]]; then
    printf 'Invalid Apple developer team identifier.\n' >&2
    exit 2
  fi
  suffix="$qa_group_suffix"
  settings+=("DEVELOPMENT_TEAM=$TEMPO_WIDGET_TEAM" "CODE_SIGN_IDENTITY=$TEMPO_WIDGET_SIGN_IDENTITY"
    "TEMPO_WIDGET_GROUP=$TEMPO_WIDGET_TEAM.$suffix" TEMPO_HOST_ENTITLEMENTS=Widgets/Host.entitlements
    TEMPO_EXTENSION_ENTITLEMENTS=Widgets/Extension.entitlements)
else
  printf 'Building an ad hoc QA bundle for packaging and gallery checks. Shared App Group data requires team signing.\n'
fi

# Keep signed products outside the synced workspace until signing completes.
sign_dir=$(mktemp -d "${TMPDIR:-/tmp}/tempo-widgets.XXXXXX")
trap 'rm -rf "$sign_dir"' EXIT
xcodebuild -project Tempo.xcodeproj -target Tempo -configuration "$qa_configuration" \
  "CONFIGURATION_BUILD_DIR=$sign_dir" "SYMROOT=$sign_dir/products" "OBJROOT=$build_dir/intermediates" "${settings[@]}" REGISTER_APP_WITH_LAUNCH_SERVICES=NO build

app="$sign_dir/Tempo.app"
extension="$app/Contents/PlugIns/TempoWidgets.appex"
if [[ -n "$qa_destination" ]]; then
  # Increment the managed QA build number so WidgetKit does not keep an old renderer.
  python3 - "$app" "$qa_destination" <<'PYQA'
import pathlib,plistlib,sys
app,old=map(pathlib.Path,sys.argv[1:])
host=app/'Contents/Info.plist'; info=plistlib.loads(host.read_bytes())
prefix,_,seq=info['CFBundleVersion'].partition('.')
previous=0
try:
 old_version=plistlib.loads((old/'Contents/Info.plist').read_bytes())['CFBundleVersion']
 old_prefix,_,old_seq=old_version.partition('.')
 if old_prefix==prefix: previous=int(old_seq)
except (FileNotFoundError,ValueError,KeyError): pass
version=prefix+'.'+str(max(int(seq),previous+1))
for file in [host,app/'Contents/PlugIns/TempoWidgets.appex/Contents/Info.plist']:
 values=plistlib.loads(file.read_bytes()); values['CFBundleVersion']=version
 file.write_bytes(plistlib.dumps(values))
PYQA
  xcrun swift Scripts/generate-qa-icon.swift "$sign_dir/QA.iconset"
  iconutil -c icns "$sign_dir/QA.iconset" -o "$app/Contents/Resources/AppIcon.icns"
  codesign --force --sign "${TEMPO_WIDGET_SIGN_IDENTITY:--}" --preserve-metadata=identifier,entitlements,requirements "$extension"
  codesign --force --sign "${TEMPO_WIDGET_SIGN_IDENTITY:--}" --preserve-metadata=identifier,entitlements,requirements "$app"
fi
codesign --verify --deep --strict "$app"
if [[ -n "${TEMPO_WIDGET_TEAM:-}" ]]; then
  for bundle in "$app" "$extension"; do
    codesign -dv --verbose=4 "$bundle" 2>&1 | rg -Fx "TeamIdentifier=$TEMPO_WIDGET_TEAM"
    expected_group="$TEMPO_WIDGET_TEAM.$suffix"
    actual_group=$(/usr/libexec/PlistBuddy -c 'Print :TempoWidgetGroup' "$bundle/Contents/Info.plist")
    codesign -d --entitlements :- "$bundle" > "$sign_dir/signed-entitlements.plist" 2>/dev/null
    signed_group=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$sign_dir/signed-entitlements.plist")
    if [[ "$actual_group" != "$expected_group" || "$signed_group" != "$expected_group" ]]; then
      printf 'App Group mismatch in %s (expected %s).\n' "$bundle" "$expected_group" >&2
      exit 1
    fi

  done
fi
test "$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$extension/Contents/Info.plist")" = com.apple.widgetkit-extension
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
archive="outputs/Tempo-v$version-${mode#--}-local-$(uuidgen).zip"
mkdir -p outputs
(set -o noclobber; : > "$archive")
ditto --norsrc --noextattr -c -k --keepParent "$app" "$archive"
if [[ -n "$qa_destination" ]]; then
  # A widget can start the host while compilation is underway. Recheck at replacement time.
  python3 Scripts/qa-build-policy.py "$mode" --check-running
  mkdir -p "$(dirname "$qa_destination")" "$build_dir"
  if [[ -e "$qa_destination" ]]; then
    # This path is exclusively managed by this script; keep a recoverable ZIP before replacement.
    rollback="$HOME/Library/Caches/Tempo Managed QA.noindex/Rollbacks/$(date +%Y%m%d-%H%M%S)-$(uuidgen).zip"
    mkdir -p "$(dirname "$rollback")"
    ditto --norsrc --noextattr -c -k --keepParent "$qa_destination" "$rollback"
    unzip -tq "$rollback"
    mv "$qa_destination" "$sign_dir/previous-managed.app"
  fi
  if ! ditto --norsrc --noextattr "$app" "$qa_destination" || ! codesign --verify --deep --strict "$qa_destination"; then
    # Restore the previous managed installation, if any. Never touch other QA bundles.
    if [[ -e "$sign_dir/previous-managed.app" ]]; then
      mv "$qa_destination" "$sign_dir/failed-managed.app"
      mv "$sign_dir/previous-managed.app" "$qa_destination"
    fi
    exit 4
  fi
  printf '%s\n' "$qa_destination" > "$build_dir/app-path.txt"
  # Register only the stable managed path. Temporary products are not runnable installations.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$qa_destination"
  printf 'Updated managed %s; archive %s\n' "$qa_destination" "$archive"
else
  printf 'Production package created at %s; no installation or registration performed.\n' "$archive"
fi
