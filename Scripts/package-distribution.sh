#!/bin/bash
set -euo pipefail
cd "${TEMPO_SOURCE_ROOT:-$(dirname "$0")/..}"

tag="${1:?Pass an existing release tag}"
output="${2:?Pass an absolute artifact directory}"
[[ "$tag" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)(-beta\.[0-9]+)?$ && "$output" == /* ]]
version="${BASH_REMATCH[1]}"
test "$(git rev-list -n 1 "$tag")" = "$(git rev-parse HEAD)"
plist=/usr/libexec/PlistBuddy
test "$("$plist" -c 'Print :CFBundleShortVersionString' Widgets/Host-Info.plist)" = "$version"
test "$("$plist" -c 'Print :CFBundleShortVersionString' Widgets/Extension-Info.plist)" = "$version"

: "${APPLE_TEAM_ID:?Configure the authorized signing team}"
: "${DEVELOPER_ID_P12_BASE64:?Developer ID Application certificate is required}"
: "${DEVELOPER_ID_P12_PASSWORD:?Configure the certificate password}"
: "${NOTARY_APPLE_ID:?Configure the notary Apple Account}"
: "${NOTARY_APP_PASSWORD:?Configure the notary app-specific password}"
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]

umask 077
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/tempo-distribution.XXXXXX")
keychain="$work/signing.keychain-db"
cleanup() {
  hdiutil detach "$work/mount" >/dev/null 2>&1 || true
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 -D > "$work/identity.p12"
security import "$work/identity.p12" -k "$keychain" -P "$DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
identity=$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/ { print $2 }')
[[ "$identity" =~ ^[A-F0-9]{40}$ ]]
group="$APPLE_TEAM_ID.tempo.widgets"

xcodebuild -project Tempo.xcodeproj -target Tempo -configuration Release \
  CODE_SIGNING_ALLOWED=NO REGISTER_APP_WITH_LAUNCH_SERVICES=NO \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO "TEMPO_WIDGET_GROUP=$group" \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) WIDGET_INLINE_ACTIONS' \
  "CONFIGURATION_BUILD_DIR=$work/products" "OBJROOT=$work/objects" build
app="$work/products/Tempo.app"
widget="$app/Contents/PlugIns/TempoWidgets.appex"
xattr -cr "$app"
for role in Extension Host; do
  sed "s/\$(TEMPO_WIDGET_GROUP)/$group/g" "Widgets/$role.entitlements" > "$work/$role.entitlements"
  bundle="$app"
  [[ "$role" == Extension ]] && bundle="$widget"
  codesign --force --sign "$identity" --keychain "$keychain" --options runtime --timestamp \
    --entitlements "$work/$role.entitlements" "$bundle"
  codesign -d --entitlements :- "$bundle" > "$work/signed.plist" 2>/dev/null
  signed=$(codesign -dvv "$bundle" 2>&1)
  grep -Fxq "TeamIdentifier=$APPLE_TEAM_ID" <<< "$signed"
  grep -Fq 'Authority=Developer ID Application:' <<< "$signed"
  test "$("$plist" -c 'Print :com.apple.security.application-groups:0' "$work/signed.plist")" = "$group"
done
codesign --verify --deep --strict "$app"
lipo "$app/Contents/MacOS/Tempo" -verify_arch arm64 x86_64
lipo "$widget/Contents/MacOS/TempoWidgets" -verify_arch arm64 x86_64

mkdir -p "$work/image" "$work/mount" "$output"
ditto "$app" "$work/image/Tempo.app"
ln -s /Applications "$work/image/Applications"
artifact="Tempo-$tag-macOS.dmg"
dmg="$output/$artifact"
test ! -e "$dmg"
hdiutil create -volname Tempo -srcfolder "$work/image" -format UDZO "$dmg"
codesign --sign "$identity" --keychain "$keychain" --timestamp "$dmg"
xcrun notarytool store-credentials tempo-notary --keychain "$keychain" --apple-id "$NOTARY_APPLE_ID" \
  --team-id "$APPLE_TEAM_ID" --password "$NOTARY_APP_PASSWORD" >/dev/null
xcrun notarytool submit "$dmg" --keychain "$keychain" --keychain-profile tempo-notary --wait --output-format json > "$work/notary.json"
test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$work/notary.json")" = Accepted
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$work/mount" "$dmg" >/dev/null
codesign --verify --deep --strict "$work/mount/Tempo.app"
spctl --assess --type execute "$work/mount/Tempo.app"
build=$("$plist" -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")
commit=$(git rev-parse HEAD)
cd "$output"
shasum -a 256 "$artifact" > SHA256SUMS
python3 - "$tag" "$version" "$build" "$commit" "$artifact" <<'PY'
import json
from pathlib import Path
import sys
tag, version, build, commit, artifact = sys.argv[1:]
manifest = dict(tag=tag, version=version, build=build, commit=commit, configuration="Release",
                architectures=["arm64", "x86_64"], artifact=artifact,
                sha256=Path("SHA256SUMS").read_text().split()[0], signing="Developer ID Application",
                notarization="accepted and stapled", gatekeeper="passed", tests="passed by workflow build step")
Path("artifact-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY
