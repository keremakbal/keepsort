import Foundation
import Testing
@testable import KeepsortCore

@Suite struct OpenRunTests {
    @Test func openRunFollowsTheMoveLog() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        #expect(!Workflow.hasOpenRun(in: sb.out))                       // nothing there
        _ = try sb.runPlan()
        #expect(!Workflow.hasOpenRun(in: sb.out))                       // planned only
        let stopped = try Workflow.executeApply(try sb.prepare(), control: RunControl(isCancelled: { true }))
        #expect(stopped.moved == 0 && !Workflow.hasOpenRun(in: sb.out)) // empty log: nothing to undo
        let flag = CallCounter()
        _ = try Workflow.executeApply(try sb.prepare(resume: true), control: RunControl(isCancelled: { flag.next() > 2 }))
        #expect(Workflow.hasOpenRun(in: sb.out))                        // stopped after 2 moves
        _ = try Workflow.executeApply(try sb.prepare(resume: true))
        #expect(Workflow.hasOpenRun(in: sb.out))                        // applied, not undone
        _ = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(!Workflow.hasOpenRun(in: sb.out))                       // clean undo renames the log
    }

    @Test func aFreshScanNeverTouchesTheMoveLogButReplacesManifestAndPlan() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        let log = try Data(contentsOf: sb.logURL)
        let manifestBefore = try Data(contentsOf: sb.out.appendingPathComponent("manifest.csv"))
        // The source is now mostly empty, so the new manifest differs: those two files are what a scan replaces.
        _ = try sb.runPlan(replace: true)
        #expect(try Data(contentsOf: sb.logURL) == log)
        #expect(try Data(contentsOf: sb.out.appendingPathComponent("manifest.csv")) != manifestBefore)
        #expect(Workflow.hasOpenRun(in: sb.out))
    }
}
