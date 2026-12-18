import MFlowCore
import SwiftUI

/// The selected channel's transcript, newest message at the bottom, above a composer.
struct ChannelView: View {
    let store: ChatStore
    let channel: MMChannel
    let open: (JumpRoute) -> Void
    @State private var timeline = ChannelTimelineCache()
    @State private var expandedIDs: Set<String> = []

    var body: some View {
        // Selection follows the navigation path, so the first frame can still show another channel's posts.
        let selected = store.selectedID == channel.id
        let posts = selected ? store.posts : []
        let roots = timeline.roots(in: posts)
        let threads = timeline.threads(in: posts, unread: [:])
        let rows = timeline.rows(in: posts, firstUnreadID: nil, expandedIDs: expandedIDs, revealing: nil)
        Transcript(store: store, channel: channel, enabled: selected, posts: posts, lastRowID: rows.last?.id) {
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
                        .contextMenu {
                            if post.type.isEmpty {
                                Button("Reply in Thread", systemImage: "arrowshape.turn.up.left") { open(.thread(containing: post)) }
                            }
                        }
                }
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

/// Messages above a composer, newest at the bottom, followed by those still waiting to send.
struct Transcript<Rows: View>: View {
    let store: ChatStore
    let channel: MMChannel
    var rootID: String?
    let enabled: Bool
    let posts: [MMPost]
    let lastRowID: String?
    @ViewBuilder let rows: Rows
    @State private var position: String?
    @State private var fits = true

    var body: some View {
        let queued = enabled ? store.queuedPosts(in: channel.id, rootID: rootID, excluding: posts) : []
        let lastID = queued.last?.id ?? lastRowID
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    rows
                    ForEach(queued) { entry in
                        let post = entry.pendingPost(userID: store.user?.id ?? "")
                        MessageRow(store: store, post: post, grouped: false, replies: 0,
                                   status: store.isDelivering(entry.id) ? "Sending…" : entry.failure ?? "Waiting to send")
                            .contextMenu {
                                Button("Retry", systemImage: "arrow.clockwise") { Task { await store.retryQueued(entry.id) } }
                                Button("Discard", systemImage: "trash", role: .destructive) { store.discardQueued(entry.id) }
                            }
                            .disabled(store.isDelivering(entry.id))
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 8)
            }
            // Lay out the first rows in a fresh scroll view: one that grew from empty misplaces them.
            .id(lastRowID == nil)
            // Track the lowest visible row: older pages then load above it without moving it,
            // and new messages scroll into view only while it is the last row.
            // Never scroll while everything fits: SwiftUI then moves the rows off screen or leaves a gap.
            // For the same reason short content stays at the top rather than bottom-aligned.
            .scrollPosition(id: $position, anchor: .bottom)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height <= $0.containerSize.height } action: { _, new in fits = new }
            .onChange(of: lastID) { old, new in
                // The first rows start from an estimated offset, so scroll once they are laid out.
                if old == nil { Task { if !fits { position = new } } }
                else if !fits, position == nil || position == old { position = new }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                // A growing last row keeps its top, e.g. when an image loads, so pin its bottom again.
                // The scroll view ignores a scroll issued during its geometry update, hence the Task.
                if let lastID, !fits, position == lastID { Task { proxy.scrollTo(lastID, anchor: .bottom) } }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaBar(edge: .bottom) {
                // Sending follows the bottom, so the new message scrolls into view.
                Composer(store: store, channel: channel, rootID: rootID, enabled: enabled) { if !fits { position = lastID } }
            }
        }
    }
}

struct MessageRow: View {
    let store: ChatStore
    let post: MMPost
    let grouped: Bool
    let replies: Int
    var status: String?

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
                        Group {
                            if let status { Text(verbatim: status) }
                            else {
                                Text(post.createdAt, format: Calendar.current.isDateInToday(post.createdAt)
                                     ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute())
                            }
                        }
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
                    NavigationLink("^[\(replies) reply](inflect: true)", value: JumpRoute.thread(containing: post))
                        .font(.caption.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, grouped ? 2 : 10)
    }
}

private struct Composer: View {
    let store: ChatStore
    let channel: MMChannel
    let rootID: String?
    let enabled: Bool
    let willSend: () -> Void

    private var key: String { rootID.map { channel.id + ":" + $0 } ?? channel.id }

    private var draft: Binding<String> {
        Binding { store.draftText(in: key) } set: {
            store.setDraftText($0, in: key)
            if !$0.isEmpty { store.publishTyping(channelID: channel.id, rootID: rootID) }
        }
    }

    private var attachmentCount: Int {
        store.attachments.staged(for: key).count + store.draftFileIDs(in: key).count
    }

    private var canSend: Bool {
        enabled && !store.isSubmittingDraft(key) && (attachmentCount > 0
            || !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let message = store.errorMessage {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(verbatim: message).font(.callout)
                    Spacer(minLength: 0)
                    Button("Dismiss", systemImage: "xmark", action: store.dismissError).labelStyle(.iconOnly)
                }
            }
            // shortcut: the iOS composer can't add or remove attachments yet; it sends any a synced draft carries.
            if attachmentCount > 0 {
                Label("^[\(attachmentCount) attachment](inflect: true) will be sent", systemImage: "paperclip")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(rootID == nil ? "Message \(channel.workspaceTitle)" : "Reply in thread…", text: draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassEffect(in: .rect(cornerRadius: 20))
                Button("Send", systemImage: "arrow.up") {
                    willSend()
                    Task { await send() }
                }
                .labelStyle(.iconOnly).fontWeight(.semibold)
                .buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.large)
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func send() async {
        guard let rootID else { await store.send(); return }
        do { _ = try await store.post(text: draft.wrappedValue, channelID: channel.id, rootID: rootID, stagingKey: key) }
        catch is BroadcastCancelled {}
        catch { store.showError(error) }
    }
}
