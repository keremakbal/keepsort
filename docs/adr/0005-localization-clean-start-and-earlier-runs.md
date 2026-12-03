# 0005 Localization, clean start and earlier runs
Status: accepted (the owner approved the earlier-runs option on 2026-12-03; the rest was decided by the implementer on the owner's instruction to decide and list)

## Localization and appearance
- English and Turkish in one String Catalog, `App/Keepsort/Localizable.xcstrings`. The app has its own `Localizer` and `Strings` (bundle lookup plus `String(format:)`), so the language changes at once and plurals work. Plural keys carry exactly one number.
- KeepsortCore stays English for the CLI and CSV files. Its results are also exposed as structured values (`PlanReason`, `SkipReason`, `PlanProblemCode`, `VerifyIssue`, `UndoSkipKind`, ...) that the app formats from the catalog; raw Core text is not shown.
- Turkish follows `docs/i18n-glossary.md`. `scripts/i18n.py` exports the catalog to JSON for review and imports it back after checking keys, placeholders and plural forms. `LocalizationTests` fail on a missing translation or a code key that is not in the catalog.
- Appearance is System, Light or Dark (`NSApp.appearance`). Colors come from system styles or the asset catalog; `ButtonFill` is teal in both modes because white on Mint fails contrast (`AppearanceTests`).
- Never put `.fixedSize(vertical:)` on multi-line text in the detail column: it blanked the window (`RenderTests` guards it).

## Clean start
- The app opens empty. Only an interrupted run (a move log with fewer moves than the plan) is carried over, with its folders and mode (taken from the manifest).
- A finished run's log is renamed to `moves.completed-<time>.log` at the next launch (or at once with Finish run, which needs a verify report with no missing or changed files). Nothing is deleted. Source and destination folder choices are then forgotten; the work folder is kept while it holds earlier runs.
- Earlier runs appear in the sidebar (newest 20) with Undo only: verify needs the manifest, which later scans replace. The sandbox forgets folder access, so the source and destination bookmarks of a run are saved when its log is put away; without them the app asks the user to choose the folders and refuses a different folder.
- Undo reports files that are no longer where they were moved to (deleted or moved by the user) and restores the rest.

## Review
- Keep in Place turns rows into skipped rows (`PlanEdit.keepInPlace`); Check again re-runs the plan checks without a move.

## Consequences
- A finished run can only be undone in the app through the Earlier runs list or, with `undo --log`, in the CLI.
- Folder choices are not remembered between launches unless a run is interrupted.
