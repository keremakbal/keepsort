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
                            .accessibilityHint(session.canOpen(stage) ? "" : "Not available yet")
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
        case .review: StagePlaceholder(title: "Review", text: "The plan review arrives in the next build stage.")
        case .apply: StagePlaceholder(title: "Apply", text: "Applying arrives in a later build stage.")
        case .verify: StagePlaceholder(title: "Verify", text: "Verify and undo arrive in a later build stage.")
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

private struct StagePlaceholder: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.title2).bold()
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
