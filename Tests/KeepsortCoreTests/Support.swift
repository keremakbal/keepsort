import Foundation
@testable import KeepsortCore

/// Synthetic temp tree under the system temp dir. Removed on `cleanup()`; only ever touches its own directory.
struct Sandbox {
    let root: URL
    let source: URL
    let dest: URL
    let out: URL

    init() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("keepsort-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        root = base.resolvingSymlinksInPath()
        source = root.appendingPathComponent("src", isDirectory: true)
        dest = root.appendingPathComponent("dest", isDirectory: true)
        out = root.appendingPathComponent("out", isDirectory: true)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
    }

    @discardableResult
    func file(_ rel: String, _ content: String = "x", in base: URL? = nil) throws -> URL {
        let url = (base ?? source).appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
        return url
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }

    func runPlan(replace: Bool = true) throws -> PlanResult {
        _ = try Workflow.inventory(source: source, outDir: out, replace: replace)
        return try Workflow.plan(source: source, dest: dest, outDir: out, replace: replace)
    }
}

/// Everything observable about a tree: relative path, type, size, mtime, content hash or link target.
struct TreeSnapshot: Equatable {
    var items: [String]

    init(of root: URL) throws {
        let fm = FileManager.default
        var items: [String] = []
        let paths = (try fm.subpathsOfDirectory(atPath: root.path)).sorted()
        for rel in paths {
            let url = root.appendingPathComponent(rel)
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let type = (attrs[.type] as? FileAttributeType)?.rawValue ?? "?"
            let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            var detail = ""
            if attrs[.type] as? FileAttributeType == .typeRegular {
                detail = try Hashing.sha256Hex(of: url)
            } else if attrs[.type] as? FileAttributeType == .typeSymbolicLink {
                detail = try fm.destinationOfSymbolicLink(atPath: url.path)
            }
            items.append("\(rel)|\(type)|\(attrs[.size] ?? 0)|\(mtime)|\(detail)")
        }
        self.items = items
    }
}
