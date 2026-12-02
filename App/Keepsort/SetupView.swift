import KeepsortCore
import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @EnvironmentObject private var session: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tidy a folder").font(.title2).bold()

            FolderRow(title: "Folder to tidy", placeholder: "Choose the folder to sort", url: session.source,
                      message: session.message(for: .source),
                      choose: { session.pickFolder(for: .source) }, drop: { session.choose($0, for: .source) })
            Picker("Sort into", selection: $session.rootMode) {
                Text("Folders inside this folder").tag(true)
                Text("Another folder").tag(false)
            }
            .pickerStyle(.radioGroup)
            .onChange(of: session.rootMode) { _ in session.refreshRestore() }

            if session.rootMode {
                optionsForm
            } else {
                FolderRow(title: "Move sorted files to", placeholder: "Choose where the sorted files go", url: session.destination,
                          message: session.message(for: .destination),
                          choose: { session.pickFolder(for: .destination) }, drop: { session.choose($0, for: .destination) })
            }

            HStack {
                Text("Work folder").frame(width: 150, alignment: .leading)
                Text(session.workFolder?.path ?? "App container (default)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Change…") { session.pickFolder(for: .work) }
                if session.workFolder != nil { Button("Use Default") { session.reset(.work) } }
            }
            if let m = session.message(for: .work) { Label(m, systemImage: "exclamationmark.triangle").font(.callout) }

            statusLine

            if let error = session.pickError { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.primary) }

            restoreNotice

            if let error = session.scanError { Label(error, systemImage: "exclamationmark.triangle") }

            HStack(spacing: 12) {
                if session.scanning {
                    ProgressView().controlSize(.small)
                    Text(session.scanProgress).foregroundStyle(.secondary)
                    Button("Cancel") { session.cancelScan() }
                } else {
                    Button("Scan") { session.scan() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!session.canScan)
                    Text("Scanning only reads. Nothing moves.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var optionsForm: some View {
        Form {
            TextField("Leave out (names, comma separated)", text: $session.excludeText)
            TextField("Only items older than (days)", text: $session.olderThanText)
        }
        .frame(maxWidth: 520)
    }

    @ViewBuilder private var restoreNotice: some View {
        switch session.restore {
        case .fresh, .scanned:
            EmptyView()
        case .planned(let rows):
            HStack {
                Label("A plan for these folders is ready (\(Format.count(rows, "item"))).", systemImage: "clock.arrow.circlepath")
                Button("Open Plan") { session.openPreviousPlan() }
            }
        case .applied(let logged, let planned):
            HStack {
                Label(logged < planned
                      ? "A previous run stopped after \(logged) of \(planned) moves. Resume or undo it before scanning again."
                      : "A previous run moved \(Format.count(logged, "item")). Verify or undo it before scanning again.",
                      systemImage: "arrow.uturn.backward.circle")
                Button(logged < planned ? "Resume or Undo…" : "Verify or Undo…") { session.openPreviousPlan() }
            }
        case .unrelated(let reason):
            if session.logPresent {
                HStack {
                    Label("The work folder holds a move log from a different run. \(reason.english) Undo it before scanning; a scan would replace the manifest and plan that verify and resume need.",
                          systemImage: "arrow.uturn.backward.circle")
                    Button("Undo…") { session.stage = .verify }
                }
            } else {
                Label("The work folder holds manifest.csv and plan.csv from a different run. \(reason.english) A new scan replaces those two files. Nothing in your folders changes.",
                      systemImage: "info.circle")
            }
        }
    }

    @ViewBuilder private var statusLine: some View {
        if session.source == nil || (!session.rootMode && session.destination == nil) {
            Text("Choose the folders to continue.").foregroundStyle(.secondary)
        } else if session.issues.isEmpty {
            Label(session.rootMode ? "Files stay on this disk. Moves are instant renames, not copies."
                                   : "Same disk: yes. Moves are instant renames, not copies.", systemImage: "checkmark.circle")
        } else {
            Text("Fix the problems above to scan.").foregroundStyle(.secondary)
        }
    }

    static func message(_ issue: SetupIssue) -> String {
        switch issue {
        case .sourceNotAFolder: return "The folder to tidy cannot be read. Choose it again."
        case .destinationInsideSource: return "The destination must not be inside the folder you are tidying. Choose another folder."
        case .differentVolume: return "The destination is on a different disk. Choose a folder on the same disk as the source."
        case .workFolderInsideSource: return "The work folder must not be inside the folder you are tidying. Choose another folder."
        }
    }
}


private struct FolderRow: View {
    let title: String
    let placeholder: String
    let url: URL?
    var message: String?
    let choose: () -> Void
    let drop: (URL) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row
            if let message { Label(message, systemImage: "exclamationmark.triangle").font(.callout) }
        }
    }

    private var row: some View {
        HStack {
            Text(title).frame(width: 150, alignment: .leading)
            Text(url?.path ?? placeholder)
                .foregroundStyle(url == nil ? .secondary : .primary)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Choose…", action: choose)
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
        .accessibilityLabel("\(title): \(url?.path ?? "none chosen")")
    }
}
