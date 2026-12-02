import ArgumentParser
import Foundation
import KeepsortCore

@main
struct Keepsort: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "keepsort",
        abstract: "Safe, no-delete cleanup for overgrown macOS Downloads folders.",
        subcommands: [InventoryCommand.self, PlanCommand.self]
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
