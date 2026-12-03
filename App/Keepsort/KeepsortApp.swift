import SwiftUI

@main
struct KeepsortApp: App {
    @StateObject private var session = SessionModel()
    @StateObject private var localizer = Localizer()

    var body: some Scene {
        // A single window: one cleanup session at a time.
        Window(String("Keepsort"), id: "main") {
            ContentView()
                .environmentObject(session)
                .environmentObject(localizer)
                .environment(\.locale, localizer.strings.locale)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear { session.localizer = localizer }
        }
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var localizer: Localizer

    var body: some View {
        let l = localizer.strings
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text(l.t("settings.language"))
                    Picker(l.t("settings.language"), selection: $localizer.language) {
                        Text(l.t("lang.system")).tag(AppLanguage.system)
                        Text(l.t("lang.en")).tag(AppLanguage.en)
                        Text(l.t("lang.tr")).tag(AppLanguage.tr)
                    }
                    .labelsHidden().fixedSize()
                }
                GridRow {
                    Text(l.t("settings.appearance"))
                    Picker(l.t("settings.appearance"), selection: $localizer.appearance) {
                        Text(l.t("appearance.system")).tag(AppAppearance.system)
                        Text(l.t("appearance.light")).tag(AppAppearance.light)
                        Text(l.t("appearance.dark")).tag(AppAppearance.dark)
                    }
                    .labelsHidden().fixedSize()
                }
            }
            Text(l.t("settings.note")).font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(width: 340)
    }
}
