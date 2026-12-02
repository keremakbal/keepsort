import Foundation

/// Exclusive, non-blocking flock on `<work folder>/.lock`. Held until `release()` or deallocation; the OS drops it
/// if the process dies, so there is never a stale lock to clean up.
public final class WorkFolderLock: @unchecked Sendable {
    public static let fileName = ".lock"
    private var fd: Int32

    private init(fd: Int32) { self.fd = fd }

    deinit { release() }

    /// Returns nil if the folder does not exist (nothing to protect yet). Throws `runAlreadyOpen` if another holder has it.
    public static func acquire(in folder: URL) throws -> WorkFolderLock? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let url = folder.appendingPathComponent(fileName)
        let fd: Int32 = url.withUnsafeFileSystemRepresentation { p in
            guard let p else { return -1 }
            return open(p, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        }
        guard fd >= 0 else { throw KeepsortError.lockFailed(String(cString: strerror(errno))) }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let err = errno
            _ = Darwin.close(fd)
            throw err == EWOULDBLOCK ? KeepsortError.runAlreadyOpen : KeepsortError.lockFailed(String(cString: strerror(err)))
        }
        return WorkFolderLock(fd: fd)
    }

    /// Idempotent.
    public func release() {
        guard fd >= 0 else { return }
        _ = flock(fd, LOCK_UN)
        _ = Darwin.close(fd)
        fd = -1
    }
}
