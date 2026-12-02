import ArgumentParser
import Foundation
import KeepsortCore

@main
struct Keepsort: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "keepsort",
        abstract: "Safe, no-delete cleanup for overgrown macOS Downloads folders.",
        subcommands: [InventoryCommand.self, PlanCommand.self, ApplyCommand.self, UndoCommand.self, VerifyCommand.self]
    )
}

private func url(_ path: String) -> URL {
    URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
}

struct InventoryCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "inventory",
        abstract: "Scan a folder (read-only) and write manifest.csv."
    )

    @Argument(help: "Folder to scan.") var source: String
    @Option(help: "Output directory. Default: ~/Library/Application Support/keepsort/") var out: String?
    @Flag(help: "Replace an existing manifest.csv.") var force = false

    func run() throws {
        let result = try Workflow.inventory(source: url(source), outDir: out.map(url), replace: force)
        print("Manifest: \(result.entries.count) entries, \(result.skipped) skipped -> \(result.manifestURL.path)")
    }
}

struct PlanCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "plan",
        abstract: "Read manifest.csv and write plan.csv. Dry run: nothing moves."
    )

    @Argument(help: "Folder that was inventoried.") var source: String
    @Option(help: "Destination root for the category folders.") var dest: String
    @Option(help: "Output directory (must contain manifest.csv). Default: ~/Library/Application Support/keepsort/") var out: String?
    @Flag(help: "Replace an existing plan.csv.") var force = false

    func run() throws {
        let result = try Workflow.plan(source: url(source), dest: url(dest), outDir: out.map(url), replace: force)
        PlanSummary.lines(result.entries).forEach { print($0) }
        print("Written: \(result.planURL.path)")
    }
}

struct ApplyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "apply",
        abstract: "Validate plan.csv, then move files (move-only, never overwrites) and log every move."
    )

    @Option(help: "Plan file. Default: <out>/plan.csv") var plan: String?
    @Option(help: "Manifest file. Default: <out>/manifest.csv") var manifest: String?
    @Option(help: "Output directory holding moves.log. Default: ~/Library/Application Support/keepsort/") var out: String?
    @Flag(help: "Continue an interrupted run: skip rows already in moves.log.") var resume = false

    func run() throws {
        let prepared = try Workflow.prepareApply(planURL: plan.map(url), manifestURL: manifest.map(url),
                                                 outDir: out.map(url), resume: resume)
        prepared.summaryLines().forEach { print($0) }
        guard prepared.hasWork else { print("Nothing to do."); return }
        if prepared.moveCount > 0 {
            print("Type \(prepared.moveCount) to move \(prepared.moveCount) entries, anything else aborts: ", terminator: "")
            guard Confirmation.matches(readLine(), expected: prepared.moveCount) else {
                print("Aborted. Nothing moved.")
                throw ExitCode.failure
            }
        }
        let result = try Workflow.executeApply(prepared)
        print("Moved \(result.moved), recovered \(result.recovered), \(result.bytes) bytes. Log: \(prepared.logURL.path)")
    }
}

struct UndoCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "undo",
        abstract: "Reverse moves.log in reverse order. Never overwrites; skipped entries are reported."
    )

    @Option(help: "Move log. Default: <out>/moves.log") var log: String?
    @Option(help: "Output directory holding moves.log. Default: ~/Library/Application Support/keepsort/") var out: String?

    func run() throws {
        let prepared = try Workflow.prepareUndo(logURL: log.map(url), outDir: out.map(url))
        print("Undo: \(prepared.count) logged moves from \(prepared.logURL.path)")
        if prepared.truncatedTail { print("  warning: incomplete last log line ignored") }
        guard prepared.count > 0 else { print("Nothing to do."); return }
        print("Type \(prepared.count) to continue, anything else aborts: ", terminator: "")
        guard Confirmation.matches(readLine(), expected: prepared.count) else {
            print("Aborted. Nothing moved.")
            throw ExitCode.failure
        }
        let result = try Workflow.executeUndo(prepared)
        print("Restored \(result.restored), skipped \(result.skipped.count)")
        for skip in result.skipped { print("  skipped: \(skip.entry.source) (\(skip.reason))") }
        if let renamed = result.renamedLog {
            print("Log renamed to \(renamed.lastPathComponent)")
        } else if result.skipped.contains(where: \.isConflict) {
            print("Conflicts found: moves.log kept.")
        } else if prepared.truncatedTail {
            print("Incomplete log line: moves.log kept.")
        }
    }
}

struct VerifyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "verify",
        abstract: "Read-only check of moved files against moves.log and manifest.csv. Writes verify-report.csv."
    )

    @Option(help: "Manifest file. Default: <out>/manifest.csv") var manifest: String?
    @Option(help: "Move log. Default: <out>/moves.log") var log: String?
    @Option(help: "Output directory. Default: ~/Library/Application Support/keepsort/") var out: String?

    func run() throws {
        let result = try Workflow.verify(manifestURL: manifest.map(url), logURL: log.map(url), outDir: out.map(url))
        result.summaryLines().forEach { print($0) }
        if result.failed { throw ExitCode.failure }
    }
}
