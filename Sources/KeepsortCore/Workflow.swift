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

    public static func inventory(source: URL, outDir: URL?, replace: Bool) throws -> InventoryResult {
        let src = try resolveSource(source)
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        guard !PathUtil.isInside(out, of: src) else { throw KeepsortError.outputInsideSource }
        let manifestURL = out.appendingPathComponent(manifestName)
        // Replacing outputs needs the work folder lock; a fresh write does not.
        let lock = replace ? try WorkFolderLock.acquire(in: out) : nil
        defer { lock?.release() }
        try OutputFile.ensureWritable(manifestURL, replace: replace)

        let entries = try Inventory.scan(source: src)
        try OutputFile.write(ManifestFile.encode(entries), to: manifestURL, replace: replace)
        return InventoryResult(manifestURL: manifestURL, entries: entries)
    }

    public static func plan(
        source: URL, dest: URL, outDir: URL?, replace: Bool,
        deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)
    ) throws -> PlanResult {
        let src = try resolveSource(source)
        let dst = PathUtil.resolvedLenient(dest)
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        guard !PathUtil.isInside(dst, of: src) else { throw KeepsortError.destinationInsideSource }
        guard !PathUtil.isInside(out, of: src) else { throw KeepsortError.outputInsideSource }
        try VolumeCheck.ensureSameVolume(sourceDevice: deviceOf(src), destDevice: deviceOf(dst))

        let planURL = out.appendingPathComponent(planName)
        let lock = replace ? try WorkFolderLock.acquire(in: out) : nil
        defer { lock?.release() }
        try OutputFile.ensureWritable(planURL, replace: replace)

        let manifestURL = out.appendingPathComponent(manifestName)
        guard let data = try? Data(contentsOf: manifestURL), let text = String(data: data, encoding: .utf8) else {
            throw KeepsortError.manifestMissing(manifestURL.path)
        }
        let manifest = try ManifestFile.decode(text)
        for e in manifest where !e.path.contains("/") {
            guard PathUtil.exists(src.appendingPathComponent(e.path)) else { throw KeepsortError.staleManifest(e.path) }
        }

        let entries = Planner(sourceRoot: src, destRoot: dst).build(manifest: manifest)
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
