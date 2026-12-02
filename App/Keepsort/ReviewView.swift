import KeepsortCore
import QuickLook
import SwiftUI

private enum Group: String, CaseIterable, Identifiable {
    case attention = "Needs a look", documents = "Documents", media = "Media", archives = "Archives",
         installers = "Installers", apps = "Apps", duplicates = "Duplicates", secrets = "Secrets", other = "Other"
    var id: String { rawValue }
}

private enum RuleFilter: String, CaseIterable, Identifiable {
    case all = "All", attention = "Needs a look", duplicates = "Duplicates", secrets = "Secrets", edited = "Changed", problems = "Problems"
    var id: String { rawValue }
}

private enum Sorting: String, CaseIterable, Identifiable {
    case name = "Name", size = "Size", destination = "Goes to"
    var id: String { rawValue }
}

struct ReviewView: View {
    @EnvironmentObject private var session: SessionModel
    @State private var selection: Set<String> = []
    @State private var filter: RuleFilter = .all
    @State private var search = ""
    @State private var sorting: Sorting = .name
    @State private var grouped = true
    @State private var quickLook: URL?
    @State private var changing = false

    var body: some View {
        VStack(spacing: 0) {
            if session.rows.isEmpty {
                Text("Nothing to move: this folder is already tidy.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    list.frame(minWidth: 520)
                    inspector.frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
                }
                statusBar
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search by name")
        .toolbar { toolbar }
        .quickLookPreview($quickLook)
        .sheet(isPresented: $changing) { ChangeDestinationSheet(sources: selection).environmentObject(session) }
    }

    // MARK: data

    private var shown: [PlanEntry] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let base = session.rows.filter { row in
            guard q.isEmpty || name(of: row).localizedCaseInsensitiveContains(q) else { return false }
            switch filter {
            case .all: return true
            case .attention: return group(of: row) == .attention
            case .duplicates: return row.rule == .duplicate
            case .secrets: return row.rule == .credential
            case .edited: return session.isEdited(row)
            case .problems: return session.problemsBySource[row.source] != nil
            }
        }
        switch sorting {
        case .name: return base.sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
        case .size: return base.sorted { ($0.size ?? 0) > ($1.size ?? 0) }
        case .destination: return base.sorted { $0.destination.localizedStandardCompare($1.destination) == .orderedAscending }
        }
    }

    private func name(of row: PlanEntry) -> String { URL(fileURLWithPath: row.source).lastPathComponent }

    private func group(of row: PlanEntry) -> Group {
        if row.rule == .skipped || row.rule == .folder && row.note.contains("review")
            || row.note.contains("renamed") || row.note.contains(PlanSummary.flagNote) { return .attention }
        let parts = URL(fileURLWithPath: row.destination).deletingLastPathComponent().pathComponents.reversed()
        for p in parts {
            switch p {
            case "doc": return .documents
            case "media": return .media
            case "zip": return .archives
            case "dmg", "pkg": return .installers
            case "app": return .apps
            case "_duplicates": return .duplicates
            case "_secrets": return .secrets
            default: continue
            }
        }
        return .other
    }

    private func reason(of row: PlanEntry) -> String {
        switch row.rule {
        case .skipped: return row.note
        case .credential: return "Looks like a credential"
        case .duplicate: return row.note.isEmpty ? "Duplicate" : row.note.capitalizedFirst
        case .folder: return row.note.contains("review") ? "Folder: review before moving" : "Whole folder"
        case .byExtension: return "By file type"
        case .other: return "No matching type"
        }
    }

    private func goesTo(_ row: PlanEntry) -> String {
        guard !row.destination.isEmpty, let root = session.destinationRoot?.path else { return "Stays where it is" }
        let p = row.destination
        return p.hasPrefix(root + "/") ? String(p.dropFirst(root.count + 1)) : p
    }

    // MARK: views

    private var list: some View {
        let rows = shown
        return List(selection: $selection) {
            if rows.isEmpty {
                VStack(spacing: 6) {
                    Text("No items match")
                    Button("Clear Filters") { filter = .all; search = "" }
                }
                .frame(maxWidth: .infinity).padding(.top, 24)
            } else if grouped {
                ForEach(Group.allCases) { g in
                    let members = rows.filter { group(of: $0) == g }
                    if !members.isEmpty {
                        DisclosureGroup {
                            ForEach(members, id: \.source) { rowView($0) }
                        } label: {
                            Text("\(g.rawValue)  ").bold() + Text("\(members.count) items, \(sizeText(members))").foregroundColor(.secondary)
                        }
                    }
                }
            } else {
                ForEach(rows, id: \.source) { rowView($0) }
            }
        }
        .contextMenu(forSelectionType: String.self) { sources in
            Button("Change Destination…") { selection = sources; changing = true }.disabled(sources.isEmpty)
            Button("Revert to Suggested") { session.revert(sources) }.disabled(sources.isEmpty)
            Divider()
            if let one = sources.first, sources.count == 1 {
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: one)]) }
            }
        }
    }

    private func rowView(_ row: PlanEntry) -> some View {
        let problems = session.problemsBySource[row.source] ?? []
        return HStack(spacing: 10) {
            Text(name(of: row)).lineLimit(1).truncationMode(.middle).frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            Text(goesTo(row)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).frame(width: 150, alignment: .leading)
            Text(reason(of: row)).lineLimit(1).truncationMode(.tail).foregroundStyle(.secondary).frame(width: 170, alignment: .leading)
            Text(row.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "").monospacedDigit()
                .foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
            if !problems.isEmpty { Image(systemName: "exclamationmark.triangle").accessibilityLabel("Problem") }
            else if session.isEdited(row) { Image(systemName: "pencil").accessibilityLabel("Changed") }
        }
        .tag(row.source)
        .accessibilityElement(children: .combine)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            if selection.count == 1, let row = session.rows.first(where: { $0.source == selection.first }) {
                Text(name(of: row)).font(.headline).lineLimit(2)
                detail("Path", row.source)
                detail("Size", row.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "n/a")
                if !row.sha256.isEmpty { detail("Hash", String(row.sha256.prefix(12)) + "…") }
                detail("Why", reason(of: row))
                detail("Goes to", row.destination.isEmpty ? "Stays where it is" : row.destination)
                ForEach(session.problemsBySource[row.source] ?? [], id: \.message) { p in
                    Label(p.message, systemImage: "exclamationmark.triangle").font(.callout)
                }
                Spacer()
            } else if selection.count > 1 {
                Text("\(selection.count) items selected").font(.headline)
                Spacer()
            } else {
                Text("Select an item to see details.").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusBar: some View {
        HStack {
            Text("\(shown.count) of \(session.rows.count) shown").foregroundStyle(.secondary)
            Spacer()
            if session.problemCount > 0 {
                Label("\(session.problemCount) problems. Fix them before applying.", systemImage: "exclamationmark.triangle")
            }
            if let e = session.editError { Text(e).foregroundStyle(.secondary) }
        }
        .font(.callout)
        .padding(.horizontal, 12).frame(height: 28)
        .background(.bar).overlay(alignment: .top) { Divider() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Picker("Show", selection: $filter) { ForEach(RuleFilter.allCases) { Text($0.rawValue).tag($0) } }
            Picker("Sort by", selection: $sorting) { ForEach(Sorting.allCases) { Text($0.rawValue).tag($0) } }
            Toggle(isOn: $grouped) { Label("Group", systemImage: "rectangle.3.group") }.help("Group by what needs attention")
            Button { changing = true } label: { Label("Change Destination", systemImage: "folder.badge.gearshape") }
                .disabled(selection.isEmpty)
            Button { quickLook = selection.count == 1 ? selection.first.map { URL(fileURLWithPath: $0) } : nil } label: {
                Label("Quick Look", systemImage: "eye")
            }
            .keyboardShortcut("y", modifiers: .command)
            .disabled(selection.count != 1)
        }
    }

    private func sizeText(_ rows: [PlanEntry]) -> String {
        ByteCountFormatter.string(fromByteCount: rows.reduce(0) { $0 + ($1.size ?? 0) }, countStyle: .file)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private struct ChangeDestinationSheet: View {
    @EnvironmentObject private var session: SessionModel
    @Environment(\.dismiss) private var dismiss
    let sources: Set<String>
    @State private var folder = ""
    @State private var subfolder = ""

    private var choices: [String] {
        let sets = session.rows.filter { sources.contains($0.source) && $0.rule != .skipped }.map { Set(PlanEdit.folderChoices(for: $0)) }
        guard var common = sets.first else { return [] }
        for s in sets.dropFirst() { common.formIntersection(s) }
        return common.sorted()
    }

    private var subfolderProblem: String? { subfolder.isEmpty ? nil : PlanEdit.subfolderProblem(subfolder) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Change destination for \(sources.count) item\(sources.count == 1 ? "" : "s")").font(.headline)
            if choices.isEmpty {
                Text("The selection mixes items that can go to different folders. Select them separately.").foregroundStyle(.secondary)
            } else {
                Picker("Folder", selection: $folder) { ForEach(choices, id: \.self) { Text($0).tag($0) } }
                if session.rootMode {
                    Text("When tidying in place, items go directly into the category folders.").font(.callout).foregroundStyle(.secondary)
                } else {
                    TextField("New subfolder (optional)", text: $subfolder)
                    if let p = subfolderProblem { Label(p, systemImage: "exclamationmark.triangle").font(.callout) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Change") {
                    session.setDestination(of: sources, folder: folder, subfolder: subfolder.isEmpty ? nil : subfolder)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(choices.isEmpty || subfolderProblem != nil || folder.isEmpty)
            }
        }
        .padding(20).frame(width: 400)
        .onAppear { folder = choices.first ?? "" }
    }
}
