import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionModel

    var body: some View {
        NavigationSplitView {
            List(selection: stageSelection) {
                Section("Stages") {
                    ForEach(Stage.allCases) { stage in
                        Label(stage.title, systemImage: stage.symbol)
                            .tag(stage)
                            .foregroundStyle(session.canOpen(stage) ? .primary : .secondary)
                            .help(session.blockedReason(for: stage) ?? stage.title)
                            .accessibilityHint(session.blockedReason(for: stage) ?? "")
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            detail
                .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        }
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

    private var footer: some View {
        HStack {
            Text("Dry run: nothing has moved. keepsort never deletes or overwrites.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
