import KeepsortCore
import SwiftUI

/// Shared typed-count confirmation: the user must type the exact number of moves.
private struct ConfirmSheet: View {
    let title: String
    let lines: [String]
    let count: Int
    let action: String
    let onConfirm: (String) -> Void
    let onCancel: () -> Void
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.self) { Text($0).font(.system(.callout, design: .monospaced)) }
            }
            Text("Nothing is deleted or overwritten. Type \(count) to confirm.").foregroundStyle(.secondary)
            TextField("Number of moves", text: $typed).frame(width: 160)
                .onSubmit { if Confirmation.matches(typed, expected: count) { onConfirm(typed) } }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button(action) { onConfirm(typed) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Confirmation.matches(typed, expected: count))
            }
        }
        .padding(20).frame(width: 460)
    }
}

struct ApplyView: View {
    @EnvironmentObject private var session: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(session.isResume ? "Resume" : "Apply").font(.title2).bold()
            content
            if let e = session.runError { Label(e, systemImage: "exclamationmark.triangle") }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: Binding(get: { session.preparedApply != nil }, set: { if !$0 { session.discardPreparedApply() } })) {
            if let p = session.preparedApply {
                ConfirmSheet(title: session.isResume ? "Resume this run?" : "Move these items?",
                             lines: ["\(Format.count(p.moveCount, "move")), \(Format.size(p.totalBytes))"] + p.summaryLines().dropFirst(), count: p.moveCount,
                             action: session.isResume ? "Resume" : "Move",
                             onConfirm: session.confirmApply, onCancel: session.discardPreparedApply)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch session.busy {
        case .applying:
            ProgressView(value: Double(session.progress.done), total: Double(max(session.progress.total, 1)))
            Text("Moved \(session.progress.done) of \(session.progress.total).").foregroundStyle(.secondary)
            Button("Stop") { session.cancelRun() }
            Text("Stopping takes effect between moves. Everything moved so far stays logged and can be resumed or undone.")
                .font(.callout).foregroundStyle(.secondary)
        case .preparing:
            HStack { ProgressView().controlSize(.small); Text("Checking the plan…") }
        default:
            idle
        }
    }

    @ViewBuilder private var idle: some View {
        if let r = session.applyResult {
            if r.cancelled {
                Label("Stopped after \(Format.count(r.moved, "move")). Resume to finish, or undo.", systemImage: "pause.circle")
            } else {
                Label("Moved \(Format.count(r.moved, "item")) (\(Format.size(r.bytes))).", systemImage: "checkmark.circle")
            }
        }
        if session.hasLog, session.applyResult?.cancelled != false, !session.isResume, session.applyResult == nil {
            Text("This run is complete. Verify it, or undo it.").foregroundStyle(.secondary)
        }
        if !session.hasPlan {
            Text("There is no plan yet. Scan a folder first.").foregroundStyle(.secondary)
        } else if let reason = session.applyBlockedReason, session.problemCount > 0 {
            Label(reason, systemImage: "exclamationmark.triangle")
        } else if session.isResume || !session.hasLog {
            HStack {
                Button(session.isResume ? "Resume…" : "Apply…") { session.prepareApply() }
                    .buttonStyle(.borderedProminent).disabled(!session.canApply)
                Text("You will see a summary and confirm before anything moves.").font(.callout).foregroundStyle(.secondary)
            }
        }
        if session.hasLog {
            Button("Undo…") { session.stage = .verify; session.prepareUndo() }
        }
    }
}

struct VerifyView: View {
    @EnvironmentObject private var session: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Verify and undo").font(.title2).bold()
            HStack(spacing: 12) {
                Button("Verify") { session.verify() }.disabled(session.busy != .none || !session.hasLog)
                Button("Undo…") { session.prepareUndo() }.disabled(session.busy != .none || !session.hasLog)
                if session.busy == .verifying {
                    ProgressView().controlSize(.small)
                    Text("Checked \(session.progress.done) of \(session.progress.total).").foregroundStyle(.secondary)
                    Button("Cancel") { session.cancelRun() }
                } else if session.busy == .undoing {
                    ProgressView().controlSize(.small); Text("Restoring…").foregroundStyle(.secondary)
                }
            }
            if !session.hasLog && session.undoResult == nil { Text("Nothing has been moved yet.").foregroundStyle(.secondary) }
            if let e = session.runError { Label(e, systemImage: "exclamationmark.triangle") }
            if let v = session.verifyResult { verifyReport(v) }
            if let u = session.undoResult { undoReport(u) }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: Binding(get: { session.preparedUndo != nil }, set: { if !$0 { session.discardPreparedUndo() } })) {
            if let p = session.preparedUndo {
                ConfirmSheet(title: "Move these items back?",
                             lines: ["Undo: \(Format.count(p.count, "move")) in reverse order"] + (p.truncatedTail ? ["The log ends with a partial line, which is ignored."] : []),
                             count: p.count, action: "Undo", onConfirm: session.confirmUndo, onCancel: session.discardPreparedUndo)
            }
        }
    }

    private func verifyReport(_ v: VerifyResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(v.failed ? "Verify found problems." : "Verify passed.", systemImage: v.failed ? "exclamationmark.triangle" : "checkmark.seal")
                .font(.headline)
            ForEach(v.summaryLines(), id: \.self) { Text($0).font(.system(.callout, design: .monospaced)) }
            if !v.problems.isEmpty {
                List(Array(v.problems.prefix(200).enumerated()), id: \.offset) { _, p in
                    Text("\(p.kind.rawValue): \(p.path) \(p.detail)").font(.callout).lineLimit(2)
                }
                .frame(minHeight: 120, maxHeight: 240)
                if v.problems.count > 200 { Text("Showing 200 of \(v.problems.count). The full list is in the report file.").font(.callout).foregroundStyle(.secondary) }
            }
        }
    }

    private func undoReport(_ u: UndoResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Restored \(Format.count(u.restored, "item")).", systemImage: "arrow.uturn.backward.circle").font(.headline)
            let conflicts = u.skipped.filter(\.isConflict)
            if conflicts.isEmpty {
                Text(u.renamedLog != nil ? "Everything is back. You can scan again." : "Nothing needed restoring.").foregroundStyle(.secondary)
            } else {
                Text("\(Format.count(conflicts.count, "item")) could not be restored. They were left alone and the log was kept.")
                List(Array(conflicts.enumerated()), id: \.offset) { _, c in Text("\(c.entry.source): \(c.reason)").font(.callout).lineLimit(2) }
                    .frame(minHeight: 100, maxHeight: 200)
            }
        }
    }
}
