#!/bin/bash
# Archives the sandboxed Mac App Store build (target HexjotAppStore) and uploads it to App Store Connect.
# It shares the iOS bundle identifier, so the build lands on the same app record as a macOS build.
set -euo pipefail
# App Store validation rejects a Mac package whose files only the owner can read, so keep the default mask.
umask 022
fail() { echo "$*" >&2; exit 1; }
usage='mac-appstore.sh archive VERSION BUILD | verify VERSION BUILD ARCHIVE | upload VERSION BUILD'
here="$(cd "$(dirname "$0")" && pwd)"
mode=${1:-}
version=${2:-}
build=${3:-}
case "$mode" in
  archive|upload) [[ $# == 3 ]] || fail "$usage" ;;
  verify) [[ $# == 4 ]] || fail "$usage" ;;
  *) fail "$usage" ;;
esac
[[ $version =~ ^[0-9]+([.][0-9]+){1,2}$ && $build =~ ^[1-9][0-9]*$ ]] || fail "$usage"
verify() {
  local app="$1/Products/Applications/Hexjot.app"
  codesign --verify --strict --deep "$app"
  python3 - "$app" "$version" "$build" <<'PY'
import pathlib, plistlib, subprocess, sys
app, version, build = sys.argv[1:]
info = plistlib.loads((pathlib.Path(app) / "Contents/Info.plist").read_bytes())
ent = plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", ":-", app], stderr=subprocess.DEVNULL))
bundle = "com.marcusfei.hexjot.ios"
def check(values, expected):
    for key, value in expected.items():
        if values.get(key) != value:
            sys.exit(f"Mismatch: {key} expected {value}, found {values.get(key)}")
check(info, dict(CFBundleIdentifier=bundle, CFBundleShortVersionString=version, CFBundleVersion=build,
                 LSApplicationCategoryType="public.app-category.productivity", ITSAppUsesNonExemptEncryption=False))
check(ent, {"com.apple.application-identifier": "Q9MD524YL5." + bundle,
            "com.apple.developer.team-identifier": "Q9MD524YL5",
            "com.apple.security.app-sandbox": True,
            "com.apple.security.network.client": True,
            "com.apple.developer.icloud-container-environment": "Production",
            "com.apple.developer.icloud-container-identifiers": ["iCloud.com.marcusfei.hexjot"]})
if "CloudKit" not in ent.get("com.apple.developer.icloud-services", []) or not ent.get("com.apple.developer.aps-environment"):
    sys.exit("Missing CloudKit or push entitlement")
binary = pathlib.Path(app) / "Contents/MacOS/Hexjot"
if b"api.github.com" in binary.read_bytes():
    sys.exit("The GitHub update check is compiled into the App Store build")
if not (pathlib.Path(app) / "Contents/Resources/PrivacyInfo.xcprivacy").exists():
    sys.exit("Missing privacy manifest")
print(f"Verified Mac {bundle} {version} ({build}): signature, team, sandbox, Production CloudKit, push, no updater")
PY
}
if [[ "$mode" == verify ]]; then verify "$4"; exit 0; fi
cd "$(git rev-parse --show-toplevel)"
[[ -f Hexjot.xcodeproj/project.pbxproj && -f Mac/HexjotAppStore.entitlements ]] || fail "Run in Hexjot"
sha=$(git rev-parse HEAD)
branch=$(git symbolic-ref --short HEAD) || fail "Detached HEAD"
clean_remote() {
  local status_output
  status_output=$(git status --porcelain --untracked-files=all) || fail "Cannot verify Git status"
  [[ $(git rev-parse HEAD) == "$sha" && -z "$status_output" ]] || fail "Source changed or uncommitted files present"
  [[ $(git ls-remote --exit-code origin "refs/heads/$branch" | cut -f1) == "$sha" ]] || fail "Remote branch differs from HEAD"
}
clean_remote
d="$PWD/build/appstore-mac/$version-$build"
a="$d/Hexjot.xcarchive"
if [[ "$mode" == archive ]]; then
  mkdir -p build/appstore-mac
  mkdir "$d" || fail "Existing run. Inspect before resuming"
  echo "$sha" > "$d/commit"
  xcodebuild -project Hexjot.xcodeproj -scheme HexjotAppStore -configuration Release \
    -destination generic/platform=macOS -derivedDataPath "$d/DerivedData" -archivePath "$a" \
    CURRENT_PROJECT_VERSION="$build" -allowProvisioningUpdates archive >"$d/archive.log" 2>&1 || fail "Archive failed. Inspect $d/archive.log"
  clean_remote
  verify "$a"
  (cd "$a" && shasum -a 256 Products/Applications/Hexjot.app/Contents/MacOS/Hexjot Info.plist) > "$d/binary.sha256"
  echo "$a"
else
  [[ "$(cat "$d/commit")" == "$sha" ]] || fail "Archive commit mismatch"
  (cd "$a" && shasum -a 256 -c "$d/binary.sha256")
  verify "$a"
  mkdir "$d/upload-attempt" || fail "Inspect App Store Connect and upload.log before retrying"
  xcodebuild -exportArchive -archivePath "$a" -exportPath "$d/export" \
    -exportOptionsPlist "$here/AppStore.plist" -allowProvisioningUpdates >"$d/upload.log" 2>&1 || fail "Check $d/upload.log and Apple status before retrying"
  echo "Check processing in App Store Connect"
fi
