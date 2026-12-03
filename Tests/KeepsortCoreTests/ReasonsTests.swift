import Foundation
import Testing
@testable import KeepsortCore

@Suite struct ReasonsTests {
    @Test func planRowsCarryStructuredReasons() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "same"); try sb.file("a copy.pdf", "same"); try sb.file("id.pem", "k")
        try sb.file("note", "n"); try sb.file("proj/x.txt", "x"); try sb.file("tool.dmg", "d")
        try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("lnk"), withDestinationURL: sb.source.appendingPathComponent("note"))
        try sb.file("c.zip", "z", in: sb.dest.appendingPathComponent("zip")) // clash in the destination, different content
        try sb.file("c.zip", "other")
        let plan = try sb.runPlan().entries
        func row(_ n: String) throws -> PlanEntry { try #require(plan.first { $0.source.hasSuffix("/" + n) }) }
        #expect(try row("a copy.pdf").reasons == [.duplicateOf(name: "a.pdf")])
        #expect(try row("a.pdf").reasons == [.byFileType])
        #expect(try row("id.pem").reasons == [.credentialName])
        #expect(try row("note").reasons == [.noMatchingType])
        #expect(try row("proj").reasons == [.folderReview])
        #expect(try row("lnk").reasons == [.skipped(.symlink)])
        #expect(try row("c.zip").reasons == [.byFileType, .renamed(to: "c (1).zip")])
        #expect(try row("proj").needsAttention && row("lnk").needsAttention && row("c.zip").needsAttention)
        #expect(try !row("a.pdf").needsAttention)
    }

    @Test func rootModeSkipReasonsAreStructured() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file(".hidden"); try sb.file("p.crdownload"); try sb.file("keep.txt")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false, root: true, exclude: ["keep.txt"])
        let plan = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: false, root: true, exclude: ["keep.txt"]).entries
        func reason(_ n: String) throws -> [PlanReason] { try #require(plan.first { $0.source.hasSuffix("/" + n) }).reasons }
        #expect(try reason(".hidden") == [.skipped(.hidden)])
        #expect(try reason("p.crdownload") == [.skipped(.partialDownload)])
        #expect(try reason("keep.txt") == [.skipped(.excluded)])
        #expect(PlanEntry.skipReason("skipped: newer than 30 days") == .newerThan(days: 30))
    }

    @Test func problemsVerifyIssuesAndUndoSkipsAreStructured() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        var plan = try sb.runPlan().entries
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent("manifest.csv"))
        let i = try #require(plan.firstIndex { $0.rule == .byExtension })
        plan[i].destination = sb.source.appendingPathComponent("x/y").path
        let p = try #require(validator.problems(for: plan).first)
        #expect(p.code == .insideSource(path: plan[i].destination))
        #expect(p.message.contains("inside the source"))

        let plan2 = try sb.runPlan(replace: true).entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        try Data("tampered".utf8).write(to: URL(fileURLWithPath: plan2[0].destination))
        let result = try Workflow.verify(manifestURL: nil, logURL: nil, outDir: sb.out)
        let mismatch = try #require(result.problems.first { $0.kind == .mismatch })
        #expect(mismatch.issues.contains(.hashDiffers))

        try Data("again".utf8).write(to: URL(fileURLWithPath: plan2[1].source))
        let undone = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(undone.skipped.contains { $0.kind == .sourceExists && $0.isConflict })
    }
}

@Suite struct ArchivedRunTests {
    @Test func finishedRunsAreListedNewestFirstAndCanBeUndoneFromTheirArchive() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "one"); try sb.file("b.zip", "two")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        _ = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)
        _ = try Workflow.executeApply(try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: sb.out, resume: false))
        #expect(Workflow.archivedRuns(in: sb.out).isEmpty)
        let archived = try #require(Workflow.archiveLog(in: sb.out))
        #expect(!FileManager.default.fileExists(atPath: sb.out.appendingPathComponent("moves.log").path))
        // An older archive, a junk file and an empty archive.
        try FileManager.default.copyItem(at: archived, to: sb.out.appendingPathComponent("moves.completed-20200101T000000Z.log"))
        try Data().write(to: sb.out.appendingPathComponent("moves.completed-20190101T000000Z.log"))
        try Data("x".utf8).write(to: sb.out.appendingPathComponent("moves.completed-junk.log"))
        let runs = Workflow.archivedRuns(in: sb.out)
        #expect(runs.count == 2)
        #expect(runs[0].logURL.lastPathComponent == archived.lastPathComponent)
        #expect(runs[0].moves == 2)
        #expect(runs[0].sourceFolder == sb.source.resolvingSymlinksInPath().path)
        #expect(Workflow.archivedRuns(in: sb.out, limit: 1).count == 1)

        let prepared = try Workflow.prepareUndo(logURL: runs[0].logURL, outDir: sb.out)
        let result = try Workflow.executeUndo(prepared)
        #expect(result.restored == 2)
        #expect(result.renamedLog?.lastPathComponent.hasPrefix("moves.undone-") == true)
        #expect(FileManager.default.fileExists(atPath: sb.source.appendingPathComponent("a.pdf").path))
        #expect(Workflow.archivedRuns(in: sb.out).count == 1)
    }

    @Test func undoReportsAFileTheUserDeletedAsNotFoundAndRestoresTheRest() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "one"); try sb.file("b.zip", "two")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        let plan = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false).entries
        _ = try Workflow.executeApply(try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: sb.out, resume: false))
        let gone = try #require(plan.first { $0.source.hasSuffix("a.pdf") })
        try FileManager.default.removeItem(atPath: gone.destination)
        let result = try Workflow.executeUndo(try Workflow.prepareUndo(logURL: nil, outDir: sb.out))
        #expect(result.restored == 1)
        #expect(result.skipped.count == 1 && result.skipped[0].kind == .destinationMissing && !result.skipped[0].isConflict)
        #expect(!FileManager.default.fileExists(atPath: sb.source.appendingPathComponent("a.pdf").path))
        #expect(FileManager.default.fileExists(atPath: sb.source.appendingPathComponent("b.zip").path))
    }
}

@Suite struct OpenRunInfoTests {
    @Test func tellsFinishedFromInterruptedWithoutLookingAtTheChosenFolders() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "one"); try sb.file("b.zip", "two")
        #expect(Workflow.openRunInfo(in: sb.out) == nil)
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        _ = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)
        final class Flag: @unchecked Sendable { var on = false }
        let flag = Flag()
        let prepared = try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: sb.out, resume: false)
        _ = try Workflow.executeApply(prepared, control: RunControl(isCancelled: { flag.on }, progress: { _, _ in flag.on = true }))
        let partial = try #require(Workflow.openRunInfo(in: sb.out))
        #expect(partial.logged == 1 && partial.planned == 2 && !partial.isComplete && partial.rootMode == false)
        let resumed = try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: sb.out, resume: true)
        _ = try Workflow.executeApply(resumed)
        let done = try #require(Workflow.openRunInfo(in: sb.out))
        #expect(done.isComplete && done.logged == 2)
    }
}

@Suite struct KeepInPlaceTests {
    @Test func aRowKeptInPlaceIsSkippedAndNothingIsMovedForIt() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "one"); try sb.file("b.zip", "two")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        var rows = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false).entries
        let i = try #require(rows.firstIndex { $0.source.hasSuffix("a.pdf") })
        rows[i] = PlanEdit.keepInPlace(rows[i])
        #expect(rows[i].rule == .skipped && rows[i].destination.isEmpty && rows[i].reasons == [.skipped(.keptByUser)] && rows[i].needsAttention)
        try PlanEdit.save(rows, outDir: sb.out)
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent(Workflow.manifestName))
        #expect(validator.problems(for: rows).isEmpty)
        let result = try Workflow.executeApply(try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: sb.out, resume: false))
        #expect(result.moved == 1)
        #expect(FileManager.default.fileExists(atPath: sb.source.appendingPathComponent("a.pdf").path))
        #expect(!FileManager.default.fileExists(atPath: sb.source.appendingPathComponent("b.zip").path))
    }
}
