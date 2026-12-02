import Foundation

public enum KeepsortError: Error, LocalizedError, Equatable {
    case notADirectory(String)
    case cancelled
    case openRunBlocksReplace(String)
    case destinationInsideSource
    case outputInsideSource
    case crossVolume
    case outputExists(String)
    case manifestMissing(String)
    case manifestInvalid(String)
    case staleManifest(String)
    case cannotReadDevice(String)
    case planMissing(String)
    case planInvalid(String)
    case validationFailed([String])
    case logExists(String)
    case logMissing(String)
    case logInvalid(String)
    case moveFailed(source: String, destination: String, reason: String)
    case logWriteFailed(String)
    case runAlreadyOpen
    case destinationRequired
    case rootDestinationMustBeSource
    case rootOnlyOption(String)
    case modeMismatch(String)
    case reservedFolderNotDirectory(String)
    case lockFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openRunBlocksReplace(let p): return "The work folder holds a move log with moves in it (\(p)). Replacing the manifest or plan would break verify and resume. Run undo first, or use another --out."
        case .cancelled: return "Cancelled. Nothing was changed."
        case .notADirectory(let p): return "Not a directory: \(p)"
        case .destinationInsideSource: return "Destination root must not be inside the source folder."
        case .outputInsideSource: return "Output directory must not be inside the source folder."
        case .crossVolume: return "Source and destination are on different volumes. Moves must stay on one volume."
        case .outputExists(let p): return "Output already exists: \(p). Pass --force to replace it."
        case .manifestMissing(let p): return "No manifest at \(p). Run inventory first."
        case .manifestInvalid(let why): return "Invalid manifest: \(why)"
        case .staleManifest(let p): return "Manifest does not match the source folder (missing top-level entry: \(p)). Re-run inventory."
        case .cannotReadDevice(let p): return "Cannot determine the volume of \(p)."
        case .planMissing(let p): return "No plan at \(p). Run plan first."
        case .planInvalid(let why): return "Invalid plan: \(why)"
        case .validationFailed(let problems):
            let shown = problems.prefix(50).map { "  - \($0)" }.joined(separator: "\n")
            let more = problems.count > 50 ? "\n  ...and \(problems.count - 50) more" : ""
            return "Validation failed, nothing was moved (\(problems.count) problems):\n\(shown)\(more)"
        case .logExists(let p): return "Move log already exists: \(p). Use --resume to continue it, or undo first."
        case .logMissing(let p): return "No move log at \(p)."
        case .logInvalid(let why): return "Invalid move log: \(why)"
        case .moveFailed(let s, let d, let r): return "Move failed (\(r)): \(s) -> \(d). Fix the cause and run apply --resume."
        case .logWriteFailed(let why): return "Cannot write the move log: \(why)"
        case .runAlreadyOpen: return "A run is already open in this work folder"
        case .destinationRequired: return "--dest is required unless --root is used."
        case .rootDestinationMustBeSource: return "With --root the destination is the source folder itself; omit --dest or pass the same folder."
        case .rootOnlyOption(let o): return "\(o) only works with --root."
        case .modeMismatch(let why): return why
        case .reservedFolderNotDirectory(let p): return "Reserved category name is not a real folder (symlink or file): \(p). Rename or remove it, then try again."
        case .lockFailed(let why): return "Cannot lock the work folder: \(why)"
        }
    }
}
