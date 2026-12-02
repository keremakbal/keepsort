import Foundation
import Testing
@testable import KeepsortCore

private extension Sandbox {
    func rootTree() throws {
        try file("a.pdf", "same"); try file("b.pdf", "same")
        try file("tool.dmg", "dmg"); try file("id.pem", "fake-key")
        try file("proj/x.txt", "xx")
        try file(".localized", "hidden")
        try file("movie.crdownload", "partial")
        try file("old/deep.txt", "kept where it is")
        try file("doc/existing.pdf", "same") // inside a category folder: never scanned
        try FileManager.default.createSymbolicLink(at: source.appendingPathComponent("lnk"), withDestinationURL: source.appendingPathComponent("a.pdf"))
    }

    func runRoot(exclude: [String] = [], planExclude: [String] = [], olderThan: Int? = nil, now: Date = Date()) throws -> PlanResult {
        _ = try Workflow.inventory(source: source, outDir: out, replace: true, root: true, exclude: exclude)
        return try Workflow.plan(source: source, dest: nil, outDir: out, replace: true, root: true,
                                 exclude: planExclude, olderThanDays: olderThan, now: now)
    }

    func age(_ name: String, days: Int, from now: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-Double(days) * 86_400)],
                                              ofItemAtPath: source.appendingPathComponent(name).path)
    }

    func rel(_ e: PlanEntry) -> String { e.destination.replacingOccurrences(of: source.path + "/", with: "") }
}

private func row(_ plan: [PlanEntry], _ name: String) -> PlanEntry? {
    plan.first { URL(fileURLWithPath: $0.source).lastPathComponent == name }
}

@Suite struct RootInventory {
    @Test func reservedHiddenPartialAndExcludedAreRecordedAsSkippedNotScanned() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        let entries = try Inventory.scan(source: sb.source, root: true, exclude: ["OLD"])
        func e(_ p: String) -> ManifestEntry? { entries.first { $0.path == p } }
        #expect(e("doc")?.kind == .skipped && e("doc")?.note == "skipped: reserved category folder")
        #expect(e(".localized")?.note == "skipped: hidden")
        #expect(e("movie.crdownload")?.note == "skipped: partial download")
        #expect(e("old")?.note == "skipped: excluded by option")
        #expect(e("doc/existing.pdf") == nil && e("old/deep.txt") == nil) // not descended
        #expect(e("proj/x.txt")?.kind == .file && e("a.pdf")?.sha256.isEmpty == false)
        #expect(e("lnk")?.kind == .symlink)
        #expect(e("doc")?.sha256.isEmpty == true && e(".localized")?.sha256.isEmpty == true) // never hashed
    }

    @Test func normalModeIsUnchanged() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        let entries = try Inventory.scan(source: sb.source)
        #expect(entries.first { $0.path == ".localized" }?.kind == .file)
        #expect(entries.contains { $0.path == "doc/existing.pdf" })
    }

    @Test func partialSuffixesAreCaseInsensitive() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        for n in ["a.crdownload", "b.download", "c.part", "d.partial", "e.opdownload", "F.CRDOWNLOAD", "ok.pdf"] { try sb.file(n, n) }
        let entries = try Inventory.scan(source: sb.source, root: true)
        #expect(entries.filter { $0.note == "skipped: partial download" }.count == 6)
        #expect(entries.first { $0.path == "ok.pdf" }?.kind == .file)
    }

    @Test func manifestRecordsTheMode() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        _ = try sb.runRoot()
        let text = try String(contentsOf: sb.out.appendingPathComponent("manifest.csv"), encoding: .utf8)
        #expect(text.hasPrefix("#keepsort mode=root\n") && ManifestFile.mode(of: text) == .root)
        #expect(!ManifestFile.encode([]).hasPrefix("#"))
        #expect(try ManifestFile.decode(text).contains { $0.path == "a.pdf" })
    }
}

@Suite struct RootPlan {
    @Test func destinationIsInsideTheSourceAndReasonsAreInThePlan() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        let before = try TreeSnapshot(of: sb.source)
        let plan = try sb.runRoot(exclude: ["old"]).entries
        #expect(try TreeSnapshot(of: sb.source) == before) // plan changes nothing
        #expect(sb.rel(row(plan, "a.pdf")!) == "doc/a.pdf")
        #expect(sb.rel(row(plan, "tool.dmg")!) == "dmg/tool.dmg")
        #expect(sb.rel(row(plan, "id.pem")!) == "_secrets/id.pem")
        #expect(sb.rel(row(plan, "proj")!) == "other/proj" && row(plan, "proj")?.rule == .folder)
        #expect(row(plan, "b.pdf")?.rule == .duplicate && sb.rel(row(plan, "b.pdf")!) == "_duplicates/b.pdf")
        for (name, note) in [(".localized", "skipped: hidden"), ("movie.crdownload", "skipped: partial download"),
                             ("old", "skipped: excluded by option"), ("doc", "skipped: reserved category folder")] {
            #expect(row(plan, name)?.rule == .skipped && row(plan, name)?.destination == "" && row(plan, name)?.note == note, "\(name)")
        }
        #expect(row(plan, "lnk")?.rule == .skipped)
        #expect(plan.allSatisfy { $0.destination.isEmpty || $0.destination.hasPrefix(sb.source.path + "/") })
    }

    @Test func planTimeExcludeSkipsNamedEntriesCaseInsensitively() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        let plan = try sb.runRoot(planExclude: ["OLD", "Proj"]).entries
        #expect(row(plan, "old")?.note == "skipped: excluded by option")
        #expect(row(plan, "proj")?.note == "skipped: excluded by option")
    }

    @Test func ageFilterUsesModifiedTimeAndDefaultsToOff() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let now = Date()
        try sb.file("old.pdf", "o"); try sb.file("new.pdf", "n"); try sb.file("edge.pdf", "e"); try sb.file("proj/x.txt", "x")
        try sb.age("old.pdf", days: 100, from: now); try sb.age("new.pdf", days: 3, from: now)
        try sb.age("edge.pdf", days: 31, from: now); try sb.age("proj", days: 2, from: now)
        let all = try sb.runRoot(now: now).entries
        #expect(all.allSatisfy { $0.rule != .skipped }) // default: no filter
        let plan = try sb.runRoot(olderThan: 30, now: now).entries
        #expect(row(plan, "old.pdf")?.rule == .byExtension)
        #expect(row(plan, "edge.pdf")?.rule == .byExtension)
        #expect(row(plan, "new.pdf")?.rule == .skipped && row(plan, "new.pdf")?.note == "skipped: newer than 30 days")
        #expect(row(plan, "proj")?.note == "skipped: newer than 30 days") // a folder counts by its own mtime
    }

    @Test func duplicatesAreOnlyAmongMovedItemsAndNotInsideCategoryFolders() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let now = Date()
        try sb.file("a.pdf", "same"); try sb.file("b.pdf", "same")
        try sb.file("doc/existing.pdf", "same") // accepted risk: not detected
        try sb.age("a.pdf", days: 90, from: now); try sb.age("b.pdf", days: 1, from: now)
        let plan = try sb.runRoot(olderThan: 30, now: now).entries
        #expect(row(plan, "a.pdf")?.rule == .byExtension) // its twin stays put, so it is not a duplicate
        #expect(row(plan, "b.pdf")?.rule == .skipped)
        #expect(row(plan, "a.pdf")?.note == "")
    }

    @Test func reservedNameThatIsASymlinkOrFileStopsThePlan() throws {
        for kind in ["symlink", "file"] {
            let sb = try Sandbox(); defer { sb.cleanup() }
            try sb.file("a.pdf", "x")
            if kind == "symlink" {
                try FileManager.default.createDirectory(at: sb.root.appendingPathComponent("elsewhere"), withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("doc"),
                                                           withDestinationURL: sb.root.appendingPathComponent("elsewhere"))
            } else {
                try sb.file("media", "i am a file")
            }
            _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, root: true)
            #expect(throws: KeepsortError.self, "\(kind)") {
                try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: true, root: true)
            }
            #expect(!PathUtil.exists(sb.out.appendingPathComponent("plan.csv")), "\(kind)")
        }
    }

    @Test func modeAndOptionMismatchesAreRejected() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "x")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, root: true)
        #expect(throws: KeepsortError.self) { try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: true) } // root manifest, no --root
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true)
        #expect(throws: KeepsortError.self) { try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: true, root: true) }
        #expect(throws: KeepsortError.rootOnlyOption("--exclude")) { try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, exclude: ["x"]) }
        #expect(throws: KeepsortError.rootOnlyOption("--older-than")) { try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: true, olderThanDays: 5) }
        #expect(throws: KeepsortError.destinationRequired) { try Workflow.plan(source: sb.source, dest: nil, outDir: sb.out, replace: true) }
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: true, root: true)
        #expect(throws: KeepsortError.rootDestinationMustBeSource) { try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: true, root: true) }
        #expect(throws: Never.self) { _ = try Workflow.plan(source: sb.source, dest: sb.source, outDir: sb.out, replace: true, root: true) }
        #expect(throws: KeepsortError.outputInsideSource) {
            try Workflow.inventory(source: sb.source, outDir: sb.source.appendingPathComponent("out"), replace: true, root: true)
        }
    }
}

@Suite struct RootApply {
    @Test func applyVerifyAndUndoRoundTripInPlace() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        let plan = try sb.runRoot(exclude: ["old"]).entries.filter { $0.rule != .skipped }
        _ = try Workflow.executeApply(try sb.prepare())
        #expect(plan.allSatisfy { PathUtil.exists(URL(fileURLWithPath: $0.destination)) && !PathUtil.exists(URL(fileURLWithPath: $0.source)) })
        #expect(PathUtil.exists(sb.source.appendingPathComponent("old/deep.txt")) && PathUtil.exists(sb.source.appendingPathComponent("doc/existing.pdf")))
        let perms = try FileManager.default.attributesOfItem(atPath: sb.source.appendingPathComponent("_secrets").path)[.posixPermissions] as? NSNumber
        #expect(perms?.intValue == 0o700)

        let v = try Workflow.verify(manifestURL: nil, logURL: nil, outDir: sb.out)
        #expect(v.problems.isEmpty && v.reconciles, "\(v.problems)") // new category folders and skipped entries are not extras
        #expect(v.loggedMoves == plan.count)

        let undo = try Workflow.executeUndo(try sb.prepareUndo())
        #expect(undo.restored == plan.count && undo.skipped.isEmpty)
        for r in plan { #expect(PathUtil.exists(URL(fileURLWithPath: r.source)) && !PathUtil.exists(URL(fileURLWithPath: r.destination))) }
    }

    @Test func verifyStillReportsRealExtrasInRootMode() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "x")
        _ = try sb.runRoot()
        _ = try Workflow.executeApply(try sb.prepare())
        try sb.file("late.txt", "n")
        try sb.file("doc/not-ours.pdf", "n") // inside a category folder: ignored
        let v = try Workflow.verify(manifestURL: nil, logURL: nil, outDir: sb.out)
        #expect(v.extras == 1 && v.problems[0].path.hasSuffix("/late.txt") && !v.failed)
    }

    @Test func handEditedDestinationsOutsideReservedFoldersAreRejected() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.rootTree()
        _ = try sb.runRoot()
        for bad in ["x/y.pdf", "doc/sub/y.pdf", "proj/y.pdf", "y.pdf"] {
            try sb.rewritePlan { entries in
                let i = entries.firstIndex { $0.source.hasSuffix("/a.pdf") }!
                entries[i].destination = sb.source.appendingPathComponent(bad).path
            }
            let before = try TreeSnapshot(of: sb.source)
            let p = problems { _ = try sb.prepare() }
            #expect(p.contains { $0.contains("directly inside a reserved category folder") }, "\(bad)")
            #expect(try TreeSnapshot(of: sb.source) == before)
        }
    }

    @Test func categoryFolderTurnedIntoSymlinkAfterPlanningIsRejectedAtApply() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "x")
        try FileManager.default.createDirectory(at: sb.source.appendingPathComponent("doc"), withIntermediateDirectories: true)
        _ = try sb.runRoot()
        let elsewhere = sb.root.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.removeItem(at: sb.source.appendingPathComponent("doc"))
        try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("doc"), withDestinationURL: elsewhere)
        let p = problems { _ = try sb.prepare() }
        #expect(p.contains { $0.contains("not a real folder") })
        #expect(PathUtil.exists(sb.source.appendingPathComponent("a.pdf")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
    }

    @Test func swapToSymlinkBetweenValidationAndMoveStopsBeforeMoving() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "x")
        try FileManager.default.createDirectory(at: sb.source.appendingPathComponent("doc"), withIntermediateDirectories: true)
        _ = try sb.runRoot()
        let prepared = try sb.prepare()
        let elsewhere = sb.root.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let doc = sb.source.appendingPathComponent("doc")
        #expect(throws: KeepsortError.reservedFolderNotDirectory(doc.path)) {
            try Workflow.runApply(prepared, hooks: ApplyHooks(beforeMove: { _ in
                try FileManager.default.removeItem(at: doc)
                try FileManager.default.createSymbolicLink(at: doc, withDestinationURL: elsewhere)
            }))
        }
        #expect(PathUtil.exists(sb.source.appendingPathComponent("a.pdf")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
        #expect(try MoveLog.read(sb.logURL).entries.isEmpty)
    }
}
