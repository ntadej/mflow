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
        }
    }
}

private struct ChannelList: View {
    let store: ChatStore
    @State private var confirmingSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Channels") {
                    ForEach(store.sidebarChannels) { channel in
                        Label(channel.workspaceTitle, systemImage: channel.channelSymbol)
                    }
                }
                Section("Direct Messages") {
                    ForEach(store.sidebarDirect) { channel in
                        Label {
                            Text(verbatim: channel.workspaceTitle)
                        } icon: {
                            WorkspaceAvatar(name: channel.workspaceTitle, id: channel.id, size: 24,
                                            user: store.user.flatMap { channel.directPartnerID(for: $0.id) })
                        }
                    }
                }
            }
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
