# keepsort

Safe, no-delete cleanup for overgrown macOS Downloads folders.

> Status: early development. The behavior below is the design contract. Features are marked as implemented once tested.

## Why

A folder that has collected years of mixed files is risky to clean with tools that delete or overwrite. keepsort only moves files, and proves that nothing was lost.

## How it works

1. **Inventory** (read-only): scans recursively and writes `manifest.csv` (path, size, modified time, SHA-256).
2. **Plan** (dry run): writes `plan.csv` (source, destination, rule). Nothing moves.
3. **Review**: you read and edit the plan.
4. **Apply**: move-only. Never overwrites; a name clash gets a suffix. Every move is written to `moves.log`.
5. **Verify**: hashes match at the destination and counts reconcile with the manifest.
6. **Undo**: reverses `moves.log`.

## Design principles

- Never deletes anything.
- Never overwrites an existing file.
- Folders move as a whole; their contents are not scattered.
- Exact duplicates (same hash) go to `_duplicates`, not removed.
- Credential-like files (`.p8`, `.pem`, `.key`, `.jks`, `key.properties`) go to `_secrets`, never into category folders.
- Moves stay on the same volume, so they are renames, not copies.

## Default categories

| Folder  | Typical content                       |
|---------|---------------------------------------|
| `dmg`   | disk images                           |
| `pkg`   | installers                            |
| `zip`   | archives                              |
| `doc`   | documents, spreadsheets, CSV, ebooks  |
| `media` | images, video, audio                  |
| `app`   | applications                          |
| `other` | everything else                       |

Categories and rules are meant to be configurable.

## Planned usage

```bash
keepsort inventory ~/Downloads/old
keepsort plan
keepsort apply
keepsort verify
keepsort undo
```

Command names may change before the first release.

## Privacy

Runs locally and makes no network calls. `manifest.csv`, `plan.csv` and `moves.log` contain your file names, so they are git-ignored. Do not publish them.

## Requirements

macOS and Python 3 (planned).

## License

MIT
