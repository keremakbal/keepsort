# keepsort

Safe, no-delete cleanup for overgrown macOS Downloads folders. A command-line tool and a native SwiftUI app share one core.

> Status: early, tested only on the author's machine. The command-line tool has an automated test suite (synthetic files only). The app builds and launches, but has had little hands-on testing. Releases so far are pre-releases.

## What it does

A folder that has collected years of mixed files is risky to clean with tools that delete or overwrite. keepsort only moves files into category folders, and checks afterwards that nothing was lost.

1. **Inventory** (read-only): scans recursively and writes `manifest.csv` (path, kind, size, modified time, SHA-256, flags).
2. **Plan** (dry run): writes `plan.csv` (source, destination, rule). Nothing moves.
3. **Review**: you read the plan and can edit it.
4. **Apply**: checks the whole plan first and moves nothing if anything is wrong, then moves item by item. You type the number of moves to start.
5. **Verify** (read-only): hashes match at the destination, folder contents match the manifest, and counts reconcile.
6. **Undo**: reverses the move log.

## Safety contract

- Never deletes anything. Never overwrites an existing file: moves are atomic no-overwrite renames, and a name clash gets a suffix (` (1)`, ` (2)`) at plan time.
- Apply validates every row against the manifest first (source unchanged, destination free, no duplicate destinations, same volume, destination outside the source). Any problem stops the run before the first move.
- Every move is appended to `moves.log` and flushed to disk right away. An interrupted or stopped run can be resumed (`--resume`) or undone.
- Undo moves an item back only if its destination exists and its source does not. A fully undone log is renamed to `moves.undone-<timestamp>.log`; on any conflict it is kept.
- One run at a time per work folder (a lock shared by the CLI and the app).
- Moves stay on one volume, so they are renames, not copies. A destination on another volume is rejected at plan time.
- Symlinks are never followed; they are skipped and listed in the plan as skipped.
- Exact duplicates (same hash) go to `_duplicates`, not removed. The copy that stays prefers a name without a ` copy`, ` copy N` or ` (N)` marker, then the shortest name, then sorted path.
- Credential-like files go to `_secrets` (mode 700). They are found by name (`.p8`, `.pem`, `.key`, `.jks`, `.p12`, `.pfx`, `key.properties`, `.env`, `.env.*`, `id_rsa*`, `id_ed25519*`, `*adminsdk*.json`, `*recovery*codes*`) and by content (a private-key block or service-account marker in the first 64 KB of small `json`, `txt`, `yml`, `yaml`, `env` and `properties` files). Folders that contain them move whole and are flagged in the plan.
- Folders move as a whole; their contents are not scattered.

| Folder  | Typical content                       |
|---------|---------------------------------------|
| `dmg`   | disk images                           |
| `pkg`   | installers                            |
| `zip`   | archives                              |
| `doc`   | documents, spreadsheets, CSV, ebooks  |
| `media` | images, video, audio                  |
| `app`   | applications (top-level `.app`)       |
| `other` | everything else                       |

Categories, the extension map and the rules are built in and not configurable yet.

## Install

Download a pre-release from [GitHub Releases](https://github.com/keremakbal/keepsort/releases) (macOS 13+): `Keepsort-<version>-macos-universal.zip` is the app, `keepsort-cli-<version>-macos-universal.tar.gz` is the command-line tool. Or build from source (macOS 13+, Swift 6 toolchain):

```bash
git clone https://github.com/keremakbal/keepsort.git && cd keepsort
swift build -c release          # binary: .build/release/keepsort
swift test
```

**Prebuilt archives.** Release archives are universal (arm64 and x86_64) with a SHA-256 checksum. `scripts/sign-notarize.sh` produces a Developer ID signed (hardened runtime, secure timestamp) and notarized CLI archive and a signed, notarized and stapled app zip; releases are built with it locally and uploaded by hand. The notarized CLI cannot carry a stapled ticket, so Gatekeeper checks it online on first launch; the app is stapled. Signed archives are not byte-reproducible (the timestamp is part of the signature); the unsigned build from `scripts/build-release.sh` stays reproducible; the CI workflow (`.github/workflows/release.yml`, on a `v*` tag or by hand) only runs the tests and the tag-matches-version check and publishes nothing. Check the checksum before use. Details: [docs/distribution.md](docs/distribution.md).

**Homebrew.** `docs/homebrew/keepsort.rb` is a draft formula and is not published anywhere.

## Command line

```bash
keepsort inventory ~/Downloads/old --out ~/keepsort-work
keepsort plan ~/Downloads/old --dest ~/Downloads/sorted --out ~/keepsort-work
keepsort apply --out ~/keepsort-work            # [--plan] [--manifest] [--resume]
keepsort verify --out ~/keepsort-work           # [--manifest] [--log]; read-only, exit 1 on mismatch or missing
keepsort undo --out ~/keepsort-work             # [--log]
```

`--out` defaults to `~/Library/Application Support/keepsort/`. An existing `manifest.csv` or `plan.csv` is only replaced with `--force`, and never while the work folder holds a move log with moves (undo first, or use another `--out`). `apply` refuses to start if `moves.log` exists unless you pass `--resume`. `verify` writes problems to `verify-report.csv`; files in the source that the manifest does not know are reported but do not fail the run. Outside root mode, the destination must not be inside the source.

### Downloads root mode

To tidy a Downloads folder in place, with the category folders created inside it:

```bash
keepsort inventory ~/Downloads --root --exclude old --out ~/keepsort-work
keepsort plan ~/Downloads --root --older-than 30 --out ~/keepsort-work
keepsort apply --out ~/keepsort-work
```

Only the top level is looked at. The category folders (including `_duplicates` and `_secrets`) are never scanned or moved, and each must be a real folder, not a symlink. Hidden entries, partial downloads (`.crdownload`, `.download`, `.part`, `.partial`, `.opdownload`), `--exclude` names and, with `--older-than <days>`, recently modified entries stay where they are, with the reason in `plan.csv`. It is a one-off run, not a background service.

## App

The app is an Xcode project in `App/` that links the same core library; a signed and notarized build is attached to each pre-release (see Install). Open `App/Keepsort.xcodeproj` and run the `Keepsort` scheme (Debug builds are ad-hoc signed and need no certificate; bundle id `com.nexsolid.keepsort`). It is sandboxed and only reads and moves in folders you pick; those choices are remembered with security-scoped bookmarks.

- **Setup**: choose the folder to tidy and either "folders inside this folder" (root mode, with leave-out names and an age filter) or another destination folder. The app always opens clean: only an interrupted run is carried over, to resume or undo; folder choices are forgotten otherwise.
- **Review**: the plan grouped by what needs attention, with filter, search, sort, a detail pane, Quick Look and Reveal in Finder. Change Destination moves one or many rows to a category folder, or to a new subfolder (not when tidying in place); Keep in Place leaves rows where they are. Every edit is checked with the same rules as apply, and Check again re-runs the checks after you fix something outside the app.
- **Apply**: a summary and a typed count, then progress. Stop takes effect between moves.
- **Verify** and **Undo**: the same checks and the same typed-count confirmation as the CLI. Finish run (enabled only after a verify report with no missing or changed files) puts the finished run away and resets Setup. Finished runs from earlier sessions are listed in the sidebar under Earlier runs, newest first, and can be undone; the app keeps access to their folders for that.
- **Settings** (bottom of the sidebar): language (System, English, Türkçe) and appearance (System, Light, Dark), applied at once. Texts live in `App/Keepsort/Localizable.xcstrings`; see `docs/i18n/README.md`.

The app's default work folder is inside its sandbox container, not the CLI's `~/Library/Application Support/keepsort/`. Pick a work folder in Setup to choose where the files live.

## Guides
- English: [user guide](docs/guide/en/user-guide.md), [how it works and test scenarios](docs/guide/en/how-it-works-and-tests.md)
- Türkçe: [kullanım kılavuzu](docs/guide/tr/kullanim-kilavuzu.md), [nasıl çalışır ve testler](docs/guide/tr/nasil-calisir-ve-testler.md)
- Translations: [docs/i18n/README.md](docs/i18n/README.md) (review the app texts as JSON)
- Synthetic test data for the scenarios: `docs/guide/make-test-folder.sh <new-folder>`

## Accepted risks

- Duplicates inside the category folders are not detected. In root mode only a same-name clash with identical content is recognized.
- A folder is checked against its own modified time before apply; changes deeper inside show up in `verify`.
- Hashing reads every file once, so a first scan of a large folder takes time.
- Command names and file formats may still change before a 1.0 release.

## Privacy

Runs locally and makes no network calls. The generated files contain your file names: `manifest.csv`, `plan.csv`, `moves.log`, `moves.undone-*.log`, `moves.completed-*.log` and `verify-report.csv`. They are git-ignored in this repository; do not publish them.

## Contributing and design notes

Design decisions are recorded in `docs/adr/`. Tests use temporary directories and synthetic files only.

## License

MIT