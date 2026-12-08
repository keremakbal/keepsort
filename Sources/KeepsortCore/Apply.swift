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
    /// Resume only: moves.log ended with a partial line (crash mid-write). It is ignored, and cut when the run executes.
    public let truncatedTail: Bool
    let appendToExistingLog: Bool
    /// Held from prepare until the run finishes (or this value is dropped).
    let lock: WorkFolderLock?
    let rootMode: Bool

    /// The number the user must type.
    public var moveCount: Int { rows.count }
    public var totalBytes: Int64 { rows.reduce(0) { $0 + ($1.size ?? 0) } }
    /// Moves per plan rule, for display.
    public var ruleCounts: [(rule: PlanRule, count: Int)] {
        PlanRule.allCases.filter { $0 != .skipped }.compactMap { r in
            let n = rows.filter { $0.rule == r }.count
            return n > 0 ? (r, n) : nil
        }
    }
    /// Moves that happened but were not logged (a crash); resume logs them.
    public var recoveredCount: Int { recovered.count }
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
    /// True when the run stopped early on request. Every completed move is logged; continue with resume or undo.
    public let cancelled: Bool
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
    public let kind: UndoSkipKind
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
        var truncatedTail = false
        if resume, logPresent {
            let read = try MoveLog.read(logURL)
            for e in read.entries { logBySource[e.source] = e }
            truncatedTail = read.truncatedTail
        }

        let checked = PlanChecker.check(plan: plan, manifest: manifest, rootMode: rootMode,
                                        logBySource: logBySource, resume: resume, deviceOf: deviceOf)
        let problems = checked.problems.map(\.text)
        let pending = checked.pending, recovered = checked.recovered
        let alreadyDone = checked.alreadyDone, skippedRows = checked.skippedRows

        if !problems.isEmpty { throw KeepsortError.validationFailed(problems) }
        return PreparedApply(rows: pending, recovered: recovered, alreadyDone: alreadyDone, skippedRows: skippedRows,
                             logURL: logURL, truncatedTail: truncatedTail, appendToExistingLog: resume && logPresent, lock: lock, rootMode: rootMode)
    }

    public static func executeApply(_ prepared: PreparedApply, control: RunControl = .none) throws -> ApplyResult {
        try runApply(prepared, hooks: ApplyHooks(), control: control)
    }

    static func runApply(_ p: PreparedApply, hooks: ApplyHooks, control: RunControl = .none) throws -> ApplyResult {
        defer { p.lock?.release() }
        let writer = try MoveLogWriter(url: p.logURL, appendToExisting: p.appendToExistingLog)
        defer { writer.close() }
        for r in p.recovered { try writer.append(logEntry(r)) }
        var moved = 0
        var bytes: Int64 = 0
        var cancelled = false
        for (i, r) in p.rows.enumerated() {
            // Cancellation is honoured only here, between moves; a move in flight always completes and is logged.
            if control.isCancelled() { cancelled = true; break }
            control.progress(i, p.rows.count)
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
        if !cancelled { control.progress(p.rows.count, p.rows.count) }
        return ApplyResult(moved: moved, recovered: p.recovered.count, bytes: bytes, cancelled: cancelled)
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
                skipped.append(UndoSkip(entry: e, reason: "destination missing (already restored?)", kind: .destinationMissing, isConflict: false))
                continue
            }
            if PathUtil.exists(src) {
                skipped.append(UndoSkip(entry: e, reason: "source exists again", kind: .sourceExists, isConflict: true))
                continue
            }
            guard isDirectory(src.deletingLastPathComponent()) else {
                skipped.append(UndoSkip(entry: e, reason: "source folder missing", kind: .sourceFolderMissing, isConflict: true))
                continue
            }
            do {
                try Mover.moveNoOverwrite(from: dst, to: src)
                restored += 1
            } catch {
                skipped.append(UndoSkip(entry: e, reason: error.localizedDescription, kind: .failed(error.localizedDescription), isConflict: true))
            }
        }
        var renamed: URL?
        if !p.entries.isEmpty, !p.truncatedTail, !skipped.contains(where: \.isConflict) {
            renamed = renameLog(p.logURL, prefix: "undone")
        }
        return UndoResult(restored: restored, skipped: skipped, renamedLog: renamed)
    }

    static func renameLog(_ log: URL, prefix: String) -> URL? {
        let stamp = Date().formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted))
        let dir = log.deletingLastPathComponent()
        for n in 0..<100 {
            let name = "moves.\(prefix)-\(stamp)\(n == 0 ? "" : "-\(n)").log"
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

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
