# Distribution

## CLI release (works today, unsigned)
- `scripts/build-release.sh [version]` builds a universal (arm64 + x86_64) release binary and writes `dist/keepsort-<version>-macos-universal.tar.gz` plus a `.sha256` file. `dist/` is git-ignored.
- Reproducible: the same commit and toolchain give identical archive bytes, also from a different checkout path (build path remapped, no Mach-O UUID, fixed tar order, owner and mtime from `SOURCE_DATE_EPOCH` or the last commit, `gzip -n`, deterministic ad-hoc signature). Compare checksums of two builds to confirm; a different Xcode version can change the bytes.
- The version comes from `keepsort --version` (set in `Sources/keepsort/Keepsort.swift`); the script refuses a mismatching argument.
- Releasing: bump the version, commit, tag `v<version>`, push the tag. `.github/workflows/release.yml` runs the tests, builds, checks the checksum and creates the GitHub Release with the archive and checksum. Pushing is the owner's action.
- Unsigned downloads carry a quarantine flag; Gatekeeper will block them until signed and notarized (below). Users can build from source with `swift build -c release`.

## Homebrew (draft)
`docs/homebrew/keepsort.rb` is a formula template for a tap. Fill in the version and checksum from a release. It installs the prebuilt binary, so it is only useful once the archive is signed and notarized.

## Signing and notarization: BLOCKED
Needs the owner's Apple Developer Program membership: a Developer ID Application certificate and notarytool credentials. Nothing here has been run.
- CLI: `scripts/sign-notarize.sh <archive>` (documents required environment variables, signs with the hardened runtime, notarizes, repackages). A bare binary cannot be stapled; Gatekeeper checks online.
- App: `App/Keepsort.xcodeproj` is ad-hoc signed with the placeholder bundle id `com.example.keepsort`. Before a release, set `PRODUCT_BUNDLE_IDENTIFIER`, the team and a Developer ID identity; archive and export with `xcodebuild`, then notarize the app (zip or dmg) with `notarytool` and staple it. The sandbox entitlements are already in `App/Keepsort.entitlements`.
- CI: signing needs the certificate and notary secrets stored as repository secrets; decide this when credentials exist.
