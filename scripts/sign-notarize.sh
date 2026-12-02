#!/bin/sh
# BLOCKED: needs the owner's Apple Developer credentials. Not run or tested in this repository.
# Signs the CLI with a Developer ID certificate, submits it for notarization, and repackages it.
#
# Required environment (never commit these):
#   DEVELOPER_ID      signing identity, e.g. "Developer ID Application: <name> (<team id>)"
#   NOTARY_PROFILE    keychain profile created once with:
#                     xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <team> --password <app-specific password>
# Usage: scripts/sign-notarize.sh dist/keepsort-<version>-macos-universal.tar.gz
# Output: dist/keepsort-<version>-macos-universal-notarized.tar.gz and its .sha256
#
# Note: a bare command-line binary cannot carry a stapled ticket. Gatekeeper checks the notarization online
# for downloads. Notarized, signed archives are not byte-reproducible (the signature has a timestamp);
# publish the checksum of the signed archive.
set -eu
: "${DEVELOPER_ID:?set DEVELOPER_ID}" "${NOTARY_PROFILE:?set NOTARY_PROFILE}"
in=${1:?usage: sign-notarize.sh <archive.tar.gz>}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

tar -xzf "$in" -C "$work"
dir=$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -1)
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$dir/keepsort"
codesign --verify --strict --verbose=2 "$dir/keepsort"

( cd "$work" && ditto -c -k --keepParent "$(basename "$dir")" submit.zip )
xcrun notarytool submit "$work/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait

out="${in%.tar.gz}-notarized.tar.gz"
( cd "$work" && tar --format ustar -czf - "$(basename "$dir")" ) > "$out"
( cd "$(dirname "$out")" && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256" )
echo "$out"
