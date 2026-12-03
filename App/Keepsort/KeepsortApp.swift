import SwiftUI

@main
struct KeepsortApp: App {
    @StateObject private var session = SessionModel()
    @StateObject private var localizer = Localizer()

    var body: some Scene {
        // A single window: one cleanup session at a time.
        Window(String("keepsort"), id: "main") {
            ContentView()
                .environmentObject(session)
                .environmentObject(localizer)
                .environment(\.locale, localizer.strings.locale)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear { session.localizer = localizer }
        }
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }

        Settings {
            SettingsView()
                .environmentObject(localizer)
                .environment(\.locale, localizer.strings.locale)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var localizer: Localizer

    var body: some View {
        let l = localizer.strings
        Form {
            Picker(l.t("settings.language"), selection: $localizer.language) {
                Text(l.t("lang.system")).tag(AppLanguage.system)
                Text(l.t("lang.en")).tag(AppLanguage.en)
                Text(l.t("lang.tr")).tag(AppLanguage.tr)
            }
            Picker(l.t("settings.appearance"), selection: $localizer.appearance) {
                Text(l.t("appearance.system")).tag(AppAppearance.system)
                Text(l.t("appearance.light")).tag(AppAppearance.light)
                Text(l.t("appearance.dark")).tag(AppAppearance.dark)
            }
            Text(l.t("settings.note")).font(.callout).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 400)
    }
}
