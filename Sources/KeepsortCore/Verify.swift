import Foundation

public struct VerifyProblem: Sendable, Equatable {
    public enum Kind: String, Sendable { case missing, mismatch, extra }
    public let kind: Kind
    public let path: String
    public let detail: String
    /// The same information as `detail`, as values a UI can format itself.
    public let issues: [VerifyIssue]

    init(kind: Kind, path: String, detail: String, issues: [VerifyIssue] = []) {
        self.kind = kind; self.path = path; self.detail = detail; self.issues = issues
    }
}

public struct VerifyResult: Sendable {
    public let reportURL: URL
    public let manifestEntries: Int
    public let loggedMoves: Int
    public let atDestination: Int
    public let inSource: Int
    public let hashedFiles: Int
    public let problems: [VerifyProblem]

    public var missing: Int { problems.filter { $0.kind == .missing }.count }
    public var mismatches: Int { problems.filter { $0.kind == .mismatch }.count }
    public var extras: Int { problems.filter { $0.kind == .extra }.count }
    /// Exit code is non-zero on any mismatch or missing entry. Extra files in the source are reported only.
    public var failed: Bool { missing + mismatches > 0 }
    /// Every manifest entry is found at the destination or still in the source.
    public var reconciles: Bool { manifestEntries == atDestination + inSource }

    public func summaryLines() -> [String] {
        [
            "Verify: \(manifestEntries) manifest entries, \(loggedMoves) logged moves",
            "  at destination: \(atDestination) (\(hashedFiles) files hashed)",
            "  still in source: \(inSource)",
            "  missing: \(missing)",
            "  mismatches: \(mismatches)",
            "  extra in source (not in manifest): \(extras)",
            "  counts reconcile: \(reconciles ? "yes" : "no") (\(manifestEntries) entries vs \(atDestination) + \(inSource) found)",
            "  result: \(failed ? "FAILED" : "ok")",
            "  report: \(reportURL.path)",
        ]
    }
}

extension Workflow {
    public static let reportName = "verify-report.csv"

    /// Read-only except for the report in the out dir.
    public static func verify(manifestURL: URL?, logURL: URL?, outDir: URL?, control: RunControl = .none) throws -> VerifyResult {
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        let manifestURL = manifestURL ?? out.appendingPathComponent(manifestName)
        let logURL = logURL ?? out.appendingPathComponent(logName)
        let reportURL = out.appendingPathComponent(reportName)
        let lock = try WorkFolderLock.acquire(in: out)
        defer { lock?.release() }

        guard let manData = try? Data(contentsOf: manifestURL), let manText = String(data: manData, encoding: .utf8) else {
            throw KeepsortError.manifestMissing(manifestURL.path)
        }
        let manifest = try ManifestFile.decode(manText)
        let rootMode = ManifestFile.mode(of: manText) == .root
        guard PathUtil.exists(logURL) else { throw KeepsortError.logMissing(logURL.path) }
        let (entries, _) = try MoveLog.read(logURL)
        guard let first = entries.first else { throw KeepsortError.logInvalid("no entries; nothing to verify") }

        let sourceRoot = URL(fileURLWithPath: first.source).deletingLastPathComponent()
        guard entries.allSatisfy({ URL(fileURLWithPath: $0.source).deletingLastPathComponent().path == sourceRoot.path }) else {
            throw KeepsortError.logInvalid("log entries come from different source folders")
        }
        guard !PathUtil.isInside(out, of: PathUtil.resolvedLenient(sourceRoot)) else { throw KeepsortError.outputInsideSource }

        // Last log entry per top-level name wins.
        var logged: [String: MoveLogEntry] = [:]
        for e in entries { logged[URL(fileURLWithPath: e.source).lastPathComponent] = e }

        var problems: [VerifyProblem] = []
        var atDestination = 0, inSource = 0, hashed = 0
        let manifestTop = Set(manifest.filter { !$0.path.contains("/") }.map(\.path))
        for (name, e) in logged where !manifestTop.contains(name) {
            problems.append(VerifyProblem(kind: .mismatch, path: e.source, detail: "logged move is not in the manifest", issues: [.notInManifest]))
        }

        for (index, m) in manifest.enumerated() {
            if control.isCancelled() { throw KeepsortError.cancelled }
            control.progress(index, manifest.count)
            let top = m.path.split(separator: "/", maxSplits: 1).first.map(String.init) ?? m.path
            let sourcePath = sourceRoot.appendingPathComponent(m.path)
            if let mv = logged[top], PathUtil.exists(URL(fileURLWithPath: mv.destination)) {
                let rest = m.path == top ? "" : String(m.path.dropFirst(top.count))
                let loc = URL(fileURLWithPath: mv.destination + rest)
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: loc.path) else {
                    problems.append(VerifyProblem(kind: .missing, path: loc.path, detail: "not at destination", issues: [.notAtDestination]))
                    continue
                }
                atDestination += 1
                var issues: [String] = []
                var codes: [VerifyIssue] = []
                let type = attrs[.type] as? FileAttributeType
                switch (m.kind, type) {
                case (.file, .typeRegular?):
                    let size = (attrs[.size] as? NSNumber)?.int64Value
                    if size != m.size { issues.append("size \(size.map(String.init) ?? "?") expected \(m.size.map(String.init) ?? "?")"); codes.append(.sizeDiffers) }
                    let expected = (m.path == top && !mv.sha256.isEmpty) ? mv.sha256 : m.sha256
                    if m.path == top, !mv.sha256.isEmpty, mv.sha256 != m.sha256 { issues.append("log sha256 differs from manifest"); codes.append(.logHashDiffers) }
                    hashed += 1
                    if let actual = try? Hashing.sha256Hex(of: loc) {
                        if actual != expected { issues.append("sha256 \(actual) expected \(expected)"); codes.append(.hashDiffers) }
                    } else {
                        issues.append("cannot read file"); codes.append(.unreadable)
                    }
                case (.dir, .typeDirectory?), (.symlink, .typeSymbolicLink?):
                    break
                case (.other, _), (.unreadable, _), (.skipped, _):
                    break
                default:
                    issues.append("kind is \(type?.rawValue ?? "unknown"), manifest says \(m.kind.rawValue)"); codes.append(.kindDiffers)
                }
                if !issues.isEmpty { problems.append(VerifyProblem(kind: .mismatch, path: loc.path, detail: issues.joined(separator: "; "), issues: codes)) }
            } else if PathUtil.exists(sourcePath) {
                inSource += 1
            } else {
                problems.append(VerifyProblem(kind: .missing, path: m.path, detail: "neither at destination nor in source", issues: [.goneEverywhere]))
            }
        }

        // Files in the source that the manifest does not know.
        // Not-descended entries (skipped, symlinks) hide their subtree; root mode also ignores reserved category folders.
        let known = Set(manifest.map(\.path))
        let opaque = Set(manifest.filter { $0.kind != .dir }.map(\.path))
        func hidden(_ rel: String) -> Bool {
            let parts = rel.split(separator: "/").map(String.init)
            if rootMode, let first = parts.first, RootMode.isReserved(first) { return true }
            var prefix = ""
            for part in parts.dropLast() {
                prefix = prefix.isEmpty ? part : prefix + "/" + part
                if opaque.contains(prefix) { return true }
            }
            return false
        }
        if let subpaths = try? FileManager.default.subpathsOfDirectory(atPath: sourceRoot.path) {
            for rel in subpaths.sorted() where !known.contains(rel) && (rel as NSString).lastPathComponent != ".DS_Store" && !hidden(rel) {
                problems.append(VerifyProblem(kind: .extra, path: sourceRoot.appendingPathComponent(rel).path, detail: "in source, not in manifest", issues: [.extraInSource]))
            }
        }

        let report = CSV.encode([["kind", "path", "detail"]] + problems.map { [$0.kind.rawValue, $0.path, $0.detail] })
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try report.write(to: reportURL, atomically: true, encoding: .utf8)
        return VerifyResult(reportURL: reportURL, manifestEntries: manifest.count, loggedMoves: logged.count,
                            atDestination: atDestination, inSource: inSource, hashedFiles: hashed, problems: problems)
    }
}
