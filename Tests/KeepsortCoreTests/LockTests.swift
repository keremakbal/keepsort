import Foundation
import Testing
@testable import KeepsortCore

private let message = "A run is already open in this work folder"

@Suite struct LockTests {
    @Test func secondHolderFailsWithTheMessage() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try FileManager.default.createDirectory(at: sb.out, withIntermediateDirectories: true)
        let first = try #require(try WorkFolderLock.acquire(in: sb.out))
        defer { first.release() }
        #expect(throws: KeepsortError.runAlreadyOpen) { try WorkFolderLock.acquire(in: sb.out) }
        #expect(KeepsortError.runAlreadyOpen.errorDescription == message)
    }

    @Test func applyUndoAndVerifyAreBlockedWhileHeld() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        let held = try #require(try WorkFolderLock.acquire(in: sb.out))
        let before = try TreeSnapshot(of: sb.source)
        #expect(throws: KeepsortError.runAlreadyOpen) { try sb.prepare() }
        #expect(throws: KeepsortError.runAlreadyOpen) { try sb.prepare(resume: true) }
        #expect(throws: KeepsortError.runAlreadyOpen) { try sb.prepareUndo() }
        #expect(throws: KeepsortError.runAlreadyOpen) { try Workflow.verify(manifestURL: nil, logURL: nil, outDir: sb.out) }
        #expect(try TreeSnapshot(of: sb.source) == before)
        #expect(!exists(sb.logURL.path))
        held.release()
        #expect(throws: Never.self) { _ = try sb.prepare() } // free again
    }

    @Test func lockIsFreeAfterTheFirstHolderFinishes() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try FileManager.default.createDirectory(at: sb.out, withIntermediateDirectories: true)
        let a = try #require(try WorkFolderLock.acquire(in: sb.out))
        a.release()
        a.release() // idempotent
        let b = try #require(try WorkFolderLock.acquire(in: sb.out))
        b.release()

        // a full apply releases the lock when it finishes, so undo can take it
        try sb.standardTree()
        _ = try sb.runPlan()
        _ = try Workflow.executeApply(try sb.prepare())
        let undo = try sb.prepareUndo()
        _ = try Workflow.executeUndo(undo)
        #expect(throws: Never.self) { try WorkFolderLock.acquire(in: sb.out)?.release() }
    }

    @Test func failedValidationAndFailedRunReleaseTheLock() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan()
        try sb.file("tool.dmg", "changed after the scan with a different size")
        #expect(throws: KeepsortError.self) { try sb.prepare() }
        #expect(throws: Never.self) { try WorkFolderLock.acquire(in: sb.out)?.release() }

        let sb2 = try Sandbox(); defer { sb2.cleanup() }
        try sb2.standardTree()
        _ = try sb2.runPlan()
        let prepared = try sb2.prepare()
        #expect(throws: Boom.self) {
            try Workflow.runApply(prepared, hooks: ApplyHooks(beforeMove: { _ in throw Boom() }))
        }
        #expect(throws: Never.self) { try WorkFolderLock.acquire(in: sb2.out)?.release() }
    }

    @Test func differentWorkFoldersDoNotBlockEachOther() throws {
        let a = try Sandbox(), b = try Sandbox()
        defer { a.cleanup(); b.cleanup() }
        try a.standardTree(); try b.standardTree()
        _ = try a.runPlan(); _ = try b.runPlan()
        let pa = try a.prepare()
        let pb = try b.prepare() // both held at the same time
        _ = try Workflow.executeApply(pa)
        _ = try Workflow.executeApply(pb)
        let ua = try a.prepareUndo()
        let ub = try b.prepareUndo()
        #expect(try Workflow.executeUndo(ua).restored > 0)
        #expect(try Workflow.executeUndo(ub).restored > 0)
    }

    @Test func readOnlyCommandsRunWhileHeldButForceDoesNot() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        try FileManager.default.createDirectory(at: sb.out, withIntermediateDirectories: true)
        let held = try #require(try WorkFolderLock.acquire(in: sb.out))
        defer { held.release() }

        // fresh inventory and plan still work
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        _ = try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)

        // --force would overwrite existing outputs: blocked, files untouched
        let manifest = sb.out.appendingPathComponent("manifest.csv"), plan = sb.out.appendingPathComponent("plan.csv")
        try Data("edited".utf8).write(to: plan)
        let manifestBefore = try Data(contentsOf: manifest)
        #expect(throws: KeepsortError.runAlreadyOpen) { try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true) }
        #expect(throws: KeepsortError.runAlreadyOpen) { try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: true) }
        #expect(try Data(contentsOf: manifest) == manifestBefore)
        #expect(try String(contentsOf: plan, encoding: .utf8) == "edited")
    }

    @Test func forceWorksWhenNoOneHoldsTheLock() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.standardTree()
        _ = try sb.runPlan(replace: false)
        #expect(throws: Never.self) { _ = try sb.runPlan(replace: true) }
    }

    @Test func missingWorkFolderIsNotLockedAndKeepsTheNaturalError() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        #expect(try WorkFolderLock.acquire(in: sb.out) == nil)
        #expect(throws: KeepsortError.planMissing(sb.out.appendingPathComponent("plan.csv").path)) { try sb.prepare() }
        #expect(!exists(sb.out.path)) // nothing was created
    }

    @Test func lockDiesWithTheProcess() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try FileManager.default.createDirectory(at: sb.out, withIntermediateDirectories: true)
        let perl = Process()
        perl.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        perl.arguments = ["-e", "use Fcntl qw(:flock); open(my $f, '>>', $ARGV[0].'/.lock') or die; flock($f, LOCK_EX|LOCK_NB) or die; $|=1; print \"ready\\n\"; sleep 60;", sb.out.path]
        let pipe = Pipe()
        perl.standardOutput = pipe
        try perl.run()
        defer { if perl.isRunning { perl.terminate() } }
        let line = pipe.fileHandleForReading.availableData
        #expect(String(decoding: line, as: UTF8.self).hasPrefix("ready"))

        #expect(throws: KeepsortError.runAlreadyOpen) { try WorkFolderLock.acquire(in: sb.out) }
        kill(perl.processIdentifier, SIGKILL) // crash, no cleanup
        perl.waitUntilExit()
        #expect(throws: Never.self) { try WorkFolderLock.acquire(in: sb.out)?.release() }
    }
}
