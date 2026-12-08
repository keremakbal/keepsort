import Foundation
import Testing
@testable import KeepsortCore

/// The app checks the plan with `PlanValidator`; with the work folder's moves.log it must agree with `apply --resume`.
/// In-place run of 12 files interrupted after 8 logged moves, in four shapes.
@Suite struct ResumePlanCheckTests {
    enum Shape: CaseIterable {
        case allRenamedTorn   // the hand test: 12 renamed, 8 logged, a torn 9th line
        case allRenamed       // A: 12 renamed, 8 logged
        case cleanStop        // B: 8 renamed and logged
        case cleanStopTorn    // C: B plus a torn last line
        var torn: Bool { self == .allRenamedTorn || self == .cleanStopTorn }
        var allRenamed: Bool { self == .allRenamedTorn || self == .allRenamed }
    }

    private func build(_ shape: Shape) throws -> (Sandbox, [PlanEntry], [PlanEntry]) {
        let sb = try Sandbox()
        for i in 1...12 { try sb.file(String(format: "f%02d.pdf", i), "content \(i)") }
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, root: true)
        let plan = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: true, root: true).entries
        let moving = plan.filter { $0.rule != .skipped }
        try #require(moving.count == 12)
        if shape.allRenamed {
            _ = try Workflow.executeApply(try sb.prepare())
            let lines = try String(contentsOf: sb.logURL, encoding: .utf8).components(separatedBy: "\n")
            try Data((lines[0...8].joined(separator: "\n") + "\n").utf8).write(to: sb.logURL) // header + 8 rows
        } else {
            #expect(throws: Boom.self) {
                try Workflow.runApply(try sb.prepare(), hooks: ApplyHooks(beforeMove: { if $0 == 8 { throw Boom() } }))
            }
        }
        if shape.torn {
            let r = moving[8]
            let line = MoveLog.line(MoveLogEntry(timestamp: "2026-01-01T00:00:00Z", source: r.source,
                                                 destination: r.destination, sha256: r.sha256, size: r.size))
            let h = try FileHandle(forWritingTo: sb.logURL)
            try h.seekToEnd(); try h.write(contentsOf: Data(line.prefix(line.count / 2).utf8)); try h.close()
        }
        #expect(try sb.logEntries().count == 8)
        #expect(moving.filter { exists($0.destination) }.count == (shape.allRenamed ? 12 : 8))
        return (sb, plan, moving)
    }

    @Test(arguments: Shape.allCases)
    func appPlanCheckWithTheLogMatchesResume(_ shape: Shape) throws {
        let (sb, plan, _) = try build(shape); defer { sb.cleanup() }
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent(Workflow.manifestName))
        let app = validator.result(for: plan, logURL: sb.logURL)
        #expect(app.problems.isEmpty, "\(app.problems.map(\.text))")
        #expect(validator.problems(for: plan, logURL: sb.logURL).isEmpty)

        let cli = try sb.prepare(resume: true)
        #expect(cli.truncatedTail == shape.torn)
        #expect(cli.alreadyDone == 8)
        #expect(cli.recoveredCount == (shape.allRenamed ? 4 : 0))
        #expect(cli.moveCount == (shape.allRenamed ? 0 : 4))
        #expect(app.alreadyDone == cli.alreadyDone)
        #expect(app.recovered.count == cli.recoveredCount)
        #expect(app.pending.count == cli.moveCount)
    }

    @Test func withoutTheLogMovedRowsAreStillProblems() throws {
        let (sb, plan, moving) = try build(.cleanStop); defer { sb.cleanup() }
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent(Workflow.manifestName))
        let rows = Set(validator.problems(for: plan).compactMap(\.source))
        #expect(rows == Set(moving.prefix(8).map(\.source)))
    }

    @Test func aReallyMissingSourceIsAProblemWithAndWithoutALog() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        for i in 1...4 { try sb.file("f\(i).pdf", "content \(i)") }
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, root: true)
        let plan = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: true, root: true).entries
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent(Workflow.manifestName))
        let gone = try #require(plan.last { $0.rule != .skipped })
        func missing(_ problems: [PlanProblem]) -> Bool { problems.contains { $0.source == gone.source && $0.code == .sourceMissing } }
        func moveAway() throws { // out of the source by hand, inside the sandbox: neither at its source nor at its destination
            try FileManager.default.moveItem(atPath: gone.source, toPath: sb.root.appendingPathComponent("elsewhere-\(UUID().uuidString)").path)
        }
        func putBack() throws {
            let away = try FileManager.default.contentsOfDirectory(atPath: sb.root.path).first { $0.hasPrefix("elsewhere-") }!
            try FileManager.default.moveItem(atPath: sb.root.appendingPathComponent(away).path, toPath: gone.source)
        }

        try moveAway()
        #expect(missing(validator.problems(for: plan)))
        #expect(missing(validator.problems(for: plan, logURL: sb.logURL))) // no log yet
        try putBack()

        // One move logged, then the last row's source disappears: still a problem with the log.
        let calls = CallCounter()
        let stopped = try Workflow.executeApply(try sb.prepare(), control: RunControl(isCancelled: { calls.next() > 1 }))
        #expect(stopped.cancelled && stopped.moved == 1)
        try moveAway()
        #expect(missing(validator.problems(for: plan, logURL: sb.logURL)))
        #expect(validator.problems(for: plan, logURL: sb.logURL).allSatisfy { $0.source == gone.source })
    }
}
