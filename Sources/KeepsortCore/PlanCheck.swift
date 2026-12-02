import Foundation

public struct PlanProblem: Sendable, Equatable {
    /// The plan row (source path) this applies to, when there is one.
    public let source: String?
    /// Plain description without the item name.
    public let message: String
    let label: String

    /// Flat text, as shown by the CLI.
    var text: String { label.isEmpty ? message : "\(label): \(message)" }
}

struct PlanCheckResult {
    var problems: [PlanProblem] = []
    var pending: [PlanEntry] = []
    var recovered: [PlanEntry] = []
    var alreadyDone = 0
    var skippedRows = 0
}

/// The one validation both `apply` and a UI use, so an edited plan is held to the same rules.
enum PlanChecker {
    static func check(
        plan: [PlanEntry], manifest: [String: ManifestEntry], rootMode: Bool,
        logBySource: [String: MoveLogEntry] = [:], resume: Bool = false,
        deviceOf: (URL) throws -> Int
    ) -> PlanCheckResult {
        var result = PlanCheckResult()
        func add(_ message: String, source: String? = nil, label: String = "") {
            result.problems.append(PlanProblem(source: source, message: message, label: label))
        }

        let moving = plan.filter { $0.rule != .skipped }
        for r in plan where r.rule == .skipped {
            result.skippedRows += 1
            if !r.destination.isEmpty { add("skipped row has a destination", source: r.source, label: r.source) }
        }

        // Source root: every moving row must be a direct child of one folder.
        let parents = Set(moving.map { URL(fileURLWithPath: $0.source).deletingLastPathComponent().path })
        if parents.count > 1 { add("plan rows come from \(parents.count) different source folders") }
        let sourcePath = parents.sorted().first ?? ""
        let sourceRoot = parents.sorted().first.map { PathUtil.resolvedLenient(URL(fileURLWithPath: $0)) }

        for r in moving {
            let label = URL(fileURLWithPath: r.source).lastPathComponent
            guard r.source.hasPrefix("/"), r.destination.hasPrefix("/") else {
                add("source and destination must be absolute paths", source: r.source, label: label)
                continue
            }
            guard let m = manifest[label] else { add("not in the manifest", source: r.source, label: label); continue }
            guard m.kind == .file || m.kind == .dir else {
                add("manifest marks it skipped (\(m.kind.rawValue))", source: r.source, label: label)
                continue
            }
            let src = URL(fileURLWithPath: r.source), dst = URL(fileURLWithPath: r.destination)

            if let logged = logBySource[r.source] {
                if logged.destination != r.destination {
                    add("log says it went to a different destination than the plan", source: r.source, label: label)
                    continue
                }
                if PathUtil.exists(dst), !PathUtil.exists(src) { result.alreadyDone += 1; continue }
            }

            if resume, !PathUtil.exists(src), PathUtil.exists(dst) {
                if movedButUnlogged(dst: dst, manifest: m) {
                    result.recovered.append(r)
                } else {
                    add("source is gone and the destination does not match the manifest", source: r.source, label: label)
                }
                continue
            }

            let before = result.problems.count
            for message in sourceProblems(src, manifest: m) { add(message, source: r.source, label: label) }
            if PathUtil.exists(dst) { add("destination exists: \(r.destination)", source: r.source, label: label) }
            if r.sha256 != m.sha256 { add("sha256 differs from the manifest", source: r.source, label: label) }
            if result.problems.count == before { result.pending.append(r) }
        }

        // Cross-row checks over every moving row.
        var seen: [String: String] = [:]
        for r in moving {
            let k = normalizedKey(r.destination)
            if let other = seen[k] {
                add("duplicate destination: \(other) and \(r.source) -> \(r.destination)", source: r.source)
            } else {
                seen[k] = r.source
            }
        }
        for (k, owner) in seen {
            var comps = k.split(separator: "/").map(String.init)
            comps.removeLast()
            while !comps.isEmpty {
                if seen["/" + comps.joined(separator: "/")] != nil {
                    add("destination nested inside another destination: \(k)", source: owner)
                    break
                }
                comps.removeLast()
            }
        }
        if let sourceRoot {
            var deviceByParent: [String: Int] = [:]
            let srcDevice = try? deviceOf(sourceRoot)
            for r in moving where r.destination.hasPrefix("/") {
                let dst = PathUtil.resolvedLenient(URL(fileURLWithPath: r.destination))
                if rootMode {
                    // Root mode: the only destination inside the source is <source>/<reserved folder>/<name>, a real directory.
                    let rawParent = URL(fileURLWithPath: r.destination).deletingLastPathComponent()
                    let okShape = rawParent.deletingLastPathComponent().path.lowercased() == sourcePath.lowercased()
                        && RootMode.isReserved(rawParent.lastPathComponent)
                    if !okShape {
                        add("destination must be directly inside a reserved category folder of the source: \(r.destination)", source: r.source)
                        continue
                    }
                    if (try? RootMode.requireRealDirectory(rawParent)) == nil {
                        add("reserved category name is not a real folder (symlink or file): \(rawParent.path)", source: r.source)
                        continue
                    }
                } else if PathUtil.isInside(dst, of: sourceRoot) {
                    add("destination is inside the source folder: \(r.destination)", source: r.source)
                    continue
                }
                let parent = dst.deletingLastPathComponent()
                if let anc = nearestExisting(parent), !isDirectory(anc) {
                    add("destination parent is not a folder: \(anc.path)", source: r.source)
                }
                let dev: Int?
                if let cached = deviceByParent[parent.path] { dev = cached } else {
                    dev = try? deviceOf(parent)
                    if let dev { deviceByParent[parent.path] = dev }
                }
                if let srcDevice, let dev {
                    if srcDevice != dev { add("different volume: \(r.destination)", source: r.source) }
                } else {
                    add("cannot determine the volume for \(r.destination)", source: r.source)
                }
            }
        }
        return result
    }

    static func normalizedKey(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }

    private static func nearestExisting(_ url: URL) -> URL? {
        var cur = url
        while !PathUtil.exists(cur) {
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { return nil }
            cur = parent
        }
        return cur
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Source must exist, have the manifest's type, size (files) and mtime.
    private static func sourceProblems(_ src: URL, manifest m: ManifestEntry) -> [String] {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: src.path) else { return ["source missing"] }
        var out: [String] = []
        switch (m.kind, attrs[.type] as? FileAttributeType) {
        case (.file, .typeRegular?):
            if (attrs[.size] as? NSNumber)?.int64Value != m.size { out.append("size changed since the manifest") }
        case (.dir, .typeDirectory?):
            break
        default:
            return ["type changed since the manifest"]
        }
        let mtime = (attrs[.modificationDate] as? Date).map(Inventory.formatMtime) ?? ""
        if mtime != m.mtime { out.append("modified time changed since the manifest") }
        return out
    }

    /// Crash between rename and log append: the destination holds exactly what the manifest describes.
    private static func movedButUnlogged(dst: URL, manifest m: ManifestEntry) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: dst.path) else { return false }
        let mtime = (attrs[.modificationDate] as? Date).map(Inventory.formatMtime) ?? ""
        guard mtime == m.mtime else { return false }
        switch (m.kind, attrs[.type] as? FileAttributeType) {
        case (.file, .typeRegular?):
            return (attrs[.size] as? NSNumber)?.int64Value == m.size && (try? Hashing.sha256Hex(of: dst)) == m.sha256
        case (.dir, .typeDirectory?):
            return true
        default:
            return false
        }
    }
}

/// Validates plan rows (for example after a user edit) with exactly the checks `apply` runs.
public struct PlanValidator: Sendable {
    private let manifest: [String: ManifestEntry]
    private let rootMode: Bool

    public init(manifestURL: URL) throws {
        guard let data = try? Data(contentsOf: manifestURL), let text = String(data: data, encoding: .utf8) else {
            throw KeepsortError.manifestMissing(manifestURL.path)
        }
        var top: [String: ManifestEntry] = [:]
        for e in try ManifestFile.decode(text) where !e.path.contains("/") { top[e.path] = e }
        manifest = top
        rootMode = ManifestFile.mode(of: text) == .root
    }

    public func problems(for rows: [PlanEntry], deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)) -> [PlanProblem] {
        PlanChecker.check(plan: rows, manifest: manifest, rootMode: rootMode, deviceOf: deviceOf).problems
    }
}
