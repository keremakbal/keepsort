import Foundation
import Testing
@testable import KeepsortCore

@Suite struct SessionStateTests {
    @Test func statesFollowTheWorkFolder() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        func state(root: Bool = false, dest: URL? = nil) -> SessionState {
            Workflow.inspectSession(workFolder: sb.out, source: sb.source, destination: dest ?? sb.dest, root: root)
        }
        #expect(state() == .fresh)
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        #expect(state() == .scanned)
        let plan = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)
        #expect(state() == .planned(rows: plan.entries.count))
        let moving = plan.entries.filter { $0.rule != .skipped }.count
        let flag = CallCounter()
        _ = try Workflow.executeApply(try sb.prepare(), control: RunControl(isCancelled: { flag.next() > 2 }))
        #expect(state() == .applied(logged: 2, planned: moving))
    }

    @Test func differentDestinationSourceOrModeIsUnrelated() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let other = sb.root.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        func isUnrelated(_ s: SessionState) -> Bool { if case .unrelated = s { return true } else { return false } }
        #expect(isUnrelated(Workflow.inspectSession(workFolder: sb.out, source: sb.source, destination: other, root: false)))
        #expect(isUnrelated(Workflow.inspectSession(workFolder: sb.out, source: other, destination: sb.dest, root: false)))
        #expect(isUnrelated(Workflow.inspectSession(workFolder: sb.out, source: sb.source, destination: sb.source, root: true)))
    }

    @Test func rootModeRunMatchesOnlyInRootMode() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false, root: true)
        _ = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: false, root: true)
        #expect(Workflow.inspectSession(workFolder: sb.out, source: sb.source, destination: sb.source, root: true) == .planned(rows: 1))
        if case .unrelated = Workflow.inspectSession(workFolder: sb.out, source: sb.source, destination: sb.dest, root: false) {} else {
            Issue.record("a root-mode run must not match a normal setup")
        }
    }
}

final class CallCounter: @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
}

@Suite struct PlanEditTests {
    private func setup() throws -> (Sandbox, [PlanEntry], PlanValidator) {
        let sb = try Sandbox()
        try sb.standardTree()
        let plan = try sb.runPlan().entries
        return (sb, plan, try PlanValidator(manifestURL: sb.out.appendingPathComponent("manifest.csv")))
    }

    @Test func untouchedPlanIsValidAndEditedRowIsToo() throws {
        let (sb, plan, validator) = try setup(); defer { sb.cleanup() }
        #expect(validator.problems(for: plan).isEmpty)
        var rows = plan
        let i = try #require(rows.firstIndex { $0.rule == .byExtension })
        rows[i].destination = try PlanEdit.destination(for: rows[i], destinationRoot: sb.dest, folder: "other", subfolder: "Taxes")
        #expect(rows[i].destination.hasSuffix("/other/Taxes/" + URL(fileURLWithPath: plan[i].destination).lastPathComponent))
        #expect(validator.problems(for: rows).isEmpty)
    }

    @Test func sameChecksAsApply() throws {
        let (sb, plan, validator) = try setup(); defer { sb.cleanup() }
        var rows = plan
        let moving = rows.indices.filter { rows[$0].rule != .skipped }
        // duplicate destination
        rows[moving[1]].destination = rows[moving[0]].destination
        #expect(validator.problems(for: rows).contains { $0.message.contains("duplicate destination") })
        // destination inside the source
        rows = plan
        rows[moving[0]].destination = sb.source.appendingPathComponent("doc/x.pdf").path
        #expect(validator.problems(for: rows).contains { $0.source == rows[moving[0]].source && $0.message.contains("inside the source") })
        // existing file at the destination
        rows = plan
        try sb.file("taken.pdf", in: sb.dest)
        rows[moving[0]].destination = sb.dest.appendingPathComponent("taken.pdf").path
        #expect(validator.problems(for: rows).contains { $0.message.contains("destination exists") })
        // different volume
        #expect(validator.problems(for: plan, deviceOf: { $0.path.hasPrefix(sb.dest.path) ? 9 : 1 }).contains { $0.message.contains("different volume") })
    }

    @Test func secretsStayInSecretsAndNamesAreChecked() throws {
        let (sb, plan, _) = try setup(); defer { sb.cleanup() }
        let secret = try #require(plan.first { $0.rule == .credential })
        #expect(PlanEdit.folderChoices(for: secret) == ["_secrets"])
        #expect(throws: KeepsortError.self) { try PlanEdit.destination(for: secret, destinationRoot: sb.dest, folder: "doc", subfolder: nil) }
        for bad in ["", "..", "a/b", ".hidden", " x", "doc", "_secrets"] { #expect(PlanEdit.subfolderProblem(bad) != nil, "\(bad)") }
        #expect(PlanEdit.subfolderProblem("Taxes 2024") == nil)
    }

    @Test func rootModeRejectsSubfolders() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false, root: true)
        let plan = try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: false, root: true).entries
        let validator = try PlanValidator(manifestURL: sb.out.appendingPathComponent("manifest.csv"))
        #expect(validator.problems(for: plan).isEmpty)
        var rows = plan
        rows[0].destination = try PlanEdit.destination(for: rows[0], destinationRoot: sb.source, folder: "doc", subfolder: "Taxes")
        #expect(validator.problems(for: rows).contains { $0.message.contains("reserved category folder") })
    }

    @Test func savedPlanRoundTripsAndApplies() throws {
        let (sb, plan, _) = try setup(); defer { sb.cleanup() }
        var rows = plan
        let i = try #require(rows.firstIndex { $0.rule == .byExtension })
        rows[i].destination = try PlanEdit.destination(for: rows[i], destinationRoot: sb.dest, folder: "other", subfolder: nil)
        try PlanEdit.save(rows, outDir: sb.out)
        _ = try Workflow.executeApply(try sb.prepare())
        #expect(exists(rows[i].destination))
    }
}
