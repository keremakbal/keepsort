# keepsort

Safe, no-delete cleanup for overgrown macOS Downloads folders.

> Status: early development. The behavior below is the design contract. Features are marked as implemented once tested.

## Why

A folder that has collected years of mixed files is risky to clean with tools that delete or overwrite. keepsort only moves files, and proves that nothing was lost.

## How it works

1. **Inventory** (read-only): scans recursively and writes `manifest.csv` (path, kind, size, modified time, SHA-256, flags).
2. **Plan** (dry run): writes `plan.csv` (source, destination, rule). Nothing moves.
3. **Review**: you read and edit the plan.
4. **Apply**: move-only. Never overwrites; a name clash gets a suffix. Every move is written to `moves.log`.
5. **Verify**: hashes match at the destination and counts reconcile with the manifest.
6. **Undo**: reverses `moves.log`.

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

Categories and rules are meant to be configurable.

## Planned usage

```bash
keepsort inventory ~/Downloads/old --out ~/keepsort-work
keepsort plan ~/Downloads/old --dest ~/Downloads/sorted --out ~/keepsort-work
keepsort apply
keepsort verify
keepsort undo
```

`inventory` and `plan` are implemented (dry run, nothing moves). `--out` defaults to `~/Library/Application Support/keepsort/`. An existing `manifest.csv` or `plan.csv` is only replaced with `--force`. `apply`, `verify` and `undo` are not implemented yet. Command names may change before the first release.

## Privacy

Runs locally and makes no network calls. `manifest.csv`, `plan.csv` and `moves.log` contain your file names, so they are git-ignored. Do not publish them.

## Requirements

macOS 13+ and Swift.

## License

MIT
