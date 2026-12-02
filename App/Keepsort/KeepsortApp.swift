import SwiftUI

@main
struct KeepsortApp: App {
    @StateObject private var session = SessionModel()

    var body: some Scene {
        // A single window: one cleanup session at a time.
        Window("keepsort", id: "main") {
            ContentView()
                .environmentObject(session)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}
