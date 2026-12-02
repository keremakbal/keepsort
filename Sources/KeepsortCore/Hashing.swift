import CryptoKit
import Foundation

enum Hashing {
    static let chunkSize = 1 << 20

    /// Streams the file in chunks; memory use is bounded by `chunkSize`.
    static func sha256Hex(of url: URL, chunkSize: Int = Hashing.chunkSize) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let done: Bool = try autoreleasepool {
                guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { return true }
                hasher.update(data: data)
                return false
            }
            if done { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
