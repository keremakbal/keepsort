import Foundation

public enum KeepsortError: Error, LocalizedError, Equatable {
    case notADirectory(String)
    case destinationInsideSource
    case outputInsideSource
    case crossVolume
    case outputExists(String)
    case manifestMissing(String)
    case manifestInvalid(String)
    case staleManifest(String)
    case cannotReadDevice(String)

    public var errorDescription: String? {
        switch self {
        case .notADirectory(let p): return "Not a directory: \(p)"
        case .destinationInsideSource: return "Destination root must not be inside the source folder."
        case .outputInsideSource: return "Output directory must not be inside the source folder."
        case .crossVolume: return "Source and destination are on different volumes. Moves must stay on one volume."
        case .outputExists(let p): return "Output already exists: \(p). Pass --force to replace it."
        case .manifestMissing(let p): return "No manifest at \(p). Run inventory first."
        case .manifestInvalid(let why): return "Invalid manifest: \(why)"
        case .staleManifest(let p): return "Manifest does not match the source folder (missing top-level entry: \(p)). Re-run inventory."
        case .cannotReadDevice(let p): return "Cannot determine the volume of \(p)."
        }
    }
}
