import Foundation
import KeepsortCore

enum Stage: String, CaseIterable, Identifiable {
    case setup, review, apply, verify

    var id: String { rawValue }
    var title: String {
        switch self {
        case .setup: return "Setup"
        case .review: return "Review"
        case .apply: return "Apply"
        case .verify: return "Verify"
        }
    }
    var symbol: String {
        switch self {
        case .setup: return "folder"
        case .review: return "list.bullet.rectangle"
        case .apply: return "arrow.right.circle"
        case .verify: return "checkmark.seal"
        }
    }
}

/// One cleanup session. Holds the user's folder choices and keeps security-scoped access open while they are in use.
@MainActor
final class SessionModel: ObservableObject {
    @Published var stage: Stage = .setup
    @Published private(set) var furthest: Stage = .setup
    @Published private(set) var source: URL?
    @Published private(set) var destination: URL?
    /// nil means the default work folder inside the app container.
    @Published private(set) var workFolder: URL?
    @Published private(set) var pickError: String?

    private var accessed: [FolderRole: URL] = [:]

    init() {
        for role in FolderRole.allCases {
            if let url = BookmarkStore.load(role), url.startAccessingSecurityScopedResource() {
                accessed[role] = url
                assign(url, to: role)
            }
        }
    }

    var effectiveWorkFolder: URL { workFolder ?? Workflow.defaultOutDirectory() }

    var issues: [SetupIssue] {
        SetupCheck.issues(source: source, destination: destination, workFolder: effectiveWorkFolder)
    }

    var canScan: Bool { source != nil && destination != nil && issues.isEmpty }

    func canOpen(_ target: Stage) -> Bool {
        guard let t = Stage.allCases.firstIndex(of: target), let f = Stage.allCases.firstIndex(of: furthest) else { return false }
        return t <= f
    }

    func choose(_ url: URL, for role: FolderRole) {
        pickError = nil
        let started = url.startAccessingSecurityScopedResource()
        do {
            try BookmarkStore.save(url, for: role)
        } catch {
            if started { url.stopAccessingSecurityScopedResource() }
            pickError = "keepsort could not keep access to that folder. Choose it again."
            return
        }
        release(role)
        if started { accessed[role] = url }
        assign(url, to: role)
    }

    func reset(_ role: FolderRole) {
        release(role)
        BookmarkStore.clear(role)
        assign(nil, to: role)
    }

    private func assign(_ url: URL?, to role: FolderRole) {
        switch role {
        case .source: source = url
        case .destination: destination = url
        case .work: workFolder = url
        }
    }

    private func release(_ role: FolderRole) {
        accessed[role]?.stopAccessingSecurityScopedResource()
        accessed[role] = nil
    }
}
