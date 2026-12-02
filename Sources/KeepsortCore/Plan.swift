import Foundation

public enum PlanRule: String, Sendable, CaseIterable {
    case credential
    case duplicate
    case folder
    case byExtension = "extension"
    case other
    case skipped
}

public struct PlanEntry: Sendable, Equatable {
    public var source: String
    public var destination: String
    public var rule: PlanRule
    public var size: Int64?
    public var sha256: String
    public var note: String
}

public struct Planner: Sendable {
    public let sourceRoot: URL
    public let destRoot: URL
    let exists: @Sendable (URL) -> Bool
    /// SHA-256 of an existing regular file in the destination, nil if it is not one. Called only on a name clash.
    let existingHash: @Sendable (URL) -> String?
    let filters: PlanFilters

    public init(sourceRoot: URL, destRoot: URL,
                exists: (@Sendable (URL) -> Bool)? = nil,
                existingHash: (@Sendable (URL) -> String?)? = nil,
                filters: PlanFilters = PlanFilters()) {
        self.sourceRoot = sourceRoot
        self.destRoot = destRoot
        self.filters = filters
        self.exists = exists ?? { PathUtil.exists($0) }
        self.existingHash = existingHash ?? { url in
            guard let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType,
                  type == .typeRegular else { return nil }
            return try? Hashing.sha256Hex(of: url)
        }
    }

    /// Pure planning: reads nothing but `exists` checks and, on a name clash, the existing destination file.
    public func build(manifest: [ManifestEntry]) -> [PlanEntry] {
        let top = manifest.filter { !$0.path.contains("/") }.sorted { $0.path < $1.path }

        var folderSize: [String: Int64] = [:]
        var folderHasCredentials: Set<String> = []
        for e in manifest where e.kind == .file {
            guard let slash = e.path.firstIndex(of: "/") else { continue }
            let folder = String(e.path[..<slash])
            folderSize[folder, default: 0] += e.size ?? 0
            let last = e.path.split(separator: "/").last.map(String.init) ?? e.path
            if Rules.isCredentialLike(name: last) || e.hasCredentialContent { folderHasCredentials.insert(folder) }
        }

        // Duplicate groups among top-level, non-credential files. Keeper: no copy marker, shortest name, sorted path.
        var groups: [String: [String]] = [:]
        // Only items that will move take part: skipped entries (age, exclude, hidden...) never count as keepers or duplicates.
        for e in top where e.kind == .file && !e.sha256.isEmpty && !isCredential(e) && skipNote(e) == nil {
            groups[e.sha256, default: []].append(e.path)
        }
        var keeperByHash: [String: String] = [:]
        for (hash, names) in groups {
            keeperByHash[hash] = names.min { a, b in
                let ma = Rules.hasCopyMarker(name: a), mb = Rules.hasCopyMarker(name: b)
                if ma != mb { return !ma }
                if a.count != b.count { return a.count < b.count }
                return a < b
            }
        }

        var claimed: Set<String> = []
        var plan: [PlanEntry] = []

        for e in top {
            let source = sourceRoot.appendingPathComponent(e.path).path
            if let note = skipNote(e) {
                plan.append(PlanEntry(source: source, destination: "", rule: .skipped, size: e.size, sha256: e.sha256, note: note))
                continue
            }

            var rule: PlanRule
            var bucket: String
            var notes: [String] = []
            var size = e.size

            if e.kind == .dir {
                size = folderSize[e.path] ?? 0
                if Rules.category(forFileName: e.path) == .app {
                    rule = .byExtension
                    bucket = Category.app.rawValue
                } else {
                    rule = .folder
                    bucket = Category.other.rawValue
                    notes.append("review")
                }
                if folderHasCredentials.contains(e.path) { notes.append(PlanSummary.flagNote) }
            } else if isCredential(e) {
                rule = .credential
                bucket = "_secrets"
                if e.hasCredentialContent && !Rules.isCredentialLike(name: e.path) { notes.append("credential-like content") }
            } else if let keeper = keeperByHash[e.sha256], keeper != e.path {
                rule = .duplicate
                bucket = "_duplicates"
                notes.append("duplicate of \(keeper)")
            } else if let category = Rules.category(forFileName: e.path) {
                rule = .byExtension
                bucket = category.rawValue
            } else {
                rule = .other
                bucket = Category.other.rawValue
            }

            var dir = destRoot.appendingPathComponent(bucket, isDirectory: true)

            // Same name already in the destination with identical content: route to _duplicates, no suffix.
            if e.kind == .file, rule != .credential, rule != .duplicate, !e.sha256.isEmpty {
                let existing = dir.appendingPathComponent(e.path)
                if exists(existing), existingHash(existing) == e.sha256 {
                    rule = .duplicate
                    notes.append("duplicate of existing \(existing.path)")
                    dir = destRoot.appendingPathComponent("_duplicates", isDirectory: true)
                }
            }

            let (dest, renamed) = uniqueDestination(in: dir, name: e.path, isDirectory: e.kind == .dir, claimed: &claimed)
            if renamed { notes.append("renamed: name clash") }
            plan.append(PlanEntry(source: source, destination: dest.path, rule: rule, size: size,
                                  sha256: e.sha256, note: notes.joined(separator: "; ")))
        }
        return plan
    }

    /// Reason a top-level entry stays where it is, or nil if it moves.
    private func skipNote(_ e: ManifestEntry) -> String? {
        if e.isSkipped { return e.note }
        if filters.exclude.contains(RootMode.nameKey(e.path)) { return "skipped: excluded by option" }
        if let days = filters.olderThanDays {
            guard let modified = try? Date(e.mtime, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) else {
                return "skipped: modified time unknown"
            }
            if modified > filters.now.addingTimeInterval(-Double(days) * 86_400) { return "skipped: newer than \(days) days" }
        }
        return nil
    }

    private func isCredential(_ e: ManifestEntry) -> Bool {
        e.kind == .file && (Rules.isCredentialLike(name: e.path) || e.hasCredentialContent)
    }

    /// Never returns a path that exists on disk or was already claimed in this plan (case-insensitive).
    func uniqueDestination(in dir: URL, name: String, isDirectory: Bool, claimed: inout Set<String>) -> (URL, Bool) {
        var candidate = dir.appendingPathComponent(name, isDirectory: isDirectory)
        var n = 0
        while claimed.contains(candidate.path.lowercased()) || exists(candidate) {
            n += 1
            candidate = dir.appendingPathComponent(Planner.suffixed(name, n, isDirectory: isDirectory), isDirectory: isDirectory)
        }
        claimed.insert(candidate.path.lowercased())
        return (candidate, n > 0)
    }

    static func suffixed(_ name: String, _ n: Int, isDirectory: Bool) -> String {
        if isDirectory { return "\(name) (\(n))" }
        let ns = name as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        return ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
    }
}

public enum PlanFile {
    static let header = ["source", "destination", "rule", "size", "sha256", "note"]

    public static func decode(_ text: String) throws -> [PlanEntry] {
        let rows = try CSV.parse(text)
        guard rows.first == header else { throw KeepsortError.planInvalid("unexpected header") }
        return try rows.dropFirst().enumerated().map { index, r in
            guard r.count == header.count, let rule = PlanRule(rawValue: r[2]) else {
                throw KeepsortError.planInvalid("bad row \(index + 2)")
            }
            return PlanEntry(source: r[0], destination: r[1], rule: rule, size: Int64(r[3]), sha256: r[4], note: r[5])
        }
    }

    public static func encode(_ entries: [PlanEntry]) -> String {
        CSV.encode([header] + entries.map {
            [$0.source, $0.destination, $0.rule.rawValue, $0.size.map(String.init) ?? "", $0.sha256, $0.note]
        })
    }
}

public enum PlanSummary {
    public static let flagNote = "contains credential-like files"

    /// Header, one line per rule, renames, flagged folders: 9 lines.
    public static func lines(_ entries: [PlanEntry]) -> [String] {
        var out = ["Plan: \(entries.count) entries (nothing moved)"]
        for rule in PlanRule.allCases {
            out.append("  \(rule.rawValue): \(entries.filter { $0.rule == rule }.count)")
        }
        out.append("  renamed (name clash): \(entries.filter { $0.note.contains("renamed: name clash") }.count)")
        out.append("  folders flagged (credential-like files inside): \(entries.filter { $0.note.contains(flagNote) }.count)")
        return out
    }
}
