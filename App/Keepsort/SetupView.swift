import KeepsortCore
import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
    @FocusState private var focus: SetupFocus?

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 16) {
            Text(l.t("setup.title")).font(.title2).bold()

            FolderRow(title: l.t("setup.source"), placeholder: l.t("setup.source.placeholder"), chooseLabel: l.t("setup.choose"),
                      url: session.source, message: session.message(for: .source).map(l.setupIssue),
                      focus: $focus, field: .source, choose: { session.pickFolder(for: .source) }, drop: { session.choose($0, for: .source) })
            Picker(l.t("setup.sortInto"), selection: $session.rootMode) {
                Text(l.t("setup.inPlace")).tag(true)
                Text(l.t("setup.another")).tag(false)
            }
            .pickerStyle(.radioGroup)
            .onChange(of: session.rootMode) { _ in session.refreshRestore() }

            if session.rootMode {
                VStack(alignment: .leading, spacing: 8) {
                    formField(l.t("setup.exclude"), text: $session.excludeText)
                    formField(l.t("setup.olderThan"), text: $session.olderThanText)
                }
                .frame(maxWidth: 560)
                Text(l.t("setup.optionsNote", l.t("setup.inPlace"))).font(.callout).foregroundStyle(.secondary)
            } else {
                Text(l.t("setup.optionsOther", l.t("setup.inPlace"))).font(.callout).foregroundStyle(.secondary)
                FolderRow(title: l.t("setup.dest"), placeholder: l.t("setup.dest.placeholder"), chooseLabel: l.t("setup.choose"),
                          url: session.destination, message: session.message(for: .destination).map(l.setupIssue),
                          focus: $focus, field: .destination, choose: { session.pickFolder(for: .destination) }, drop: { session.choose($0, for: .destination) })
            }

            HStack {
                Text(l.t("setup.work")).frame(width: 190, alignment: .leading)
                Text(session.workFolder?.path ?? l.t("setup.work.default")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(l.t("setup.change")) { session.pickFolder(for: .work) }
                if session.workFolder != nil { Button(l.t("setup.useDefault")) { session.reset(.work) } }
            }
            if let m = session.message(for: .work) { Label(l.setupIssue(m), systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout) }

            statusLine(l)

            if let error = session.pickError { Label(l.render(error), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }

            restoreNotice(l)

            if let error = session.scanError { Label(l.render(error), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }

            HStack(spacing: 12) {
                if session.scanning {
                    ProgressView().controlSize(.small)
                    Text(l.scanProgress(session.scanProgress)).foregroundStyle(.secondary)
                    Button(l.t("setup.cancel")) { session.cancelScan() }
                } else {
                    Button(l.t("setup.scan")) { session.scan() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color("ButtonFill"))
                        .keyboardShortcut(.defaultAction)
                        .disabled(!session.canScan)
                    Text(l.t("setup.scanNote")).font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .defaultFocus($focus, .source)
        .onAppear { focus = .source }
    }

    /// A text field with its label in the same leading column as the other Setup rows.
    private func formField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label).frame(width: 190, alignment: .leading)
            TextField(text: text, prompt: Text(verbatim: "")) { Text(label) }.labelsHidden()
        }
    }

    @ViewBuilder private func restoreNotice(_ l: Strings) -> some View {
        switch session.restore {
        case .fresh, .scanned, .planned:
            EmptyView()
        case .applied(let logged, let planned):
            HStack {
                Label(logged < planned ? l.t("restore.stopped", logged, planned) : l.t("restore.done", logged),
                      systemImage: "arrow.uturn.backward.circle")
                Button(logged < planned ? l.t("restore.resumeOrUndo") : l.t("restore.verifyOrUndo")) { session.openPreviousPlan() }
            }
        case .unrelated(let reason):
            if session.logPresent {
                HStack {
                    Label(l.t("restore.unrelatedLog", l.unrelated(reason)), systemImage: "arrow.uturn.backward.circle")
                    Button(l.t("undo.button")) { session.stage = .verify }
                }
            }
        }
    }

    @ViewBuilder private func statusLine(_ l: Strings) -> some View {
        if session.source == nil || (!session.rootMode && session.destination == nil) {
            Text(l.t("setup.chooseFolders")).foregroundStyle(.secondary)
        } else if session.issues.isEmpty {
            Label(session.rootMode ? l.t("setup.disk.inPlace") : l.t("setup.disk.same"), systemImage: "checkmark.circle")
        } else {
            Text(l.t("setup.fixAbove")).foregroundStyle(.secondary)
        }
    }
}

enum SetupFocus: Hashable { case source, destination }

private struct FolderRow: View {
    let title: String
    let placeholder: String
    let chooseLabel: String
    let url: URL?
    var message: String?
    let focus: FocusState<SetupFocus?>.Binding
    let field: SetupFocus
    let choose: () -> Void
    let drop: (URL) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row
            if let message { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout) }
        }
    }

    private var row: some View {
        HStack {
            Text(title).frame(width: 190, alignment: .leading)
            Text(url?.path ?? placeholder)
                .foregroundStyle(url == nil ? .secondary : .primary)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(chooseLabel, action: choose).focusable().focused(focus, equals: field)
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.5),
                                                                 style: StrokeStyle(lineWidth: 1, dash: [4])))
        .dropDestination(for: URL.self) { urls, _ in
            guard let first = urls.first, (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
            drop(first)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "\(title): \(url?.path ?? "")"))
    }
}
