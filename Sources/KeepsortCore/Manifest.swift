import Foundation

public enum EntryKind: String, Sendable {
    case file, dir, symlink, other, unreadable
    /// Top-level entry deliberately not scanned (root mode: reserved, hidden, partial, excluded). Reason in `note`.
    case skipped
}

public struct ManifestEntry: Sendable, Equatable {
    public var path: String
    public var kind: EntryKind
    public var size: Int64?
    public var mtime: String
    public var sha256: String
    public var note: String
    public var flags: String

    public init(path: String, kind: EntryKind, size: Int64? = nil, mtime: String = "", sha256: String = "", note: String = "", flags: String = "") {
        self.path = path
        self.kind = kind
        self.size = size
        self.mtime = mtime
        self.sha256 = sha256
        self.note = note
        self.flags = flags
    }

    public var hasCredentialContent: Bool { flags == Rules.contentFlag }

    public var isSkipped: Bool { kind == .symlink || kind == .other || kind == .unreadable || kind == .skipped }
}

public enum Inventory {
    /// Read-only recursive scan. Symlinks are recorded, never followed. `.DS_Store` is ignored.
    /// `root`: Downloads root mode. `exclude` names are matched case-insensitively and only at the top level.
    public static func scan(source: URL, root: Bool = false, exclude: Set<String> = [], control: RunControl = .none) throws -> [ManifestEntry] {
        let fm = FileManager.default
        var entries: [ManifestEntry] = []
        let rootNames = try fm.contentsOfDirectory(atPath: source.path)
        let ctx = root ? ScanContext(exclude: Set(exclude.map(RootMode.nameKey))) : nil
        try walk(dir: source, rel: "", names: rootNames, into: &entries, fm: fm, root: ctx, control: control)
        control.progress(entries.count, entries.count)
        return entries
    }

    private struct ScanContext { let exclude: Set<String> }

    /// Millisecond precision, so a change within the same second is still detected.
    static func formatMtime(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    private static func walk(dir: URL, rel: String, names: [String], into entries: inout [ManifestEntry], fm: FileManager,
                             root: ScanContext? = nil, control: RunControl) throws {
        for name in names.sorted() where name != ".DS_Store" {
            if control.isCancelled() { throw KeepsortError.cancelled }
            control.progress(entries.count, 0)
            let url = dir.appendingPathComponent(name)
            let relPath = rel.isEmpty ? name : rel + "/" + name
            guard let attrs = try? fm.attributesOfItem(atPath: url.path) else {
                entries.append(ManifestEntry(path: relPath, kind: .unreadable, note: "skipped: cannot stat"))
                continue
            }
            let mtime = (attrs[.modificationDate] as? Date).map(formatMtime) ?? ""
            let type = attrs[.type] as? FileAttributeType
            if let root, rel.isEmpty,
               let reason = RootMode.scanSkipReason(name: name, isDirectory: type == .typeDirectory, exclude: root.exclude) {
                entries.append(ManifestEntry(path: relPath, kind: .skipped, mtime: mtime, note: "skipped: \(reason)"))
                continue
            }
            switch type {
            case .typeSymbolicLink:
                entries.append(ManifestEntry(path: relPath, kind: .symlink, mtime: mtime, note: "skipped: symlink not followed"))
            case .typeDirectory:
                if let children = try? fm.contentsOfDirectory(atPath: url.path) {
                    entries.append(ManifestEntry(path: relPath, kind: .dir, mtime: mtime))
                    try walk(dir: url, rel: relPath, names: children, into: &entries, fm: fm, control: control)
                } else {
                    entries.append(ManifestEntry(path: relPath, kind: .unreadable, mtime: mtime, note: "skipped: cannot list directory"))
                }
            case .typeRegular:
                let size = (attrs[.size] as? NSNumber)?.int64Value
                if let hash = try? Hashing.sha256Hex(of: url) {
                    let flagged = Rules.isContentScanCandidate(name: name, size: size) && Rules.scanContent(at: url)
                    entries.append(ManifestEntry(path: relPath, kind: .file, size: size, mtime: mtime, sha256: hash,
                                                 flags: flagged ? Rules.contentFlag : ""))
                } else {
                    entries.append(ManifestEntry(path: relPath, kind: .unreadable, size: size, mtime: mtime, note: "skipped: cannot read file"))
                }
            default:
                entries.append(ManifestEntry(path: relPath, kind: .other, mtime: mtime, note: "skipped: not a regular file"))
            }
        }
    }
}

public enum ManifestFile {
    static let header = ["path", "kind", "size", "mtime", "sha256", "note", "flags"]

    static let modePrefix = "#keepsort mode="

    /// First line `#keepsort mode=root` marks a root-mode manifest; normal manifests have no marker.
    public static func mode(of text: String) -> RunMode {
        text.hasPrefix(modePrefix + RunMode.root.rawValue) ? .root : .normal
    }

    public static func encode(_ entries: [ManifestEntry], mode: RunMode = .normal) -> String {
        (mode == .root ? modePrefix + "root\n" : "") + encodeRows(entries)
    }

    private static func encodeRows(_ entries: [ManifestEntry]) -> String {
        let rows = [header] + entries.map {
            [$0.path, $0.kind.rawValue, $0.size.map(String.init) ?? "", $0.mtime, $0.sha256, $0.note, $0.flags]
        }
        return CSV.encode(rows)
    }

    public static func decode(_ text: String) throws -> [ManifestEntry] {
        var body = Substring(text)
        if body.hasPrefix(modePrefix), let nl = body.firstIndex(of: "\n") { body = body[body.index(after: nl)...] }
        let rows = try CSV.parse(String(body))
        guard rows.first == header else { throw KeepsortError.manifestInvalid("unexpected header") }
        return try rows.dropFirst().enumerated().map { index, r in
            guard r.count == header.count, let kind = EntryKind(rawValue: r[1]) else {
                throw KeepsortError.manifestInvalid("bad row \(index + 2)")
            }
            return ManifestEntry(path: r[0], kind: kind, size: Int64(r[2]), mtime: r[3], sha256: r[4], note: r[5], flags: r[6])
        }
    }
}
