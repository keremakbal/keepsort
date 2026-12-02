# keepsort

Safe, no-delete cleanup for overgrown macOS Downloads folders.

> Status: early development. The behavior below is the design contract. Features are marked as implemented once tested.

## Why

A folder that has collected years of mixed files is risky to clean with tools that delete or overwrite. keepsort only moves files, and proves that nothing was lost.

## How it works

1. **Inventory** (read-only): scans recursively and writes `manifest.csv` (path, kind, size, modified time, SHA-256, flags).
2. **Plan** (dry run): writes `plan.csv` (source, destination, rule). Nothing moves.
3. **Review**: you read and edit the plan.
4. **Apply**: validates the whole plan first and moves nothing if anything is wrong. Then move-only: never overwrites (atomic no-overwrite rename), a name clash gets a suffix at plan time. Every move is appended to `moves.log` and flushed right away. You must type the entry count to start.
5. **Verify** (read-only): hashes match at the destination, folder contents match the manifest, and counts reconcile (every manifest entry is at the destination or still in the source). Problems go to `verify-report.csv`; the exit code is non-zero on any mismatch or missing file. Files in the source that the manifest does not know are reported but do not fail the run.
6. **Undo**: reverses `moves.log` in reverse order, only where the destination exists and the source does not. A fully undone log is renamed to `moves.undone-<timestamp>.log`; on any conflict it is kept.

## Design principles

- Never deletes anything.
- Never overwrites an existing file.
- Folders move as a whole; their contents are not scattered.
- Exact duplicates (same hash) go to `_duplicates`, not removed. The copy that stays prefers a name without a ` copy`, ` copy N` or ` (N)` marker, then the shortest name, then sorted path. A file whose name clashes with an existing destination file of identical content also goes to `_duplicates`.
- Credential-like files go to `_secrets`. They are found by name (`.p8`, `.pem`, `.key`, `.jks`, `.p12`, `.pfx`, `key.properties`, `.env`, `.env.*`, `id_rsa*`, `id_ed25519*`, `*adminsdk*.json`, `*recovery*codes*`) and by content (a private-key block or a service-account marker in the first 64 KB of small `json`, `txt`, `yml`, `yaml`, `env` and `properties` files). Folders that contain them move whole and are flagged for review in the plan.
- Moves stay on the same volume, so they are renames, not copies.

## Default categories

| Folder  | Typical content                       |
|---------|---------------------------------------|
| `dmg`   | disk images                           |
| `pkg`   | installers                            |
| `zip`   | archives                              |
| `doc`   | documents, spreadsheets, CSV, ebooks  |
| `media` | images, video, audio                  |
| `app`   | applications (top-level `.app`)       |
| `other` | everything else                       |

Categories, extension map and rules are built in and not configurable yet. A small JSON rules file (extension map and reserved names; credential rules would stay fixed) is a possible later addition.

## Planned usage

```bash
keepsort inventory ~/Downloads/old --out ~/keepsort-work
keepsort plan ~/Downloads/old --dest ~/Downloads/sorted --out ~/keepsort-work
keepsort apply --out ~/keepsort-work            # [--plan] [--manifest] [--resume]
keepsort undo --out ~/keepsort-work             # [--log]
keepsort verify --out ~/keepsort-work           # [--manifest] [--log]; read-only, exit 1 on mismatch or missing
```

`inventory`, `plan`, `apply`, `undo` and `verify` are implemented. `--out` defaults to `~/Library/Application Support/keepsort/`. An existing `manifest.csv` or `plan.csv` is only replaced with `--force`. `apply` refuses to start if `moves.log` exists; `--resume` continues an interrupted run. Command names may change before the first release.

### Downloads root mode

For a Downloads folder you want to tidy in place, with the category folders created inside it:

```bash
keepsort inventory ~/Downloads --root --exclude old --out ~/keepsort-work
keepsort plan ~/Downloads --root --older-than 30 --out ~/keepsort-work
keepsort apply --out ~/keepsort-work
```

Only the top level is looked at. The category folders (`dmg`, `pkg`, `zip`, `doc`, `media`, `app`, `other`, `_duplicates`, `_secrets`) are never scanned or moved, and each must be a real folder, not a symlink. Hidden entries, partial downloads (`.crdownload`, `.download`, `.part`, `.partial`, `.opdownload`), `--exclude` names and, with `--older-than <days>`, recently modified entries stay where they are, with the reason in `plan.csv`. Duplicates are only looked for among the items that will move. It is a one-off run, not a background service.

## Accepted risks

- Duplicates inside the category folders are not detected. In root mode only a same-name clash with identical content is recognized.
- A folder is checked against its own modified time before apply; changes deeper inside show up in `verify`.

## Privacy

Runs locally and makes no network calls. These generated files contain your file names, so they are git-ignored: `manifest.csv`, `plan.csv`, `moves.log`, `moves.undone-*.log` and `verify-report.csv`. Do not publish them.

## Requirements

macOS 13+ and Swift.

## License

MIT
