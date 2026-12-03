import Foundation

/// Rules for changing one plan row's destination. The result is still checked by `PlanValidator`, the same checks `apply` runs.
public enum PlanEdit {
    /// Folders a row may be sent to. Credential-like files can only go to `_secrets`.
    public static func folderChoices(for row: PlanEntry) -> [String] {
        if row.rule == .credential { return ["_secrets"] }
        return Category.allCases.map(\.rawValue) + ["_duplicates"]
    }

    /// Nil when `name` is usable as one new subfolder name; otherwise what is wrong with it.
    public static func subfolderProblem(_ name: String) -> SubfolderProblem? {
        if name.isEmpty { return .empty }
        if name == "." || name == ".." { return .invalid }
        if name.contains("/") || name.contains(":") || name.contains("\0") { return .badCharacters }
        if name.hasPrefix(".") { return .startsWithDot }
        if name != name.trimmingCharacters(in: .whitespacesAndNewlines) { return .edgeSpace }
        if name.utf8.count > 255 { return .tooLong }
        if RootMode.isReserved(name) { return .reserved }
        return nil
    }

    /// `<destinationRoot>/<folder>[/<subfolder>]/<file name>`. The file name is kept from the current destination.
    public static func destination(for row: PlanEntry, destinationRoot: URL, folder: String, subfolder: String?) throws -> String {
        guard folderChoices(for: row).contains(folder) else {
            throw KeepsortError.validationFailed(["\(URL(fileURLWithPath: row.source).lastPathComponent): cannot go to \(folder)"])
        }
        var url = destinationRoot.appendingPathComponent(folder, isDirectory: true)
        if let subfolder, !subfolder.isEmpty {
            if let reason = subfolderProblem(subfolder) { throw KeepsortError.validationFailed([reason.english]) }
            url.appendPathComponent(subfolder, isDirectory: true)
        }
        return url.appendingPathComponent(URL(fileURLWithPath: row.destination).lastPathComponent).path
    }

    /// The note of a row the user chose to leave in place (written without the "skipped: " prefix, as Core does).
    public static let keptInPlaceNote = "kept in place by user"

    /// The row as a skipped one: it stays where it is and nothing is moved for it.
    public static func keepInPlace(_ row: PlanEntry) -> PlanEntry {
        var out = row
        out.rule = .skipped
        out.destination = ""
        out.note = "skipped: " + keptInPlaceNote
        return out
    }

    /// Persists edited rows. The work folder lock is held for the write; a run in progress blocks it.
    public static func save(_ rows: [PlanEntry], outDir: URL) throws {
        let out = PathUtil.resolvedLenient(outDir)
        let lock = try WorkFolderLock.acquire(in: out)
        defer { lock?.release() }
        try OutputFile.write(PlanFile.encode(rows), to: out.appendingPathComponent(Workflow.planName), replace: true)
    }
}
