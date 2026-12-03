import KeepsortCore
import SwiftUI

/// Shared typed-count confirmation: the user must type the exact number of moves.
private struct ConfirmSheet: View {
    @EnvironmentObject private var localizer: Localizer
    let title: String
    let lines: [String]
    let count: Int
    let action: String
    let onConfirm: (String) -> Void
    let onCancel: () -> Void
    @State private var typed = ""

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.self) { Text($0).font(.system(.callout, design: .monospaced)) }
            }
            Text(l.t("apply.typeCount", count)).foregroundStyle(.secondary)
            TextField(l.t("apply.field"), text: $typed).frame(width: 200)
                .onSubmit { if Confirmation.matches(typed, expected: count) { onConfirm(typed) } }
            HStack {
                Spacer()
                Button(l.t("apply.cancel"), role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button(action) { onConfirm(typed) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Confirmation.matches(typed, expected: count))
            }
        }
        .padding(20).frame(width: 500)
    }
}

struct ApplyView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 14) {
            Text(session.isResume ? l.t("resume.title") : l.t("apply.title")).font(.title2).bold()
            content(l)
            if let e = session.runError { Label(l.render(e), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: Binding(get: { session.preparedApply != nil }, set: { if !$0 { session.discardPreparedApply() } })) {
            if let p = session.preparedApply {
                ConfirmSheet(title: session.isResume ? l.t("resume.confirmTitle") : l.t("apply.confirmTitle"),
                             lines: l.applyLines(p), count: p.moveCount,
                             action: session.isResume ? l.t("resume.confirm") : l.t("apply.move"),
                             onConfirm: session.confirmApply, onCancel: session.discardPreparedApply)
                    .environmentObject(localizer)
            }
        }
    }

    @ViewBuilder private func content(_ l: Strings) -> some View {
        switch session.busy {
        case .applying:
            ProgressView(value: Double(session.progress.done), total: Double(max(session.progress.total, 1)))
            Text(l.t("apply.progress", session.progress.done, session.progress.total)).foregroundStyle(.secondary)
            Button(l.t("apply.stop")) { session.cancelRun() }
            Text(l.t("apply.stopNote")).font(.callout).foregroundStyle(.secondary)
        case .preparing:
            HStack { ProgressView().controlSize(.small); Text(l.t("apply.checking")) }
        default:
            idle(l)
        }
    }

    @ViewBuilder private func idle(_ l: Strings) -> some View {
        if let r = session.applyResult {
            if r.cancelled {
                Label(l.t("apply.stopped", r.moved), systemImage: "pause.circle")
            } else {
                Label(l.t("apply.movedBytes", l.t("group.count", r.moved), Format.size(r.bytes)), systemImage: "checkmark.circle")
            }
        }
        if session.hasLog, !session.isResume, session.applyResult == nil {
            Text(l.t("apply.complete")).foregroundStyle(.secondary)
        }
        if !session.hasPlan {
            Text(l.t("apply.noPlan")).foregroundStyle(.secondary)
        } else if let block = session.applyBlock, session.problemCount > 0 {
            HStack {
                Label(l.applyBlock(block), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Button(l.t("review.recheck")) { session.recheck() }
            }
        } else if session.isResume || !session.hasLog {
            HStack {
                Button(session.isResume ? l.t("resume.button") : l.t("apply.button")) { session.prepareApply() }
                    .buttonStyle(.borderedProminent).tint(Color("ButtonFill")).disabled(!session.canApply)
                Text(l.t("apply.note")).font(.callout).foregroundStyle(.secondary)
            }
        }
        if session.hasLog {
            Button(l.t("undo.button")) { session.stage = .verify; session.prepareUndo() }
        }
    }
}

struct VerifyView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 14) {
            Text(l.t("verify.title")).font(.title2).bold()
            HStack(spacing: 12) {
                Button(l.t("verify.button")) { session.verify() }.disabled(session.busy != .none || !session.hasLog)
                Button(l.t("undo.button")) { session.prepareUndo() }.disabled(session.busy != .none || !session.hasLog)
                if session.canFinishRun { Button(l.t("verify.finish")) { session.finishRun() }.help(l.t("verify.finishNote")) }
                if session.busy == .verifying {
                    ProgressView().controlSize(.small)
                    Text(l.t("verify.checked", session.progress.done, session.progress.total)).foregroundStyle(.secondary)
                    Button(l.t("setup.cancel")) { session.cancelRun() }
                } else if session.busy == .undoing {
                    ProgressView().controlSize(.small); Text(l.t("verify.restoring")).foregroundStyle(.secondary)
                }
            }
            if !session.hasLog && session.undoResult == nil { Text(l.t("stage.blocked.nothingMoved")).foregroundStyle(.secondary) }
            if let e = session.runError { Label(l.render(e), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if session.canFinishRun { Text(l.t("verify.finishNote")).font(.callout).foregroundStyle(.secondary) }
            if let v = session.verifyResult { verifyReport(v, l) }
            if let u = session.undoResult { UndoReportView(result: u) }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func verifyReport(_ v: VerifyResult, _ l: Strings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(v.failed ? l.t("verify.failed") : l.t("verify.passed"), systemImage: v.failed ? "exclamationmark.triangle" : "checkmark.seal")
                .font(.headline).foregroundStyle(v.failed ? Color.red : Color.primary)
            ForEach(l.verifyLines(v), id: \.self) { Text($0).font(.system(.callout, design: .monospaced)) }
            if !v.problems.isEmpty {
                List(Array(v.problems.prefix(200).enumerated()), id: \.offset) { _, p in
                    Text(verbatim: "\(p.path): \(p.issues.map(l.verifyIssue).joined(separator: " "))").font(.callout).lineLimit(2)
                }
                .frame(minHeight: 120, maxHeight: 240)
                if v.problems.count > 200 { Text(l.t("verify.showing", v.problems.count)).font(.callout).foregroundStyle(.secondary) }
            }
        }
    }
}

/// The report after an undo: what came back, what was not found, what was left alone.
struct UndoReportView: View {
    @EnvironmentObject private var localizer: Localizer
    let result: UndoResult

    var body: some View {
        let l = localizer.strings, u = result
        VStack(alignment: .leading, spacing: 6) {
            Label(l.t("undo.restored", u.restored), systemImage: "arrow.uturn.backward.circle").font(.headline)
            let conflicts = u.skipped.filter(\.isConflict)
            let missing = u.skipped.filter { !$0.isConflict }
            if !missing.isEmpty {
                Text(l.t("undo.missing", missing.count))
                List(Array(missing.enumerated()), id: \.offset) { _, c in
                    Text(verbatim: c.entry.destination).font(.callout).lineLimit(2).truncationMode(.middle)
                }
                .frame(minHeight: 60, maxHeight: 140)
            }
            if conflicts.isEmpty {
                if missing.isEmpty {
                    Text(u.renamedLog != nil ? l.t("undo.allBack") : l.t("undo.nothing")).foregroundStyle(.secondary)
                }
            } else {
                Text(l.t("undo.conflicts", conflicts.count))
                List(Array(conflicts.enumerated()), id: \.offset) { _, c in
                    Text(verbatim: "\(c.entry.source): \(l.undoSkip(c.kind))").font(.callout).lineLimit(2)
                }
                .frame(minHeight: 100, maxHeight: 200)
            }
        }
    }
}

/// The confirmation sheet for undoing a run (the current one or one from the sidebar list).
struct UndoSheet: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer

    var body: some View {
        let l = localizer.strings
        if let p = session.preparedUndo {
            ConfirmSheet(title: l.t("undo.confirmTitle"),
                         lines: [l.t("undo.line", p.count)] + (p.truncatedTail ? [l.t("undo.truncated")] : []),
                         count: p.count, action: l.t("undo.confirm"), onConfirm: session.confirmUndo, onCancel: session.discardPreparedUndo)
        }
    }
}

/// A finished run from an earlier session, chosen in the sidebar. Only undo applies to it.
struct EarlierRunView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
    let id: String

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 14) {
            if let run = session.earlierRuns.first(where: { $0.id == id }) {
                Text(verbatim: run.date.formatted(.dateTime.locale(l.locale).year().month().day().hour().minute())).font(.title2).bold()
                Text(l.t("group.count", run.moves)).foregroundStyle(.secondary)
                if let from = run.sourceFolder { LabeledContent(l.t("insp.path"), value: from) }
                if let to = run.destinationFolder { LabeledContent(l.t("insp.goesTo"), value: to) }
                Text(l.t("verify.earlierNote")).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(l.t("undo.button")) { session.prepareUndo(earlier: run) }.disabled(session.busy != .none)
                    if session.busy == .undoing { ProgressView().controlSize(.small) }
                }
            } else {
                Text(l.t("verify.earlier")).font(.title2).bold()
            }
            if let e = session.runError { Label(l.render(e), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let u = session.undoResult { UndoReportView(result: u) }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
