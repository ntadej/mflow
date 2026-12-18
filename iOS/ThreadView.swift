import MFlowCore
import SwiftUI

/// A thread's root message and its replies, above a reply composer. `Mac/ChannelThread.swift` is the full version.
// shortcut: no follow toggle, unread divider or read marking yet; add them with the Inbox.
struct ThreadView: View {
    let store: ChatStore
    let channel: MMChannel
    let rootID: String
    @State private var posts: [MMPost] = []
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Transcript(store: store, channel: channel, rootID: rootID, enabled: true, posts: posts, lastRowID: posts.last?.id) {
            ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                VStack(alignment: .leading, spacing: 0) {
                    // The first reply sits below the divider, so it always shows its author.
                    MessageRow(store: store, post: post, grouped: index > 1 && post.groups(with: posts[index - 1]), replies: 0)
                    if post.id == rootID {
                        HStack(spacing: 8) {
                            Text("^[\(posts.count - 1) reply](inflect: true)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Rectangle().fill(.quaternary).frame(height: 1)
                        }
                        .padding(.horizontal, 12).padding(.top, 10)
                    }
                }
            }
        }
        .overlay {
            if posts.isEmpty {
                if loading { ProgressView() }
                else if let errorText {
                    ContentUnavailableView("Couldn’t Load Thread", systemImage: "exclamationmark.triangle",
                                           description: Text(verbatim: errorText))
                }
            }
        }
        .navigationTitle("Thread")
        .navigationSubtitle((channel.isDM ? "" : "#") + channel.workspaceTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.openedThread(rootID, in: channel.id) }
        .onReceive(store.sentPosts) { post in
            if post.channelID == channel.id, post.rootID == rootID { posts = store.merged(posts, [post]) }
        }
        .task(id: store.revision(in: channel.id)) { await refresh() }
    }

    private func refresh() async {
        guard let client = store.client else { return }
        if posts.isEmpty {
            let cached = await store.cachedThread(rootID, in: channel.id)
            guard !Task.isCancelled, store.client === client else { return }
            posts = store.merged(cached, posts)
        }
        do {
            let known = Set(posts.map(\.id))
            let fetched = try await client.thread(rootID)
            try Task.checkCancellation()
            guard store.client === client else { return }
            // Keep replies that arrived during the fetch, such as one just sent.
            let refreshed = store.merged(posts.filter { !known.contains($0.id) }, fetched.filter { $0.channelID == channel.id })
            if refreshed != posts || errorText != nil {
                posts = refreshed
                try await store.retainThread(refreshed, rootID: rootID, in: channel.id)
                try Task.checkCancellation()
            }
            await store.resolveAuthors(posts)
            errorText = nil
        } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
        if !Task.isCancelled { loading = false }
    }
}
