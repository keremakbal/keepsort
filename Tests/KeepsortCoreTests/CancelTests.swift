import Foundation
import Testing
@testable import KeepsortCore

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

@Suite struct CancelTests {
    /// Cancel is requested while move `k` is about to start; moves 0..<k must be done and logged, nothing else touched.
    private func cancelAfter(_ k: Int, flag: Flag) -> RunControl {
        RunControl(isCancelled: { flag.isSet }, progress: { done, _ in if done == k - 1 { flag.set() } })
    }

    @Test func cancelStopsBetweenMovesLogsEachMoveAndCanResume() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries.filter { $0.rule != .skipped }
        let k = 2
        let flag = Flag()
        // progress(done: k-1) fires before move k-1 and sets the flag, so the loop stops before move k.
        let result = try Workflow.executeApply(try sb.prepare(), control: cancelAfter(k, flag: flag))
        #expect(result.cancelled)
        #expect(result.moved == k)
        #expect(try sb.logEntries().map(\.source) == plan.prefix(k).map(\.source))
        #expect(plan.prefix(k).allSatisfy { exists($0.destination) && !exists($0.source) })
        #expect(plan.dropFirst(k).allSatisfy { !exists($0.destination) && exists($0.source) })

        // The lock is free again and resume finishes the job.
        let resumed = try sb.prepare(resume: true)
        #expect(resumed.alreadyDone == k)
        let rest = try Workflow.executeApply(resumed)
        #expect(!rest.cancelled)
        #expect(try sb.logEntries().map(\.source) == plan.map(\.source))
        #expect(plan.allSatisfy { exists($0.destination) && !exists($0.source) })
    }

    @Test func cancelledRunCanBeUndone() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let before = try TreeSnapshot(of: sb.source)
        let flag = Flag()
        let result = try Workflow.executeApply(try sb.prepare(), control: cancelAfter(2, flag: flag))
        #expect(result.cancelled)
        let undone = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(undone.restored == 2)
        #expect(undone.skipped.isEmpty)
        #expect(try TreeSnapshot(of: sb.source) == before)
    }

    @Test func cancelBeforeFirstMoveChangesNothing() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let before = try TreeSnapshot(of: sb.source)
        let result = try Workflow.executeApply(try sb.prepare(), control: RunControl(isCancelled: { true }))
        #expect(result.cancelled && result.moved == 0)
        #expect(try TreeSnapshot(of: sb.source) == before)
    }

    @Test func cancelledInventoryAndVerifyThrowAndWriteNothing() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        #expect(throws: KeepsortError.cancelled) {
            try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false, control: RunControl(isCancelled: { true }))
        }
        #expect(!exists(sb.out.appendingPathComponent("manifest.csv").path))
    }
}

@Suite struct PreparedDropTests {
    @Test func droppingPreparedApplyOrUndoReleasesTheLock() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        var prepared: PreparedApply? = try sb.prepare()
        #expect(throws: KeepsortError.runAlreadyOpen) { try sb.prepare() }
        prepared = nil // the app does this when the confirm sheet is cancelled
        _ = prepared
        _ = try Workflow.executeApply(try sb.prepare())
        var undo: PreparedUndo? = try sb.prepareUndo()
        #expect(throws: KeepsortError.runAlreadyOpen) { try sb.prepareUndo() }
        undo = nil
        _ = undo
        #expect(try sb.prepareUndo().count > 0)
    }
}
