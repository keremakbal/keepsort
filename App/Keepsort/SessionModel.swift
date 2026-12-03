import Foundation
import KeepsortCore
import os

enum Stage: String, CaseIterable, Identifiable {
    case setup, review, apply, verify

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .setup: return "folder"
        case .review: return "list.bullet.rectangle"
        case .apply: return "arrow.right.circle"
        case .verify: return "checkmark.seal"
        }
    }
}

/// One cleanup session. Holds the user's folder choices and keeps security-scoped access open while they are in use.
@MainActor
final class SessionModel: ObservableObject {
    @Published var stage: Stage = .setup { didSet { selectedEarlierID = nil } }
    /// A finished run from an earlier session chosen in the sidebar; replaces the stage screen.
    @Published var selectedEarlierID: String?
    @Published private(set) var source: URL?
    @Published private(set) var destination: URL?
    /// nil means the default work folder inside the app container.
    @Published private(set) var workFolder: URL?
    @Published private(set) var pickError: Message?

    // Setup options
    /// Tidy inside the source folder (Downloads root mode) instead of moving to another folder.
    @Published var rootMode = true
    @Published var excludeText = ""
    @Published var olderThanText = ""

    // Scan
    @Published private(set) var scanning = false
    @Published private(set) var scanProgress = ScanProgress.none
    @Published private(set) var scanError: Message?
    private var cancelBox: CancelBox?

    // Review
    @Published private(set) var rows: [PlanEntry] = []
    @Published private(set) var problemsBySource: [String: [PlanProblem]] = [:]
    @Published private(set) var generalProblems: [PlanProblem] = []
    @Published private(set) var editError: Message?
    private var suggested: [String: PlanEntry] = [:]
    private var validator: PlanValidator?

    // Previous run found in the work folder
    @Published private(set) var restore: SessionState = .fresh
    /// A move log with moves exists in the work folder: that run can still be undone.
    @Published private(set) var logPresent = false
    /// Finished runs from earlier sessions in the work folder (log moved aside); only undo applies to them.
    @Published private(set) var earlierRuns: [ArchivedRun] = []

    // Apply, verify, undo
    enum Busy: Equatable { case none, preparing, applying, verifying, undoing }
    @Published var busy: Busy = .none
    @Published var progress: (done: Int, total: Int) = (0, 0)
    @Published var preparedApply: PreparedApply?
    @Published var preparedUndo: PreparedUndo?
    @Published var applyResult: ApplyResult?
    @Published var undoResult: UndoResult?
    @Published var verifyResult: VerifyResult?
    @Published var runError: Message?
    var runCancel: RunCancelBox?

    private var accessed: [FolderRole: URL] = [:]
    /// The folder panel; replaced in tests.
    var folderPicker: ((String) -> URL?)?
    func pickURL(_ message: String) -> URL? {
        if let folderPicker { return folderPicker(message) }
        return FolderPicker.pick(message: message, prompt: strings.t("panel.prompt"))
    }
    /// Folders opened for undoing an earlier run; closed when that undo ends.
    var earlierAccess: [URL] = []
    /// Set by the app; only used for the folder panel's text.
    weak var localizer: Localizer?
    var strings: Strings { localizer?.strings ?? Strings(language: .system) }

    final class RunCancelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
        func cancel() { lock.lock(); flag = true; lock.unlock() }
    }

    private final class CancelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
        func cancel() { lock.lock(); flag = true; lock.unlock() }
    }

    init() {
        for role in FolderRole.allCases {
            if let url = BookmarkStore.load(role), url.startAccessingSecurityScopedResource() {
                accessed[role] = url
                assign(url, to: role)
            }
        }
        startFresh()
    }

    /// The app opens clean. A finished run's log is moved aside (kept on disk, listed under earlier runs) so a new scan
    /// is not blocked, and the folder choices are forgotten (the work folder is kept while it holds earlier runs).
    /// An interrupted run, or a log that cannot be matched to its plan, keeps its folders so it can be resumed or undone.
    func startFresh() {
        Self.log.notice("startFresh begin work=\(self.effectiveWorkFolder.path, privacy: .public)")
        defer { Self.log.notice("startFresh end") }
        guard let run = Workflow.openRunInfo(in: effectiveWorkFolder) else { forgetFolders(); return }
        Self.log.notice("startFresh open run logged=\(run.logged) planned=\(run.planned ?? -1)")
        if run.isComplete, let archived = Workflow.archiveLog(in: effectiveWorkFolder) {
            rememberAccess(for: archived, inPlace: run.rootMode ?? rootMode)
            forgetFolders(); return
        }
        if let root = run.rootMode { rootMode = root }
        refreshRestore()
    }

    /// Keeps access to the run's source and destination folders so it can be undone after the app was restarted.
    private func rememberAccess(for archive: URL, inPlace: Bool) {
        let name = archive.lastPathComponent
        if let source { BookmarkStore.saveEarlier(source, key: name + ".source") }
        if let dest = inPlace ? source : destination { BookmarkStore.saveEarlier(dest, key: name + ".destination") }
    }

    private func forgetFolders() {
        reset(.source); reset(.destination)
        if Workflow.archivedRuns(in: effectiveWorkFolder, limit: 1).isEmpty { reset(.work) }
        refreshRestore()
    }

    /// True when every planned move is done and verified (a report exists), so the log can be put away.
    var canFinishRun: Bool {
        if busy == .none, verifyResult != nil, case .applied(let logged, let planned) = restore { return logged >= planned }
        return false
    }

    /// Moves the finished run's log aside so a new scan can start. Nothing is deleted; the run stays under earlier runs.
    func finishRun() {
        guard canFinishRun else { return }
        guard let archived = Workflow.archiveLog(in: effectiveWorkFolder) else { runError = .key("err.finishFailed"); return }
        rememberAccess(for: archived, inPlace: rootMode)
        rows = []; suggested = [:]; validator = nil
        problemsBySource = [:]; generalProblems = []; editError = nil
        verifyResult = nil; applyResult = nil; undoResult = nil; runError = nil
        excludeText = ""; olderThanText = ""; rootMode = true
        pickError = nil; scanError = nil
        stage = .setup
        forgetFolders()
    }

    /// Runs the plan checks again, for problems the user fixed outside the app.
    func recheck() { revalidate() }

    var effectiveWorkFolder: URL { workFolder ?? Workflow.defaultOutDirectory() }

    var issues: [SetupIssue] {
        SetupCheck.issues(source: source, destination: rootMode ? nil : destination, workFolder: effectiveWorkFolder)
    }

    /// The setup problem that belongs next to a field, in plain words.
    func message(for role: FolderRole) -> SetupIssue? {
        let mine: [SetupIssue]
        switch role {
        case .source: mine = [.sourceNotAFolder]
        case .destination: mine = [.destinationInsideSource, .differentVolume]
        case .work: mine = [.workFolderInsideSource]
        }
        return issues.first { mine.contains($0) }
    }

    var canScan: Bool { source != nil && (rootMode || destination != nil) && issues.isEmpty && !scanning && !blockedByPreviousRun }

    /// A move log means moves may be pending or undoable; a new scan would replace the manifest and plan that verify and resume need.
    var blockedByPreviousRun: Bool { logPresent }

    /// Where sorted files go: the source itself in root mode.
    var destinationRoot: URL? { rootMode ? source : destination }

    var hasPlan: Bool { !rows.isEmpty }
    var problemCount: Int { problemsBySource.values.reduce(0) { $0 + $1.count } + generalProblems.count }

    func canOpen(_ target: Stage) -> Bool { blockedReason(for: target) == nil }

    /// Why a stage cannot be opened now, in plain words; nil when it can.
    func blockedReason(for target: Stage) -> StageBlock? {
        switch target {
        case .setup: return nil
        case .review, .apply: return hasPlan ? nil : .noPlan
        case .verify: return hasLog ? nil : .nothingMoved
        }
    }

    private static let log = Logger(subsystem: "keepsort", category: "folders")

    func choose(_ url: URL, for role: FolderRole) {
        Self.log.notice("choose role=\(role.rawValue, privacy: .public) path=\(url.path, privacy: .public)")
        pickError = nil
        let started = url.startAccessingSecurityScopedResource()
        do {
            try BookmarkStore.save(url, for: role)
        } catch {
            if started { url.stopAccessingSecurityScopedResource() }
            pickError = .key("pick.noAccess")
            return
        }
        release(role)
        if started { accessed[role] = url }
        assign(url, to: role)
        // Never keep a different folder than the one picked.
        let shown = (role == .source ? source : role == .destination ? destination : workFolder)
        if shown?.standardizedFileURL.path != url.standardizedFileURL.path {
            reset(role)
            pickError = .key("pick.mismatch")
            return
        }
        Self.log.notice("chosen role=\(role.rawValue, privacy: .public) source=\(self.source?.path ?? "-", privacy: .public) destination=\(self.destination?.path ?? "-", privacy: .public) work=\(self.workFolder?.path ?? "-", privacy: .public)")
        refreshRestore()
    }

    /// Opens the folder panel for `role` and applies the result.
    func pickFolder(for role: FolderRole) {
        let message: String
        switch role {
        case .source: message = strings.t("panel.source")
        case .destination: message = strings.t("panel.dest")
        case .work: message = strings.t("panel.work")
        }
        guard let url = pickURL(message) else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            pickError = .key("pick.notFolder")
            return
        }
        choose(url, for: role)
    }

    func reset(_ role: FolderRole) {
        release(role)
        BookmarkStore.clear(role)
        assign(nil, to: role)
        refreshRestore()
    }

    // MARK: restore

    /// Compares what the work folder holds with the folders chosen now.
    func refreshRestore() {
        logPresent = Workflow.hasOpenRun(in: effectiveWorkFolder)
        earlierRuns = Workflow.archivedRuns(in: effectiveWorkFolder)
        guard let source else { restore = .fresh; return }
        restore = Workflow.inspectSession(workFolder: effectiveWorkFolder, source: source,
                                          destination: destinationRoot, root: rootMode)
    }

    /// Opens the previous plan when it matches the chosen folders.
    func openPreviousPlan() {
        switch restore {
        case .applied: break
        default: return
        }
        do { try loadPlan() } catch { scanError = .error(error) }
    }

    // MARK: scan

    func scan() {
        guard canScan, let source else { return }
        let work = effectiveWorkFolder
        clearRunMessages()
        verifyResult = nil
        let root = rootMode
        let dest = destination
        let exclude = excludeText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let days = Int(olderThanText.trimmingCharacters(in: .whitespaces))
        let box = CancelBox()
        cancelBox = box
        scanning = true
        scanError = nil
        scanProgress = .reading
        let control = RunControl(isCancelled: { box.isCancelled }, progress: { [weak self] done, _ in
            if done % 25 == 0 { Task { @MainActor in self?.scanProgress = .scanned(done) } }
        })
        Task.detached { [weak self] in
            let outcome: Result<Void, Error> = Result {
                _ = try Workflow.inventory(source: source, outDir: work, replace: true, root: root, exclude: exclude, control: control)
                _ = try Workflow.plan(source: source, dest: root ? nil : dest, outDir: work, replace: true,
                                      root: root, exclude: exclude, olderThanDays: days)
            }
            await self?.finishScan(outcome)
        }
    }

    func cancelScan() { cancelBox?.cancel() }

    private func finishScan(_ outcome: Result<Void, Error>) {
        scanning = false
        cancelBox = nil
        switch outcome {
        case .success:
            do { try loadPlan() } catch { scanError = .error(error) }
        case .failure(let error):
            if case KeepsortError.cancelled = error { scanError = nil } else { scanError = .error(error) }
        }
        refreshRestore()
    }

    private func loadPlan() throws {
        let work = effectiveWorkFolder
        let text = try String(contentsOf: work.appendingPathComponent(Workflow.planName), encoding: .utf8)
        rows = try PlanFile.decode(text)
        suggested = Dictionary(rows.map { ($0.source, $0) }, uniquingKeysWith: { a, _ in a })
        validator = try PlanValidator(manifestURL: work.appendingPathComponent(Workflow.manifestName))
        editError = nil
        revalidate()
        stage = .review
        if case .applied = restore { stage = .apply }
    }

    // MARK: edits

    func isEdited(_ row: PlanEntry) -> Bool { suggested[row.source].map { $0.destination != row.destination || $0.rule != row.rule } ?? false }

    func setDestination(of sources: Set<String>, folder: String, subfolder: String?) {
        guard let root = destinationRoot else { return }
        editError = nil
        var updated = rows
        do {
            for i in updated.indices where sources.contains(updated[i].source) && updated[i].rule != .skipped {
                updated[i].destination = try PlanEdit.destination(for: updated[i], destinationRoot: root, folder: folder, subfolder: subfolder)
            }
        } catch {
            editError = .error(error)
            return
        }
        commit(updated)
    }

    func revert(_ sources: Set<String>) {
        var updated = rows
        for i in updated.indices where sources.contains(updated[i].source) { updated[i] = suggested[updated[i].source] ?? updated[i] }
        commit(updated)
    }

    /// Leaves the chosen items where they are: they become skipped rows and nothing is moved for them.
    func keepInPlace(_ sources: Set<String>) {
        editError = nil
        var updated = rows
        for i in updated.indices where sources.contains(updated[i].source) && updated[i].rule != .skipped {
            updated[i] = PlanEdit.keepInPlace(updated[i])
        }
        commit(updated)
    }

    private func commit(_ updated: [PlanEntry]) {
        rows = updated
        do { try PlanEdit.save(updated, outDir: effectiveWorkFolder) } catch { editError = .error(error) }
        revalidate()
    }

    private func revalidate() {
        guard let validator else { return }
        let all = validator.problems(for: rows)
        problemsBySource = Dictionary(grouping: all.filter { $0.source != nil }, by: { $0.source! })
        generalProblems = all.filter { $0.source == nil }
    }

    private func assign(_ url: URL?, to role: FolderRole) {
        switch role {
        case .source: source = url
        case .destination: destination = url
        case .work: workFolder = url
        }
    }

    private func release(_ role: FolderRole) {
        accessed[role]?.stopAccessingSecurityScopedResource()
        accessed[role] = nil
    }
}
