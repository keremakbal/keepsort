import Foundation

enum Mover {
    /// Atomic rename that fails if the destination exists (renamex_np with RENAME_EXCL). Never overwrites, even under a race.
    static func moveNoOverwrite(from: URL, to: URL) throws {
        var err: Int32 = 0
        let rc: Int32 = from.withUnsafeFileSystemRepresentation { f in
            to.withUnsafeFileSystemRepresentation { t in
                guard let f, let t else { err = EINVAL; return -1 }
                let r = renamex_np(f, t, UInt32(RENAME_EXCL))
                if r != 0 { err = errno }
                return r
            }
        }
        guard rc == 0 else {
            let reason = err == EEXIST ? "destination exists" : String(cString: strerror(err))
            throw KeepsortError.moveFailed(source: from.path, destination: to.path, reason: reason)
        }
    }

    /// Creates the destination's parent folder. `_secrets` is created with mode 700; existing folders are left alone.
    static func ensureParent(of destination: URL) throws {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent()
        if fm.fileExists(atPath: parent.path) { return }
        try fm.createDirectory(at: parent.deletingLastPathComponent(), withIntermediateDirectories: true)
        let attrs: [FileAttributeKey: Any]? = parent.lastPathComponent == "_secrets" ? [.posixPermissions: 0o700] : nil
        do {
            try fm.createDirectory(at: parent, withIntermediateDirectories: false, attributes: attrs)
        } catch {
            if !fm.fileExists(atPath: parent.path) { throw error }
        }
    }
}

public struct MoveLogEntry: Sendable, Equatable {
    public var timestamp: String
    public var source: String
    public var destination: String
    public var sha256: String
    public var size: Int64?
}

public enum MoveLog {
    static let header = ["timestamp", "source", "destination", "sha256", "size"]

    static func line(_ e: MoveLogEntry) -> String {
        CSV.encode([[e.timestamp, e.source, e.destination, e.sha256, e.size.map(String.init) ?? ""]])
    }

    /// A trailing line without newline (crash mid-write) is ignored and reported.
    public static func read(_ url: URL) throws -> (entries: [MoveLogEntry], truncatedTail: Bool) {
        guard let data = try? Data(contentsOf: url), var text = String(data: data, encoding: .utf8) else {
            throw KeepsortError.logMissing(url.path)
        }
        var truncated = false
        if !text.isEmpty, !text.hasSuffix("\n") {
            truncated = true
            if let idx = text.lastIndex(of: "\n") { text = String(text[...idx]) } else { text = "" }
        }
        let rows = try CSV.parse(text)
        guard rows.first == header else { throw KeepsortError.logInvalid("unexpected header") }
        let entries: [MoveLogEntry] = try rows.dropFirst().enumerated().map { i, r in
            guard r.count == header.count, r[1].hasPrefix("/"), r[2].hasPrefix("/") else {
                throw KeepsortError.logInvalid("bad row \(i + 2)")
            }
            return MoveLogEntry(timestamp: r[0], source: r[1], destination: r[2], sha256: r[3], size: Int64(r[4]))
        }
        return (entries, truncated)
    }
}

/// Append-only writer. Each entry is one write() followed by a full fsync.
final class MoveLogWriter {
    private let fd: Int32
    private var isClosed = false

    init(url: URL, appendToExisting: Bool) throws {
        let flags = appendToExisting ? (O_WRONLY | O_APPEND) : (O_WRONLY | O_APPEND | O_CREAT | O_EXCL)
        let opened: Int32 = url.withUnsafeFileSystemRepresentation { p in
            guard let p else { return -1 }
            return open(p, flags, 0o600)
        }
        if opened < 0 {
            if errno == EEXIST { throw KeepsortError.logExists(url.path) }
            throw KeepsortError.logWriteFailed(String(cString: strerror(errno)))
        }
        fd = opened
        if appendToExisting {
            try repairTail(url)
        } else {
            try write(CSV.encode([MoveLog.header]))
        }
    }

    deinit { close() }

    /// Idempotent: a second close would hit a descriptor another thread may already have reused.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        _ = Darwin.close(fd)
    }

    func append(_ entry: MoveLogEntry) throws { try write(MoveLog.line(entry)) }

    /// Cuts a partial last line left by a crash so the next entry starts on a fresh line.
    private func repairTail(_ url: URL) throws {
        guard let data = try? Data(contentsOf: url), !data.isEmpty, data.last != UInt8(ascii: "\n") else { return }
        let keep = (data.lastIndex(of: UInt8(ascii: "\n")).map { $0 + 1 }) ?? 0
        guard ftruncate(fd, off_t(keep)) == 0 else { throw KeepsortError.logWriteFailed(String(cString: strerror(errno))) }
    }

    private func write(_ text: String) throws {
        let bytes = Array(text.utf8)
        let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard n == bytes.count else { throw KeepsortError.logWriteFailed(String(cString: strerror(errno))) }
        if fcntl(fd, F_FULLFSYNC) == -1, fsync(fd) == -1 {
            throw KeepsortError.logWriteFailed(String(cString: strerror(errno)))
        }
    }
}
