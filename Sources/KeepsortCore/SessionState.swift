import Foundation

/// What the work folder holds, judged against the folders the user has chosen now.
public enum SessionState: Sendable, Equatable {
    case fresh
    /// A manifest from this source, no plan yet.
    case scanned
    /// A plan for this source and destination, nothing applied.
    case planned(rows: Int)
    /// A move log exists: `logged` moves done of `planned` moving rows. logged < planned means interrupted.
    case applied(logged: Int, planned: Int)
    /// Files from a different run. Shown as such; the app starts fresh and never reuses them.
    case unrelated(reason: UnrelatedReason)
}

extension Workflow {
    /// Read-only. Manifest and plan must agree with the chosen source, destination and mode, or the run is unrelated.
    public static func inspectSession(workFolder: URL, source: URL, destination: URL?, root: Bool) -> SessionState {
        let out = PathUtil.resolvedLenient(workFolder)
        let manifestURL = out.appendingPathComponent(manifestName)
        let planURL = out.appendingPathComponent(planName)
        let logURL = out.appendingPathComponent(logName)
        let hasManifest = PathUtil.exists(manifestURL), hasPlan = PathUtil.exists(planURL), hasLog = PathUtil.exists(logURL)
        if !hasManifest, !hasPlan, !hasLog { return .fresh }
        let src = PathUtil.resolvedLenient(source)

        guard hasManifest, let mdata = try? Data(contentsOf: manifestURL), let mtext = String(data: mdata, encoding: .utf8),
              let manifest = try? ManifestFile.decode(mtext) else {
            return .unrelated(reason: .manifestUnreadable)
        }
        if (ManifestFile.mode(of: mtext) == .root) != root {
            return .unrelated(reason: root ? .previousWasNotInPlace : .previousWasInPlace)
        }
        for e in manifest where !e.path.contains("/") {
            if !PathUtil.exists(src.appendingPathComponent(e.path)) && !hasLog {
                return .unrelated(reason: .itemsNotInFolder)
            }
        }
        guard hasPlan else { return hasLog ? .unrelated(reason: .logWithoutPlan) : .scanned }
        guard let pdata = try? Data(contentsOf: planURL), let ptext = String(data: pdata, encoding: .utf8),
              let plan = try? PlanFile.decode(ptext) else {
            return .unrelated(reason: .planUnreadable)
        }
        let moving = plan.filter { $0.rule != .skipped }
        let dst = destination.map { PathUtil.resolvedLenient($0) }
        for r in moving {
            let parent = PathUtil.resolvedLenient(URL(fileURLWithPath: r.source).deletingLastPathComponent())
            guard parent.path == src.path else { return .unrelated(reason: .differentSource) }
            if root {
                let folder = URL(fileURLWithPath: r.destination).deletingLastPathComponent()
                guard folder.deletingLastPathComponent().path.lowercased() == src.path.lowercased() else {
                    return .unrelated(reason: .differentDestination)
                }
            } else {
                guard let dst, r.destination.hasPrefix(dst.path + "/") else {
                    return .unrelated(reason: .differentDestination)
                }
            }
        }
        if hasLog {
            guard let log = try? MoveLog.read(logURL) else { return .unrelated(reason: .logUnreadable) }
            let planned = Set(moving.map(\.source))
            if log.entries.contains(where: { !planned.contains($0.source) }) {
                return .unrelated(reason: .logNotFromPlan)
            }
            return .applied(logged: Set(log.entries.map(\.source)).count, planned: moving.count)
        }
        return .planned(rows: plan.count)
    }
}

extension Workflow {
    /// True when the work folder holds a move log with at least one move, or one that cannot be read.
    /// Such a run may still be undone, verified or resumed, so its files must not be replaced by a new scan.
    /// A log without moves (a run stopped before its first move) does not count.
    public static func hasOpenRun(in workFolder: URL) -> Bool {
        let log = PathUtil.resolvedLenient(workFolder).appendingPathComponent(logName)
        guard PathUtil.exists(log) else { return false }
        guard let read = try? MoveLog.read(log) else { return true }
        return !read.entries.isEmpty
    }
}

extension Workflow {
    /// Renames a move log out of the way (moves.completed-<time>.log) so a new scan can start. Never deletes.
    /// The caller decides when a run counts as finished; the file stays on disk for the CLI's undo --log.
    public static func archiveLog(in workFolder: URL) -> URL? {
        let out = PathUtil.resolvedLenient(workFolder)
        guard let lock = try? WorkFolderLock.acquire(in: out) else { return nil }
        defer { lock.release() }
        return renameLog(out.appendingPathComponent(logName), prefix: "completed")
    }
}
