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

    static let credentialSuffixes = [".p8", ".pem", ".key", ".jks", ".p12"]

    public static func isCredentialLike(name: String) -> Bool {
        let lower = name.lowercased()
        return lower == "key.properties" || credentialSuffixes.contains { lower.hasSuffix($0) }
    }

    public static func category(forFileName name: String) -> Category? {
        let ext = (name as NSString).pathExtension.lowercased()
        return ext.isEmpty ? nil : extensionMap[ext]
    }
}
