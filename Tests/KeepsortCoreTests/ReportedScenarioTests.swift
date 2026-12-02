import Foundation
import Testing
@testable import KeepsortCore

@Suite struct ReportedScenarioTests {
    /// Root mode on a mixed folder with an existing category folder holding a different c.zip.
    @Test func rootModeScenarioPlansWithoutProblems() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        for (n, c) in [("a", "a"), ("b.pdf", "b"), ("c.zip", "new zip"), ("d.png", "d"), ("x.pkg", "x"), ("e.txt", "e"),
                       ("e copy.txt", "e"), ("id_rsa", "k"), (".hidden", "h"), ("partial.crdownload", "p"),
                       ("Tool.app/bin", "t"), ("proj/f.txt", "f"), ("zip/c.zip", "old zip")] { try sb.file(n, c) }
        for r in RootMode.reservedNames.sorted() { try FileManager.default.createDirectory(at: sb.source.appendingPathComponent(r), withIntermediateDirectories: true) }
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false, root: true)
        let plan = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: false, root: true).entries
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent("manifest.csv"))
        let problems = validator.problems(for: plan)
        #expect(problems.isEmpty, "\(problems.map(\.message))")
        let clash = try #require(plan.first { $0.source.hasSuffix("/c.zip") })
        #expect(clash.destination.hasSuffix("/zip/c (1).zip"))
        #expect(clash.note.contains("renamed"))
    }

    /// A top-level folder is never a duplicate: folders have no content hash and move whole to other/.
    @Test func foldersNeverGoToDuplicates() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try FileManager.default.createDirectory(at: sb.source.appendingPathComponent("zip"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sb.source.appendingPathComponent("empty"), withIntermediateDirectories: true)
        try sb.file("zip/c.zip", "same"); try sb.file("c.zip", "same")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        let plan = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false).entries
        for name in ["zip", "empty"] {
            let row = try #require(plan.first { $0.source.hasSuffix("/" + name) })
            #expect(row.rule == .folder && row.destination.hasSuffix("/other/" + name), "\(row.destination)")
        }
    }
}
