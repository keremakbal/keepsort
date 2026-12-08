import Foundation
import KeepsortCore

/// A message the model wants shown: either a catalog key or a Core error. Views turn it into text.
enum Message {
    case key(String, [any CVarArg] = [])
    case error(Error)
}

enum ScanProgress { case none, reading, scanned(Int) }
enum StageBlock { case noPlan, nothingMoved }
enum ApplyBlock { case noPlan, problems(rows: Int, general: Int), applied, busy }
enum FooterState {
    case dryRun, moving, movingBack, restored, earlierRun
    case restoredPartial(restored: Int, leftAlone: Int)
    case stopped(done: Int, planned: Int)
    case moved(Int)
}

/// Turns Core's structured values into text in the chosen language.
extension Strings {
    func render(_ m: Message) -> String {
        switch m {
        case .key(let k, let args): return t(k, args)
        case .error(let e): return error(e)
        }
    }

    func t(_ key: String, _ args: [any CVarArg]) -> String {
        let format = bundle.localizedString(forKey: key, value: "⟦\(key)⟧", table: nil)
        return args.isEmpty ? format : String(format: format, locale: locale, arguments: args)
    }

    func scanProgress(_ p: ScanProgress) -> String {
        switch p {
        case .none: return ""
        case .reading: return t("setup.reading")
        case .scanned(let n): return t("setup.scanned", n)
        }
    }

    func stage(_ s: Stage) -> String { t("stage." + s.rawValue) }

    func stageBlock(_ b: StageBlock) -> String {
        switch b {
        case .noPlan: return t("stage.blocked.noPlan")
        case .nothingMoved: return t("stage.blocked.nothingMoved")
        }
    }

    func applyBlock(_ b: ApplyBlock) -> String {
        switch b {
        case .noPlan: return t("apply.noPlan")
        case .applied: return t("blocked.applied")
        case .busy: return t("blocked.busy")
        case .problems(let rows, let general):
            var parts: [String] = []
            if rows > 0 { parts.append(t("blocked.rows", rows)) }
            if general > 0 { parts.append(t("blocked.general", general)) }
            parts.append(t("blocked.fix"))
            return parts.joined(separator: " ")
        }
    }

    func footer(_ s: FooterState) -> String {
        let never = t("footer.never"), undo = t("footer.undoAvailable")
        switch s {
        case .dryRun: return "\(t("footer.dryRun")) \(never)"
        case .moving: return "\(t("footer.moving")) \(never)"
        case .movingBack: return "\(t("footer.movingBack")) \(never)"
        case .restored: return "\(t("footer.restored")) \(never)"
        case .restoredPartial(let r, let l): return "\(t("footer.restoredPartial", r, l)) \(never)"
        case .earlierRun: return "\(t("footer.earlierRun")) \(never)"
        case .stopped(let d, let p): return "\(t("footer.stopped", d, p)) \(never) \(undo)"
        case .moved(let n): return "\(t("footer.moved", n)) \(never) \(undo)"
        }
    }

    func setupIssue(_ i: SetupIssue) -> String {
        switch i {
        case .sourceNotAFolder: return t("issue.sourceNotAFolder")
        case .destinationInsideSource: return t("issue.destInside")
        case .differentVolume: return t("issue.diffVolume")
        case .workFolderInsideSource: return t("issue.workInside")
        }
    }

    func unrelated(_ r: UnrelatedReason) -> String {
        switch r {
        case .manifestUnreadable: return t("unrelated.manifestUnreadable")
        case .previousWasInPlace: return t("unrelated.previousWasInPlace")
        case .previousWasNotInPlace: return t("unrelated.previousWasNotInPlace")
        case .itemsNotInFolder: return t("unrelated.itemsNotInFolder")
        case .logWithoutPlan: return t("unrelated.logWithoutPlan")
        case .planUnreadable: return t("unrelated.planUnreadable")
        case .differentSource: return t("unrelated.differentSource")
        case .differentDestination: return t("unrelated.differentDestination")
        case .logUnreadable: return t("unrelated.logUnreadable")
        case .logNotFromPlan: return t("unrelated.logNotFromPlan")
        }
    }

    func subfolder(_ p: SubfolderProblem) -> String {
        switch p {
        case .empty: return t("sub.empty")
        case .invalid: return t("sub.invalid")
        case .badCharacters: return t("sub.badChars")
        case .startsWithDot: return t("sub.dot")
        case .edgeSpace: return t("sub.space")
        case .tooLong: return t("sub.long")
        case .reserved: return t("sub.reserved")
        }
    }

    func skip(_ r: SkipReason) -> String {
        switch r {
        case .symlink: return t("skip.symlink")
        case .notRegularFile: return t("skip.notRegular")
        case .cannotRead: return t("skip.cannotRead")
        case .cannotListFolder: return t("skip.cannotList")
        case .cannotStat: return t("skip.cannotStat")
        case .excluded: return t("skip.excluded")
        case .modifiedTimeUnknown: return t("skip.modUnknown")
        case .newerThan(let days): return t("skip.newer", days)
        case .reservedFolder: return t("skip.reserved")
        case .hidden: return t("skip.hidden")
        case .partialDownload: return t("skip.partial")
        case .keptByUser: return t("skip.keptByUser")
        case .other: return t("skip.other")
        }
    }

    func reason(_ r: PlanReason) -> String {
        switch r {
        case .skipped(let s): return skip(s)
        case .credentialName: return t("reason.credentialName")
        case .credentialContent: return t("reason.credentialContent")
        case .duplicateOf(let name): return t("reason.duplicateOf", name)
        case .duplicateOfExisting: return t("reason.duplicateOfExisting")
        case .folderReview: return t("reason.folderReview")
        case .wholeFolder: return t("reason.wholeFolder")
        case .containsCredentialFiles: return t("reason.containsCredentials")
        case .byFileType: return t("reason.byFileType")
        case .noMatchingType: return t("reason.noMatch")
        case .renamed(let name): return t("reason.renamed", name)
        }
    }

    /// The Why column: every reason of the row, in order.
    func why(_ row: PlanEntry) -> String { row.reasons.map(reason).joined(separator: "; ") }

    func problem(_ c: PlanProblemCode) -> String {
        switch c {
        case .skippedRowHasDestination: return t("prob.skippedHasDest")
        case .multipleSourceFolders(let n): return t("prob.multiSources", n)
        case .pathsNotAbsolute: return t("prob.notAbsolute")
        case .notInManifest: return t("prob.notInManifest")
        case .manifestSkipped(let kind): return t("prob.manifestSkipped", kind)
        case .logDestinationDiffers: return t("prob.logDiffers")
        case .sourceGoneDestinationDiffers: return t("prob.goneDiffers")
        case .sourceMissing: return t("prob.sourceMissing")
        case .typeChanged: return t("prob.typeChanged")
        case .sizeChanged: return t("prob.sizeChanged")
        case .modifiedChanged: return t("prob.modChanged")
        case .destinationExists(let p): return t("prob.destExists", p)
        case .hashDiffers: return t("prob.hashDiffers")
        case .duplicateDestination(_, let p): return t("prob.dupDest", p)
        case .nestedDestination(let p): return t("prob.nested", p)
        case .notInReservedFolder(let p): return t("prob.notInReserved", p)
        case .reservedNotRealFolder(let p): return t("prob.reservedNotReal", p)
        case .insideSource(let p): return t("prob.insideSource", p)
        case .parentNotFolder(let p): return t("prob.parentNotFolder", p)
        case .differentVolume(let p): return t("prob.diffVolume", p)
        case .volumeUnknown(let p): return t("prob.volumeUnknown", p)
        }
    }

    func verifyIssue(_ i: VerifyIssue) -> String {
        switch i {
        case .notInManifest: return t("vi.notInManifest")
        case .notAtDestination: return t("vi.notAtDestination")
        case .goneEverywhere: return t("vi.goneEverywhere")
        case .extraInSource: return t("vi.extraInSource")
        case .sizeDiffers: return t("vi.sizeDiffers")
        case .logHashDiffers: return t("vi.logHashDiffers")
        case .hashDiffers: return t("vi.hashDiffers")
        case .unreadable: return t("vi.unreadable")
        case .kindDiffers: return t("vi.kindDiffers")
        }
    }

    func verifyLines(_ v: VerifyResult) -> [String] {
        [
            t("verify.l.entries", v.manifestEntries, v.loggedMoves),
            t("verify.l.atDest", v.atDestination, v.hashedFiles),
            t("verify.l.inSource", v.inSource),
            t("verify.l.missing", v.missing),
            t("verify.l.mismatch", v.mismatches),
            t("verify.l.extra", v.extras),
            t(v.reconciles ? "verify.l.reconcile.yes" : "verify.l.reconcile.no"),
            t("verify.l.report", v.reportURL.path),
        ]
    }

    func undoSkip(_ k: UndoSkipKind) -> String {
        switch k {
        case .destinationMissing: return t("uk.destMissing")
        case .sourceExists: return t("uk.sourceExists")
        case .sourceFolderMissing: return t("uk.sourceFolderMissing")
        case .failed(let why): return t("uk.failed", why)
        }
    }

    func ruleName(_ r: PlanRule) -> String { t("rule." + (r == .byExtension ? "extension" : r.rawValue)) }

    func applyLines(_ p: PreparedApply) -> [String] {
        var out = [t("apply.movesSize", p.moveCount) + ", " + Format.size(p.totalBytes)]
        for (rule, n) in p.ruleCounts { out.append(t("apply.rule", ruleName(rule), n)) }
        out.append(t("apply.state", p.alreadyDone, p.recoveredCount, p.skippedRows))
        if p.truncatedTail { out.append(t("resume.truncated")) }
        return out
    }

    func error(_ e: Error) -> String {
        guard let k = e as? KeepsortError else { return t("err.generic") }
        switch k {
        case .cancelled: return t("err.cancelled")
        case .openRunBlocksReplace: return t("err.openRun")
        case .notADirectory(let p): return t("err.notADirectory", p)
        case .destinationInsideSource, .rootDestinationMustBeSource: return t("err.destInside")
        case .outputInsideSource: return t("err.workInside")
        case .crossVolume: return t("err.crossVolume")
        case .outputExists(let p): return t("err.outputExists", p)
        case .manifestMissing: return t("err.manifestMissing")
        case .manifestInvalid: return t("err.manifestInvalid")
        case .staleManifest(let p): return t("err.staleManifest", p)
        case .cannotReadDevice(let p): return t("err.cannotReadDevice", p)
        case .planMissing: return t("err.planMissing")
        case .planInvalid: return t("err.planInvalid")
        case .validationFailed(let problems): return t("err.validation", problems.count)
        case .logExists: return t("err.logExists")
        case .logMissing: return t("err.logMissing")
        case .logInvalid: return t("err.logInvalid")
        case .moveFailed(_, _, let reason): return t("err.moveFailed", reason)
        case .logWriteFailed: return t("err.logWrite")
        case .runAlreadyOpen: return t("err.runOpen")
        case .modeMismatch: return t("err.modeMismatch")
        case .reservedFolderNotDirectory(let p): return t("err.reservedNotDir", p)
        case .lockFailed(let why): return t("err.lock", why)
        case .destinationRequired, .rootOnlyOption: return t("err.generic")
        }
    }
}
