import Foundation

/// One place for user-visible counts and sizes.
enum Format {
    /// One size format everywhere: "512 B", "8 KB", "1.2 MB".
    static func size(_ bytes: Int64) -> String {
        if bytes < 1000 { return "\(bytes) B" }
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: bytes)
    }
}
