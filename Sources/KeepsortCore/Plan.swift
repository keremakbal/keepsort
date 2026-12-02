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

    public init(sourceRoot: URL, destRoot: URL, exists: (@Sendable (URL) -> Bool)? = nil) {
        self.sourceRoot = sourceRoot
        self.destRoot = destRoot
        self.exists = exists ?? { PathUtil.exists($0) }
    }

    /// Pure planning: reads nothing but `exists` checks under the destination root.
    public func build(manifest: [ManifestEntry]) -> [PlanEntry] {
        let top = manifest.filter { !$0.path.contains("/") }.sorted { $0.path < $1.path }

        var folderSize: [String: Int64] = [:]
        var folderHasCredentials: Set<String> = []
        for e in manifest where e.kind == .file {
            guard let slash = e.path.firstIndex(of: "/") else { continue }
            let folder = String(e.path[..<slash])
            folderSize[folder, default: 0] += e.size ?? 0
            if let last = e.path.split(separator: "/").last, Rules.isCredentialLike(name: String(last)) {
                folderHasCredentials.insert(folder)
            }
        }

        var firstByHash: [String: String] = [:]
        var claimed: Set<String> = []
        var plan: [PlanEntry] = []

        for e in top {
            let source = sourceRoot.appendingPathComponent(e.path).path
            if e.isSkipped {
                plan.append(PlanEntry(source: source, destination: "", rule: .skipped, size: e.size, sha256: e.sha256, note: e.note))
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
            } else if Rules.isCredentialLike(name: e.path) {
                rule = .credential
                bucket = "_secrets"
            } else if let first = firstByHash[e.sha256] {
                rule = .duplicate
                bucket = "_duplicates"
                notes.append("duplicate of \(first)")
            } else {
                firstByHash[e.sha256] = e.path
                if let category = Rules.category(forFileName: e.path) {
                    rule = .byExtension
                    bucket = category.rawValue
                } else {
                    rule = .other
                    bucket = Category.other.rawValue
                }
            }

            let dir = destRoot.appendingPathComponent(bucket, isDirectory: true)
            let (dest, renamed) = uniqueDestination(in: dir, name: e.path, isDirectory: e.kind == .dir, claimed: &claimed)
            if renamed { notes.append("renamed: name clash") }
            plan.append(PlanEntry(source: source, destination: dest.path, rule: rule, size: size,
                                  sha256: e.sha256, note: notes.joined(separator: "; ")))
        }
        return plan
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

    public static func encode(_ entries: [PlanEntry]) -> String {
        CSV.encode([header] + entries.map {
            [$0.source, $0.destination, $0.rule.rawValue, $0.size.map(String.init) ?? "", $0.sha256, $0.note]
        })
    }
}

public enum PlanSummary {
    static let flagNote = "contains credential-like files"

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
