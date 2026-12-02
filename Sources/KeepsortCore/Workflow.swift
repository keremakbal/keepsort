import Foundation

public struct InventoryResult: Sendable {
    public let manifestURL: URL
    public let entries: [ManifestEntry]
    public var skipped: Int { entries.filter(\.isSkipped).count }
}

public struct PlanResult: Sendable {
    public let planURL: URL
    public let entries: [PlanEntry]
}

public enum Workflow {
    public static let manifestName = "manifest.csv"
    public static let planName = "plan.csv"

    /// Default output location, outside any repo or source folder.
    public static func defaultOutDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("keepsort", isDirectory: true)
    }

    public static func inventory(source: URL, outDir: URL?, replace: Bool, root: Bool = false, exclude: [String] = [], control: RunControl = .none) throws -> InventoryResult {
        if !root, !exclude.isEmpty { throw KeepsortError.rootOnlyOption("--exclude") }
        let src = try resolveSource(source)
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        guard !PathUtil.isInside(out, of: src) else { throw KeepsortError.outputInsideSource }
        let manifestURL = out.appendingPathComponent(manifestName)
        // Replacing outputs needs the work folder lock; a fresh write does not.
        let lock = replace ? try WorkFolderLock.acquire(in: out) : nil
        defer { lock?.release() }
        if replace, hasOpenRun(in: out) { throw KeepsortError.openRunBlocksReplace(out.appendingPathComponent(logName).path) }
        try OutputFile.ensureWritable(manifestURL, replace: replace)

        let entries = try Inventory.scan(source: src, root: root, exclude: Set(exclude), control: control)
        try OutputFile.write(ManifestFile.encode(entries, mode: root ? .root : .normal), to: manifestURL, replace: replace)
        return InventoryResult(manifestURL: manifestURL, entries: entries)
    }

    public static func plan(
        source: URL, dest: URL?, outDir: URL?, replace: Bool,
        root: Bool = false, exclude: [String] = [], olderThanDays: Int? = nil, now: Date = Date(),
        deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)
    ) throws -> PlanResult {
        if !root {
            if !exclude.isEmpty { throw KeepsortError.rootOnlyOption("--exclude") }
            if olderThanDays != nil { throw KeepsortError.rootOnlyOption("--older-than") }
        }
        let src = try resolveSource(source)
        let dst: URL
        if root {
            if let dest, PathUtil.resolvedLenient(dest).path.lowercased() != src.path.lowercased() {
                throw KeepsortError.rootDestinationMustBeSource
            }
            dst = src
            try RootMode.checkReservedFolders(in: src)
        } else {
            guard let dest else { throw KeepsortError.destinationRequired }
            dst = PathUtil.resolvedLenient(dest)
            guard !PathUtil.isInside(dst, of: src) else { throw KeepsortError.destinationInsideSource }
        }
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        guard !PathUtil.isInside(out, of: src) else { throw KeepsortError.outputInsideSource }
        try VolumeCheck.ensureSameVolume(sourceDevice: deviceOf(src), destDevice: deviceOf(dst))

        let planURL = out.appendingPathComponent(planName)
        let lock = replace ? try WorkFolderLock.acquire(in: out) : nil
        defer { lock?.release() }
        if replace, hasOpenRun(in: out) { throw KeepsortError.openRunBlocksReplace(out.appendingPathComponent(logName).path) }
        try OutputFile.ensureWritable(planURL, replace: replace)

        let manifestURL = out.appendingPathComponent(manifestName)
        guard let data = try? Data(contentsOf: manifestURL), let text = String(data: data, encoding: .utf8) else {
            throw KeepsortError.manifestMissing(manifestURL.path)
        }
        let manifest = try ManifestFile.decode(text)
        let manifestMode = ManifestFile.mode(of: text)
        if manifestMode == .root, !root {
            throw KeepsortError.modeMismatch("This manifest was made with --root. Pass --root to plan, or run inventory again without it.")
        }
        if manifestMode == .normal, root {
            throw KeepsortError.modeMismatch("This manifest was not made with --root. Run inventory --root first.")
        }
        for e in manifest where !e.path.contains("/") {
            guard PathUtil.exists(src.appendingPathComponent(e.path)) else { throw KeepsortError.staleManifest(e.path) }
        }

        let filters = PlanFilters(exclude: Set(exclude), olderThanDays: olderThanDays, now: now)
        let entries = Planner(sourceRoot: src, destRoot: dst, filters: filters).build(manifest: manifest)
        try OutputFile.write(PlanFile.encode(entries), to: planURL, replace: replace)
        return PlanResult(planURL: planURL, entries: entries)
    }

    private static func resolveSource(_ source: URL) throws -> URL {
        let resolved = source.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue else {
            throw KeepsortError.notADirectory(source.path)
        }
        return resolved
    }
}

enum OutputFile {
    static func ensureWritable(_ url: URL, replace: Bool) throws {
        if !replace, PathUtil.exists(url) { throw KeepsortError.outputExists(url.path) }
    }

    static func write(_ text: String, to url: URL, replace: Bool) throws {
        try ensureWritable(url, replace: replace)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
