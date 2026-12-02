import Foundation

public enum Confirmation {
    /// The user must type the exact entry count.
    public static func matches(_ input: String?, expected: Int) -> Bool {
        input?.trimmingCharacters(in: .whitespacesAndNewlines) == String(expected)
    }
}

public struct PreparedApply: Sendable {
    public let rows: [PlanEntry]
    let recovered: [PlanEntry]
    public let alreadyDone: Int
    public let skippedRows: Int
    public let logURL: URL
    let appendToExistingLog: Bool
    /// Held from prepare until the run finishes (or this value is dropped).
    let lock: WorkFolderLock?
    let rootMode: Bool

    /// The number the user must type.
    public var moveCount: Int { rows.count }
    public var totalBytes: Int64 { rows.reduce(0) { $0 + ($1.size ?? 0) } }
    public var hasWork: Bool { !rows.isEmpty || !recovered.isEmpty }

    public func summaryLines() -> [String] {
        var out = ["Apply: \(rows.count) moves, \(totalBytes) bytes"]
        for rule in PlanRule.allCases where rule != .skipped {
            let n = rows.filter { $0.rule == rule }.count
            if n > 0 { out.append("  \(rule.rawValue): \(n)") }
        }
        out.append("  already done: \(alreadyDone), recovered (moved but unlogged): \(recovered.count), skipped rows: \(skippedRows)")
        return out
    }
}

public struct ApplyResult: Sendable {
    public let moved: Int
    public let recovered: Int
    public let bytes: Int64
}

struct ApplyHooks {
    var beforeMove: (Int) throws -> Void = { _ in }
    var afterMoveBeforeLog: (Int) throws -> Void = { _ in }
}

public struct PreparedUndo: Sendable {
    public let entries: [MoveLogEntry]
    public let logURL: URL
    public let truncatedTail: Bool
    var lock: WorkFolderLock? = nil
    /// The number the user must type.
    public var count: Int { entries.count }
}

public struct UndoSkip: Sendable {
    public let entry: MoveLogEntry
    public let reason: String
    /// True when the skip is a real conflict; false when the entry was already restored.
    public let isConflict: Bool
}

public struct UndoResult: Sendable {
    public let restored: Int
    public let skipped: [UndoSkip]
    /// Set when every entry was restored or already restored: the log was renamed to moves.undone-<timestamp>.log.
    public let renamedLog: URL?
}

extension Workflow {
    public static let logName = "moves.log"

    // MARK: apply

    public static func prepareApply(
        planURL: URL?, manifestURL: URL?, outDir: URL?, resume: Bool,
        deviceOf: (URL) throws -> Int = VolumeCheck.device(of:)
    ) throws -> PreparedApply {
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        let planURL = planURL ?? out.appendingPathComponent(planName)
        let manifestURL = manifestURL ?? out.appendingPathComponent(manifestName)
        let logURL = out.appendingPathComponent(logName)
        let lock = try WorkFolderLock.acquire(in: out)

        let logPresent = PathUtil.exists(logURL)
        if logPresent, !resume { throw KeepsortError.logExists(logURL.path) }

        guard let planData = try? Data(contentsOf: planURL), let planText = String(data: planData, encoding: .utf8) else {
            throw KeepsortError.planMissing(planURL.path)
        }
        guard let manData = try? Data(contentsOf: manifestURL), let manText = String(data: manData, encoding: .utf8) else {
            throw KeepsortError.manifestMissing(manifestURL.path)
        }
        let plan = try PlanFile.decode(planText)
        var manifest: [String: ManifestEntry] = [:]
        for e in try ManifestFile.decode(manText) where !e.path.contains("/") { manifest[e.path] = e }
        let rootMode = ManifestFile.mode(of: manText) == .root

        var logBySource: [String: MoveLogEntry] = [:]
        if resume, logPresent {
            for e in try MoveLog.read(logURL).entries { logBySource[e.source] = e }
        }

        var problems: [String] = []
        var pending: [PlanEntry] = []
        var recovered: [PlanEntry] = []
        var alreadyDone = 0
        var skippedRows = 0

        let moving = plan.filter { $0.rule != .skipped }
        for r in plan where r.rule == .skipped {
            skippedRows += 1
            if !r.destination.isEmpty { problems.append("\(r.source): skipped row has a destination") }
        }

        // Source root: every moving row must be a direct child of one folder.
        let parents = Set(moving.map { URL(fileURLWithPath: $0.source).deletingLastPathComponent().path })
        if parents.count > 1 { problems.append("plan rows come from \(parents.count) different source folders") }
        let sourceRoot = parents.sorted().first.map { PathUtil.resolvedLenient(URL(fileURLWithPath: $0)) }

        for r in moving {
            let label = URL(fileURLWithPath: r.source).lastPathComponent
            guard r.source.hasPrefix("/"), r.destination.hasPrefix("/") else {
                problems.append("\(label): source and destination must be absolute paths")
                continue
            }
            guard let m = manifest[label] else { problems.append("\(label): not in the manifest"); continue }
            guard m.kind == .file || m.kind == .dir else { problems.append("\(label): manifest marks it skipped (\(m.kind.rawValue))"); continue }
            let src = URL(fileURLWithPath: r.source), dst = URL(fileURLWithPath: r.destination)

            if let logged = logBySource[r.source] {
                if logged.destination != r.destination {
                    problems.append("\(label): log says it went to a different destination than the plan")
                    continue
                }
                if PathUtil.exists(dst), !PathUtil.exists(src) { alreadyDone += 1; continue }
            }

            if resume, !PathUtil.exists(src), PathUtil.exists(dst) {
                if movedButUnlogged(dst: dst, row: r, manifest: m) {
                    recovered.append(r)
                } else {
                    problems.append("\(label): source is gone and the destination does not match the manifest")
                }
                continue
            }

            let before = problems.count
            checkSource(src, label: label, manifest: m, problems: &problems)
            if PathUtil.exists(dst) { problems.append("\(label): destination exists: \(r.destination)") }
            if r.sha256 != m.sha256 { problems.append("\(label): sha256 differs from the manifest") }
            if problems.count == before { pending.append(r) }
        }

        // Cross-row checks over every moving row.
        var seen: [String: String] = [:]
        for r in moving {
            let k = normalizedKey(r.destination)
            if let other = seen[k] {
                problems.append("duplicate destination: \(other) and \(r.source) -> \(r.destination)")
            } else {
                seen[k] = r.source
            }
        }
        for k in seen.keys {
            var comps = k.split(separator: "/").map(String.init)
            comps.removeLast()
            while !comps.isEmpty {
                if seen["/" + comps.joined(separator: "/")] != nil { problems.append("destination nested inside another destination: \(k)"); break }
                comps.removeLast()
            }
        }
        if let sourceRoot {
            var deviceByParent: [String: Int] = [:]
            let srcDevice = try? deviceOf(sourceRoot)
            let sourcePath = parents.sorted().first ?? ""
            for r in moving where r.destination.hasPrefix("/") {
                let dst = PathUtil.resolvedLenient(URL(fileURLWithPath: r.destination))
                if rootMode {
                    // Root mode: the only destination inside the source is <source>/<reserved folder>/<name>, a real directory.
                    let rawParent = URL(fileURLWithPath: r.destination).deletingLastPathComponent()
                    let okShape = rawParent.deletingLastPathComponent().path.lowercased() == sourcePath.lowercased()
                        && RootMode.isReserved(rawParent.lastPathComponent)
                    if !okShape {
                        problems.append("destination must be directly inside a reserved category folder of the source: \(r.destination)")
                        continue
                    }
                    if (try? RootMode.requireRealDirectory(rawParent)) == nil {
                        problems.append("reserved category name is not a real folder (symlink or file): \(rawParent.path)")
                        continue
                    }
                } else if PathUtil.isInside(dst, of: sourceRoot) {
                    problems.append("destination is inside the source folder: \(r.destination)")
                    continue
                }
                let parent = dst.deletingLastPathComponent()
                if let anc = nearestExisting(parent), !isDirectory(anc) {
                    problems.append("destination parent is not a folder: \(anc.path)")
                }
                let dev: Int?
                if let cached = deviceByParent[parent.path] { dev = cached } else {
                    dev = try? deviceOf(parent)
                    if let dev { deviceByParent[parent.path] = dev }
                }
                if let srcDevice, let dev {
                    if srcDevice != dev { problems.append("different volume: \(r.destination)") }
                } else {
                    problems.append("cannot determine the volume for \(r.destination)")
                }
            }
        }

        if !problems.isEmpty { throw KeepsortError.validationFailed(problems) }
        return PreparedApply(rows: pending, recovered: recovered, alreadyDone: alreadyDone, skippedRows: skippedRows,
                             logURL: logURL, appendToExistingLog: resume && logPresent, lock: lock, rootMode: rootMode)
    }

    public static func executeApply(_ prepared: PreparedApply) throws -> ApplyResult {
        try runApply(prepared, hooks: ApplyHooks())
    }

    static func runApply(_ p: PreparedApply, hooks: ApplyHooks) throws -> ApplyResult {
        defer { p.lock?.release() }
        let writer = try MoveLogWriter(url: p.logURL, appendToExisting: p.appendToExistingLog)
        defer { writer.close() }
        for r in p.recovered { try writer.append(logEntry(r)) }
        var moved = 0
        var bytes: Int64 = 0
        for (i, r) in p.rows.enumerated() {
            try hooks.beforeMove(i)
            let src = URL(fileURLWithPath: r.source), dst = URL(fileURLWithPath: r.destination)
            try Mover.ensureParent(of: dst)
            if p.rootMode { try RootMode.requireRealDirectory(dst.deletingLastPathComponent()) } // re-checked right before each move
            try Mover.moveNoOverwrite(from: src, to: dst)
            try hooks.afterMoveBeforeLog(i)
            try writer.append(logEntry(r))
            moved += 1
            bytes += r.size ?? 0
        }
        return ApplyResult(moved: moved, recovered: p.recovered.count, bytes: bytes)
    }

    // MARK: undo

    public static func prepareUndo(logURL: URL?, outDir: URL?) throws -> PreparedUndo {
        let out = PathUtil.resolvedLenient(outDir ?? defaultOutDirectory())
        let url = logURL ?? out.appendingPathComponent(logName)
        let lock = try WorkFolderLock.acquire(in: url.deletingLastPathComponent())
        guard PathUtil.exists(url) else { throw KeepsortError.logMissing(url.path) }
        let (entries, truncated) = try MoveLog.read(url)
        return PreparedUndo(entries: entries, logURL: url, truncatedTail: truncated, lock: lock)
    }

    /// Reverse order. Moves back only if the destination exists and the source does not. Never overwrites; safe to repeat.
    /// When nothing conflicted, the log is renamed so a fresh apply can start; otherwise it is kept.
    public static func executeUndo(_ p: PreparedUndo) throws -> UndoResult {
        defer { p.lock?.release() }
        var restored = 0
        var skipped: [UndoSkip] = []
        for e in p.entries.reversed() {
            let src = URL(fileURLWithPath: e.source), dst = URL(fileURLWithPath: e.destination)
            if !PathUtil.exists(dst) {
                skipped.append(UndoSkip(entry: e, reason: "destination missing (already restored?)", isConflict: false))
                continue
            }
            if PathUtil.exists(src) {
                skipped.append(UndoSkip(entry: e, reason: "source exists again", isConflict: true))
                continue
            }
            guard isDirectory(src.deletingLastPathComponent()) else {
                skipped.append(UndoSkip(entry: e, reason: "source folder missing", isConflict: true))
                continue
            }
            do {
                try Mover.moveNoOverwrite(from: dst, to: src)
                restored += 1
            } catch {
                skipped.append(UndoSkip(entry: e, reason: error.localizedDescription, isConflict: true))
            }
        }
        var renamed: URL?
        if !p.entries.isEmpty, !p.truncatedTail, !skipped.contains(where: \.isConflict) {
            renamed = renameUndoneLog(p.logURL)
        }
        return UndoResult(restored: restored, skipped: skipped, renamedLog: renamed)
    }

    private static func renameUndoneLog(_ log: URL) -> URL? {
        let stamp = Date().formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted))
        let dir = log.deletingLastPathComponent()
        for n in 0..<100 {
            let name = "moves.undone-\(stamp)\(n == 0 ? "" : "-\(n)").log"
            let target = dir.appendingPathComponent(name)
            if (try? Mover.moveNoOverwrite(from: log, to: target)) != nil { return target }
            if !PathUtil.exists(log) { return nil }
        }
        return nil
    }

    // MARK: helpers

    private static func logEntry(_ r: PlanEntry) -> MoveLogEntry {
        MoveLogEntry(timestamp: Date().formatted(Date.ISO8601FormatStyle()), source: r.source,
                     destination: r.destination, sha256: r.sha256, size: r.size)
    }

    private static func normalizedKey(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }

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
    private static func checkSource(_ src: URL, label: String, manifest m: ManifestEntry, problems: inout [String]) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: src.path) else {
            problems.append("\(label): source missing")
            return
        }
        let type = attrs[.type] as? FileAttributeType
        switch (m.kind, type) {
        case (.file, .typeRegular?):
            if (attrs[.size] as? NSNumber)?.int64Value != m.size { problems.append("\(label): size changed since the manifest") }
        case (.dir, .typeDirectory?):
            break
        default:
            problems.append("\(label): type changed since the manifest")
            return
        }
        let mtime = (attrs[.modificationDate] as? Date).map(Inventory.formatMtime) ?? ""
        if mtime != m.mtime { problems.append("\(label): modified time changed since the manifest") }
    }

    /// Crash between rename and log append: the destination holds exactly what the manifest describes.
    private static func movedButUnlogged(dst: URL, row: PlanEntry, manifest m: ManifestEntry) -> Bool {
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
