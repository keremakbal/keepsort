# How keepsort works, and how to test it by hand

## How it works
The command line tool and the app share one core library, so both behave the same.

**Flow.** Inventory (read-only scan) → Plan (dry run) → Review (you may change destinations) → Apply (moves) → Verify (read-only) → Undo (optional). In the app these are Scan, Review, Apply, Verify and Undo.

**Safety contract.**
- Never deletes, never overwrites: a move is an atomic no-overwrite rename. A name that is taken gets a suffix at plan time (`bundle (1).zip`).
- Apply first checks every row against the scan (source unchanged, destination free, no two rows with the same destination, same disk, destination outside the source). One problem stops everything before the first move.
- Every move is appended to `moves.log` and flushed to disk at once. A crash loses at most the line being written; resume recovers a move that happened but was not logged.
- Undo moves an item back only if its destination exists and its source does not; it never overwrites.
- One run at a time per work folder (a `.lock` file held while a step runs).

**What happens on disk, by stage** (all in the work folder unless noted):
| Stage | Reads | Writes |
|---|---|---|
| Scan | the folder, every file's content (SHA-256) | `manifest.csv`, then `plan.csv`. Nothing in your folder changes. |
| Review | `plan.csv`, `manifest.csv` | `plan.csv` after each destination change |
| Apply | plan, manifest, the folders | creates category folders at the destination; `moves.log` (one line per move) |
| Verify | manifest, log, both folders | `verify-report.csv` |
| Undo | `moves.log` | moves items back; renames a fully undone log to `moves.undone-<time>.log` |

A scan replaces `manifest.csv` and `plan.csv`. It is refused while `moves.log` holds moves, so a run that can still be undone, verified or resumed is never lost. At app start, a log whose every planned move was done is renamed to `moves.completed-<time>.log` (kept, not deleted) so the app opens clean; an interrupted run is left alone and offered for resume or undo. The CLI can still undo a renamed log with `--log`. The default work folder is inside the app's sandbox container; the command line tool defaults to `~/Library/Application Support/keepsort/`.

## Test scenarios
Needs the app built from source. Make synthetic data first (nothing real is touched):
`docs/guide/make-test-folder.sh ~/keepsort-lab` (add `--large` for scenario 20). It creates `Downloads-test`, `Sorted` and `work` inside `~/keepsort-lab`. Delete the folder afterwards. Counts below are for the default data: 22 rows, 21 moves. With `--large`: 25 rows, 24 moves, and **Other** gets the three `big-*.bin` files.

### Setup and pickers
1. Start the app. Expect: **Setup** with a **Settings** button at the bottom left of the sidebar, **Setup**, **Review**/**Apply**/**Verify** dimmed (tooltips say why), bottom bar "Dry run: nothing has moved. keepsort never deletes or overwrites."
2. **Folder to tidy** → **Choose…** → `Downloads-test`. Expect: the path shows in the field; **Sort into** defaults to **Folders inside this folder**; **Scan** is enabled.
3. Choose **Another folder**. Expect: **Move sorted files to** appears and **Scan** is disabled. **Choose…** a folder inside `Downloads-test`: a message under the field says the destination must not be inside the folder you tidy, and **Scan** stays disabled. Choose `Sorted`: the message goes away and "Same disk: yes…" shows.
4. **Work folder** → **Change…** → `work`. Expect: the row shows that path. **Use Default** returns "App container (default)". Set it to `work` again.
5. Drop a folder from Finder on the **Folder to tidy** field. Expect: the field shows it.

### Scan and Review (use Another folder with `Sorted`)
6. **Scan**. Expect: Review opens with 22 rows; the status bar says "Ready to apply…".
7. Groups (each shows count and size): **Needs a look**: `keys-folder`, `project-notes`, `bundle.zip`, `shortcut-to-report`. **Documents**: `report-01.pdf`, `notes.txt`, `budget.xlsx`, `old-report.pdf`. **Media**: `photo-01.png`, `clip.mp4`. **Archives**: `data.tar.gz`. **Installers**: `setup.dmg`, `tool.pkg`. **Apps**: `Sample.app`. **Duplicates**: `report-01 copy.pdf`, `empty-b.dat`. **Secrets**: `id_rsa`, `service-account.json`. **Other**: `.hidden-note`, `empty-a.dat`, `readme-noext`, `video.mp4.crdownload`.
8. Why column. Expect: `bundle.zip`: "By file type; Renamed to “bundle (1).zip” (name taken)". `shortcut-to-report`: "Skipped: shortcut (symlink) is not followed", Goes to "Stays where it is". `keys-folder`: "Folder: review before moving; Contains credential-like files". `id_rsa`: "Looks like a credential". `service-account.json`: "Contains credential-like content". `report-01 copy.pdf`: "Same content as report-01.pdf".
9. Open the first menu in the toolbar (it shows **All**; its tooltip is "Show") and pick **Duplicates** (rows whose content is identical to another file's): 2 rows, "Showing 2 of 22". Type `report` in the search field: 3 rows. Choose a filter with no match: "No items match" and **Clear Filters** restores. **Sort by** → **Size**; the **Group** button turns grouping off and on.
10. Select `report-01.pdf`, press ⌘Y (or the **Quick Look** button). Expect: a preview of the text. The detail pane shows path, size, hash, why, goes to.

### Destination changes
11. Select `notes.txt` (a file row; with a group heading selected the toolbar button and **Quick Look** stay disabled) → **Change Destination…** → **Folder** `other`, **New subfolder (optional)** `Taxes` → **Change**. Expect: Goes to `other/Taxes/notes.txt`, a pencil icon, and **Show** → **Changed** lists it. Context menu **Revert to Suggested** restores `doc/notes.txt`.
12. Rejected changes. Select `id_rsa`: the **Folder** list offers only `_secrets`. Select `id_rsa` and `notes.txt` together: "The selection mixes items that can go to different folders. Select them separately." Type `.x`, `a/b` or `doc` as subfolder: a message appears ("A folder name cannot start with a dot.", "…cannot contain / or :.", "That name is reserved.") and **Change** is disabled.
13. Problems from outside. In Terminal create `Sorted/media/photo-01.png`. In Review change `clip.mp4` to `media`. Expect: `photo-01.png` shows a triangle; the bar says "1 row has problems. Fix them in Review first." with **Show Problems**; the detail pane says the destination already exists; the **Apply** screen shows the same reason and no **Apply…** button. Delete the file and click **Check again** (bar or Apply screen): the problem clears without moving anything. If the file is still there, the problem stays.

### Apply, Verify, Undo
14. **Apply** → **Apply…**. Expect: a sheet "Move these items?" with "21 moves, <size>", counts per kind and the typed-count request. Type `5`: **Move** stays disabled. Click **Cancel**: nothing moved. Open again, type `21`, click **Move**. Expect: progress, then "Moved 21 items (<size>).". Bottom bar: "Moved 21 items. keepsort never deletes or overwrites. Undo is available." In Finder, files are in `Sorted`'s category folders.
15. Go to **Setup**. Expect: **Scan** is disabled and a notice says a previous run moved 21 items; verify or undo first.
16. **Verify** → **Verify**. Expect: "Verify passed." and the counts; `verify-report.csv` is in the work folder.
17. Append a line to one moved file in `Sorted`, then **Verify**. Expect: "Verify found problems." naming that file with "The content differs from the scan."
18. **Undo…**. Expect: "Undo: 21 moves in reverse order". Wrong number: **Undo** disabled. Right number: **Undo**. Expect: "Restored 21 items." and "Everything is back. You can scan again."; bottom bar "Everything is restored…"; **Scan** is enabled; the log was renamed to `moves.undone-…log`.
19. Undo conflict. Apply again (rescan first), then create `Downloads-test/notes.txt` by hand and **Undo…**. Expect: "Restored: 20. Left alone: 1." in the bar, "1 item could not be restored…", the reason listed, `moves.log` kept. Remove the file and **Undo…** again: it restores the last item.

### Interrupted run, cancel, restore
20. Scan cancel (use `--large`). Choose the large test folder, click **Scan**, then **Cancel** while it runs. Expect: no error, no `manifest.csv` change in the work folder, **Scan** available again.
21. Interrupted run (a simulation: a real crash cannot be forced by hand; changing folder permissions does not make a move fail, because the app resets them). **Apply** a plan and quit the app before restarting it. In the **Work folder** (see "The work folder" in the user guide), open `moves.log` in a text editor and keep the header plus the first N complete rows; optionally add half of the next row with no newline after it, as a crash mid-write would leave it. Save and start the app. Expect: Setup says "A previous run stopped after N of 21 moves…". Click **Resume or Undo…**: the screen is titled **Resume** and shows no problem rows. **Resume…**: the summary reads "Already done: N. Recovered (moved but not logged): 21−N…", plus a line about the partial last line if you added one. Type the number shown (0, because every file had already moved) and click **Resume**: it finishes, and `moves.log` has 21 complete rows. The **Stop** button cannot be tried by hand (moves take milliseconds); the automated tests cover it.
22. Clean start. Scan, quit, restart. Expect: Setup shows no notice and no earlier plan; **Review**, **Apply** and **Verify** are dimmed; the **Folder to tidy** field is empty again (choices are forgotten; the **Work folder** stays while it holds earlier runs). Then **Apply** a plan, **Verify** it, quit and restart. Expect: no notice, **Scan** enabled, bottom bar "Dry run: nothing has moved…", the work folder holds `moves.completed-…log` instead of `moves.log`, **Verify** stays dimmed, and the sidebar has a separate **Earlier runs** section below the stages listing the run. Repeat scenario 21 up to the restart: the interrupted run is still offered and its folders are still filled in (not cleaned).

### In place, language, appearance
23. Choose **Folders inside this folder** on a fresh `Downloads-test`. Enter `notes.txt` in **Leave out** and `30` in **Only items older than (days)**. Scan. Expect: only `old-report.pdf` moves; others show "Skipped: modified less than 30 days ago", `notes.txt` "Skipped: left out by option". Clear the age field and rescan: `.hidden-note` "Skipped: hidden item", `video.mp4.crdownload` "Skipped: partial download". After Apply the category folders are inside `Downloads-test`; **Change Destination** has no subfolder field.
24. Language. Click **Settings** at the bottom left of the sidebar (or ⌘,; there is no Settings item in the menu bar), set **Language** to **Türkçe**. Expect: every label changes at once, including an open Review and the bottom bar ("Henüz hiçbir şey taşınmadı. keepsort hiçbir dosyayı silmez veya üzerine yazmaz."). Switch to **English**, then **System**. Restart: the choice is kept.
25. Dark mode. In the same **Settings** popover set **Appearance** to **Dark**. Walk through Setup, Review, the **Change Destination…** sheet, the Apply sheet, Verify and Undo. Expect: no unreadable text, icons or borders; **Scan** and **Apply…** have a teal fill with a white label. Repeat with **Light** and **System** (change System Settings → Appearance while the app runs).
26. Undo from the list. Click a run in the sidebar's **Earlier runs** section (its screen shows date, count and folders), then click **Undo…**. A run put away by this version needs no prompt; for an older one the app asks you to choose its source and destination folders (a wrong folder is refused with "That is not the folder this run used…"). Expect: the sheet "Move these items back?" with the move count; the wrong number keeps **Undo** disabled; the right number restores the items, the list entry disappears and the log is renamed `moves.undone-…log`.
27. Deleted file. Apply, quit, restart (scenario 22), then in Finder delete one moved file from `Sorted` before step 26. Expect: "Restored N items.", then "1 item was not found where it was moved to…" with its path; the other items are back and the log is renamed `moves.undone-…log`.
28. Finish run. After applying, open **Verify**: **Finish run** is disabled. Click **Verify**; once a report with no problems shows, it is enabled (after a report with missing or changed files it stays disabled; undo or fix the cause and verify again). Click it. Expect: **Setup** is selected and empty (no folders, options cleared), **Review**, **Apply** and **Verify** are dimmed, and the run appears in **Earlier runs** with date and time. Quit and restart: the same state.
29. Keep in place. In Review select `notes.txt` and `clip.mp4` and click **Keep in Place** (or use the context menu). Expect: both show Goes to "Stays where it is" and Why "Skipped: kept in place by you", a pencil icon, and move to **Needs a look**; **Apply…** shows two moves fewer. Select one and use **Revert to Suggested**: it returns to its folder. After Apply, the kept files are still in `Downloads-test`.
