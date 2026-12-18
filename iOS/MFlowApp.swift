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
    @State private var path: [JumpRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Channels") {
                    ForEach(store.sidebarChannels) { channel in
                        NavigationLink(value: JumpRoute.channel(channel.id)) {
                            Label(channel.workspaceTitle, systemImage: channel.channelSymbol)
                        }
                    }
                }
                Section("Direct Messages") {
                    ForEach(store.sidebarDirect) { channel in
                        NavigationLink(value: JumpRoute.channel(channel.id)) {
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
            .navigationDestination(for: JumpRoute.self) { route in
                switch route {
                case .channel(let id):
                    if let channel = store.channel(withID: id) { ChannelView(store: store, channel: channel) { path.append($0) } }
                case let .thread(channelID, rootID, _):
                    if let channel = store.channel(withID: channelID) { ThreadView(store: store, channel: channel, rootID: rootID) }
                default: EmptyView()
                }
            }
            // A thread keeps its channel selected, so going back shows the channel without reloading it.
            .onChange(of: path) {
                switch path.last {
                case .channel(let id), .thread(channelID: let id, rootID: _, replyID: _): store.navigate(.channel(id))
                default: store.navigate(.inbox)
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
