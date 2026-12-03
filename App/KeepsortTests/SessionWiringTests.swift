import KeepsortCore
import XCTest
@testable import Keepsort

@MainActor
final class SessionWiringTests: XCTestCase {
    private var root: URL!
    private var suite: String!

    override func setUp() async throws {
        suite = "keepsort-tests-\(UUID().uuidString)"
        BookmarkStore.defaults = UserDefaults(suiteName: suite)!
        root = FileManager.default.temporaryDirectory.appendingPathComponent("keepsort-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        BookmarkStore.defaults = .standard
        try? FileManager.default.removeItem(at: root)
    }

    private func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testPickingTheWorkFolderSetsOnlyTheWorkFolder() throws {
        let src = try folder("src"), work = try folder("work")
        let session = SessionModel()
        session.choose(src, for: .source)
        session.folderPicker = { _ in work }
        session.pickFolder(for: .work)
        XCTAssertEqual(session.workFolder?.standardizedFileURL.path, work.standardizedFileURL.path)
        XCTAssertEqual(session.source?.standardizedFileURL.path, src.standardizedFileURL.path)
        XCTAssertNil(session.destination)
        XCTAssertEqual(session.effectiveWorkFolder.standardizedFileURL.path, work.standardizedFileURL.path)
        XCTAssertNil(session.pickError)
    }

    func testPickingTheSourceDoesNotTouchTheWorkFolder() throws {
        let src = try folder("src")
        let session = SessionModel()
        session.folderPicker = { _ in src }
        session.pickFolder(for: .source)
        XCTAssertEqual(session.source?.standardizedFileURL.path, src.standardizedFileURL.path)
        XCTAssertNil(session.workFolder)
    }

    func testChoicesAreForgottenOnRelaunchWhenNoRunIsOpen() throws {
        let src = try folder("src"), work = try folder("work")
        let first = SessionModel()
        first.choose(src, for: .source)
        first.choose(work, for: .work)
        let second = SessionModel()
        XCTAssertNil(second.source)
        XCTAssertNil(second.workFolder)
        XCTAssertNil(BookmarkStore.load(.source))
    }
}

@MainActor
final class RunStateTests: XCTestCase {
    private let en = Strings(language: .en)
    private var root: URL!

    override func setUp() async throws {
        let suite = "keepsort-tests-\(UUID().uuidString)"
        BookmarkStore.defaults = UserDefaults(suiteName: suite)!
        root = FileManager.default.temporaryDirectory.appendingPathComponent("keepsort-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        BookmarkStore.defaults = .standard
        try? FileManager.default.removeItem(at: root)
    }

    private func dir(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Source with two files, planned and applied once into `dest`, work folder `work`.
    private func appliedRun() throws -> (src: URL, dest: URL, work: URL) {
        let src = try dir("src"), dest = try dir("dest"), work = try dir("work")
        try Data("one".utf8).write(to: src.appendingPathComponent("a.pdf"))
        try Data("two".utf8).write(to: src.appendingPathComponent("b.zip"))
        _ = try Workflow.inventory(source: src, outDir: work, replace: false)
        _ = try Workflow.plan(source: src, dest: dest, outDir: work, replace: false)
        _ = try Workflow.executeApply(try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: work, resume: false))
        return (src, dest, work)
    }

    private func session(_ src: URL, _ dest: URL, _ work: URL) -> SessionModel {
        let s = SessionModel()
        s.rootMode = false
        s.choose(src, for: .source); s.choose(dest, for: .destination); s.choose(work, for: .work)
        return s
    }

    func testFooterFollowsTheRunAndScanIsBlockedWhileUndoIsPossible() throws {
        let run = try appliedRun()
        let s = session(run.src, run.dest, run.work)
        XCTAssertTrue(en.footer(s.footerState).contains("Moved 2 items"), en.footer(s.footerState))
        XCTAssertTrue(en.footer(s.footerState).contains("never deletes or overwrites"))
        XCTAssertTrue(en.footer(s.footerState).contains("Undo is available"))
        XCTAssertFalse(s.canScan)
        XCTAssertTrue(s.hasLog)

        _ = try Workflow.executeUndo(try Workflow.prepareUndo(logURL: nil, outDir: run.work))
        s.refreshRestore()
        XCTAssertTrue(en.footer(s.footerState).hasPrefix("Dry run: nothing has moved"), en.footer(s.footerState))
        XCTAssertTrue(s.canScan)
    }

    func testAMoveLogFromAnUnrelatedRunStillBlocksScanning() throws {
        let run = try appliedRun()
        let other = try dir("other-src")
        let s = session(other, run.dest, run.work)
        if case .unrelated = s.restore {} else { XCTFail("expected an unrelated run, got \(s.restore)") }
        XCTAssertTrue(s.hasLog)
        XCTAssertFalse(s.canScan)
        XCTAssertTrue(en.footer(s.footerState).contains("can still be undone"), en.footer(s.footerState))
    }

    func testStartFreshMovesAFinishedRunAsideButKeepsAnInterruptedOne() throws {
        let run = try appliedRun()
        let s = session(run.src, run.dest, run.work)
        XCTAssertTrue(s.hasLog)
        s.startFresh()
        XCTAssertFalse(s.hasLog)
        XCTAssertNil(s.source); XCTAssertNil(s.destination)
        XCTAssertNil(BookmarkStore.load(.source))
        XCTAssertEqual(s.earlierRuns.count, 1)
        XCTAssertEqual(s.earlierRuns[0].moves, 2)
        XCTAssertFalse(s.canOpen(.verify), "a run from an earlier session does not open Verify")
        XCTAssertTrue(en.footer(s.footerState).hasPrefix("Dry run"))
        let names = try FileManager.default.contentsOfDirectory(atPath: run.work.path)
        XCTAssertFalse(names.contains("moves.log"))
        XCTAssertTrue(names.contains { $0.hasPrefix("moves.completed-") }, "\(names)")

        // Interrupted: a plan with a row that was never moved stays open.
        let src2 = try dir("src2"), dest2 = try dir("dest2"), work2 = try dir("work2")
        try Data("one".utf8).write(to: src2.appendingPathComponent("a.pdf"))
        try Data("two".utf8).write(to: src2.appendingPathComponent("b.zip"))
        _ = try Workflow.inventory(source: src2, outDir: work2, replace: false)
        _ = try Workflow.plan(source: src2, dest: dest2, outDir: work2, replace: false)
        let prepared = try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: work2, resume: false)
        final class Flag: @unchecked Sendable { var on = false }
        let flag = Flag()
        let control = RunControl(isCancelled: { flag.on }, progress: { done, _ in flag.on = true })
        _ = try Workflow.executeApply(prepared, control: control)
        let t = session(src2, dest2, work2)
        t.startFresh()
        XCTAssertTrue(t.hasLog)
        XCTAssertTrue(t.isResume, "\(t.restore)")
        XCTAssertEqual(t.source?.standardizedFileURL.path, src2.standardizedFileURL.path, "an interrupted run keeps its folders")
    }

    func testAnEarlierRunCanBeUndoneFromTheList() async throws {
        let run = try appliedRun()
        let s = session(run.src, run.dest, run.work)
        s.startFresh()
        s.choose(run.work, for: .work)
        let earlier = try XCTUnwrap(s.earlierRuns.first)
        var asked = 0
        s.folderPicker = { _ in asked += 1; return nil }
        s.prepareUndo(earlier: earlier)
        for _ in 0..<100 where s.preparedUndo == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        let prepared = try XCTUnwrap(s.preparedUndo)
        XCTAssertEqual(prepared.count, 2)
        s.confirmUndo(typed: "2")
        for _ in 0..<100 where s.undoResult == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(s.undoResult?.restored, 2)
        XCTAssertEqual(asked, 0, "access to both folders was remembered when the run was put away")
        XCTAssertTrue(s.earlierRuns.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: run.src.appendingPathComponent("a.pdf").path))
    }

    func testFinishedRunIsArchivedEvenWhenTheModeSwitchWasNotRemembered() throws {
        let run = try appliedRun()
        let s = SessionModel()
        s.choose(run.src, for: .source); s.choose(run.dest, for: .destination); s.choose(run.work, for: .work)
        s.rootMode = true // the app starts in place; the run was into another folder
        s.startFresh()
        XCTAssertFalse(s.hasLog)
        XCTAssertEqual(s.earlierRuns.count, 1)
        XCTAssertNil(s.source)
        XCTAssertEqual(s.workFolder?.standardizedFileURL.path, run.work.standardizedFileURL.path, "kept while it holds earlier runs")
    }

    func testInterruptedRunRestoresItsModeAndFolders() throws {
        let src = try dir("isrc"), dest = try dir("idest"), work = try dir("iwork")
        try Data("one".utf8).write(to: src.appendingPathComponent("a.pdf"))
        try Data("two".utf8).write(to: src.appendingPathComponent("b.zip"))
        _ = try Workflow.inventory(source: src, outDir: work, replace: false)
        _ = try Workflow.plan(source: src, dest: dest, outDir: work, replace: false)
        final class Flag: @unchecked Sendable { var on = false }
        let flag = Flag()
        let prepared = try Workflow.prepareApply(planURL: nil, manifestURL: nil, outDir: work, resume: false)
        _ = try Workflow.executeApply(prepared, control: RunControl(isCancelled: { flag.on }, progress: { _, _ in flag.on = true }))
        let s = SessionModel()
        s.choose(src, for: .source); s.choose(dest, for: .destination); s.choose(work, for: .work)
        s.rootMode = true
        s.startFresh()
        XCTAssertFalse(s.rootMode)
        XCTAssertTrue(s.isResume, "\(s.restore)")
        XCTAssertFalse(s.canFinishRun)
    }

    func testFinishRunIsRefusedWhenVerifyFindsAProblem() async throws {
        let run = try appliedRun()
        // Change a moved file's content so verify reports a mismatch.
        let moved = try XCTUnwrap(FileManager.default.enumerator(at: run.dest, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.first { $0.lastPathComponent == "a.pdf" })
        let h = try FileHandle(forWritingTo: moved); try h.seekToEnd(); try h.write(contentsOf: Data("x".utf8)); try h.close()
        let s = session(run.src, run.dest, run.work)
        s.stage = .verify
        s.verify()
        for _ in 0..<100 where s.verifyResult == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(s.verifyResult?.failed, true)
        XCTAssertFalse(s.canFinishRun)
        s.finishRun()
        XCTAssertTrue(s.hasLog)
    }

    func testFinishRunNeedsAVerifyReportThenResetsEverythingButSetup() async throws {
        let run = try appliedRun()
        let s = session(run.src, run.dest, run.work)
        s.excludeText = "x"; s.rootMode = false
        XCTAssertFalse(s.canFinishRun, "not before Verify has produced a report")
        s.finishRun()
        XCTAssertTrue(s.hasLog, "finishing without a report does nothing")
        s.stage = .verify
        s.verify()
        for _ in 0..<100 where s.verifyResult == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertNotNil(s.verifyResult)
        XCTAssertTrue(s.canFinishRun)
        s.finishRun()
        XCTAssertFalse(s.hasLog)
        XCTAssertFalse(s.canFinishRun)
        XCTAssertEqual(s.earlierRuns.count, 1)
        XCTAssertEqual(s.stage, .setup)
        XCTAssertNil(s.source); XCTAssertNil(s.destination)
        XCTAssertTrue(s.rootMode); XCTAssertEqual(s.excludeText, "")
        XCTAssertFalse(s.hasPlan)
        XCTAssertTrue(s.canOpen(.setup))
        XCTAssertFalse(s.canOpen(.review)); XCTAssertFalse(s.canOpen(.apply)); XCTAssertFalse(s.canOpen(.verify))
    }

    func testEarlierRunWithoutRememberedAccessAsksForTheFoldersAndRefusesTheWrongOne() async throws {
        let run = try appliedRun()
        _ = Workflow.archiveLog(in: run.work)
        BookmarkStore.defaults = UserDefaults(suiteName: "keepsort-tests-\(UUID().uuidString)")! // nothing remembered
        let s = SessionModel()
        s.choose(run.work, for: .work)
        let earlier = try XCTUnwrap(s.earlierRuns.first)
        var messages: [String] = []
        s.folderPicker = { m in messages.append(m); return self.root.appendingPathComponent("wrong") }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("wrong"), withIntermediateDirectories: true)
        s.prepareUndo(earlier: earlier)
        XCTAssertNil(s.preparedUndo)
        XCTAssertNotNil(s.runError)
        XCTAssertEqual(messages.count, 1)

        s.folderPicker = { m in messages.append(m); return m.contains(run.dest.lastPathComponent) ? run.dest : run.src }
        s.prepareUndo(earlier: earlier)
        for _ in 0..<100 where s.preparedUndo == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertNotNil(s.preparedUndo)
        XCTAssertEqual(messages.count, 3, "one prompt per folder")
        s.discardPreparedUndo()
    }

    func testKeepInPlaceMakesRowsSkippedAndRevertRestoresThem() async throws {
        let src = try dir("ksrc"), dest = try dir("kdest"), work = try dir("kwork")
        try Data("one".utf8).write(to: src.appendingPathComponent("a.pdf"))
        try Data("two".utf8).write(to: src.appendingPathComponent("b.zip"))
        let s = session(src, dest, work)
        s.scan()
        for _ in 0..<100 where !s.hasPlan { try await Task.sleep(nanoseconds: 50_000_000) }
        let a = try XCTUnwrap(s.rows.first { $0.source.hasSuffix("/a.pdf") })
        s.keepInPlace([a.source])
        let kept = try XCTUnwrap(s.rows.first { $0.source == a.source })
        XCTAssertEqual(kept.rule, .skipped)
        XCTAssertEqual(kept.destination, "")
        XCTAssertTrue(s.isEdited(kept))
        XCTAssertEqual(s.problemCount, 0)
        s.revert([a.source])
        let back = try XCTUnwrap(s.rows.first { $0.source == a.source })
        XCTAssertEqual(back, a)
        XCTAssertFalse(s.isEdited(back))
    }

    func testFreshSessionShowsTheDryRunLine() throws {
        let s = SessionModel()
        XCTAssertTrue(en.footer(s.footerState).hasPrefix("Dry run: nothing has moved. keepsort never deletes or overwrites."))
    }
}
