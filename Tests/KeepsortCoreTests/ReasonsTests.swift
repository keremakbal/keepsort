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
