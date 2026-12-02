import Foundation
import Testing
@testable import KeepsortCore

private extension Sandbox {
    var reportURL: URL { out.appendingPathComponent("verify-report.csv") }

    func appliedTree() throws -> [PlanEntry] {
        try standardTree()
        let moving = try runPlan().entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try prepare())
        return moving
    }

    func verify() throws -> VerifyResult { try Workflow.verify(manifestURL: nil, logURL: nil, outDir: out) }

    func destination(ofName name: String, in plan: [PlanEntry]) -> URL {
        URL(fileURLWithPath: plan.first { $0.source.hasSuffix("/" + name) }!.destination)
    }
}

@Suite struct VerifyTests {
    @Test func cleanRunReconcilesAndWritesHeaderOnlyReport() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let plan = try sb.appliedTree()
        let manifestCount = try ManifestFile.decode(String(contentsOf: sb.out.appendingPathComponent("manifest.csv"), encoding: .utf8)).count
        let r = try sb.verify()
        #expect(r.problems.isEmpty && !r.failed && r.reconciles)
        #expect(r.manifestEntries == manifestCount)
        #expect(r.loggedMoves == plan.count)
        #expect(r.inSource == 1) // the skipped symlink never moved
        #expect(r.atDestination + r.inSource == r.manifestEntries)
        #expect(r.hashedFiles == 7) // a, b, id.pem, tool.dmg, note, proj/x.txt, proj/sub/y.jpg
        #expect(r.summaryLines().count <= 10)
        #expect(try String(contentsOf: sb.reportURL, encoding: .utf8) == "kind,path,detail\n")
    }

    @Test func oneCorruptedByteAfterMoveIsAMismatch() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let plan = try sb.appliedTree()
        let dest = sb.destination(ofName: "tool.dmg", in: plan)
        var data = try Data(contentsOf: dest)
        data[0] ^= 0x01
        try data.write(to: dest)
        let r = try sb.verify()
        #expect(r.failed && r.mismatches == 1 && r.missing == 0)
        #expect(r.problems[0].path == dest.path && r.problems[0].detail.contains("sha256"))
        #expect(try String(contentsOf: sb.reportURL, encoding: .utf8).contains("mismatch,\(dest.path),"))
    }

    @Test func missingMovedFileIsReported() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let plan = try sb.appliedTree()
        let dest = sb.destination(ofName: "note", in: plan)
        try FileManager.default.removeItem(at: dest)
        let r = try sb.verify()
        #expect(r.failed && r.missing == 1 && r.mismatches == 0)
        #expect(!r.reconciles)
        #expect(r.problems[0].kind == .missing)
    }

    @Test func changedNestedFileInMovedFolderIsReportedWithItsPath() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let plan = try sb.appliedTree()
        let folder = sb.destination(ofName: "proj", in: plan)
        try Data("changed".utf8).write(to: folder.appendingPathComponent("sub/y.jpg"))
        try FileManager.default.removeItem(at: folder.appendingPathComponent("x.txt"))
        let r = try sb.verify()
        #expect(r.failed && r.mismatches == 1 && r.missing == 1)
        #expect(r.problems.contains { $0.kind == .mismatch && $0.path == folder.appendingPathComponent("sub/y.jpg").path })
        #expect(r.problems.contains { $0.kind == .missing && $0.path == folder.appendingPathComponent("x.txt").path })
    }

    @Test func partialApplyReconciles() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let prepared = try sb.prepare()
        #expect(throws: Boom.self) {
            try Workflow.runApply(prepared, hooks: ApplyHooks(beforeMove: { if $0 == 2 { throw Boom() } }))
        }
        let r = try sb.verify()
        #expect(r.loggedMoves == 2)
        #expect(r.problems.isEmpty && r.reconciles && !r.failed)
        #expect(r.inSource > 1 && r.atDestination >= 2)
        // after resume everything is at the destination except the symlink
        _ = try Workflow.executeApply(try sb.prepare(resume: true))
        let done = try sb.verify()
        #expect(done.inSource == 1 && done.problems.isEmpty && done.reconciles)
    }

    @Test func newFileInSourceIsReportedButDoesNotFail() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        _ = try sb.appliedTree()
        try sb.file("brand-new.txt", "n")
        let r = try sb.verify()
        #expect(r.extras == 1 && !r.failed && r.reconciles)
        #expect(r.problems[0].kind == .extra && r.problems[0].path.hasSuffix("/brand-new.txt"))
    }

    @Test func newFileInsideUnmovedFolderIsAlsoExtra() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        #expect(throws: Boom.self) {
            try Workflow.runApply(try sb.prepare(), hooks: ApplyHooks(beforeMove: { if $0 == 4 { throw Boom() } }))
        }
        let folderStillThere = PathUtil.exists(sb.source.appendingPathComponent("proj"))
        #expect(folderStillThere) // proj sorts last, so it has not moved yet
        try sb.file("proj/late.txt", "n")
        let r = try sb.verify()
        #expect(r.extras == 1 && r.problems[0].path.hasSuffix("/proj/late.txt"))
    }

    @Test func verifyIsReadOnlyApartFromTheReport() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        _ = try sb.appliedTree()
        let src = try TreeSnapshot(of: sb.source), dst = try TreeSnapshot(of: sb.dest)
        let outBefore = try TreeSnapshot(of: sb.out)
        _ = try sb.verify()
        #expect(try TreeSnapshot(of: sb.source) == src)
        #expect(try TreeSnapshot(of: sb.dest) == dst)
        let outAfter = try TreeSnapshot(of: sb.out)
        #expect(outAfter.items.count == outBefore.items.count + 1) // only verify-report.csv is new
        #expect(outAfter.items.contains { $0.hasPrefix("verify-report.csv|") })
        _ = try sb.verify() // rerun replaces the report
    }

    @Test func errorsWithoutLogOrWithEmptyLog() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        #expect(throws: KeepsortError.logMissing(sb.logURL.path)) { try sb.verify() }
        try Data("timestamp,source,destination,sha256,size\n".utf8).write(to: sb.logURL)
        #expect(throws: KeepsortError.self) { try sb.verify() }
    }

    @Test func loggedMoveMissingFromManifestIsAMismatch() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        _ = try sb.appliedTree()
        let h = try FileHandle(forWritingTo: sb.logURL)
        try h.seekToEnd()
        try h.write(contentsOf: Data(MoveLog.line(MoveLogEntry(timestamp: "t", source: sb.source.appendingPathComponent("ghost").path,
                                                                destination: sb.dest.appendingPathComponent("other/ghost").path,
                                                                sha256: "", size: nil)).utf8))
        try h.close()
        let r = try sb.verify()
        #expect(r.failed && r.problems.contains { $0.detail == "logged move is not in the manifest" })
    }
}
