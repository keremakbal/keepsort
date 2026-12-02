import Foundation

/// Rules for changing one plan row's destination. The result is still checked by `PlanValidator`, the same checks `apply` runs.
public enum PlanEdit {
    /// Folders a row may be sent to. Credential-like files can only go to `_secrets`.
    public static func folderChoices(for row: PlanEntry) -> [String] {
        if row.rule == .credential { return ["_secrets"] }
        return Category.allCases.map(\.rawValue) + ["_duplicates"]
    }

    /// Nil when `name` is usable as one new subfolder name; otherwise the reason in plain words.
    public static func subfolderProblem(_ name: String) -> String? {
        if name.isEmpty { return "Enter a folder name." }
        if name == "." || name == ".." { return "That is not a valid folder name." }
        if name.contains("/") || name.contains(":") || name.contains("\0") { return "A folder name cannot contain / or :." }
        if name.hasPrefix(".") { return "A folder name cannot start with a dot." }
        if name != name.trimmingCharacters(in: .whitespacesAndNewlines) { return "A folder name cannot start or end with a space." }
        if name.utf8.count > 255 { return "That name is too long." }
        if RootMode.isReserved(name) { return "That name is reserved." }
        return nil
    }

    /// `<destinationRoot>/<folder>[/<subfolder>]/<file name>`. The file name is kept from the current destination.
    public static func destination(for row: PlanEntry, destinationRoot: URL, folder: String, subfolder: String?) throws -> String {
        guard folderChoices(for: row).contains(folder) else {
            throw KeepsortError.validationFailed(["\(URL(fileURLWithPath: row.source).lastPathComponent): cannot go to \(folder)"])
        }
        var url = destinationRoot.appendingPathComponent(folder, isDirectory: true)
        if let subfolder, !subfolder.isEmpty {
            if let reason = subfolderProblem(subfolder) { throw KeepsortError.validationFailed([reason]) }
            url.appendPathComponent(subfolder, isDirectory: true)
        }
        return url.appendingPathComponent(URL(fileURLWithPath: row.destination).lastPathComponent).path
    }

    /// Persists edited rows. The work folder lock is held for the write; a run in progress blocks it.
    public static func save(_ rows: [PlanEntry], outDir: URL) throws {
        let out = PathUtil.resolvedLenient(outDir)
        let lock = try WorkFolderLock.acquire(in: out)
        defer { lock?.release() }
        try OutputFile.write(PlanFile.encode(rows), to: out.appendingPathComponent(Workflow.planName), replace: true)
    }
}
