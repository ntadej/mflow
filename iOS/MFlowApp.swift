import MFlowCore
import SwiftUI

@main
struct MFlowApp: App {
    @State private var store = ChatStore(disk: WorkspaceDisk())

    var body: some Scene {
        WindowGroup {
            Group {
                if store.user == nil { SignInView(store: store) }
                else { ChannelList(store: store) }
            }
            .environment(store.avatars)
            .environment(store.emoji)
            .task { await store.start() }
            // Load from the root like the Mac: a pushed view's task can be cancelled mid-load, and reloadPosts drops overlapping calls.
            .task(id: store.selectionVersion) { if store.selectedID != nil { await store.reloadPosts() } }
        }
    }
}

private struct ChannelList: View {
    let store: ChatStore
    @State private var confirmingSignOut = false
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Channels") {
                    ForEach(store.sidebarChannels) { channel in
                        NavigationLink(value: channel.id) {
                            Label(channel.workspaceTitle, systemImage: channel.channelSymbol)
                        }
                    }
                }
                Section("Direct Messages") {
                    ForEach(store.sidebarDirect) { channel in
                        NavigationLink(value: channel.id) {
                            Label {
                                Text(verbatim: channel.workspaceTitle)
                            } icon: {
                                WorkspaceAvatar(name: channel.workspaceTitle, id: channel.id, size: 24,
                                                user: store.user.flatMap { channel.directPartnerID(for: $0.id) })
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: String.self) { id in
                if let channel = store.channel(withID: id) { ChannelView(store: store, channel: channel) }
            }
            .onChange(of: path) { store.navigate(path.last.map { .channel($0) } ?? .inbox) }
            .overlay { if store.isLoadingChannels && store.channels.isEmpty { ProgressView() } }
            .navigationTitle("MFlow")
            .toolbar {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") { confirmingSignOut = true }
            }
            .confirmationDialog("Sign out of MFlow?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await store.signOut() } }
            } message: {
                if let unsent = store.unsentSummary { Text("Signing out removes \(unsent) from this device.") }
            }
        }
    }
}
