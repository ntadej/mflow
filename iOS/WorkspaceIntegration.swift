import MFlowCore

/// The system hooks the shared stores call. `Mac/WorkspaceIntegration.swift` is the full version.
// shortcut: Spotlight, badges and local notifications do nothing on iOS yet; fill these in after the core screens.
@MainActor
final class WorkspaceIntegration {
    static let shared = WorkspaceIntegration()

    func showWorkspace() {}
    func update(_ store: ChatStore) {}
    func clear(account: String) {}
    func removeChannelFromIndex(_ channel: String, account: String) {}
    func index(_ posts: [MMPost], in store: ChatStore) {}
    func indexAttachment(id: String, name: String, text: String, channel: String, post: String, account: String) {}
    func removeIndex(for post: MMPost) {}
    func notify(pending: [MMPost], store: ChatStore) async {}
}
