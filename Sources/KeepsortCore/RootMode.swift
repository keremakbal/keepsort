import Foundation

/// `root`: the source folder is also the destination root (Downloads root mode). Recorded in the manifest.
public enum RunMode: String, Sendable { case normal, root }

public struct PlanFilters: Sendable {
    public var exclude: Set<String> = []
    public var olderThanDays: Int?
    public var now: Date = Date()
    public init(exclude: Set<String> = [], olderThanDays: Int? = nil, now: Date = Date()) {
        self.exclude = Set(exclude.map(RootMode.nameKey))
        self.olderThanDays = olderThanDays
        self.now = now
    }
}

public enum RootMode {
    /// Category folders that root mode never scans, moves or deduplicates against.
    static let reservedNames: Set<String> = Set(Category.allCases.map(\.rawValue) + ["_duplicates", "_secrets"])
    static let partialSuffixes = [".crdownload", ".download", ".part", ".partial", ".opdownload"]

    static func nameKey(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }
    static func isReserved(_ name: String) -> Bool { reservedNames.contains(nameKey(name)) }
    static func isPartialDownload(_ name: String) -> Bool { partialSuffixes.contains { nameKey(name).hasSuffix($0) } }

    /// Why a top-level entry is not scanned in root mode, or nil. Reserved names only count when they are real directories;
    /// anything else with a reserved name falls through so planning can stop with a clear error.
    static func scanSkipReason(name: String, isDirectory: Bool, exclude: Set<String>) -> String? {
        if exclude.contains(nameKey(name)) { return "excluded by option" }
        if isDirectory, isReserved(name) { return "reserved category folder" }
        if name.hasPrefix(".") { return "hidden" }
        if isPartialDownload(name) { return "partial download" }
        return nil
    }

    /// A reserved name that exists must be a real directory (lstat: no symlink, no file).
    static func requireRealDirectory(_ url: URL) throws {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return } // absent: will be created
        guard attrs[.type] as? FileAttributeType == .typeDirectory else {
            throw KeepsortError.reservedFolderNotDirectory(url.path)
        }
    }

    static func checkReservedFolders(in source: URL) throws {
        for name in reservedNames.sorted() { try requireRealDirectory(source.appendingPathComponent(name)) }
    }
}
