import KeepsortCore
import QuickLook
import SwiftUI

private enum PlanGroup: String, CaseIterable, Identifiable {
    case attention, documents, media, archives, installers, apps, duplicates, secrets, other
    var id: String { rawValue }
}

private enum RuleFilter: String, CaseIterable, Identifiable {
    case all, attention, duplicates, secrets, changed, problems
    var id: String { rawValue }
}

private enum Sorting: String, CaseIterable, Identifiable {
    case name, size, goesTo
    var id: String { rawValue }
}

struct ReviewView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
    @State private var selection: Set<String> = []
    @State private var filter: RuleFilter = .all
    @State private var search = ""
    @State private var sorting: Sorting = .name
    @State private var grouped = true
    @State private var quickLook: URL?
    @State private var changing = false

    /// Selected plan rows only; a group heading is selectable in the list but is not a file.
    private var selectedSources: Set<String> { selection.intersection(Set(session.rows.map(\.source))) }

    var body: some View {
        let l = localizer.strings
        VStack(spacing: 0) {
            if session.rows.isEmpty {
                Text(l.t("review.empty")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    list(l).frame(minWidth: 520)
                    inspector(l).frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
                }
                statusBar(l)
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: l.t("review.search"))
        .toolbar { toolbar(l) }
        .quickLookPreview($quickLook)
        .sheet(isPresented: $changing) { ChangeDestinationSheet(sources: selectedSources) }
    }

    // MARK: data

    private func shown(_ l: Strings) -> [PlanEntry] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let base = session.rows.filter { row in
            guard q.isEmpty || name(of: row).localizedCaseInsensitiveContains(q) else { return false }
            switch filter {
            case .all: return true
            case .attention: return row.needsAttention
            case .duplicates: return row.rule == .duplicate
            case .secrets: return row.rule == .credential
            case .changed: return session.isEdited(row)
            case .problems: return session.problemsBySource[row.source] != nil
            }
        }
        switch sorting {
        case .name: return base.sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
        case .size: return base.sorted { ($0.size ?? 0) > ($1.size ?? 0) }
        case .goesTo: return base.sorted { $0.destination.localizedStandardCompare($1.destination) == .orderedAscending }
        }
    }

    private func name(of row: PlanEntry) -> String { URL(fileURLWithPath: row.source).lastPathComponent }

    private func group(of row: PlanEntry) -> PlanGroup {
        if row.needsAttention { return .attention }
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

    private func goesTo(_ row: PlanEntry, _ l: Strings) -> String {
        guard !row.destination.isEmpty, let root = session.destinationRoot?.path else { return l.t("insp.stays") }
        let p = row.destination
        return p.hasPrefix(root + "/") ? String(p.dropFirst(root.count + 1)) : p
    }

    // MARK: views

    private func header(_ l: Strings) -> some View {
        HStack(spacing: 10) {
            Text(l.t("col.name")).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            Text(l.t("col.goesTo")).frame(minWidth: 110, idealWidth: 180, maxWidth: .infinity, alignment: .leading)
            Text(l.t("col.why")).frame(minWidth: 140, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
            Text(l.t("col.size")).frame(width: 80, alignment: .trailing)
            Color.clear.frame(width: 16, height: 1)
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 5)
        .background(.bar).overlay(alignment: .bottom) { Divider() }
        .accessibilityHidden(true)
    }

    private func list(_ l: Strings) -> some View {
        VStack(spacing: 0) { header(l); listBody(l) }
    }

    private func listBody(_ l: Strings) -> some View {
        let rows = shown(l)
        return List(selection: $selection) {
            if rows.isEmpty {
                VStack(spacing: 6) {
                    Text(l.t("review.noMatch"))
                    Button(l.t("review.clearFilters")) { filter = .all; search = "" }
                }
                .frame(maxWidth: .infinity).padding(.top, 24)
            } else if grouped {
                ForEach(PlanGroup.allCases) { g in
                    let members = rows.filter { group(of: $0) == g }
                    if !members.isEmpty {
                        DisclosureGroup {
                            ForEach(members, id: \.source) { rowView($0, l) }
                        } label: {
                            Text(verbatim: "\(l.t("group." + g.rawValue))  ").bold()
                                + Text(verbatim: "\(l.t("group.count", members.count)), \(sizeText(members))").foregroundColor(.secondary)
                        }
                    }
                }
            } else {
                ForEach(rows, id: \.source) { rowView($0, l) }
            }
        }
        .contextMenu(forSelectionType: String.self) { sources in
            let files = sources.intersection(Set(session.rows.map(\.source)))
            Button(l.t("ctx.change")) { selection = files; changing = true }.disabled(files.isEmpty)
            Button(l.t("ctx.keep")) { session.keepInPlace(files) }.disabled(files.isEmpty)
            Button(l.t("ctx.revert")) { session.revert(files) }.disabled(files.isEmpty)
            Divider()
            if let one = files.first, files.count == 1 {
                Button(l.t("ctx.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: one)]) }
            }
        }
    }

    private func rowView(_ row: PlanEntry, _ l: Strings) -> some View {
        let problems = session.problemsBySource[row.source] ?? []
        let why = l.why(row)
        return HStack(spacing: 10) {
            Text(name(of: row)).lineLimit(2).truncationMode(.middle).help(name(of: row))
                .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            Text(goesTo(row, l)).lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary).help(row.destination)
                .frame(minWidth: 110, idealWidth: 180, maxWidth: .infinity, alignment: .leading)
            Text(why).lineLimit(2).foregroundStyle(.secondary).help(why)
                .frame(minWidth: 140, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
            Text(row.size.map(Format.size) ?? "").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)
            Group {
                if !problems.isEmpty { Image(systemName: "exclamationmark.triangle").accessibilityLabel(l.t("a11y.problem")) }
                else if session.isEdited(row) { Image(systemName: "pencil").accessibilityLabel(l.t("a11y.changed")) }
                else { Color.clear }
            }
            .frame(width: 16)
        }
        .tag(row.source)
        .accessibilityElement(children: .combine)
    }

    private func inspector(_ l: Strings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if selectedSources.count == 1, let row = session.rows.first(where: { $0.source == selectedSources.first }) {
                Text(name(of: row)).font(.headline).lineLimit(2)
                detail(l.t("insp.path"), row.source)
                detail(l.t("insp.size"), row.size.map(Format.size) ?? l.t("insp.na"))
                if !row.sha256.isEmpty { detail(l.t("insp.hash"), String(row.sha256.prefix(12)) + "…") }
                detail(l.t("insp.why"), l.why(row))
                detail(l.t("insp.goesTo"), row.destination.isEmpty ? l.t("insp.stays") : row.destination)
                ForEach(session.problemsBySource[row.source] ?? [], id: \.code) { p in
                    Label(l.problem(p.code), systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
                }
                Spacer()
            } else if selectedSources.count > 1 {
                Text(l.t("insp.multi", selectedSources.count)).font(.headline)
                Spacer()
            } else {
                Text(l.t("insp.selectOne")).foregroundStyle(.secondary)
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

    private func statusBar(_ l: Strings) -> some View {
        HStack {
            Text(l.t("status.shown", shown(l).count, session.rows.count)).foregroundStyle(.secondary)
            Spacer()
            if let e = session.editError { Text(l.render(e)).foregroundStyle(.secondary) }
            if let block = session.applyBlock {
                Label(l.applyBlock(block), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                if session.problemCount > 0 {
                    Button(l.t("status.showProblems")) { filter = .problems }
                    Button(l.t("review.recheck")) { session.recheck() }
                }
            } else {
                Label(l.t("status.ready"), systemImage: "checkmark.circle")
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(.bar).overlay(alignment: .top) { Divider() }
    }

    @ToolbarContentBuilder private func toolbar(_ l: Strings) -> some ToolbarContent {
        ToolbarItemGroup {
            Picker(l.t("toolbar.show"), selection: $filter) { ForEach(RuleFilter.allCases) { Text(l.t("filter." + $0.rawValue)).tag($0) } }
                .help(l.t("help.show"))
            Picker(l.t("toolbar.sortBy"), selection: $sorting) { ForEach(Sorting.allCases) { Text(l.t("sort." + $0.rawValue)).tag($0) } }
                .help(l.t("help.sort"))
            Toggle(isOn: $grouped) { Label(l.t("toolbar.group"), systemImage: "rectangle.3.group") }.help(l.t("help.group"))
            Button { changing = true } label: { Label(l.t("toolbar.change"), systemImage: "folder.badge.gearshape") }
                .help(l.t("help.change")).disabled(selectedSources.isEmpty)
            Button { session.keepInPlace(selectedSources) } label: { Label(l.t("toolbar.keep"), systemImage: "pin") }
                .help(l.t("help.keep")).disabled(selectedSources.isEmpty)
            Button { quickLook = selectedSources.count == 1 ? selectedSources.first.map { URL(fileURLWithPath: $0) } : nil } label: {
                Label(l.t("toolbar.quickLook"), systemImage: "eye")
            }
            .keyboardShortcut("y", modifiers: .command)
            .help(l.t("help.quickLook"))
            .disabled(selectedSources.count != 1)
        }
    }

    private func sizeText(_ rows: [PlanEntry]) -> String { Format.size(rows.reduce(0) { $0 + ($1.size ?? 0) }) }
}

private struct ChangeDestinationSheet: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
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

    private var subfolderProblem: SubfolderProblem? { subfolder.isEmpty ? nil : PlanEdit.subfolderProblem(subfolder) }

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 14) {
            Text(l.t("change.title", sources.count)).font(.headline)
            if choices.isEmpty {
                Text(l.t("change.mixed")).foregroundStyle(.secondary)
            } else {
                Picker(l.t("change.folder"), selection: $folder) { ForEach(choices, id: \.self) { Text($0).tag($0) } }
                if session.rootMode {
                    Text(l.t("change.inPlace")).font(.callout).foregroundStyle(.secondary)
                } else {
                    TextField(l.t("change.subfolder"), text: $subfolder)
                    if let p = subfolderProblem { Label(l.subfolder(p), systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout) }
                }
            }
            HStack {
                Spacer()
                Button(l.t("change.cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.t("change.confirm")) {
                    session.setDestination(of: sources, folder: folder, subfolder: subfolder.isEmpty ? nil : subfolder)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(choices.isEmpty || subfolderProblem != nil || folder.isEmpty)
            }
        }
        .padding(20).frame(width: 420)
        .onAppear { folder = choices.first ?? "" }
    }
}
