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
    case unrelated(reason: String)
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
            return .unrelated(reason: "The previous run's manifest is missing or unreadable.")
        }
        if (ManifestFile.mode(of: mtext) == .root) != root {
            return .unrelated(reason: root ? "The previous run did not tidy in place." : "The previous run tidied a folder in place.")
        }
        for e in manifest where !e.path.contains("/") {
            if !PathUtil.exists(src.appendingPathComponent(e.path)) && !hasLog {
                return .unrelated(reason: "The previous run listed items that are not in this folder.")
            }
        }
        guard hasPlan else { return hasLog ? .unrelated(reason: "A move log exists without a plan.") : .scanned }
        guard let pdata = try? Data(contentsOf: planURL), let ptext = String(data: pdata, encoding: .utf8),
              let plan = try? PlanFile.decode(ptext) else {
            return .unrelated(reason: "The previous run's plan is unreadable.")
        }
        let moving = plan.filter { $0.rule != .skipped }
        let dst = destination.map { PathUtil.resolvedLenient($0) }
        for r in moving {
            let parent = PathUtil.resolvedLenient(URL(fileURLWithPath: r.source).deletingLastPathComponent())
            guard parent.path == src.path else { return .unrelated(reason: "The previous run used a different source folder.") }
            if root {
                let folder = URL(fileURLWithPath: r.destination).deletingLastPathComponent()
                guard folder.deletingLastPathComponent().path.lowercased() == src.path.lowercased() else {
                    return .unrelated(reason: "The previous run used a different destination.")
                }
            } else {
                guard let dst, r.destination.hasPrefix(dst.path + "/") else {
                    return .unrelated(reason: "The previous run used a different destination folder.")
                }
            }
        }
        if hasLog {
            guard let log = try? MoveLog.read(logURL) else { return .unrelated(reason: "The previous run's move log is unreadable.") }
            let planned = Set(moving.map(\.source))
            if log.entries.contains(where: { !planned.contains($0.source) }) {
                return .unrelated(reason: "The move log does not belong to the previous plan.")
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
