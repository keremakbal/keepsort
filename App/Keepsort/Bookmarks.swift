import Foundation

/// Which folder a security-scoped bookmark belongs to.
enum FolderRole: String, CaseIterable, Sendable {
    case source, destination, work
}

/// Persists security-scoped bookmarks so the sandboxed app keeps access to folders the user picked.
enum BookmarkStore {
    static func save(_ url: URL, for role: FolderRole) throws {
        let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: key(role))
    }

    /// Returns nil if there is no bookmark or it no longer resolves. A stale bookmark is refreshed.
    static func load(_ role: FolderRole) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key(role)) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale { try? save(url, for: role) }
        return url
    }

    static func clear(_ role: FolderRole) { UserDefaults.standard.removeObject(forKey: key(role)) }

    private static func key(_ role: FolderRole) -> String { "bookmark.\(role.rawValue)" }
}
