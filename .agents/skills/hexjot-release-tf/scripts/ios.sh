#!/bin/bash
set -euo pipefail
umask 077
fail() { echo "$*" >&2; exit 1; }
usage='ios.sh check | archive VERSION BUILD | verify VERSION BUILD ARCHIVE | upload VERSION BUILD'
here="$(cd "$(dirname "$0")" && pwd)"
# Internal.plist uploads a build for internal TestFlight only. HEXJOT_EXPORT=AppStore uploads one
# that can also go to external testers and App Review.
options="$here/${HEXJOT_EXPORT:-Internal}.plist"
[[ -f "$options" ]] || { echo "No export options at $options" >&2; exit 1; }
mode=${1:-}
version=${2:-}
build=${3:-}
case "$mode" in
  check) [[ $# == 1 ]] || fail "$usage" ;;
  archive|upload) [[ $# == 3 ]] || fail "$usage" ;;
  verify) [[ $# == 4 ]] || fail "$usage" ;;
  *) fail "$usage" ;;
esac
if [[ "$mode" != check ]]; then
  [[ $version =~ ^[0-9]+([.][0-9]+){1,2}$ && $build =~ ^[1-9][0-9]*$ ]] || fail "$usage"
fi
verify() {
  local app="$1/Products/Applications/HexjotMobile.app"
  codesign --verify --strict --deep "$app"
  python3 - "$app" "$version" "$build" <<'PY'
import pathlib, plistlib, subprocess, sys
app, version, build = sys.argv[1:]
info = plistlib.loads((pathlib.Path(app) / "Info.plist").read_bytes())
ent = plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", ":-", app], stderr=subprocess.DEVNULL))
bundle = "com.marcusfei.hexjot.ios"
def check(values, expected):
    for key, value in expected.items():
        if values.get(key) != value:
            sys.exit(f"Mismatch: {key} expected {value}, found {values.get(key)}")
check(info, dict(CFBundleIdentifier=bundle, CFBundleShortVersionString=version, CFBundleVersion=build))
check(ent, {"application-identifier": "Q9MD524YL5." + bundle,
            "com.apple.developer.team-identifier": "Q9MD524YL5",
            "com.apple.developer.icloud-container-environment": "Production",
            "com.apple.developer.icloud-container-identifiers": ["iCloud.com.marcusfei.hexjot"]})
if "CloudKit" not in ent.get("com.apple.developer.icloud-services", []) or not ent.get("aps-environment"):
    sys.exit("Missing CloudKit or push entitlement")
print(f"Verified {bundle} {version} ({build}), signature, team, Production CloudKit and push")
PY
}
if [[ "$mode" == verify ]]; then verify "$4"; exit 0; fi
cd "$(git rev-parse --show-toplevel)"
[[ -f Hexjot.xcodeproj/project.pbxproj && -f iOS/HexjotApp.swift ]] || fail "Run in Hexjot"
for kind in fetch push; do
  if [[ "$kind" == push ]]; then
    url=$(git remote get-url --push --all origin)
  else
    url=$(git remote get-url --all origin)
  fi
  case "$url" in
    https://github.com/mmmmmmarcus/Hexjot.git|git@github.com:mmmmmmarcus/Hexjot.git) ;;
    *) fail "Verify origin $kind destination for mmmmmmarcus/Hexjot" ;;
  esac
done
sha=$(git rev-parse HEAD)
git status --short --branch
echo "HEAD $sha"
if [[ "$mode" == check ]]; then
  plutil -lint iOS/Info.plist iOS/HexjotMobile.entitlements "$here/Internal.plist" "$here/AppStore.plist"
  exit 0
fi
branch=$(git symbolic-ref --short HEAD) || fail "Detached HEAD"
clean_remote() {
  local status_output
  status_output=$(git status --porcelain --untracked-files=all) || fail "Cannot verify Git status"
  [[ $(git rev-parse HEAD) == "$sha" && -z "$status_output" ]] || fail "Source changed or uncommitted files present"
  [[ $(git ls-remote --exit-code origin "refs/heads/$branch" | cut -f1) == "$sha" ]] || fail "Remote branch differs from HEAD"
}
clean_remote
d="$PWD/build/testflight/$version-$build"
a="$d/HexjotMobile.xcarchive"
if [[ "$mode" == archive ]]; then
  mkdir -p build/testflight
  mkdir "$d" || fail "Existing run. Inspect before resuming"
  echo "$sha" > "$d/commit"
  xcodebuild -project Hexjot.xcodeproj -scheme HexjotMobile -configuration Release \
    -destination generic/platform=iOS -derivedDataPath "$d/DerivedData" -archivePath "$a" \
    CURRENT_PROJECT_VERSION="$build" -allowProvisioningUpdates archive >"$d/archive.log" 2>&1 || fail "Archive failed. Inspect $d/archive.log"
  clean_remote
  verify "$a"
  (cd "$a" && shasum -a 256 Products/Applications/HexjotMobile.app/HexjotMobile Info.plist) > "$d/binary.sha256"
  echo "$a"
else
  [[ "$(cat "$d/commit")" == "$sha" ]] || fail "Archive commit mismatch"
  (cd "$a" && shasum -a 256 -c "$d/binary.sha256")
  verify "$a"
  mkdir "$d/upload-attempt" || fail "Inspect App Store Connect and upload.log before retrying"
  xcodebuild -exportArchive -archivePath "$a" -exportPath "$d/export" \
    -exportOptionsPlist "$options" -allowProvisioningUpdates >"$d/upload.log" 2>&1 || fail "Check $d/upload.log and Apple status before retrying"
  echo "Check processing and tester availability in App Store Connect"
fi
