import Foundation
import KeepsortCore

/// Apply, verify and undo. All logic lives in KeepsortCore; this only moves work off the main thread
/// and publishes progress and results.
extension SessionModel {
    var isResume: Bool { if case .applied(let logged, let planned) = restore { return logged < planned } else { return false } }
    var hasLog: Bool { logPresent }
    var canApply: Bool { applyBlock == nil }

    /// What the bottom bar reports. It follows what has actually happened.
    var footerState: FooterState {
        if busy == .applying { return .moving }
        if busy == .undoing { return .movingBack }
        if let u = undoResult {
            let conflicts = u.skipped.filter(\.isConflict).count
            return conflicts == 0 ? .restored : .restoredPartial(restored: u.restored, leftAlone: conflicts)
        }
        if case .applied(let logged, let planned) = restore {
            return logged < planned ? .stopped(done: logged, planned: planned) : .moved(logged)
        }
        if logPresent { return .earlierRun }
        return .dryRun
    }

    /// Why Apply cannot start now; nil when it can.
    var applyBlock: ApplyBlock? {
        if !hasPlan { return .noPlan }
        if problemCount > 0 { return .problems(rows: problemsBySource.count, general: generalProblems.count) }
        if hasLog, !isResume { return .applied }
        if busy != .none { return .busy }
        return nil
    }

    func clearRunMessages() { runError = nil; applyResult = nil; undoResult = nil }

    // MARK: apply

    /// Validates and takes the work-folder lock. The confirm sheet opens when this succeeds.
    func prepareApply() {
        guard canApply else { return }
        let work = effectiveWorkFolder, resume = isResume
        clearRunMessages()
        busy = .preparing
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: work, resume: resume) }
            await self?.finishPrepareApply(outcome)
        }
    }

    private func finishPrepareApply(_ outcome: Result<PreparedApply, Error>) {
        busy = .none
        switch outcome {
        case .success(let p): preparedApply = p
        case .failure(let e): runError = .error(e)
        }
    }

    /// Closing the sheet without confirming drops the prepared value, which releases the lock.
    func discardPreparedApply() { preparedApply = nil }

    func confirmApply(typed: String) {
        guard let p = preparedApply, Confirmation.matches(typed, expected: p.moveCount) else { return }
        preparedApply = nil
        let box = RunCancelBox()
        runCancel = box
        progress = (0, p.moveCount)
        busy = .applying
        let control = RunControl(isCancelled: { box.isCancelled }, progress: { [weak self] done, total in
            Task { @MainActor in self?.progress = (done, total) }
        })
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.executeApply(p, control: control) }
            await self?.finishApply(outcome)
        }
    }

    private func finishApply(_ outcome: Result<ApplyResult, Error>) {
        busy = .none
        runCancel = nil
        switch outcome {
        case .success(let r): applyResult = r
        case .failure(let e): runError = .error(e)
        }
        refreshRestore()
    }

    func cancelRun() { runCancel?.cancel() }

    // MARK: verify

    func verify() {
        guard busy == .none else { return }
        let work = effectiveWorkFolder
        clearRunMessages()
        verifyResult = nil
        let box = RunCancelBox()
        runCancel = box
        progress = (0, 0)
        busy = .verifying
        let control = RunControl(isCancelled: { box.isCancelled }, progress: { [weak self] done, total in
            Task { @MainActor in self?.progress = (done, total) }
        })
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.verify(manifestURL: nil, logURL: nil, outDir: work, control: control) }
            await self?.finishVerify(outcome)
        }
    }

    private func finishVerify(_ outcome: Result<VerifyResult, Error>) {
        busy = .none
        runCancel = nil
        switch outcome {
        case .success(let r): verifyResult = r
        case .failure(let e):
            if case KeepsortError.cancelled = e { break }
            runError = .error(e)
        }
    }

    // MARK: undo

    /// Undo the current run, or a finished run from `earlier`.
    func prepareUndo(earlier: ArchivedRun? = nil) {
        guard busy == .none else { return }
        if let earlier, !openFolders(of: earlier) { return }
        let logURL = earlier?.logURL
        let work = effectiveWorkFolder
        clearRunMessages()
        busy = .preparing
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.prepareUndo(logURL: logURL, outDir: work) }
            await self?.finishPrepareUndo(outcome)
        }
    }

    private func finishPrepareUndo(_ outcome: Result<PreparedUndo, Error>) {
        busy = .none
        switch outcome {
        case .success(let p): preparedUndo = p
        case .failure(let e): runError = .error(e); closeEarlierAccess()
        }
    }

    func discardPreparedUndo() { preparedUndo = nil; closeEarlierAccess() }

    /// The sandbox only lets the app touch folders the user chose. For a run from an earlier session the
    /// remembered access is used; if there is none, the user is asked to choose the folder again.
    private func openFolders(of run: ArchivedRun) -> Bool {
        closeEarlierAccess()
        clearRunMessages()
        let name = run.logURL.lastPathComponent
        var seen = Set<String>()
        for (suffix, path) in [("source", run.sourceFolder), ("destination", run.destinationFolder)] {
            guard let path, seen.insert(path).inserted else { continue }
            let wanted = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            var url = BookmarkStore.loadEarlier(key: name + "." + suffix)
            if url?.resolvingSymlinksInPath().path != wanted {
                guard let picked = pickURL(strings.t("panel.earlier", path)) else { closeEarlierAccess(); return false }
                guard picked.resolvingSymlinksInPath().path == wanted else {
                    runError = .key("err.earlierFolder"); closeEarlierAccess(); return false
                }
                BookmarkStore.saveEarlier(picked, key: name + "." + suffix)
                url = picked
            }
            if let url, url.startAccessingSecurityScopedResource() { earlierAccess.append(url) }
        }
        return true
    }

    private func closeEarlierAccess() {
        earlierAccess.forEach { $0.stopAccessingSecurityScopedResource() }
        earlierAccess = []
    }

    func confirmUndo(typed: String) {
        guard let p = preparedUndo, Confirmation.matches(typed, expected: p.count) else { return }
        preparedUndo = nil
        busy = .undoing
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.executeUndo(p) }
            await self?.finishUndo(outcome)
        }
    }

    private func finishUndo(_ outcome: Result<UndoResult, Error>) {
        busy = .none
        closeEarlierAccess()
        switch outcome {
        case .success(let r): undoResult = r; verifyResult = nil
        case .failure(let e): runError = .error(e)
        }
        refreshRestore()
    }
}
