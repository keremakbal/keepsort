import Foundation
import Testing
@testable import KeepsortCore

private func byName(_ plan: [PlanEntry], root: URL) -> [String: PlanEntry] {
    var map: [String: PlanEntry] = [:]
    for e in plan { map[URL(fileURLWithPath: e.source).lastPathComponent] = e }
    return map
}

private func relDest(_ e: PlanEntry, dest: URL) -> String {
    e.destination.replacingOccurrences(of: dest.path + "/", with: "")
}

@Suite struct HashingAndCSV {
    @Test func sha256KnownVectorAcrossChunks() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let url = try sb.file("abc.txt", "abc")
        let expected = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(try Hashing.sha256Hex(of: url) == expected)
        #expect(try Hashing.sha256Hex(of: url, chunkSize: 1) == expected)
    }

    @Test func csvRoundTripsHostileNames() throws {
        let rows = [["a,b", "say \"hi\"", "line\nbreak", "crlf\r\nx", ""], ["plain", "é ü", "", "", "z"]]
        #expect(try CSV.parse(CSV.encode(rows)) == rows)
    }

    @Test func manifestRoundTrip() throws {
        let entries = [
            ManifestEntry(path: "a,b.pdf", kind: .file, size: 3, mtime: "2026-01-01T00:00:00Z", sha256: "ab"),
            ManifestEntry(path: "l", kind: .symlink, note: "skipped: symlink not followed"),
        ]
        #expect(try ManifestFile.decode(ManifestFile.encode(entries)) == entries)
    }
}

@Suite struct InventoryTests {
    @Test func recordsFilesDirsAndSkipsDSStore() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.txt", "abc")
        try sb.file(".DS_Store")
        try sb.file("folder/.DS_Store")
        try sb.file("folder/inner.txt", "hello")
        let entries = try Inventory.scan(source: sb.source)
        #expect(entries.map(\.path) == ["a.txt", "folder", "folder/inner.txt"])
        #expect(entries[0].sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(entries[0].size == 3)
        #expect(entries[1].kind == .dir)
    }

    @Test func symlinkIsRecordedSkippedAndNotFollowed() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let target = try sb.file("outside/target.txt", "secret-ish", in: sb.root)
        try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("link.txt"), withDestinationURL: target)
        try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("dirlink"), withDestinationURL: target.deletingLastPathComponent())
        let entries = try Inventory.scan(source: sb.source)
        #expect(entries.map(\.path) == ["dirlink", "link.txt"])
        #expect(entries.allSatisfy { $0.kind == .symlink && $0.sha256.isEmpty && $0.isSkipped })

        let plan = try sb.runPlan().entries
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.rule == .skipped && $0.destination.isEmpty })
    }
}

@Suite struct PlanRules {
    @Test func secretsGoToSecretsAndAreNotDeduplicated() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        for n in ["a.p8", "b.pem", "c.KEY", "d.jks", "e.p12", "key.properties"] { try sb.file(n, "same") }
        try sb.file("notes.txt", "n")
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for n in ["a.p8", "b.pem", "c.KEY", "d.jks", "e.p12", "key.properties"] {
            #expect(plan[n]?.rule == .credential, "\(n)")
            #expect(relDest(plan[n]!, dest: sb.dest) == "_secrets/\(n)")
        }
        #expect(plan["notes.txt"]?.rule == .byExtension)
    }

    @Test func duplicatesAmongTopLevelFilesFirstSortedStays() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("b.pdf", "same")
        try sb.file("a.pdf", "same")
        try sb.file("c.pdf", "same")
        try sb.file("d.pdf", "different")
        // identical content nested in a folder is not deduplicated
        try sb.file("folder/e.pdf", "same")
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        #expect(plan["a.pdf"]?.rule == .byExtension)
        #expect(relDest(plan["a.pdf"]!, dest: sb.dest) == "doc/a.pdf")
        for n in ["b.pdf", "c.pdf"] {
            #expect(plan[n]?.rule == .duplicate)
            #expect(relDest(plan[n]!, dest: sb.dest) == "_duplicates/\(n)")
            #expect(plan[n]?.note == "duplicate of a.pdf")
        }
        #expect(plan["d.pdf"]?.rule == .byExtension)
        #expect(plan["folder"]?.rule == .folder)
        #expect(plan.count == 5)
    }

    @Test func folderMovesWholeToOtherForReview() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("proj/one.jpg", "12345")
        try sb.file("proj/sub/two.pdf", "123")
        let plan = try sb.runPlan().entries
        #expect(plan.count == 1)
        let e = plan[0]
        #expect(e.rule == .folder)
        #expect(relDest(e, dest: sb.dest) == "other/proj")
        #expect(e.size == 8)
        #expect(e.note == "review")
    }

    @Test func folderWithCredentialLikeFileIsFlagged() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("proj/id.pem", "k")
        let e = try sb.runPlan().entries[0]
        #expect(e.rule == .folder)
        #expect(e.note == "review; contains credential-like files")
    }

    @Test func appBundleGoesToAppNotFolderRule() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("Thing.app/Contents/Info.plist", "p")
        try sb.file("Other.APP/Contents/x", "q")
        try sb.file("plain/x", "r")
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for n in ["Thing.app", "Other.APP"] {
            #expect(plan[n]?.rule == .byExtension)
            #expect(relDest(plan[n]!, dest: sb.dest) == "app/\(n)")
            #expect(plan[n]?.size == 1)
        }
        #expect(plan["plain"]?.rule == .folder)
    }

    @Test func summaryCountsFlaggedFolders() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("p1/id.pem", "k"); try sb.file("p2/key.properties", "k"); try sb.file("p3/x", "x")
        let lines = PlanSummary.lines(try sb.runPlan().entries)
        #expect(lines.count <= 10)
        #expect(lines.last == "  folders flagged (credential-like files inside): 2")
    }

    @Test func extensionMapAndFallback() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let cases = ["x.dmg": "dmg", "x.pkg": "pkg", "x.zip": "zip", "x.tar.gz": "zip", "x.PDF": "doc",
                     "x.csv": "doc", "x.JPG": "media", "x.mp4": "media", "x.app": "app",
                     "x.unknownext": "other", "noext": "other"]
        var i = 0
        for n in cases.keys.sorted() { try sb.file(n, "content-\(i)"); i += 1 }
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for (n, cat) in cases {
            #expect(relDest(plan[n]!, dest: sb.dest) == "\(cat)/\(n)", "\(n)")
        }
        #expect(plan["noext"]?.rule == .other)
    }
}

@Suite struct NameClashes {
    @Test func clashWithExistingDestinationFileGetsSuffix() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("report.pdf", "new")
        try sb.file("doc/report.pdf", "old", in: sb.dest)
        try sb.file("doc/report (1).pdf", "old2", in: sb.dest)
        let destBefore = try TreeSnapshot(of: sb.dest)
        let e = try sb.runPlan().entries[0]
        #expect(relDest(e, dest: sb.dest) == "doc/report (2).pdf")
        #expect(e.note == "renamed: name clash")
        #expect(try TreeSnapshot(of: sb.dest) == destBefore)
    }

    @Test func folderClashSuffixGoesAtEnd() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("v1.2/a.txt")
        try FileManager.default.createDirectory(at: sb.dest.appendingPathComponent("other/v1.2"), withIntermediateDirectories: true)
        let e = try sb.runPlan().entries[0]
        #expect(relDest(e, dest: sb.dest) == "other/v1.2 (1)")
    }

    @Test func plannedClashesAreCaseInsensitiveAndNeverOverwrite() throws {
        let manifest = [
            ManifestEntry(path: "A.pdf", kind: .file, size: 1, sha256: "h1"),
            ManifestEntry(path: "a.pdf", kind: .file, size: 1, sha256: "h2"),
        ]
        let dest = URL(fileURLWithPath: "/nonexistent-dest-root")
        let plan = Planner(sourceRoot: URL(fileURLWithPath: "/nonexistent-src"), destRoot: dest, exists: { _ in false })
            .build(manifest: manifest)
        #expect(plan.map { relDest($0, dest: dest) } == ["doc/A.pdf", "doc/a (1).pdf"])
    }
}

@Suite struct SafetyChecks {
    @Test func crossVolumeIsRejected() throws {
        #expect(throws: KeepsortError.crossVolume) { try VolumeCheck.ensureSameVolume(sourceDevice: 1, destDevice: 2) }
        #expect(throws: Never.self) { try VolumeCheck.ensureSameVolume(sourceDevice: 7, destDevice: 7) }
    }

    @Test func planAbortsWhenDevicesDiffer() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.txt")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        #expect(throws: KeepsortError.crossVolume) {
            try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false,
                              deviceOf: { $0.path.hasPrefix(sb.dest.path) ? 2 : 1 })
        }
        #expect(!FileManager.default.fileExists(atPath: sb.out.appendingPathComponent("plan.csv").path))
    }

    @Test func realDeviceLookupWorksForNonexistentDestinationAndMatchesAncestor() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let missing = sb.dest.appendingPathComponent("not/yet/created")
        #expect(try VolumeCheck.device(of: missing) == VolumeCheck.device(of: sb.dest))
        #expect(try VolumeCheck.device(of: missing) == VolumeCheck.device(of: sb.source))
    }

    @Test func outputInsideSourceAndDestinationInsideSourceAreRejected() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.txt")
        #expect(throws: KeepsortError.outputInsideSource) {
            try Workflow.inventory(source: sb.source, outDir: sb.source.appendingPathComponent("out"), replace: false)
        }
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        #expect(throws: KeepsortError.destinationInsideSource) {
            try Workflow.plan(source: sb.source, dest: sb.source.appendingPathComponent("sorted"), outDir: sb.out, replace: false)
        }
    }

    @Test func existingOutputsAreNotReplacedWithoutForce() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.txt")
        _ = try sb.runPlan(replace: false)
        let planURL = sb.out.appendingPathComponent("plan.csv")
        try Data("edited by reviewer".utf8).write(to: planURL)
        #expect(throws: KeepsortError.self) {
            try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)
        }
        #expect(try String(contentsOf: planURL, encoding: .utf8) == "edited by reviewer")
    }

    @Test func planRejectsManifestThatDoesNotMatchSource() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.txt")
        _ = try Workflow.inventory(source: sb.source, outDir: sb.out, replace: false)
        try FileManager.default.removeItem(at: sb.source.appendingPathComponent("a.txt"))
        #expect(throws: KeepsortError.staleManifest("a.txt")) {
            try Workflow.plan(source: sb.source, dest: sb.dest, outDir: sb.out, replace: false)
        }
    }

    @Test func inventoryAndPlanLeaveSourceTreeUnchanged() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf", "same"); try sb.file("b.pdf", "same")
        try sb.file("k.pem", "key"); try sb.file("app.dmg", "d")
        try sb.file("folder/x.jpg", "x"); try sb.file("folder/deep/y.txt", "y"); try sb.file(".DS_Store")
        try FileManager.default.createSymbolicLink(at: sb.source.appendingPathComponent("lnk"),
                                                   withDestinationURL: sb.source.appendingPathComponent("a.pdf"))
        let before = try TreeSnapshot(of: sb.source)
        let plan = try sb.runPlan().entries
        #expect(!plan.isEmpty)
        #expect(try TreeSnapshot(of: sb.source) == before)
        // nothing was created at the destination either
        #expect(try FileManager.default.contentsOfDirectory(atPath: sb.dest.path).isEmpty)
    }

    @Test func summaryHasAtMostTenLines() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("a.pdf")
        #expect(PlanSummary.lines(try sb.runPlan().entries).count <= 10)
    }
}
