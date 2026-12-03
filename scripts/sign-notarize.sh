#!/bin/sh
# Builds, Developer-ID-signs, notarizes and packages the keepsort CLI and the Keepsort app, locally.
# Usage: scripts/sign-notarize.sh [cli|app|all]      (default: all)
# Output in dist/:
#   keepsort-<version>-macos-universal-notarized.tar.gz (+ .sha256)   the signed, notarized CLI
#   Keepsort-<version>-macos-universal.zip (+ .sha256)                the signed, notarized, stapled app
#
# Environment (overridable; the profile holds the credentials in the login keychain, nothing secret is stored here):
#   SIGN_IDENTITY   default "Developer ID Application: Nexsolid OU (47LFAAK29S)"
#   TEAM_ID         default 47LFAAK29S
#   NOTARY_PROFILE  default keepsort-notary, created once with `xcrun notarytool store-credentials`
#
# A bare command-line binary cannot carry a stapled ticket (Gatekeeper checks it online), so the CLI ships as a
# .tar.gz of the same signed binary that was notarized. Signing with a secure timestamp makes these archives
# not byte-reproducible; the unsigned build (scripts/build-release.sh) stays reproducible.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
SIGN_IDENTITY=${SIGN_IDENTITY:-"Developer ID Application: Nexsolid OU (47LFAAK29S)"}
TEAM_ID=${TEAM_ID:-47LFAAK29S}
NOTARY_PROFILE=${NOTARY_PROFILE:-keepsort-notary}
what=${1:-all}
case "$what" in cli|app|all) ;; *) echo "usage: sign-notarize.sh [cli|app|all]" >&2; exit 2;; esac

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p dist

# Submits a file, waits, and fails (with the notarytool log) unless the status is Accepted.
notarize() {
  json="$work/submit.json"
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$json" || true
  id=$(plutil -extract id raw -o - "$json" 2>/dev/null || true)
  status=$(plutil -extract status raw -o - "$json" 2>/dev/null || true)
  echo "notarization submission id: ${id:-unknown}  status: ${status:-unknown}"
  if [ "$status" != "Accepted" ]; then
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || cat "$json" >&2
    echo "notarization failed" >&2; exit 1
  fi
}

version=$(grep -o 'version: "[^"]*"' Sources/keepsort/Keepsort.swift | head -1 | cut -d'"' -f2)

if [ "$what" = cli ] || [ "$what" = all ]; then
  swift build -c release --arch arm64 --arch x86_64 >/dev/null
  bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/keepsort
  version=$("$bin" --version)
  archs=$(lipo -archs "$bin"); echo "cli archs: $archs"
  name="keepsort-$version-macos-universal"
  mkdir -p "$work/cli/$name"
  cp "$bin" "$work/cli/$name/keepsort"; cp LICENSE README.md "$work/cli/$name/"
  strip -x "$work/cli/$name/keepsort"
  codesign --force --options runtime --timestamp --identifier keepsort --sign "$SIGN_IDENTITY" "$work/cli/$name/keepsort"
  codesign --verify --strict --verbose=2 "$work/cli/$name/keepsort"
  ( cd "$work/cli" && ditto -c -k --keepParent "$name" "$work/cli.zip" )
  notarize "$work/cli.zip"
  out="dist/$name-notarized.tar.gz"
  ( cd "$work/cli" && tar --format ustar -czf - "$name" ) > "$out"
  ( cd dist && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256" && cat "$(basename "$out").sha256" )
fi

if [ "$what" = app ] || [ "$what" = all ]; then
  xcodebuild -project App/Keepsort.xcodeproj -scheme Keepsort -configuration Release -destination 'generic/platform=macOS' \
    -archivePath "$work/Keepsort.xcarchive" -derivedDataPath "$work/dd" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    DEVELOPMENT_TEAM="$TEAM_ID" ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" archive >"$work/archive.log" 2>&1 \
    || { tail -30 "$work/archive.log" >&2; exit 1; }
  app="$work/Keepsort.xcarchive/Products/Applications/Keepsort.app"
  [ -d "$app" ] || { echo "no app in the archive" >&2; exit 1; }
  echo "app archs: $(lipo -archs "$app/Contents/MacOS/Keepsort")"
  codesign --verify --deep --strict --verbose=2 "$app"
  codesign -dvv "$app" 2>&1 | grep -E "Authority=Developer ID Application|TeamIdentifier|flags=|Timestamp" 
  ditto -c -k --keepParent "$app" "$work/app-submit.zip"
  notarize "$work/app-submit.zip"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=4 "$app"
  appver=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist" 2>/dev/null || echo "$version")
  out="dist/Keepsort-$version-macos-universal.zip"
  rm -f "$out"; ditto -c -k --keepParent "$app" "$out"
  ( cd dist && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256" && cat "$(basename "$out").sha256" )
  # The zip must hold the stapled app: unpack and re-check.
  mkdir "$work/check" && ditto -x -k "$out" "$work/check" && xcrun stapler validate "$work/check/Keepsort.app" && spctl --assess --type execute "$work/check/Keepsort.app"
  echo "app bundle version $appver"
fi
