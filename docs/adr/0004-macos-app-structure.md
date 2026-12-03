# 0004 macOS app structure
Status: accepted (owner approved)

## Decisions
- Hand-maintained Xcode project `App/Keepsort.xcodeproj` (no XcodeGen or other generator), one app target `Keepsort`, with the repo root added as a local Swift package. The app links only the `KeepsortCore` library product. The CLI stays a SwiftPM executable.
- The app target uses a file-system synchronized group: files under `App/Keepsort/` join the target without editing the project file.
- macOS 13+, Swift 6 mode, single `Window` scene (one session), minimum content size 960x640.
- App Sandbox with user-selected read-write access and app-scoped security bookmarks; hardened runtime; no network entitlement. Source, destination and work-folder choices are stored as bookmarks; ADR 0005 says what is re-opened at launch.
- Bundle identifier is `com.nexsolid.keepsort` (tests `.tests`). Debug and the project defaults stay ad-hoc signed (`CODE_SIGN_IDENTITY = -`) so anyone can build without a certificate; `scripts/sign-notarize.sh` passes the Developer ID identity, team and hardened runtime as `xcodebuild` overrides (see `docs/distribution.md`).
- Accent color is an asset: Keep Teal `#0F766E` in light, Mint `#5EEAD4` in dark. The app icon PNGs are generated from the brand SVGs by `App/scripts/make-app-icon.sh` (needs Chrome) and committed.
- Early setup checks (source is a folder, destination not inside it, same volume, work folder not inside the source) live in KeepsortCore as `SetupCheck`, so the app and `plan` share one rule set.

## Consequences
- Signing and notarization are done by `scripts/sign-notarize.sh` with the owner's credentials; distribution is in `docs/distribution.md`.

## Stage 2 decisions (owner approved)
- Core takes an optional `RunControl` (progress callback, cancel poll) on inventory, apply and verify. Defaults do nothing, so the CLI is unchanged. Cancel is polled only between entries. Apply stops between moves with every completed move already logged (fsync per move), reports `cancelled`, and the run can be resumed (`--resume`) or undone. Inventory and verify throw `cancelled` and leave no output.
- Setup offers "Folders inside this folder" (root mode, default) or "Another folder", with leave-out names and an age filter in root mode.
- At launch and on every folder change the work folder is inspected (`Workflow.inspectSession`). The manifest and plan must match the chosen source, destination and mode (manifest mode, listed items present in the source, plan source parent and destination root), otherwise the files are shown as an unrelated previous run and a scan starts fresh. A related move log blocks scanning until resume or undo exists in the UI.
- Destination overrides use `PlanEdit` (credential rows only to `_secrets`, validated subfolder names) and every edit runs `PlanValidator`, which runs the same `PlanChecker` as apply. In root mode apply only allows `<source>/<category>/<name>`, so the picker offers no subfolder there.
