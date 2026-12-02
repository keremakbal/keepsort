import Foundation

enum PathUtil {
    /// Resolves symlinks on the longest existing ancestor and appends the rest. Never touches disk beyond reads.
    static func resolvedLenient(_ url: URL) -> URL {
        let fm = FileManager.default
        var current = url.standardizedFileURL
        var tail: [String] = []
        while !fm.fileExists(atPath: current.path) {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            tail.insert(current.lastPathComponent, at: 0)
            current = parent
        }
        var resolved = current.resolvingSymlinksInPath()
        for part in tail { resolved.appendPathComponent(part) }
        return resolved
    }

    /// True if `child` equals `parent` or is below it. Case-insensitive: the default macOS volume is.
    static func isInside(_ child: URL, of parent: URL) -> Bool {
        let c = child.pathComponents.map { $0.lowercased() }
        let p = parent.pathComponents.map { $0.lowercased() }
        return c.count >= p.count && Array(c.prefix(p.count)) == p
    }

    static func exists(_ url: URL) -> Bool {
        // attributesOfItem uses lstat, so dangling symlinks count as existing.
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }
}
