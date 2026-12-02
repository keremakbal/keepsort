# 0003 Downloads root mode
Status: accepted (owner approved)

## Decisions
- `inventory --root` and `plan --root`: the source folder is also the destination root; category folders are created inside it. No daemon, no watching: one explicit run.
- The manifest starts with `#keepsort mode=root`. `plan` refuses a manifest whose mode does not match its `--root` flag; `apply` and `verify` read the mode from the manifest.
- Top level only. Reserved names (`dmg pkg zip doc media app other _duplicates _secrets`, case-insensitive) are never scanned, moved or deduplicated against. Hidden entries, partial downloads (`.crdownload .download .part .partial .opdownload`) and `--exclude` names are recorded as `skipped` (not hashed, not descended) and appear in the plan with a reason.
- `plan --older-than <days>`: entries modified more recently are skipped with a reason. Modified time only; a folder counts by its own mtime. Default: no filter. `--exclude` and `--older-than` need `--root`.
- Duplicates are found only among items that will move. A skipped twin never makes another file a duplicate.
- A reserved name that exists must be a real directory (lstat: no symlink, no file). Checked at plan, at apply validation, and again right before every move; otherwise stop with an error.
- In root mode the only destination inside the source is `<source>/<reserved folder>/<name>`; anything else in a hand-edited plan fails validation.
- Verify ignores reserved folders and the subtrees of skipped entries when looking for extra files.

## Accepted risk
- Duplicates inside category folders are not detected (only a same-name clash with identical content is).
