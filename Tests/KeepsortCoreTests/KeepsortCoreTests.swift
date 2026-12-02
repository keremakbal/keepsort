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

// MARK: - Plan v2

private let fakePEM = "-----BEGIN " + "RSA PRIVATE KEY-----\nFAKE-NOT-A-KEY\n-----END " + "RSA PRIVATE KEY-----\n"
private let fakeServiceAccount = "{\n  \"type\": \"service_account\",\n  \"project_id\": \"synthetic\"\n}\n"

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func hit() { lock.lock(); n += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return n }
}

@Suite struct CredentialNames {
    @Test func newNamePatternsMatchCaseInsensitively() {
        let yes = ["my-app-firebase-adminsdk-x1.json", "ADMINSDK.JSON", "Recovery-Codes.txt", "backup recovery codes.pdf",
                   "recovery_codes", ".env", ".ENV", ".env.production", "id_rsa", "id_rsa.pub", "id_ed25519", "ID_ED25519.pub",
                   "cert.pfx", "CERT.PFX", "old.p12"]
        for n in yes { #expect(Rules.isCredentialLike(name: n), "\(n)") }
        let no = ["adminsdk.txt", "environment.txt", "recovery.txt", "codes recovery.txt", "env", "my.env.txt", "id_dsa.txt", "notes.json"]
        for n in no { #expect(!Rules.isCredentialLike(name: n), "\(n)") }
    }

    @Test func planRoutesNamePatternsToSecrets() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        let names = ["proj-adminsdk-1.json", "Recovery Codes.txt", ".env", ".env.local", "id_rsa", "id_ed25519.pub", "x.pfx"]
        for (i, n) in names.enumerated() { try sb.file(n, "c\(i)") }
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for n in names {
            #expect(plan[n]?.rule == .credential, "\(n)")
            #expect(relDest(plan[n]!, dest: sb.dest) == "_secrets/\(n)")
        }
    }
}

@Suite struct CredentialContent {
    @Test func fakePEMAndServiceAccountAreDetectedByContent() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("notes.txt", "hello\n" + fakePEM)
        try sb.file("config.json", fakeServiceAccount)
        try sb.file("compact.json", "{\"type\":\"service_account\"}")
        try sb.file("deploy.yml", "key: |\n" + fakePEM)
        try sb.file("app.properties", fakePEM)
        try sb.file("harmless.txt", "just text")
        try sb.file("cert.txt", "-----BEGIN " + "CERTIFICATE-----\nFAKE\n")
        try sb.file("other.json", "{\"type\": \"user\"}")
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for n in ["notes.txt", "config.json", "compact.json", "deploy.yml", "app.properties"] {
            #expect(plan[n]?.rule == .credential, "\(n)")
            #expect(relDest(plan[n]!, dest: sb.dest) == "_secrets/\(n)")
            #expect(plan[n]?.note == "credential-like content")
        }
        for n in ["harmless.txt", "cert.txt", "other.json"] { #expect(plan[n]?.rule != .credential, "\(n)") }
    }

    @Test func detectionLimits() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        // wrong extension
        try sb.file("a.md", fakePEM)
        // marker past the first 64 KB
        try sb.file("late.txt", String(repeating: "a", count: 70_000) + fakePEM)
        // larger than 1 MB, marker at the start
        try sb.file("big.txt", fakePEM + String(repeating: "a", count: 1_048_576))
        // exactly at the size limit is still scanned
        let atLimit = fakePEM + String(repeating: "b", count: 1_048_576 - fakePEM.utf8.count)
        try sb.file("limit.txt", atLimit)
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        for n in ["a.md", "late.txt", "big.txt"] { #expect(plan[n]?.rule == .byExtension, "\(n)") }
        #expect(plan["limit.txt"]?.rule == .credential)
    }

    @Test func contentInsideFolderFlagsFolderWithoutSplitting() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("proj/sub/service.json", fakeServiceAccount)
        try sb.file("proj/readme.txt", "hi")
        try sb.file("clean/readme.txt", "hi2")
        let plan = try sb.runPlan().entries
        #expect(plan.count == 2)
        let proj = plan.first { $0.source.hasSuffix("/proj") }!
        #expect(proj.rule == .folder)
        #expect(relDest(proj, dest: sb.dest) == "other/proj")
        #expect(proj.note == "review; contains credential-like files")
        #expect(plan.first { $0.source.hasSuffix("/clean") }!.note == "review")
    }

    @Test func manifestCarriesContentFlag() throws {
        let e = ManifestEntry(path: "a.txt", kind: .file, size: 1, sha256: "h", flags: Rules.contentFlag)
        let back = try ManifestFile.decode(ManifestFile.encode([e]))
        #expect(back == [e])
        #expect(back[0].hasCredentialContent)
    }
}

@Suite struct DuplicateKeeper {
    @Test func copyMarkerDetection() {
        for n in ["x copy.pdf", "x copy 2.pdf", "x copy 12.pdf", "x (3).pdf", "x Copy.pdf", "x COPY 2", "x (10)"] {
            #expect(Rules.hasCopyMarker(name: n), "\(n)")
        }
        for n in ["copycat.pdf", "x (a).pdf", "x copy of.pdf", "x.pdf", "(1) x.pdf", "xcopy.pdf"] {
            #expect(!Rules.hasCopyMarker(name: n), "\(n)")
        }
    }

    @Test func prefersNoMarkerThenShortestThenSorted() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        // marker beats sort order and length
        for n in ["a copy.pdf", "a (1).pdf", "a copy 2.pdf", "report-final.pdf"] { try sb.file(n, "g1") }
        // no markers: shortest wins even though it sorts later
        for n in ["a-longer-name.pdf", "b.pdf"] { try sb.file(n, "g2") }
        // no markers, equal length: sorted path
        for n in ["y.pdf", "x.pdf"] { try sb.file(n, "g3") }
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        #expect(plan["report-final.pdf"]?.rule == .byExtension)
        for n in ["a copy.pdf", "a (1).pdf", "a copy 2.pdf"] {
            #expect(plan[n]?.rule == .duplicate, "\(n)")
            #expect(plan[n]?.note == "duplicate of report-final.pdf")
        }
        #expect(plan["b.pdf"]?.rule == .byExtension)
        #expect(plan["a-longer-name.pdf"]?.note == "duplicate of b.pdf")
        #expect(plan["x.pdf"]?.rule == .byExtension)
        #expect(plan["y.pdf"]?.note == "duplicate of x.pdf")
    }

    @Test func allCopiesMarkedFallsBackToShortestThenSorted() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        for n in ["r copy 2.pdf", "r (1).pdf", "r copy.pdf"] { try sb.file(n, "same") }
        let plan = byName(try sb.runPlan().entries, root: sb.root)
        #expect(plan["r (1).pdf"]?.rule == .byExtension)
        #expect(plan["r copy.pdf"]?.note == "duplicate of r (1).pdf")
    }
}

@Suite struct ExistingDestinationDuplicates {
    @Test func identicalExistingFileRoutesToDuplicatesWithoutSuffix() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("report.pdf", "same content")
        let existing = try sb.file("doc/report.pdf", "same content", in: sb.dest)
        let destBefore = try TreeSnapshot(of: sb.dest)
        let e = try sb.runPlan().entries[0]
        #expect(e.rule == .duplicate)
        #expect(relDest(e, dest: sb.dest) == "_duplicates/report.pdf")
        #expect(e.note == "duplicate of existing \(existing.path)")
        #expect(try TreeSnapshot(of: sb.dest) == destBefore)
    }

    @Test func differentExistingContentKeepsSuffixRule() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("report.pdf", "new")
        try sb.file("doc/report.pdf", "old", in: sb.dest)
        let e = try sb.runPlan().entries[0]
        #expect(e.rule == .byExtension)
        #expect(relDest(e, dest: sb.dest) == "doc/report (1).pdf")
        #expect(e.note == "renamed: name clash")
    }

    @Test func duplicatesBucketClashStillGetsSuffix() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("report.pdf", "same")
        try sb.file("doc/report.pdf", "same", in: sb.dest)
        try sb.file("_duplicates/report.pdf", "same", in: sb.dest)
        let e = try sb.runPlan().entries[0]
        #expect(e.rule == .duplicate)
        #expect(relDest(e, dest: sb.dest) == "_duplicates/report (1).pdf")
    }

    @Test func credentialFileNeverLeavesSecretsEvenIfIdenticalExists() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("id.pem", "same")
        try sb.file("_secrets/id.pem", "same", in: sb.dest)
        let e = try sb.runPlan().entries[0]
        #expect(e.rule == .credential)
        #expect(relDest(e, dest: sb.dest) == "_secrets/id (1).pem")
    }

    @Test func existingFileIsHashedOnlyOnClash() throws {
        let counter = Counter()
        let manifest = [
            ManifestEntry(path: "clash.pdf", kind: .file, size: 1, sha256: "h1"),
            ManifestEntry(path: "free.pdf", kind: .file, size: 1, sha256: "h2"),
            ManifestEntry(path: "folder", kind: .dir),
        ]
        let planner = Planner(
            sourceRoot: URL(fileURLWithPath: "/s"), destRoot: URL(fileURLWithPath: "/d"),
            exists: { $0.lastPathComponent == "clash.pdf" && $0.path.contains("/doc/") },
            existingHash: { _ in counter.hit(); return "h1" })
        let plan = planner.build(manifest: manifest)
        #expect(counter.value == 1)
        #expect(plan.first { $0.source.hasSuffix("clash.pdf") }?.rule == .duplicate)
        #expect(plan.first { $0.source.hasSuffix("free.pdf") }?.rule == .byExtension)
    }

    @Test func existingDirectoryOfSameNameFallsBackToSuffix() throws {
        let sb = try Sandbox(); defer { sb.cleanup() }
        try sb.file("report.pdf", "x")
        try FileManager.default.createDirectory(at: sb.dest.appendingPathComponent("doc/report.pdf"), withIntermediateDirectories: true)
        let e = try sb.runPlan().entries[0]
        #expect(relDest(e, dest: sb.dest) == "doc/report (1).pdf")
    }
}
