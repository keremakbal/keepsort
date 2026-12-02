import KeepsortCore
import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @EnvironmentObject private var session: SessionModel
    @State private var picking: FolderRole?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tidy a folder").font(.title2).bold()

            FolderRow(title: "Folder to tidy", placeholder: "Choose the folder to sort", url: session.source,
                      choose: { picking = .source }, drop: { session.choose($0, for: .source) })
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
                          choose: { picking = .destination }, drop: { session.choose($0, for: .destination) })
            }

            HStack {
                Text("Work folder").frame(width: 150, alignment: .leading)
                Text(session.workFolder?.path ?? "App container (default)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Change…") { picking = .work }
                if session.workFolder != nil { Button("Use Default") { session.reset(.work) } }
            }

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
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                      allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result, let role = picking { session.choose(url, for: role) }
            picking = nil
        }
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
                Label("A plan for these folders is ready (\(rows) items).", systemImage: "clock.arrow.circlepath")
                Button("Open Plan") { session.openPreviousPlan() }
            }
        case .applied(let logged, let planned):
            HStack {
                Label(logged < planned
                      ? "A previous run stopped after \(logged) of \(planned) moves. Resume or undo it before scanning again."
                      : "A previous run moved \(logged) items. Verify or undo it before scanning again.",
                      systemImage: "arrow.uturn.backward.circle")
                Button(logged < planned ? "Resume or Undo…" : "Verify or Undo…") { session.openPreviousPlan() }
            }
        case .unrelated(let reason):
            Label("Earlier files in the work folder belong to a different run. \(reason) Scanning starts fresh and replaces them.",
                  systemImage: "info.circle")
        }
    }

    @ViewBuilder private var statusLine: some View {
        if session.source == nil || (!session.rootMode && session.destination == nil) {
            Text("Choose the folders to continue.").foregroundStyle(.secondary)
        } else if session.issues.isEmpty {
            Label(session.rootMode ? "Files stay on this disk. Moves are instant renames, not copies."
                                   : "Same disk: yes. Moves are instant renames, not copies.", systemImage: "checkmark.circle")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(session.issues, id: \.self) { issue in
                    Label(Self.message(issue), systemImage: "exclamationmark.triangle")
                }
            }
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
    let choose: () -> Void
    let drop: (URL) -> Void
    @State private var targeted = false

    var body: some View {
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
