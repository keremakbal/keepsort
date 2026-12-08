import Foundation
import Testing
@testable import KeepsortCore

/// The two crash windows apply and resume handle: a rename that happened but was not logged,
/// and a log line torn by a crash mid-write. Each run ends with verify and a full undo.
@Suite struct CrashWindowTests {
    /// Applies rows 0..<k normally and stops before row k. Returns the moving rows, k and the source snapshot taken first.
    private func applyFirstRows(_ sb: Sandbox) throws -> (plan: [PlanEntry], k: Int, before: TreeSnapshot) {
        try sb.standardTree()
        let plan = try sb.runPlan().entries.filter { $0.rule != .skipped }
        // Row k must be a file: recovery hashes files, so the hand-moved row is checked by content.
        // Neither the first nor the last row, so rows are done before it and pending after it.
        let k = try #require(plan.indices.dropFirst().dropLast().first { i in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: plan[i].source, isDirectory: &isDir) && !isDir.boolValue
        })
        let before = try TreeSnapshot(of: sb.source)
        #expect(throws: Boom.self) {
            try Workflow.runApply(try sb.prepare(), hooks: ApplyHooks(beforeMove: { if $0 == k { throw Boom() } }))
        }
        #expect(try sb.logEntries().map(\.source) == plan.prefix(k).map(\.source))
        return (plan, k, before)
    }

    /// Performs row `r`'s rename the way apply would, without touching moves.log.
    private func renameByHand(_ r: PlanEntry) throws {
        let dst = URL(fileURLWithPath: r.destination)
        try Mover.ensureParent(of: dst)
        try Mover.moveNoOverwrite(from: URL(fileURLWithPath: r.source), to: dst)
    }

    private func appendRaw(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    /// Every row done and logged exactly once, the log valid line by line, verify clean, undo restores the source.
    private func expectFinishedVerifiedAndUndoable(_ sb: Sandbox, plan: [PlanEntry], before: TreeSnapshot) throws {
        #expect(plan.allSatisfy { exists($0.destination) && !exists($0.source) })
        for r in plan {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: r.destination, isDirectory: &isDir), !isDir.boolValue else { continue }
            #expect(try Hashing.sha256Hex(of: URL(fileURLWithPath: r.destination)) == r.sha256, "\(r.destination)")
        }

        let raw = try String(contentsOf: sb.logURL, encoding: .utf8)
        #expect(raw.hasSuffix("\n"))
        #expect(raw.split(separator: "\n", omittingEmptySubsequences: false).count == plan.count + 2) // header + rows + final ""
        let read = try MoveLog.read(sb.logURL)
        #expect(!read.truncatedTail)
        #expect(read.entries.count == plan.count)
        #expect(Set(read.entries.map(\.source)) == Set(plan.map(\.source)))
        for r in plan {
            #expect(read.entries.filter { $0.source == r.source }.count == 1, "\(r.source)")
            #expect(read.entries.first { $0.source == r.source }?.destination == r.destination)
        }

        let v = try Workflow.verify(manifestURL: nil, logURL: nil, outDir: sb.out)
        #expect(v.problems.isEmpty && !v.failed && v.reconciles)
        #expect(v.missing == 0 && v.mismatches == 0)
        #expect(v.loggedMoves == plan.count)

        let undone = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(undone.restored == plan.count)
        #expect(undone.skipped.isEmpty)
        #expect(undone.renamedLog != nil)
        #expect(try TreeSnapshot(of: sb.source) == before)
    }

    @Test func renameDoneButNotLoggedIsRecoveredOnResume() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let (plan, k, before) = try applyFirstRows(sb)
        let hand = plan[k]
        let handBytes = try Data(contentsOf: URL(fileURLWithPath: hand.source))
        try renameByHand(hand)
        #expect(try sb.logEntries().count == k)

        let resumed = try sb.prepare(resume: true)
        #expect(resumed.alreadyDone == k)
        #expect(resumed.recoveredCount == 1)
        #expect(!resumed.truncatedTail)
        #expect(resumed.moveCount == plan.count - k - 1)
        #expect(!resumed.rows.contains { $0.source == hand.source })
        let result = try Workflow.executeApply(resumed)
        #expect(result.recovered == 1 && result.moved == plan.count - k - 1 && !result.cancelled)
        #expect(try Data(contentsOf: URL(fileURLWithPath: hand.destination)) == handBytes) // not overwritten

        try expectFinishedVerifiedAndUndoable(sb, plan: plan, before: before)
    }

    @Test func tornLastLogLineIsCutOnResume() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let (plan, k, before) = try applyFirstRows(sb)
        let logged = try Data(contentsOf: sb.logURL)
        // A real prefix of the next row's line, cut mid-path, no newline.
        let next = plan[k]
        let line = MoveLog.line(MoveLogEntry(timestamp: "2026-01-01T00:00:00Z", source: next.source,
                                             destination: next.destination, sha256: next.sha256, size: next.size))
        let torn = String(line.prefix(line.count / 2))
        try #require(!torn.isEmpty && !torn.contains("\n"))
        try appendRaw(torn, to: sb.logURL)

        // Reported by the log reader and by undo; rows before it are kept.
        let read = try MoveLog.read(sb.logURL)
        #expect(read.truncatedTail && read.entries.count == k)
        #expect(try sb.prepareUndo().truncatedTail)

        let tornLog = try Data(contentsOf: sb.logURL)
        let resumed = try sb.prepare(resume: true)
        #expect(resumed.truncatedTail) // reported on resume
        #expect(try Data(contentsOf: sb.logURL) == tornLog) // prepare only reports; the cut happens on execute
        #expect(resumed.alreadyDone == k)
        #expect(resumed.recoveredCount == 0)
        #expect(resumed.moveCount == plan.count - k)
        _ = try Workflow.executeApply(resumed)

        let raw = try Data(contentsOf: sb.logURL)
        #expect(raw.prefix(logged.count) == logged) // logged rows untouched
        #expect(!String(decoding: raw, as: UTF8.self).contains(torn + "\n"))
        #expect(String(decoding: raw, as: UTF8.self).components(separatedBy: torn).count == 1)
        do {
            let again = try sb.prepare(resume: true) // the cut line is not reported again
            #expect(!again.truncatedTail && !again.hasWork)
        }

        try expectFinishedVerifiedAndUndoable(sb, plan: plan, before: before)
    }

    @Test func tornLastLogLineForARenameThatHappenedIsRecovered() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let (plan, k, before) = try applyFirstRows(sb)
        let hand = plan[k]
        try renameByHand(hand)
        let line = MoveLog.line(MoveLogEntry(timestamp: "2026-01-01T00:00:00Z", source: hand.source,
                                             destination: hand.destination, sha256: hand.sha256, size: hand.size))
        let torn = String(line.dropLast(5))
        try appendRaw(torn, to: sb.logURL)
        #expect(try MoveLog.read(sb.logURL).truncatedTail)

        let resumed = try sb.prepare(resume: true)
        #expect(resumed.truncatedTail)
        #expect(resumed.alreadyDone == k)
        #expect(resumed.recoveredCount == 1)
        #expect(resumed.moveCount == plan.count - k - 1)
        _ = try Workflow.executeApply(resumed)
        #expect(String(decoding: try Data(contentsOf: sb.logURL), as: UTF8.self).components(separatedBy: torn).count == 1)

        try expectFinishedVerifiedAndUndoable(sb, plan: plan, before: before)
    }
}
