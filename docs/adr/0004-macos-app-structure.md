# 0004 macOS app structure
Status: accepted (owner approved)

## Decisions
- Hand-maintained Xcode project `App/Keepsort.xcodeproj` (no XcodeGen or other generator), one app target `Keepsort`, with the repo root added as a local Swift package. The app links only the `KeepsortCore` library product. The CLI stays a SwiftPM executable.
- The app target uses a file-system synchronized group: files under `App/Keepsort/` join the target without editing the project file.
- macOS 13+, Swift 6 mode, single `Window` scene (one session), minimum content size 960x640.
- App Sandbox with user-selected read-write access and app-scoped security bookmarks; hardened runtime; no network entitlement. Source, destination and work-folder choices are stored as bookmarks and re-opened at launch.
- Bundle identifier is the neutral placeholder `com.example.keepsort`; change `PRODUCT_BUNDLE_IDENTIFIER` before any signed build. The build is ad-hoc signed (`CODE_SIGN_IDENTITY = -`) until real credentials exist.
- Accent color is an asset: Keep Teal `#0F766E` in light, Mint `#5EEAD4` in dark. The app icon PNGs are generated from the brand SVGs by `App/scripts/make-app-icon.sh` (needs Chrome) and committed.
- Early setup checks (source is a folder, destination not inside it, same volume, work folder not inside the source) live in KeepsortCore as `SetupCheck`, so the app and `plan` share one rule set.

## Consequences
- Bundle id and signing are the owner's to set; distribution is item 4.
