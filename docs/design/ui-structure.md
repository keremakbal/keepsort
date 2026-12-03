# keepsort app: UI structure (phase 2, design only)
Decided: sandboxed, notarized direct download; min window 960x640; single window, one session; typed count for apply and undo; override = category-folder picker plus new subfolder name, validated like apply. Wireframes are grayscale; brand color is under Visual direction. System controls, SF Symbols, native Table and List styles. No gradients, glow or blur, emoji icons, card grids, purple or blue-violet accents, large radii, decorative art.

## Flow
Setup -> Scanning -> Review -> Confirm sheet -> Applying -> Verify -> (Undo sheet). One window; a sidebar lists the stages (Setup, Review, Apply, Verify) with status and is only enabled up to the furthest stage reached. Undo is a button on Verify and in the File menu.

## Screens
1. **Setup.** Purpose: choose source folder and destination root. Elements: two drop-and-choose rows, same-volume check, "Scan" (dry run, nothing moves). Empty: "Choose a folder to tidy." Error: unreadable folder (explain permission, retry); destination on another volume or inside the source (blocking, plain reason, how to fix).
2. **Scanning.** Purpose: inventory and hashing. Elements: item and byte counts, Cancel (writes nothing). Loading: indeterminate until the count is known. Error: unreadable items are counted as skipped, shown after the scan, never fatal.
3. **Review.** Purpose: read and adjust the plan. Elements: filter bar, table, inspector (see below). Empty: "Nothing to move: this folder is already tidy." No results: "No items match" plus Clear Filters. Error: stale manifest (source changed) offers Rescan.
4. **Confirm sheet.** Summary (entries, bytes, count per rule), safety text, backup advice, field to type the entry count; Move enabled only on an exact match; Esc cancels.
5. **Applying.** Progress and count; Cancel stops after the current move, log stays valid, Resume offered. Error: a failed move stops the run and names the item.
6. **Verify.** Runs automatically. Elements: result, counts that reconcile, problem table (verify-report.csv), Reveal in Finder, Undo. Error: mismatch or missing items listed, never hidden.
7. **Undo sheet.** Same typed count. Result: restored, skipped with reasons; conflicts keep the log and say so.
Relaunch with an unfinished moves.log shows a banner: Resume or Undo.

## Reviewing 600+ rows
- Default view groups by what needs attention: **Needs a look** (folders for review, folders with credential-like files, renamed clashes, skipped), then Documents, Media, Archives, Installers, Apps, Duplicates, Secrets, Other. Groups are collapsible and show counts and sizes.
- Filter by rule (segmented or token), search by name (Cmd-F), sort by any column. Counts update live; a status line shows "412 of 638 shown".
- Table columns: Name, Goes to, Reason (plain words), Size. Inspector: full path, size, short hash, why, destination. Space opens Quick Look on the source file; the context menu has Reveal in Finder.
- Override: "Change Destination" on one or many selected rows opens a picker listing the category folders under the destination root plus a New subfolder name field. Secrets can only go to _secrets subfolders. Every edit runs the apply validation (duplicate destination, existing file, same volume, inside source). An invalid row shows a symbol and text; Apply stays disabled and the toolbar counts the problems. "Revert to suggested" per row.

## Sidebar and settings (see ADR 0005)
- The sidebar has the four stages, then an "Earlier runs" section (finished runs from earlier sessions, each with an Undo screen), and a Settings button at the bottom (language, appearance).
- Verify opens only for a run of the current session. Finish run is enabled only after a verify report without problems and returns to an empty Setup.

## Safety communication
- Persistent footer in Setup and Review: "Dry run: nothing has moved. keepsort never deletes or overwrites."
- Confirm sheet: what will happen, that every move is logged and undoable, and "Back up first (Time Machine or a copy) if this folder matters."
- After apply: "Moved 600 items. Undo is available." Plain note that moves stay on one disk, so they are instant renames, not copies.
- Credential-like files are named as such and kept in _secrets (mode 700), never mixed with categories.

## CLI runs under the sandbox (decided: B)
Under the sandbox the default out dir is the app container, so CLI logs are invisible to the app. Options:
- A. Container only: simple, but CLI and app histories are separate.
- B. Container by default, plus an optional "Work folder" chosen with an open panel (security-scoped bookmark). Point the CLI `--out` at the same folder and both see one history. Validated against the source (never inside it).
- C. Import: Open Existing Run copies manifest, plan and log into the container. Undo of a CLI run still needs fresh access grants to its source and destination.
Decided: **B**.
Concurrency: apply, undo and resume take an exclusive `flock` on `.lock` in the work folder (implemented in KeepsortCore, shared by the app and the CLI); a second writer stops with "A run is already open in this work folder" and changes nothing.

## Visual direction
- Accent: keepsort teal is the app's AccentColor asset, `#0F766E` in light and Mint `#5EEAD4` in dark. If the user's system accent is not Multicolor, theirs wins; the app never overrides it.
- Everything else uses system colors: label and secondaryLabel for text (4.5:1), windowBackground, controlBackground and separator for surfaces. No custom grays, no custom corner radii.
- Amber `#F2A93B` is not used in UI chrome in v1: it lives in the logo and app icon only. Any in-app use needs approval, never as text color or as the only signal.
- Type: SF Pro through system text styles. Icons: SF Symbols, monochrome or hierarchical, never multicolor. The wordmark appears only as the outlined SVG (Setup header, About), never retyped.
- Dark mode from day one: every screen is designed and checked in light and dark, with Increase Contrast variants for the accent.
- App icon source: `docs/brand/keepsort-logo/keepsort-app-icon.svg`, with `-app-icon-small.svg` for the 16 and 32 pt renditions. Exported PNG sizes are generated, not committed by hand.

## Accessibility
- Every action works by keyboard; logical focus order; sheets focus the count field, Esc cancels, Return does not confirm a destructive step unless the count matches.
- Meaning never by color alone (grayscale anyway): each state has a symbol and text. Text uses system label colors for 4.5:1 contrast.
- VoiceOver rows read "name, moves to doc, 2.1 MB, reason duplicate"; progress and results are announced; sortable headers are labeled.
- System text styles, Reduce Motion, Increase Contrast and Dark Mode are honored; no hover-only controls; standard control sizes.
