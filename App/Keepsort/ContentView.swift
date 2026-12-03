import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionModel
    @EnvironmentObject private var localizer: Localizer
    @State private var showSettings = false

    var body: some View {
        let l = localizer.strings
        NavigationSplitView {
            List(selection: stageSelection) {
                Section(l.t("stage.section")) {
                    ForEach(Stage.allCases) { stage in
                        let block = session.blockedReason(for: stage).map(l.stageBlock)
                        Label(l.stage(stage), systemImage: stage.symbol)
                            .tag(stage)
                            .foregroundStyle(block == nil ? .primary : .secondary)
                            .help(block ?? l.stage(stage))
                            .accessibilityHint(block ?? "")
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom, spacing: 0) { settingsButton(l) }
        } detail: {
            detail
                .safeAreaInset(edge: .bottom, spacing: 0) { footer(l) }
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

    private var stageSelection: Binding<Stage?> {
        Binding(
            get: { session.stage },
            set: { if let new = $0, session.canOpen(new) { session.stage = new } }
        )
    }

    @ViewBuilder private var detail: some View {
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
