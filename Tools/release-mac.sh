#!/bin/bash
# Builds, signs, notarizes and publishes the Mac app as a GitHub Release.
#
# Requirements:
#   - Xcode signed in to the developer account for team Q9MD524YL5 (Settings > Accounts).
#     The export creates a Developer ID provisioning profile with the iCloud container,
#     which CloudKit requires outside the Mac App Store.
#   - A notarytool keychain profile for the same team. NOTARY_KEYCHAIN_PROFILE overrides
#     the default, "spotter-notary".
#   - gh signed in with write access to the repository.
#
# Usage: Tools/release-mac.sh [--app <exported Hexjot.app>] [--no-publish]
#   --app skips archiving and exporting and starts from an app already exported with Developer ID,
#   for example by Xcode's Organizer (Distribute App > Direct Distribution).
set -euo pipefail
PUBLISH=1
SOURCE_APP=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-publish) PUBLISH=0 ;;
        --app) SOURCE_APP="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift ;;
        *) echo "Unknown option $1" >&2; exit 1 ;;
    esac
    shift
done
cd "$(dirname "$0")/.."

TEAM_ID="Q9MD524YL5"
NOTARY_PROFILE="${NOTARY_KEYCHAIN_PROFILE:-spotter-notary}"
VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}$/\1/p' project.yml)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "No x.y.z MARKETING_VERSION in project.yml" >&2; exit 1; }
OUT="build/release"
ARCHIVE="$OUT/Hexjot.xcarchive"
APP="$OUT/export/Hexjot.app"
DMG="$OUT/Hexjot-$VERSION.dmg"

if [[ -n "$SOURCE_APP" ]]; then
    [[ -d "$SOURCE_APP" ]] || { echo "No app at $SOURCE_APP" >&2; exit 1; }
    rm -rf "$OUT/export" "$OUT/dmg" "$OUT"/*.dmg "$OUT"/*.zip
    mkdir -p "$OUT/export"
    ditto "$SOURCE_APP" "$APP"
else
rm -rf "$OUT"
mkdir -p "$OUT"
xcodegen generate >/dev/null

echo "Archiving Hexjot $VERSION…"
xcodebuild -project Hexjot.xcodeproj -scheme Hexjot -configuration Release \
    -archivePath "$ARCHIVE" -allowProvisioningUpdates \
    ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" archive -quiet

cat > "$OUT/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF

echo "Exporting with Developer ID…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
    -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates -quiet
fi

echo "Checking the signature…"
codesign --verify --deep --strict "$APP"
INFO="$(codesign -dv --verbose=4 "$APP" 2>&1)"
grep -q "^Authority=Developer ID Application" <<< "$INFO" || { echo "Not signed with Developer ID" >&2; exit 1; }
grep -q "^TeamIdentifier=$TEAM_ID$" <<< "$INFO" || { echo "Wrong team" >&2; exit 1; }
grep -q "flags=.*runtime" <<< "$INFO" || { echo "Hardened Runtime is off" >&2; exit 1; }
codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "iCloud.com.marcusfei.hexjot" \
    || { echo "The iCloud container entitlement is missing" >&2; exit 1; }
[[ -f "$APP/Contents/embedded.provisionprofile" ]] || { echo "No provisioning profile embedded" >&2; exit 1; }

if xcrun stapler validate "$APP" >/dev/null 2>&1; then
    echo "The app is already notarized."
else
    echo "Notarizing the app…"
    ditto -c -k --keepParent "$APP" "$OUT/Hexjot-notarization.zip"
    xcrun notarytool submit "$OUT/Hexjot-notarization.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
fi

echo "Building the disk image…"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Hexjot" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
IDENTITY="$(sed -n 's/^Authority=\(Developer ID Application.*\)$/\1/p' <<< "$INFO" | head -1)"
codesign --sign "$IDENTITY" --timestamp "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
shasum -a 256 "$DMG"

[[ "$PUBLISH" == 1 ]] || { echo "Built $DMG"; exit 0; }

echo "Publishing v$VERSION…"
NOTES="docs/releases/$VERSION.md"
[[ -s "$NOTES" ]] || { echo "Write $NOTES first" >&2; exit 1; }
gh release create "v$VERSION" "$DMG" --title "Hexjot $VERSION" --notes-file "$NOTES" --target main
gh release view "v$VERSION" --json assets --jq '.assets[].url'
