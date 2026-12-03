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

/// A finished run whose log was moved aside by `archiveLog`. Only undo is possible: the manifest it needs for verify is
/// replaced by later scans.
public struct ArchivedRun: Sendable, Equatable, Identifiable {
    public let logURL: URL
    /// When the log was archived; falls back to the file's modification date.
    public let date: Date
    public let moves: Int
    /// Folder the first moved item came from, and the folder it went to (for recognising the run).
    public let sourceFolder: String?
    public let destinationFolder: String?
    public var id: String { logURL.path }
}

extension Workflow {
    /// Read-only. Newest first, at most `limit` runs; unreadable or empty logs are left out.
    public static func archivedRuns(in workFolder: URL, limit: Int = 20) -> [ArchivedRun] {
        let out = PathUtil.resolvedLenient(workFolder)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? [])
            .filter { $0.hasPrefix("moves.completed-") && $0.hasSuffix(".log") }
        let style = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)
        var runs: [ArchivedRun] = []
        for name in names {
            let url = out.appendingPathComponent(name)
            guard let read = try? MoveLog.read(url), let first = read.entries.first else { continue }
            let stamp = String(name.dropFirst("moves.completed-".count).dropLast(".log".count)).split(separator: "-").first.map(String.init) ?? ""
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let date = (try? Date(stamp, strategy: style)) ?? modified ?? .distantPast
            runs.append(ArchivedRun(logURL: url, date: date, moves: read.entries.count,
                                    sourceFolder: URL(fileURLWithPath: first.source).deletingLastPathComponent().path,
                                    destinationFolder: URL(fileURLWithPath: first.destination).deletingLastPathComponent().deletingLastPathComponent().path))
        }
        return Array(runs.sorted { ($0.date, $0.logURL.path) > ($1.date, $1.logURL.path) }.prefix(limit))
    }
}

/// The move log in a work folder, judged on its own (not against the folders chosen in a UI).
public struct OpenRunInfo: Sendable, Equatable {
    /// True for a run that sorted inside the source folder; nil when the manifest cannot be read.
    public let rootMode: Bool?
    /// Distinct sources in the log, and moving rows in the plan; nil when the plan is unreadable or the log is not from it.
    public let logged: Int
    public let planned: Int?
    /// Every planned move is in the log.
    public var isComplete: Bool { planned.map { logged >= $0 } ?? false }
}

extension Workflow {
    /// Read-only. nil when the work folder holds no move log with moves.
    public static func openRunInfo(in workFolder: URL) -> OpenRunInfo? {
        guard hasOpenRun(in: workFolder) else { return nil }
        let out = PathUtil.resolvedLenient(workFolder)
        var root: Bool?
        if let m = try? String(contentsOf: out.appendingPathComponent(manifestName), encoding: .utf8) {
            root = ManifestFile.mode(of: m) == .root
        }
        guard let log = try? MoveLog.read(out.appendingPathComponent(logName)),
              let ptext = try? String(contentsOf: out.appendingPathComponent(planName), encoding: .utf8),
              let plan = try? PlanFile.decode(ptext) else {
            return OpenRunInfo(rootMode: root, logged: 0, planned: nil)
        }
        let moving = Set(plan.filter { $0.rule != .skipped }.map(\.source))
        let logged = Set(log.entries.map(\.source))
        guard logged.isSubset(of: moving) else { return OpenRunInfo(rootMode: root, logged: logged.count, planned: nil) }
        return OpenRunInfo(rootMode: root, logged: logged.count, planned: moving.count)
    }
}
