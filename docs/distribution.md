# Distribution

## CLI release (works today, unsigned)
- `scripts/build-release.sh [version]` builds a universal (arm64 + x86_64) release binary and writes `dist/keepsort-cli-<version>-macos-universal-unsigned.tar.gz` plus a `.sha256` file. `dist/` is git-ignored.
- Reproducible: the same commit and toolchain give identical archive bytes, also from a different checkout path (build path remapped, no Mach-O UUID, fixed tar order, owner and mtime from `SOURCE_DATE_EPOCH` or the last commit, `gzip -n`, deterministic ad-hoc signature). Compare checksums of two builds to confirm; a different Xcode version can change the bytes.
- The version comes from `keepsort --version` (set in `Sources/keepsort/Keepsort.swift`); the script refuses a mismatching argument.
- Releasing: bump the version, commit, run `scripts/sign-notarize.sh all`, tag `v<version>`, push the tag, then create the GitHub Release by hand from `dist/` (the signed app zip, the signed CLI `keepsort-cli-<version>-macos-universal.tar.gz` and both `.sha256` files). `.github/workflows/release.yml` only checks (on a `v*` tag, or by hand from any branch with *Run workflow*, which skips the tag check): it runs the tests and the tag-matches-version check, and creates no Release and uploads nothing. The reproducible unsigned build is verified locally only: the runner's toolchain (Swift 6.3.3, Xcode 26.6) rejects the linker flag `-no_uuid`, and `-Wl,-no_uuid` does not work locally. Pushing is the owner's action.
- Unsigned downloads carry a quarantine flag; Gatekeeper blocks them. Use the signed and notarized archives (below). Users can build from source with `swift build -c release`.

## Homebrew (draft)
`docs/homebrew/keepsort.rb` is a formula template for a tap. Fill in the version and checksum from a release. It installs the prebuilt binary, so use the checksum of the signed, notarized archive.

## Signing and notarization (works locally)
`scripts/sign-notarize.sh [cli|app|all]` builds, signs, notarizes and packages both products into `dist/`. It was run end to end on 2026-12-03 and both notarizations were Accepted.
- Defaults (environment-overridable): `SIGN_IDENTITY` "Developer ID Application: Nexsolid OU (47LFAAK29S)", `TEAM_ID` 47LFAAK29S, `NOTARY_PROFILE` `keepsort-notary` (a notarytool keychain profile created once with `xcrun notarytool store-credentials`; no credentials live in the repository).
- CLI: universal binary, signed with the hardened runtime and a secure timestamp, notarized from a zip, shipped as `keepsort-cli-<version>-macos-universal.tar.gz` plus `.sha256`. A bare binary cannot be stapled, so Gatekeeper checks it online.
- App: universal Release archive, signed, zipped with `ditto`, notarized, stapled, checked with `stapler validate` and `spctl --assess` (also on the unpacked zip), shipped as `Keepsort-<version>-macos-universal.zip` plus `.sha256`.
- The Xcode project stays buildable without a certificate (Debug and defaults are ad-hoc, bundle id `com.nexsolid.keepsort`); identity, team and hardened runtime are passed by the script as `xcodebuild` overrides. Sandbox entitlements are in `App/Keepsort.entitlements`.
- Any status other than Accepted stops the script and prints the notarytool log.
- Developer ID signing with a secure timestamp makes these archives no longer byte-reproducible. Only the unsigned build from `scripts/build-release.sh` is reproducible; publish the checksum of the signed archive.
- Not done: publishing. Tagging, pushing and creating the GitHub release remain the owner's actions, and the release workflow is a check only. Signing in CI would need the certificate and notary credentials as repository secrets.
