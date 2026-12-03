import AppKit

/// Folder chooser on NSOpenPanel. The result is the panel's selected URL and nothing else.
@MainActor
enum FolderPicker {
    static func pick(message: String, prompt: String, startingAt: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.prompt = prompt
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = startingAt
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url
    }
}
