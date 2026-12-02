# 0002 Apply and undo
Status: accepted (owner approved)

## Decisions
- `moves.log` is CSV in the out dir (timestamp, source, destination, sha256, size). One line is appended and fully fsynced right after each successful move.
- Before the first move, the whole plan is re-validated; any problem aborts with a list and nothing moves. Checks: row in manifest, source exists with manifest size and mtime (millisecond precision), destination absent, no duplicate destinations (case-insensitive, Unicode-normalized), destination not inside source, same volume.
- Moves use `renamex_np(RENAME_EXCL)`: atomic, never overwrites, even under a race. `_secrets` is created with mode 700.
- The user types the entry count to start `apply` and `undo`.
- `apply` refuses to start if `moves.log` exists. `--resume` skips rows already logged and moved, re-validates the rest, and logs rows that were moved but not yet logged (crash between rename and append).
- `undo` walks the log in reverse; moves back only if the destination exists and the source does not; otherwise skips and reports. It is safe to repeat. If every entry was restored or already restored, the log is renamed to `moves.undone-<timestamp>.log` so a fresh apply can start; on any conflict (or an incomplete log line) `moves.log` is kept and the conflict reported.

## Consequences
- Folder moves are validated by the folder's own mtime; nested changes after inventory are reported by verify.

## Work folder lock
- `apply` (including `--resume`), `undo` and `verify` take an exclusive non-blocking `flock` on `<work folder>/.lock` before touching any output file. If it is held they stop with "A run is already open in this work folder" and change nothing.
- The lock lives until the run finishes or the process dies; the OS drops it on a crash, so there is no stale-lock cleanup. `inventory` and `plan` are not blocked, but `--force` (replacing outputs) needs the lock.
- A run in another work folder is unaffected. `.lock` is git-ignored.
