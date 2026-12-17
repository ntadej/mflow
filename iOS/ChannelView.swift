import MFlowCore
import SwiftUI

/// A read-only transcript of the selected channel, newest message at the bottom.
struct ChannelView: View {
    let store: ChatStore
    let channel: MMChannel
    @State private var timeline = ChannelTimelineCache()
    @State private var expandedIDs: Set<String> = []

    var body: some View {
        // Selection follows the navigation path, so the first frame can still show another channel's posts.
        let selected = store.selectedID == channel.id
        let posts = selected ? store.posts : []
        let roots = timeline.roots(in: posts)
        let threads = timeline.threads(in: posts, unread: [:])
        let rows = timeline.rows(in: posts, firstUnreadID: nil, expandedIDs: expandedIDs, revealing: nil)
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
            .padding(.vertical, 8)
        }
        .defaultScrollAnchor(.bottom)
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
                ForEach(post.files, id: \.id) { file in
                    Label(file.name, systemImage: "paperclip").font(.callout).foregroundStyle(.secondary)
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
