import Foundation

// Structured counterparts of the English notes Core writes to CSV files and CLI output.
// The CLI keeps printing English; a UI formats these values in its own language.

public enum SkipReason: Equatable, Sendable {
    case symlink, notRegularFile, cannotRead, cannotListFolder, cannotStat
    case excluded, modifiedTimeUnknown, newerThan(days: Int)
    case reservedFolder, hidden, partialDownload
    /// The user chose to leave this item where it is.
    case keptByUser
    case other
}

public enum PlanReason: Equatable, Sendable {
    case skipped(SkipReason)
    case credentialName, credentialContent
    case duplicateOf(name: String)
    case duplicateOfExisting
    case folderReview, wholeFolder, containsCredentialFiles
    case byFileType, noMatchingType
    /// The file got a new name because the destination name was taken.
    case renamed(to: String)
}

extension PlanEntry {
    /// Why this row is where it is, in order of importance. Derived from the rule and the note Core wrote.
    public var reasons: [PlanReason] {
        var out: [PlanReason] = []
        switch rule {
        case .skipped: return [.skipped(Self.skipReason(note))]
        case .credential: out.append(note.contains("credential-like content") ? .credentialContent : .credentialName)
        case .duplicate:
            if note.contains("duplicate of existing") { out.append(.duplicateOfExisting) }
            else if let r = note.range(of: "duplicate of ") {
                out.append(.duplicateOf(name: String(note[r.upperBound...].prefix { $0 != ";" })))
            } else { out.append(.duplicateOf(name: "")) }
        case .folder: out.append(note.contains("review") ? .folderReview : .wholeFolder)
        case .byExtension: out.append(.byFileType)
        case .other: out.append(.noMatchingType)
        }
        if note.contains(PlanSummary.flagNote) { out.append(.containsCredentialFiles) }
        if note.contains("renamed: name clash") { out.append(.renamed(to: URL(fileURLWithPath: destination).lastPathComponent)) }
        return out
    }

    /// Rows a person should look at before applying: skipped, folders to review, renamed or flagged items.
    public var needsAttention: Bool {
        reasons.contains {
            switch $0 {
            case .skipped, .folderReview, .containsCredentialFiles, .renamed: return true
            default: return false
            }
        }
    }

    static func skipReason(_ note: String) -> SkipReason {
        let n = note.hasPrefix("skipped: ") ? String(note.dropFirst("skipped: ".count)) : note
        switch n {
        case "symlink not followed": return .symlink
        case "not a regular file": return .notRegularFile
        case "cannot read file": return .cannotRead
        case "cannot list directory": return .cannotListFolder
        case "cannot stat": return .cannotStat
        case "excluded by option": return .excluded
        case "modified time unknown": return .modifiedTimeUnknown
        case "reserved category folder": return .reservedFolder
        case "hidden": return .hidden
        case "partial download": return .partialDownload
        case PlanEdit.keptInPlaceNote: return .keptByUser
        default:
            if n.hasPrefix("newer than "), let days = Int(n.dropFirst("newer than ".count).split(separator: " ").first ?? "") {
                return .newerThan(days: days)
            }
            return .other
        }
    }
}

public enum UnrelatedReason: Equatable, Sendable {
    case manifestUnreadable, previousWasInPlace, previousWasNotInPlace, itemsNotInFolder, logWithoutPlan, planUnreadable
    case differentSource, differentDestination, logUnreadable, logNotFromPlan

    public var english: String {
        switch self {
        case .manifestUnreadable: return "The previous run's manifest is missing or unreadable."
        case .previousWasInPlace: return "The previous run tidied a folder in place."
        case .previousWasNotInPlace: return "The previous run did not tidy in place."
        case .itemsNotInFolder: return "The previous run listed items that are not in this folder."
        case .logWithoutPlan: return "A move log exists without a plan."
        case .planUnreadable: return "The previous run's plan is unreadable."
        case .differentSource: return "The previous run used a different source folder."
        case .differentDestination: return "The previous run used a different destination folder."
        case .logUnreadable: return "The previous run's move log is unreadable."
        case .logNotFromPlan: return "The move log does not belong to the previous plan."
        }
    }
}

public enum SubfolderProblem: Equatable, Sendable {
    case empty, invalid, badCharacters, startsWithDot, edgeSpace, tooLong, reserved

    public var english: String {
        switch self {
        case .empty: return "Enter a folder name."
        case .invalid: return "That is not a valid folder name."
        case .badCharacters: return "A folder name cannot contain / or :."
        case .startsWithDot: return "A folder name cannot start with a dot."
        case .edgeSpace: return "A folder name cannot start or end with a space."
        case .tooLong: return "That name is too long."
        case .reserved: return "That name is reserved."
        }
    }
}

public enum VerifyIssue: Equatable, Sendable {
    case notInManifest, notAtDestination, goneEverywhere, extraInSource
    case sizeDiffers, logHashDiffers, hashDiffers, unreadable, kindDiffers
}

public enum UndoSkipKind: Equatable, Sendable {
    case destinationMissing, sourceExists, sourceFolderMissing
    /// The system's own message for a failed move.
    case failed(String)
}
