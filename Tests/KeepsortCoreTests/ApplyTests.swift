import Foundation
import Testing
@testable import KeepsortCore

private struct Boom: Error {}

private extension Sandbox {
    var planURL: URL { out.appendingPathComponent("plan.csv") }
    var logURL: URL { out.appendingPathComponent("moves.log") }

    func standardTree() throws {
        try file("a.pdf", "same-pdf")
        try file("b.pdf", "same-pdf")
        try file("id.pem", "fake-key")
        try file("tool.dmg", "dmg")
        try file("note", "plain")
        try file("proj/x.txt", "xx")
        try file("proj/sub/y.jpg", "yy")
        try FileManager.default.createSymbolicLink(at: source.appendingPathComponent("lnk"),
                                                   withDestinationURL: source.appendingPathComponent("a.pdf"))
    }

    func prepare(resume: Bool = false, deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)) throws -> PreparedApply {
        try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: out, resume: resume, deviceOf: deviceOf)
    }

    func prepareUndo() throws -> PreparedUndo { try Workflow.prepareUndo(logURL: nil, outDir: out) }

    func rewritePlan(_ edit: (inout [PlanEntry]) -> Void) throws {
        var entries = try PlanFile.decode(String(contentsOf: planURL, encoding: .utf8))
        edit(&entries)
        try PlanFile.encode(entries).write(to: planURL, atomically: true, encoding: .utf8)
    }

    func logEntries() throws -> [MoveLogEntry] { try MoveLog.read(logURL).entries }
}

private func problems(_ body: () throws -> Void) -> [String] {
    do { try body(); return [] } catch KeepsortError.validationFailed(let p) { return p } catch { return ["unexpected: \(error)"] }
}

private func exists(_ path: String) -> Bool { PathUtil.exists(URL(fileURLWithPath: path)) }

@Suite struct ApplyTests {
    @Test func fullApplyMovesEverythingAndLogsEveryMove() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries
        let moving = plan.filter { $0.rule != .skipped }
        let prepared = try sb.prepare()
        #expect(prepared.moveCount == moving.count)
        #expect(prepared.summaryLines().count <= 10)
        let result = try Workflow.executeApply(prepared)
        #expect(result.moved == moving.count)

        for r in moving {
            #expect(exists(r.destination), "\(r.destination)")
            #expect(!exists(r.source), "\(r.source)")
        }
        #expect(exists(sb.source.appendingPathComponent("lnk").path)) // skipped symlink untouched
        let log = try sb.logEntries()
        #expect(log.map(\.source) == moving.map(\.source))
        #expect(log.map(\.destination) == moving.map(\.destination))
        #expect(log.map(\.sha256) == moving.map(\.sha256))
        #expect(log.map(\.size) == moving.map(\.size))
        #expect(try String(contentsOf: sb.logURL, encoding: .utf8).hasPrefix("timestamp,source,destination,sha256,size\n"))

        let perms = try FileManager.default.attributesOfItem(atPath: sb.dest.appendingPathComponent("_secrets").path)[.posixPermissions] as? NSNumber
        #expect(perms?.intValue == 0o700)
    }

    @Test func existingLogBlocksStartAndIsNotModified() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        let logBefore = try Data(contentsOf: sb.logURL)
        #expect(throws: KeepsortError.logExists(sb.logURL.path)) { try sb.prepare() }
        #expect(try Data(contentsOf: sb.logURL) == logBefore)
    }

    @Test func resumeAfterInjectedFailureAtMoveK() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries.filter { $0.rule != .skipped }
        let prepared = try sb.prepare()
        let k = 2
        #expect(throws: Boom.self) {
            try Workflow.runApply(prepared, hooks: ApplyHooks(beforeMove: { if $0 == k { throw Boom() } }))
        }
        #expect(try sb.logEntries().count == k)
        #expect(plan.filter { exists($0.destination) }.count == k)

        #expect(throws: KeepsortError.logExists(sb.logURL.path)) { try sb.prepare() }

        let resumed = try sb.prepare(resume: true)
        #expect(resumed.alreadyDone == k)
        #expect(resumed.moveCount == plan.count - k)
        _ = try Workflow.executeApply(resumed)
        let log = try sb.logEntries()
        #expect(log.map(\.source) == plan.map(\.source))
        #expect(plan.allSatisfy { exists($0.destination) && !exists($0.source) })
    }

    @Test func resumeRecoversMoveThatWasNotLogged() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries.filter { $0.rule != .skipped }
        let prepared = try sb.prepare()
        #expect(throws: Boom.self) {
            try Workflow.runApply(prepared, hooks: ApplyHooks(afterMoveBeforeLog: { if $0 == 1 { throw Boom() } }))
        }
        #expect(try sb.logEntries().count == 1)
        #expect(plan.filter { exists($0.destination) }.count == 2) // moved but unlogged

        let resumed = try sb.prepare(resume: true)
        #expect(resumed.alreadyDone == 1)
        #expect(resumed.summaryLines().contains { $0.contains("recovered (moved but unlogged): 1") })
        _ = try Workflow.executeApply(resumed)
        #expect(try sb.logEntries().map(\.source) == plan.map(\.source))
    }

    @Test func partialLastLogLineIsIgnoredAndRepairedOnResume() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries.filter { $0.rule != .skipped }
        #expect(throws: Boom.self) {
            try Workflow.runApply(try sb.prepare(), hooks: ApplyHooks(beforeMove: { if $0 == 2 { throw Boom() } }))
        }
        let handle = try FileHandle(forWritingTo: sb.logURL)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("2026-01-01T00:00:00Z,/half".utf8)); try handle.close()
        let read = try MoveLog.read(sb.logURL)
        #expect(read.truncatedTail && read.entries.count == 2)

        _ = try Workflow.executeApply(try sb.prepare(resume: true))
        let final = try MoveLog.read(sb.logURL)
        #expect(!final.truncatedTail)
        #expect(final.entries.map(\.source) == plan.map(\.source))
    }

    @Test func refusesWhenDestinationExistsAndMovesNothing() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let plan = try sb.runPlan().entries
        let target = plan.first { $0.source.hasSuffix("/tool.dmg") }!
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: target.destination).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("squatter".utf8).write(to: URL(fileURLWithPath: target.destination))
        let before = try TreeSnapshot(of: sb.source)
        let p = problems { _ = try sb.prepare() }
        #expect(p.contains { $0.contains("destination exists") })
        #expect(try TreeSnapshot(of: sb.source) == before)
        #expect(!exists(sb.logURL.path))
        #expect(try String(contentsOfFile: target.destination, encoding: .utf8) == "squatter")
    }

    @Test func abortsWhenSourceChangedAfterManifest() throws {
        for change in ["size", "mtime", "folder", "removed"] {
            let sb = try Sandbox(); defer { sb.cleanup() }
            try sb.standardTree()
            _ = try sb.runPlan()
            switch change {
            case "size":
                let h = try FileHandle(forWritingTo: sb.source.appendingPathComponent("tool.dmg"))
                try h.seekToEnd(); try h.write(contentsOf: Data("more".utf8)); try h.close()
            case "mtime":
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -50_000)],
                                                      ofItemAtPath: sb.source.appendingPathComponent("note").path)
            case "folder":
                try sb.file("proj/new.txt", "late")
            default:
                try FileManager.default.removeItem(at: sb.source.appendingPathComponent("id.pem"))
            }
            let before = try TreeSnapshot(of: sb.source)
            let p = problems { _ = try sb.prepare() }
            #expect(!p.isEmpty, "\(change)")
            #expect(try TreeSnapshot(of: sb.source) == before, "\(change)")
            #expect(!exists(sb.logURL.path), "\(change)")
        }
    }

    @Test func abortsOnHandEditedPlanWithDuplicateDestinations() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        try sb.rewritePlan { $0[1].destination = $0[0].destination }
        let before = try TreeSnapshot(of: sb.source)
        #expect(problems { _ = try sb.prepare() }.contains { $0.contains("duplicate destination") })
        #expect(try TreeSnapshot(of: sb.source) == before)
        #expect(!exists(sb.logURL.path))
    }

    @Test func duplicateDestinationCheckIsCaseAndUnicodeInsensitive() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let doc = sb.dest.appendingPathComponent("doc").path
        try sb.rewritePlan {
            $0[0].destination = doc + "/caf\u{e9}.pdf"
            $0[1].destination = doc + "/CAFE\u{301}.PDF"
        }
        #expect(problems { _ = try sb.prepare() }.contains { $0.contains("duplicate destination") })
    }

    @Test func abortsOnRowsNotInManifestOrDestinationInsideSource() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        try sb.file("late-arrival.txt", "n")
        try sb.rewritePlan {
            $0.append(PlanEntry(source: sb.source.appendingPathComponent("late-arrival.txt").path,
                                destination: sb.dest.appendingPathComponent("other/late-arrival.txt").path,
                                rule: .other, size: 1, sha256: "x", note: ""))
            $0[0].destination = sb.source.appendingPathComponent("inside/a.pdf").path
        }
        let p = problems { _ = try sb.prepare() }
        #expect(p.contains { $0.contains("late-arrival.txt: not in the manifest") })
        #expect(p.contains { $0.contains("inside the source folder") })
    }

    @Test func crossVolumeIsCaughtAtValidation() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let before = try TreeSnapshot(of: sb.source)
        let p = problems { _ = try sb.prepare(deviceOf: { $0.path.hasPrefix(sb.dest.path) ? 2 : 1 }) }
        #expect(p.contains { $0.contains("different volume") })
        #expect(try TreeSnapshot(of: sb.source) == before)
    }
}

@Suite struct UndoTests {
    @Test func undoRestoresOriginalTreeAndIsIdempotent() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let before = try TreeSnapshot(of: sb.source)
        let moving = try sb.runPlan().entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        #expect(try TreeSnapshot(of: sb.source) != before)

        let prepared = try sb.prepareUndo()
        #expect(prepared.count == moving.count)
        let result = try Workflow.executeUndo(prepared)
        #expect(result.restored == moving.count && result.skipped.isEmpty)
        #expect(try TreeSnapshot(of: sb.source) == before)
        // only (empty) category folders remain in the destination
        let leftovers = try FileManager.default.subpathsOfDirectory(atPath: sb.dest.path).filter { rel in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: sb.dest.appendingPathComponent(rel).path, isDirectory: &isDir)
            return !isDir.boolValue
        }
        #expect(leftovers.isEmpty)

        // log was renamed, so a second undo has nothing to read
        #expect(throws: KeepsortError.logMissing(sb.logURL.path)) { try sb.prepareUndo() }
        #expect(try TreeSnapshot(of: sb.source) == before)
        let again = try Workflow.executeUndo(PreparedUndo(entries: prepared.entries, logURL: sb.logURL, truncatedTail: false))
        #expect(again.restored == 0 && again.skipped.count == moving.count && again.skipped.allSatisfy { !$0.isConflict })
        #expect(again.renamedLog == nil) // log no longer exists, nothing to rename
        #expect(try TreeSnapshot(of: sb.source) == before)
    }

    @Test func cleanUndoRenamesLogAndFreshApplyWorksWithoutResume() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let moving = try sb.runPlan().entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        let logBytes = try Data(contentsOf: sb.logURL)
        let result = try Workflow.executeUndo(try sb.prepareUndo())
        let renamed = try #require(result.renamedLog)
        #expect(!exists(sb.logURL.path))
        #expect(renamed.deletingLastPathComponent() == sb.out)
        #expect(renamed.lastPathComponent.hasPrefix("moves.undone-") && renamed.pathExtension == "log")
        #expect(try Data(contentsOf: renamed) == logBytes)

        let fresh = try sb.prepare() // no --resume needed
        #expect(fresh.alreadyDone == 0 && fresh.moveCount == moving.count)
        _ = try Workflow.executeApply(fresh)
        #expect(try sb.logEntries().count == moving.count) // new log holds each move once
        #expect(exists(renamed.path)) // the old log is kept
    }

    @Test func alreadyRestoredEntriesStillAllowRename() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let moving = try sb.runPlan().entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        // user put one file back by hand
        let manual = moving[0]
        try FileManager.default.moveItem(atPath: manual.destination, toPath: manual.source)
        let result = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(result.restored == moving.count - 1)
        #expect(result.skipped.count == 1 && !result.skipped[0].isConflict)
        #expect(result.renamedLog != nil)
        #expect(!exists(sb.logURL.path))
    }

    @Test func conflictKeepsLogAndReportsIt() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        try Data("intruder".utf8).write(to: sb.source.appendingPathComponent("note"))
        let logBytes = try Data(contentsOf: sb.logURL)
        let result = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(result.renamedLog == nil)
        #expect(result.skipped.contains { $0.isConflict })
        #expect(try Data(contentsOf: sb.logURL) == logBytes)
        // once the intruder is gone, a second undo finishes the job and renames the log
        try FileManager.default.removeItem(at: sb.source.appendingPathComponent("note"))
        let second = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(second.restored == 1)
        #expect(second.skipped.allSatisfy { !$0.isConflict } && second.renamedLog != nil)
    }

    @Test func partialLogTailKeepsLog() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        let h = try FileHandle(forWritingTo: sb.logURL)
        try h.seekToEnd(); try h.write(contentsOf: Data("2026-01-01T00:00:00Z,/half".utf8)); try h.close()
        let result = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(result.renamedLog == nil && exists(sb.logURL.path))
    }

    @Test func undoSkipsWhenSourceReappearedAndNeverOverwrites() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        let moving = try sb.runPlan().entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        let a = sb.source.appendingPathComponent("tool.dmg")
        try Data("intruder".utf8).write(to: a)
        let moved = moving.first { $0.source == a.path }!

        let result = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(result.restored == moving.count - 1)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].entry.source == a.path)
        #expect(result.skipped[0].reason == "source exists again")
        #expect(result.skipped[0].isConflict && result.renamedLog == nil)
        #expect(try String(contentsOf: a, encoding: .utf8) == "intruder")
        #expect(try String(contentsOfFile: moved.destination, encoding: .utf8) == "dmg")
    }
}

@Suite struct MoverTests {
    @Test func neverOverwritesFilesOrFolders() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let from = try sb.file("one.txt", "one")
        let to = try sb.file("two.txt", "two")
        #expect(throws: KeepsortError.self) { try Mover.moveNoOverwrite(from: from, to: to) }
        #expect(try String(contentsOf: from, encoding: .utf8) == "one")
        #expect(try String(contentsOf: to, encoding: .utf8) == "two")

        let d1 = sb.source.appendingPathComponent("d1"), d2 = sb.source.appendingPathComponent("d2")
        try FileManager.default.createDirectory(at: d1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: d2, withIntermediateDirectories: true)
        try sb.file("d2/keep.txt", "k")
        #expect(throws: KeepsortError.self) { try Mover.moveNoOverwrite(from: d1, to: d2) }
        #expect(PathUtil.exists(d1) && PathUtil.exists(d2.appendingPathComponent("keep.txt")))
    }

    @Test func confirmationRequiresExactCount() {
        #expect(Confirmation.matches("12", expected: 12))
        #expect(Confirmation.matches(" 12\n", expected: 12))
        #expect(!Confirmation.matches("y", expected: 12))
        #expect(!Confirmation.matches("120", expected: 12))
        #expect(!Confirmation.matches(nil, expected: 12))
    }

    @Test func planFileRoundTrips() throws {
        let entries = [PlanEntry(source: "/s/a,b.pdf", destination: "/d/doc/a,b.pdf", rule: .byExtension, size: 3, sha256: "ab", note: "n\"q"),
                       PlanEntry(source: "/s/l", destination: "", rule: .skipped, size: nil, sha256: "", note: "skipped")]
        #expect(try PlanFile.decode(PlanFile.encode(entries)) == entries)
    }
}
