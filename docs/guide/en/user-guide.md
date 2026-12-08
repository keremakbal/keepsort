# keepsort user guide

keepsort tidies an overgrown folder such as Downloads. It sorts files into category folders and proves afterwards that nothing was lost. For a deeper look, see [how it works and test scenarios](how-it-works-and-tests.md).

## The safety promise
- keepsort never deletes or overwrites a file. It only moves files, and only on the same disk, so a move is an instant rename, not a copy.
- Nothing moves until you confirm by typing the number of moves.
- Every move is written to a log. Undo puts everything back. Verify checks that every file is where it should be and unchanged.
- Symlinks (shortcuts) are never followed; they stay where they are.
- keepsort works offline. It writes a few files that contain your file names (see "The work folder").

## Installing and first start
Download `Keepsort-<version>-macos-universal.zip` from the GitHub Releases page (a pre-release), unzip it and open Keepsort.app (macOS 13 or later). To build from source instead, open `App/Keepsort.xcodeproj` in Xcode and run the **Keepsort** scheme. See the README for details. The app is sandboxed: it can only read and move in folders you choose, and it remembers your choices.

On first start the **Setup** screen opens. The app always opens clean: it does not show earlier plans or finished moves, only a run that was interrupted (see "Interrupted runs"). Folder choices are forgotten too, unless a run was interrupted. Language and appearance are under **Settings** at the bottom left of the sidebar (⌘,): **Language** is System, English or Türkçe, and **Appearance** is System, Light or Dark. Both change immediately.

## Tidying a folder, step by step
The sidebar lists the stages: **Setup**, **Review**, **Apply**, **Verify**. Review and Apply open after a scan; Verify opens after something has moved.

### 1. Setup
1. Next to **Folder to tidy**, click **Choose…** (or drop a folder on the field) and pick the folder.
2. Under **Sort into**, pick **Folders inside this folder** (sorts inside the same folder) or **Another folder** (then **Move sorted files to** appears; choose an empty or existing folder on the same disk, outside the folder you tidy).
3. Optional, only with **Folders inside this folder**: **Leave out (names, comma separated)** keeps the named items where they are; **Only items older than (days)** leaves items newer than that many days alone. With **Another folder** these two fields are hidden: everything at the top level is moved.
4. Click **Scan**. Scanning only reads; nothing moves. **Cancel** stops it and changes nothing.

Messages under a field explain what to fix, for example that the destination must not be inside the folder you tidy. **Scan** stays disabled until everything is valid.

### 2. Review
Review shows the plan: what goes where and why. Columns: **Name**, **Goes to**, **Why**, **Size**. Rows are grouped:
- **Needs a look**: folders to check first, folders containing credential-like files, files renamed because the name was taken, and skipped items.
- **Documents**, **Media**, **Archives**, **Installers**, **Apps**: sorted by file type.
- **Duplicates**: exact copies of another file; the original stays in its group.
- **Secrets**: files that look like keys, certificates or tokens; they go to a protected `_secrets` folder.
- **Other**: everything without a known type.

Tools: **Show** (filter), **Sort by**, **Group**, search by name, the detail pane, **Quick Look** (⌘Y) to preview a file, and **Reveal in Finder** in the context menu. The first menu in the toolbar (it shows **All** at first) filters the list, for example to duplicates only. **Quick Look** and **Change Destination…** work on selected files, not on a group heading.

To send items elsewhere, select them and choose **Change Destination…**: pick a **Folder** and, when sorting into another folder, an optional **New subfolder**. Credential-like files can only go to `_secrets`. To leave items exactly where they are, select them and click **Keep in Place** (toolbar or context menu); they become skipped rows and nothing is moved for them. **Revert to Suggested** undoes any of these changes. Edited rows show a pencil. A row with a triangle has a problem; the bar at the bottom says how many and **Show Problems** lists them. Apply stays unavailable until all problems are fixed. After fixing one outside the app (for example removing the file that blocks a destination), click **Check again** in the bottom bar or on the Apply screen; no move is needed to re-check.

### 3. Apply
Open **Apply** and click **Apply…**. A summary shows the number of moves, the total size and the count per kind. Type the number shown into **Number of moves** and click **Move**. Progress is shown; **Stop** takes effect between moves, so nothing is half-moved.

### 4. Verify
Open **Verify** and click **Verify**. keepsort checks that every file is at its destination or still at the source, and that contents are unchanged. "Verify passed." means all is well. Otherwise the problems are listed, and the full list is in `verify-report.csv`.

### 5. Undo
In **Verify**, click **Undo…**, type the number shown and click **Undo**. Everything moves back. If an item cannot go back (for example something with that name exists again), it is left alone, the log is kept and you are told which items. A file you deleted or moved yourself cannot come back; the report lists it as not found where it was moved to, and the rest is restored. The earlier runs of the current **Work folder** are the ones listed. Fix the cause and run Undo again.

## Interrupted runs
If a run stops (an error, a closed app, a power cut), every finished move is already logged. Start the app: Setup says "A previous run stopped after … moves". Click **Resume or Undo…** to open Apply. **Resume…** finishes the job; **Undo…** reverses what happened. If the stop cut the last line of `moves.log` in half, the resume summary says so (`apply --resume` prints a warning); that line is ignored and removed when the run continues. Scanning is blocked until you finish or undo, so the log is never lost. A run that finished completely is not offered as current after you quit: at the next start its log is renamed to `moves.completed-<time>.log` (kept, never deleted) and listed in its own **Earlier runs** section in the sidebar, below the stages (newest 20, with date and time; the tooltip shows the source folder). Click one to see its date, number of items and folders, and choose **Undo…** (the app remembers access to the run's folders; if it cannot, it asks you to choose them again); verifying works only for the current run. To put a finished run away without quitting, click **Verify**, wait for the report, then click **Finish run** (it stays disabled until a report exists): the log is renamed at once, Setup comes back empty with only **Setup** enabled, and the run moves to **Earlier runs**.

## In place or another folder
- **Folders inside this folder** creates the category folders (`dmg`, `pkg`, `zip`, `doc`, `media`, `app`, `other`, `_duplicates`, `_secrets`) inside the folder. Only the top level is looked at. Hidden items, partial downloads and the category folders themselves stay where they are. No subfolders can be chosen in Review.
- **Another folder** puts the category folders into the destination. Everything at the top level moves, including hidden items.

## The work folder
Scan results and logs live in the **Work folder**: `manifest.csv` (what was found), `plan.csv` (the plan), `moves.log` (every move), `verify-report.csv` and a `.lock` file. Finished runs leave `moves.completed-*.log` and `moves.undone-*.log` behind. By default it is inside the app's own container; **Change…** picks another folder and **Use Default** goes back. Keep it outside the folder you tidy. These files contain your file names, so do not share them.

## Questions and limits
- **Can it delete duplicates?** No. Duplicates are moved to `_duplicates`; you decide what to do.
- **Why must the destination be on the same disk?** So that moves are renames. Another disk would mean copying and deleting, which keepsort never does.
- **I used the wrong settings.** Undo restores everything; then scan again.
- **Can I change the categories?** Not yet; they are built in.
- **A folder with the same name as a category** (for example `zip`) is moved as a folder when sorting into another folder.
- Duplicates are only detected among the files that move in this run.
- The app is early software. The app and the command line tool are Developer ID signed and notarized by Apple; the app carries a stapled ticket. Double-clicking the command line tool in Finder shows an Apple warning, because a single binary cannot carry a stapled ticket; run it from Terminal.
