import Foundation

public enum EntryKind: String, Sendable {
    case file, dir, symlink, other, unreadable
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

    public var isSkipped: Bool { kind == .symlink || kind == .other || kind == .unreadable }
}

public enum Inventory {
    /// Read-only recursive scan. Symlinks are recorded, never followed. `.DS_Store` is ignored.
    public static func scan(source: URL) throws -> [ManifestEntry] {
        let fm = FileManager.default
        var entries: [ManifestEntry] = []
        let rootNames = try fm.contentsOfDirectory(atPath: source.path)
        walk(dir: source, rel: "", names: rootNames, into: &entries, fm: fm)
        return entries
    }

    /// Millisecond precision, so a change within the same second is still detected.
    static func formatMtime(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    private static func walk(dir: URL, rel: String, names: [String], into entries: inout [ManifestEntry], fm: FileManager) {
        for name in names.sorted() where name != ".DS_Store" {
            let url = dir.appendingPathComponent(name)
            let relPath = rel.isEmpty ? name : rel + "/" + name
            guard let attrs = try? fm.attributesOfItem(atPath: url.path) else {
                entries.append(ManifestEntry(path: relPath, kind: .unreadable, note: "skipped: cannot stat"))
                continue
            }
            let mtime = (attrs[.modificationDate] as? Date).map(formatMtime) ?? ""
            switch attrs[.type] as? FileAttributeType {
            case .typeSymbolicLink:
                entries.append(ManifestEntry(path: relPath, kind: .symlink, mtime: mtime, note: "skipped: symlink not followed"))
            case .typeDirectory:
                if let children = try? fm.contentsOfDirectory(atPath: url.path) {
                    entries.append(ManifestEntry(path: relPath, kind: .dir, mtime: mtime))
                    walk(dir: url, rel: relPath, names: children, into: &entries, fm: fm)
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

    public static func encode(_ entries: [ManifestEntry]) -> String {
        let rows = [header] + entries.map {
            [$0.path, $0.kind.rawValue, $0.size.map(String.init) ?? "", $0.mtime, $0.sha256, $0.note, $0.flags]
        }
        return CSV.encode(rows)
    }

    public static func decode(_ text: String) throws -> [ManifestEntry] {
        let rows = try CSV.parse(text)
        guard rows.first == header else { throw KeepsortError.manifestInvalid("unexpected header") }
        return try rows.dropFirst().enumerated().map { index, r in
            guard r.count == header.count, let kind = EntryKind(rawValue: r[1]) else {
                throw KeepsortError.manifestInvalid("bad row \(index + 2)")
            }
            return ManifestEntry(path: r[0], kind: kind, size: Int64(r[2]), mtime: r[3], sha256: r[4], note: r[5], flags: r[6])
        }
    }
}
