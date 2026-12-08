import Foundation

public enum PlanProblemCode: Equatable, Hashable, Sendable {
    case skippedRowHasDestination
    case multipleSourceFolders(Int)
    case pathsNotAbsolute
    case notInManifest
    /// The manifest marks the item as skipped (symlink, unreadable...); `kind` is the manifest kind.
    case manifestSkipped(kind: String)
    case logDestinationDiffers
    case sourceGoneDestinationDiffers
    case sourceMissing
    case typeChanged
    case sizeChanged
    case modifiedChanged
    case destinationExists(path: String)
    case hashDiffers
    case duplicateDestination(other: String, path: String)
    case nestedDestination(path: String)
    case notInReservedFolder(path: String)
    case reservedNotRealFolder(path: String)
    case insideSource(path: String)
    case parentNotFolder(path: String)
    case differentVolume(path: String)
    case volumeUnknown(path: String)

    /// The text the CLI prints.
    public var english: String {
        switch self {
        case .skippedRowHasDestination: return "skipped row has a destination"
        case .multipleSourceFolders(let n): return "plan rows come from \(n) different source folders"
        case .pathsNotAbsolute: return "source and destination must be absolute paths"
        case .notInManifest: return "not in the manifest"
        case .manifestSkipped(let kind): return "manifest marks it skipped (\(kind))"
        case .logDestinationDiffers: return "log says it went to a different destination than the plan"
        case .sourceGoneDestinationDiffers: return "source is gone and the destination does not match the manifest"
        case .sourceMissing: return "source missing"
        case .typeChanged: return "type changed since the manifest"
        case .sizeChanged: return "size changed since the manifest"
        case .modifiedChanged: return "modified time changed since the manifest"
        case .destinationExists(let p): return "destination exists: \(p)"
        case .hashDiffers: return "sha256 differs from the manifest"
        case .duplicateDestination(let o, let p): return "duplicate destination: \(o) and \(p)"
        case .nestedDestination(let p): return "destination nested inside another destination: \(p)"
        case .notInReservedFolder(let p): return "destination must be directly inside a reserved category folder of the source: \(p)"
        case .reservedNotRealFolder(let p): return "reserved category name is not a real folder (symlink or file): \(p)"
        case .insideSource(let p): return "destination is inside the source folder: \(p)"
        case .parentNotFolder(let p): return "destination parent is not a folder: \(p)"
        case .differentVolume(let p): return "different volume: \(p)"
        case .volumeUnknown(let p): return "cannot determine the volume for \(p)"
        }
    }
}

public struct PlanProblem: Sendable, Equatable {
    /// The plan row (source path) this applies to, when there is one.
    public let source: String?
    public let code: PlanProblemCode
    let label: String

    /// Plain English description without the item name.
    public var message: String { code.english }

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
        func add(_ code: PlanProblemCode, source: String? = nil, label: String = "") {
            result.problems.append(PlanProblem(source: source, code: code, label: label))
        }

        let moving = plan.filter { $0.rule != .skipped }
        for r in plan where r.rule == .skipped {
            result.skippedRows += 1
            if !r.destination.isEmpty { add(.skippedRowHasDestination, source: r.source, label: r.source) }
        }

        // Source root: every moving row must be a direct child of one folder.
        let parents = Set(moving.map { URL(fileURLWithPath: $0.source).deletingLastPathComponent().path })
        if parents.count > 1 { add(.multipleSourceFolders(parents.count)) }
        let sourcePath = parents.sorted().first ?? ""
        let sourceRoot = parents.sorted().first.map { PathUtil.resolvedLenient(URL(fileURLWithPath: $0)) }

        for r in moving {
            let label = URL(fileURLWithPath: r.source).lastPathComponent
            guard r.source.hasPrefix("/"), r.destination.hasPrefix("/") else {
                add(.pathsNotAbsolute, source: r.source, label: label)
                continue
            }
            guard let m = manifest[label] else { add(.notInManifest, source: r.source, label: label); continue }
            guard m.kind == .file || m.kind == .dir else {
                add(.manifestSkipped(kind: m.kind.rawValue), source: r.source, label: label)
                continue
            }
            let src = URL(fileURLWithPath: r.source), dst = URL(fileURLWithPath: r.destination)

            if let logged = logBySource[r.source] {
                if logged.destination != r.destination {
                    add(.logDestinationDiffers, source: r.source, label: label)
                    continue
                }
                if PathUtil.exists(dst), !PathUtil.exists(src) { result.alreadyDone += 1; continue }
            }

            if resume, !PathUtil.exists(src), PathUtil.exists(dst) {
                if movedButUnlogged(dst: dst, manifest: m) {
                    result.recovered.append(r)
                } else {
                    add(.sourceGoneDestinationDiffers, source: r.source, label: label)
                }
                continue
            }

            let before = result.problems.count
            for code in sourceProblems(src, manifest: m) { add(code, source: r.source, label: label) }
            if PathUtil.exists(dst) { add(.destinationExists(path: r.destination), source: r.source, label: label) }
            if r.sha256 != m.sha256 { add(.hashDiffers, source: r.source, label: label) }
            if result.problems.count == before { result.pending.append(r) }
        }

        // Cross-row checks over every moving row.
        var seen: [String: String] = [:]
        for r in moving {
            let k = normalizedKey(r.destination)
            if let other = seen[k] {
                add(.duplicateDestination(other: other, path: "\(r.source) -> \(r.destination)"), source: r.source)
            } else {
                seen[k] = r.source
            }
        }
        for (k, owner) in seen {
            var comps = k.split(separator: "/").map(String.init)
            comps.removeLast()
            while !comps.isEmpty {
                if seen["/" + comps.joined(separator: "/")] != nil {
                    add(.nestedDestination(path: k), source: owner)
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
                        add(.notInReservedFolder(path: r.destination), source: r.source)
                        continue
                    }
                    if (try? RootMode.requireRealDirectory(rawParent)) == nil {
                        add(.reservedNotRealFolder(path: rawParent.path), source: r.source)
                        continue
                    }
                } else if PathUtil.isInside(dst, of: sourceRoot) {
                    add(.insideSource(path: r.destination), source: r.source)
                    continue
                }
                let parent = dst.deletingLastPathComponent()
                if let anc = nearestExisting(parent), !isDirectory(anc) {
                    add(.parentNotFolder(path: anc.path), source: r.source)
                }
                let dev: Int?
                if let cached = deviceByParent[parent.path] { dev = cached } else {
                    dev = try? deviceOf(parent)
                    if let dev { deviceByParent[parent.path] = dev }
                }
                if let srcDevice, let dev {
                    if srcDevice != dev { add(.differentVolume(path: r.destination), source: r.source) }
                } else {
                    add(.volumeUnknown(path: r.destination), source: r.source)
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
    private static func sourceProblems(_ src: URL, manifest m: ManifestEntry) -> [PlanProblemCode] {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: src.path) else { return [.sourceMissing] }
        var out: [PlanProblemCode] = []
        switch (m.kind, attrs[.type] as? FileAttributeType) {
        case (.file, .typeRegular?):
            if (attrs[.size] as? NSNumber)?.int64Value != m.size { out.append(.sizeChanged) }
        case (.dir, .typeDirectory?):
            break
        default:
            return [.typeChanged]
        }
        let mtime = (attrs[.modificationDate] as? Date).map(Inventory.formatMtime) ?? ""
        if mtime != m.mtime { out.append(.modifiedChanged) }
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

    /// `logURL`: the work folder's moves.log. When it exists the rows are checked as `apply --resume` checks them,
    /// so moves already done or done but unlogged are not problems.
    public func problems(for rows: [PlanEntry], logURL: URL? = nil, deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)) -> [PlanProblem] {
        result(for: rows, logURL: logURL, deviceOf: deviceOf).problems
    }

    func result(for rows: [PlanEntry], logURL: URL?, deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)) -> PlanCheckResult {
        var logBySource: [String: MoveLogEntry] = [:]
        let logPresent = logURL.map(PathUtil.exists) ?? false
        // An unreadable log gives no entries here; apply refuses it with its own error.
        if logPresent, let logURL, let read = try? MoveLog.read(logURL) {
            for e in read.entries { logBySource[e.source] = e }
        }
        return PlanChecker.check(plan: rows, manifest: manifest, rootMode: rootMode,
                                 logBySource: logBySource, resume: logPresent, deviceOf: deviceOf)
    }
}
