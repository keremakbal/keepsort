import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
    @State private var showSettings = false

    var body: some View {
        let l = localizer.strings
        NavigationSplitView {
            List(selection: sidebarSelection) {
                Section(l.t("stage.section")) {
                    ForEach(Stage.allCases) { stage in
                        let block = session.blockedReason(for: stage).map(l.stageBlock)
                        Label(l.stage(stage), systemImage: stage.symbol)
                            .tag(SidebarItem.stage(stage))
                            .foregroundStyle(block == nil ? .primary : .secondary)
                            .help(block ?? l.stage(stage))
                            .accessibilityHint(block ?? "")
                    }
                }
                if !session.earlierRuns.isEmpty {
                    Section(l.t("verify.earlier")) {
                        ForEach(session.earlierRuns) { run in
                            Label(run.date.formatted(.dateTime.locale(l.locale).day().month().hour().minute()), systemImage: "clock.arrow.circlepath")
                                .tag(SidebarItem.earlier(run.id))
                                .help(run.sourceFolder ?? "")
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom, spacing: 0) { settingsButton(l) }
        } detail: {
            detail
                .safeAreaInset(edge: .bottom, spacing: 0) { footer(l) }
                .sheet(isPresented: Binding(get: { session.preparedUndo != nil }, set: { if !$0 { session.discardPreparedUndo() } })) {
                    UndoSheet()
                }
        }
    }

    private func settingsButton(_ l: Strings) -> some View {
        HStack {
            Button { showSettings.toggle() } label: { Label(l.t("settings.title"), systemImage: "gearshape") }
                .buttonStyle(.borderless)
                .keyboardShortcut(",", modifiers: .command)
                .popover(isPresented: $showSettings, arrowEdge: .trailing) {
                    SettingsView().environmentObject(localizer)
                }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private enum SidebarItem: Hashable {
        case stage(Stage)
        case earlier(String)
    }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(
            get: { session.selectedEarlierID.map(SidebarItem.earlier) ?? .stage(session.stage) },
            set: {
                switch $0 {
                case .stage(let new)?:
                    if session.canOpen(new) { session.stage = new; session.selectedEarlierID = nil }
                case .earlier(let id)?:
                    session.selectedEarlierID = id
                case nil: break
                }
            }
        )
    }

    @ViewBuilder private var detail: some View {
        if let id = session.selectedEarlierID {
            EarlierRunView(id: id)
        } else {
            stageDetail
        }
    }

    @ViewBuilder private var stageDetail: some View {
        switch session.stage {
        case .setup: SetupView()
        case .review: ReviewView()
        case .apply: ApplyView()
        case .verify: VerifyView()
        }
    }

    private func footer(_ l: Strings) -> some View {
        HStack {
            Text(l.footer(session.footerState))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
