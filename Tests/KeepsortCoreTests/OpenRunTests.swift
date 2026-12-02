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

    @Test func replacingManifestOrPlanIsRefusedWhileAMoveLogHasMoves() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        let log = try Data(contentsOf: sb.logURL)
        let manifest = try Data(contentsOf: sb.out.appendingPathComponent("manifest.csv"))
        let plan = try Data(contentsOf: sb.planURL)
        #expect(throws: KeepsortError.self) { try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true) }
        #expect(throws: KeepsortError.self) { try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: true) }
        let message = KeepsortError.openRunBlocksReplace("x").errorDescription ?? ""
        #expect(message.contains("undo") && message.contains("--out"))
        // Nothing changed.
        #expect(try Data(contentsOf: sb.logURL) == log)
        #expect(try Data(contentsOf: sb.out.appendingPathComponent("manifest.csv")) == manifest)
        #expect(try Data(contentsOf: sb.planURL) == plan)
        // After a clean undo the log is renamed and replacing works again.
        _ = try Workflow.executeUndo(try sb.prepareUndo())
        _ = try sb.runPlan(replace: true)
    }

    @Test func replacingIsAllowedWhenTheLogHasNoMoves() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare(), control: RunControl(isCancelled: { true }))
        _ = try sb.runPlan(replace: true)
    }
}
