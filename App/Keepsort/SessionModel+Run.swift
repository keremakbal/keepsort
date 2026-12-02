import Foundation
import KeepsortCore

/// Apply, verify and undo. All logic lives in KeepsortCore; this only moves work off the main thread
/// and publishes progress and results.
extension SessionModel {
    var isResume: Bool { if case .applied(let logged, let planned) = restore { return logged < planned } else { return false } }
    var hasLog: Bool { logPresent }
    var canApply: Bool { applyBlockedReason == nil }

    /// The line shown at the bottom of every screen. It follows what has actually happened.
    var footerText: String {
        let never = "keepsort never deletes or overwrites."
        if busy == .applying { return "Moving items. \(never)" }
        if busy == .undoing { return "Moving items back. \(never)" }
        if let u = undoResult {
            let conflicts = u.skipped.filter(\.isConflict).count
            return conflicts == 0 ? "Everything is restored. \(never)"
                : "Restored \(Format.count(u.restored, "item")); \(Format.count(conflicts, "item")) could not be restored and \(conflicts == 1 ? "was" : "were") left alone. \(never)"
        }
        if case .applied(let logged, let planned) = restore {
            let done = logged < planned ? "Stopped after \(logged) of \(Format.count(planned, "move"))." : "Moved \(Format.count(logged, "item"))."
            return "\(done) \(never) Undo is available."
        }
        if logPresent { return "An earlier run can still be undone. \(never)" }
        return "Dry run: nothing has moved. \(never)"
    }

    /// Why Apply cannot start now; nil when it can.
    var applyBlockedReason: String? {
        if !hasPlan { return "There is no plan yet. Scan a folder first." }
        if problemCount > 0 {
            let rows = problemsBySource.count
            let general = generalProblems.count
            var parts: [String] = []
            if rows > 0 { parts.append(Format.count(rows, "row") + (rows == 1 ? " has" : " have") + " problems") }
            if general > 0 { parts.append(Format.count(general, "plan-wide problem")) }
            return parts.joined(separator: " and ").capitalizedFirst + ". Fix them in Review first."
        }
        if hasLog, !isResume { return "This run is already applied. Verify it or undo it." }
        if busy != .none { return "Another step is running." }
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
        case .failure(let e): runError = e.localizedDescription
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
        case .failure(let e): runError = e.localizedDescription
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
            runError = e.localizedDescription
        }
    }

    // MARK: undo

    func prepareUndo() {
        guard busy == .none else { return }
        let work = effectiveWorkFolder
        clearRunMessages()
        busy = .preparing
        Task.detached { [weak self] in
            let outcome = Result { try Workflow.prepareUndo(logURL: nil, outDir: work) }
            await self?.finishPrepareUndo(outcome)
        }
    }

    private func finishPrepareUndo(_ outcome: Result<PreparedUndo, Error>) {
        busy = .none
        switch outcome {
        case .success(let p): preparedUndo = p
        case .failure(let e): runError = e.localizedDescription
        }
    }

    func discardPreparedUndo() { preparedUndo = nil }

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
        switch outcome {
        case .success(let r): undoResult = r; verifyResult = nil
        case .failure(let e): runError = e.localizedDescription
        }
        refreshRestore()
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
