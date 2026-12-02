import Foundation

public enum Category: String, Sendable, CaseIterable {
    case dmg, pkg, zip, doc, media, app, other
}

public enum Rules {
    /// Extension map for rule 4. Extensions are matched lowercase, last component only.
    /// "key" is deliberately absent from `doc`: credential rule 1 owns it.
    static let extensionMap: [String: Category] = {
        let groups: [(Category, [String])] = [
            (.dmg, ["dmg", "iso", "sparseimage"]),
            (.pkg, ["pkg", "mpkg"]),
            (.zip, ["zip", "tar", "gz", "tgz", "bz2", "xz", "zst", "7z", "rar"]),
            (.doc, ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers",
                    "txt", "rtf", "md", "csv", "tsv", "odt", "ods", "odp", "epub", "mobi", "azw3"]),
            (.media, ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tif", "tiff", "bmp", "svg", "dng",
                      "mp4", "mov", "m4v", "avi", "mkv", "webm",
                      "mp3", "m4a", "wav", "aac", "flac", "aiff", "ogg"]),
            (.app, ["app"]),
        ]
        var map: [String: Category] = [:]
        for (category, exts) in groups { for e in exts { map[e] = category } }
        return map
    }()

    static let credentialSuffixes = [".p8", ".pem", ".key", ".jks", ".p12", ".pfx"]
    static let credentialPrefixes = [".env.", "id_rsa", "id_ed25519"]

    /// Name-based credential detection, case-insensitive.
    public static func isCredentialLike(name: String) -> Bool {
        let lower = name.lowercased()
        if lower == "key.properties" || lower == ".env" { return true }
        if credentialSuffixes.contains(where: { lower.hasSuffix($0) }) { return true }
        if credentialPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        if lower.hasSuffix(".json"), lower.contains("adminsdk") { return true }
        // *recovery*codes*
        if let r = lower.range(of: "recovery"), lower[r.upperBound...].contains("codes") { return true }
        return false
    }

    // Content-based detection.
    static let contentExtensions: Set<String> = ["json", "txt", "yml", "yaml", "env", "properties"]
    static let contentMaxSize: Int64 = 1_048_576
    static let contentScanBytes = 64 * 1024
    public static let contentFlag = "credential-content"

    static func isContentScanCandidate(name: String, size: Int64?) -> Bool {
        guard let size, size <= contentMaxSize else { return false }
        return contentExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Private-key PEM block or a service-account JSON marker in the first 64 KB.
    static func isCredentialContent(_ data: Data) -> Bool {
        let text = String(decoding: data, as: UTF8.self)
        if text.contains("-----BEGIN"), text.contains("PRIVATE KEY") { return true }
        return text.range(of: "\"type\"\\s*:\\s*\"service_account\"", options: .regularExpression) != nil
    }

    static func scanContent(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: contentScanBytes) else { return false }
        return isCredentialContent(data)
    }

    // Duplicate keeper preference.
    /// True for stems ending in " copy", " copy N" or " (N)".
    static func hasCopyMarker(name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        return stem.range(of: "( copy( [0-9]+)?| \\([0-9]+\\))$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func category(forFileName name: String) -> Category? {
        let ext = (name as NSString).pathExtension.lowercased()
        return ext.isEmpty ? nil : extensionMap[ext]
    }
}
