import MFlowCore
import SwiftUI

/// A read-only transcript of the selected channel, newest message at the bottom.
struct ChannelView: View {
    let store: ChatStore
    let channel: MMChannel
    @State private var timeline = ChannelTimelineCache()
    @State private var expandedIDs: Set<String> = []
    @State private var position: String?

    var body: some View {
        // Selection follows the navigation path, so the first frame can still show another channel's posts.
        let selected = store.selectedID == channel.id
        let posts = selected ? store.posts : []
        let roots = timeline.roots(in: posts)
        let threads = timeline.threads(in: posts, unread: [:])
        let rows = timeline.rows(in: posts, firstUnreadID: nil, expandedIDs: expandedIDs, revealing: nil)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if selected && store.canLoadOlder {
                        ProgressView().frame(maxWidth: .infinity).padding()
                            .task(id: roots.first?.id) { await store.loadOlder() }
                    }
                    ForEach(rows) { row in
                        TimelinePostContent(row: row, expandedIDs: $expandedIDs) {
                            let post = roots[row.index]
                            MessageRow(store: store, post: post,
                                       grouped: row.index > 0 && post.groups(with: roots[row.index - 1]),
                                       replies: threads[post.id]?.count ?? 0)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 8)
            }
            // Track the lowest visible row: older pages then load above it without moving it,
            // and new messages scroll into view only while it is the last row.
            .scrollPosition(id: $position, anchor: .bottom)
            .defaultScrollAnchor(.bottom)
            .onChange(of: rows.last?.id) { old, new in if position == nil || position == old { position = new } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                // A growing last row keeps its top, e.g. when an image loads, so pin its bottom again.
                // The scroll view ignores a scroll issued during its geometry update, hence the Task.
                if let last = rows.last?.id, position == last { Task { proxy.scrollTo(last, anchor: .bottom) } }
            }
        }
        .overlay {
            if posts.isEmpty {
                if store.isLoadingPosts || !selected { ProgressView() }
                else if let message = store.errorMessage {
                    ContentUnavailableView("Couldn’t Load Messages", systemImage: "exclamationmark.triangle",
                                           description: Text(verbatim: message))
                }
            }
        }
        .navigationTitle(channel.workspaceTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MessageRow: View {
    let store: ChatStore
    let post: MMPost
    let grouped: Bool
    let replies: Int

    private var author: String {
        store.users[post.userID]?.displayName ?? (post.userID.isEmpty ? "System" : "Member " + String(post.userID.prefix(6)))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if grouped { Color.clear.frame(width: 32, height: 1) }
            else { WorkspaceAvatar(name: author, id: post.userID, size: 32, user: post.userID) }
            VStack(alignment: .leading, spacing: 3) {
                if !grouped {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: author).fontWeight(.semibold)
                        Text(post.createdAt, format: Calendar.current.isDateInToday(post.createdAt)
                             ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                // shortcut: inline Markdown only, no emoji shortcodes, tables or code blocks; port MessageInline later.
                Text((try? AttributedString(markdown: post.message,
                                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                     ?? AttributedString(post.message))
                    .foregroundStyle(post.type.isEmpty ? .primary : .secondary)
                    .textSelection(.enabled)
                if !post.fileIDs.isEmpty {
                    PostAttachments(post: post, context: [post], store: store.attachments).padding(.top, 4)
                }
                if replies > 0 {
                    Text("^[\(replies) reply](inflect: true)").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, grouped ? 2 : 10)
    }
}
