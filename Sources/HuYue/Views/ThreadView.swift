import SwiftUI

@MainActor
final class ThreadViewModel: ObservableObject {
    @Published var detail: ThreadDetail?
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(tid: Int) async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await HupuAPI.shared.fetchThread(tid: tid)
        } catch {
            if detail == nil { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}

struct ThreadView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var history: HistoryStore
    let tid: Int
    let title: String
    @StateObject private var model = ThreadViewModel()
    @State private var shareTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        Group {
            if model.isLoading && model.detail == nil {
                LoadingStateView()
            } else if let error = model.errorMessage, model.detail == nil {
                ErrorStateView(message: error) {
                    Task { await model.load(tid: tid) }
                }
            } else if let detail = model.detail {
                List {
                    opCard(detail)
                        .staggeredEntrance(id: "thread-op-\(detail.tid)", index: 0)
                        .cardRow(top: 8, bottom: 6)

                    if !detail.lightReplies.isEmpty {
                        Section {
                            ForEach(Array(detail.lightReplies.enumerated()), id: \.element.id) { index, reply in
                                ReplyRowView(tid: detail.tid, reply: reply, highlighted: true)
                                    .staggeredEntrance(id: "thread-light-\(reply.id)", index: index + 1)
                                    .cardRow(top: 4, bottom: 4)
                            }
                        } header: {
                            CardSectionHeader(title: "亮了的回复",
                                              systemImage: "lightbulb.fill",
                                              trailing: "\(detail.lightReplies.count) 条")
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                        }
                    }

                    Section {
                        if detail.replies.isEmpty {
                            Text("暂无回复")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .cardStyle(padding: 16)
                                .cardRow(top: 4, bottom: 4)
                        } else {
                            ForEach(Array(detail.replies.enumerated()), id: \.element.id) { index, reply in
                                ReplyRowView(tid: detail.tid, reply: reply, highlighted: false)
                                    .staggeredEntrance(id: "thread-reply-\(reply.id)", index: index + 1)
                                    .cardRow(top: 4, bottom: 4)
                            }
                            if detail.totalReplies > detail.replies.count {
                                Text("仅显示前 \(detail.replies.count) 条回复，完整内容可在原帖查看")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .cardRow(top: 8, bottom: 16)
                            }
                        }
                    } header: {
                        CardSectionHeader(title: "全部回复",
                                          systemImage: "bubble.left.and.bubble.right.fill",
                                          trailing: "\(detail.totalReplies.formatted()) 条")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }
                }
                .groupedList()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let detail = model.detail {
                    ShareLink(item: detail.url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .simultaneousGesture(TapGesture().onEnded { shareTick += 1 })
                }
            }
        }
        .refreshable {
            await model.load(tid: tid)
            if model.errorMessage == nil {
                refreshSuccessTick += 1
            } else {
                refreshErrorTick += 1
            }
        }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
        .haptic(.impact(weight: .light), trigger: shareTick)
        .task {
            if model.detail == nil { await model.load(tid: tid) }
            if let detail = model.detail {
                history.recordThread(tid: detail.tid, title: detail.title,
                                     author: detail.authorName,
                                     boardName: detail.boardName)
            }
        }
    }

    private func opCard(_ detail: ThreadDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(detail.title)
                .font(.title3.bold())
                .lineSpacing(3)

            HStack(spacing: 8) {
                if let author = detail.authorName, !author.isEmpty {
                    ProfileTapTarget(ref: detail.authorPuid.map {
                        UserRef(puid: $0, nickname: author)
                    }) {
                        HStack(spacing: 8) {
                            InitialAvatarView(name: author, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(author)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("楼主")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Spacer()
                if let board = detail.boardName, !board.isEmpty {
                    BadgeView(text: board)
                }
                BadgeView(text: "\(detail.totalReplies.formatted()) 回复",
                          systemImage: "bubble.right.fill",
                          color: .secondary)
            }

            if !detail.blocks.isEmpty {
                Divider()
                ContentBlocksView(blocks: detail.blocks)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground,
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(theme.accentGradient)
                .frame(width: 5)
                .padding(.vertical, 14)
                .padding(.leading, 5)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 3)
    }
}

struct ReplyRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let tid: Int
    let reply: Reply
    var highlighted: Bool = false
    @State private var showingSubReplies = false
    @State private var subRepliesTapTick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                ProfileTapTarget(ref: reply.puid.map {
                    UserRef(puid: $0, nickname: reply.username,
                            avatarURL: reply.avatarURL)
                }) {
                    HStack(spacing: 9) {
                        if reply.avatarURL != nil {
                            AvatarView(url: reply.avatarURL, size: 34)
                        } else {
                            InitialAvatarView(name: reply.username, size: 34)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(reply.username)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                if reply.isOP {
                                    BadgeView(text: "楼主")
                                }
                            }
                            if let time = reply.timeText, !time.isEmpty {
                                Text(time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Spacer()
                if highlighted {
                    Image(systemName: "lightbulb.fill")
                        .font(.footnote)
                        .foregroundStyle(.yellow)
                }
            }

            if let quoteUser = reply.quoteUsername, !reply.quoteBlocks.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(theme.accent.opacity(0.55))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("引用 \(quoteUser)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ContentBlocksView(blocks: reply.quoteBlocks)
                            .opacity(0.8)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.insetBackground,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            ContentBlocksView(blocks: reply.blocks)

            HStack(spacing: 18) {
                CountLabel(value: reply.lightCount,
                           systemImage: reply.lightCount > 0 ? "lightbulb.fill" : "lightbulb",
                           color: reply.lightCount > 0 ? theme.accent : Color.secondary)
                if reply.replyCount > 0 {
                    Button {
                        subRepliesTapTick += 1
                        showingSubReplies = true
                    } label: {
                        ViewRepliesCapsuleView(count: reply.replyCount, interactive: true)
                    }
                    .buttonStyle(.springyCard(scale: 0.93))
                    .accessibilityLabel("查看 \(reply.replyCount) 条回复")
                } else {
                    Label("0", systemImage: "bubble.right")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
        .haptic(.impact(weight: .light), trigger: subRepliesTapTick)
        .sheet(isPresented: $showingSubReplies) {
            SubRepliesView(tid: tid, parent: reply)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - Sub-replies （楼中楼）

@MainActor
final class SubRepliesViewModel: ObservableObject {
    @Published var replies: [Reply] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var hasMore = false
    @Published var errorMessage: String?
    private var loadedOnce = false

    func load(tid: Int, pid: String) async {
        guard !loadedOnce else { return }
        loadedOnce = true
        isLoading = true
        errorMessage = nil
        do {
            let page = try await HupuAPI.shared.fetchSubReplies(tid: tid, pid: pid, maxPid: nil)
            replies = page.replies
            hasMore = page.hasMore
        } catch {
            errorMessage = error.localizedDescription
            loadedOnce = false
        }
        isLoading = false
    }

    func loadMore(tid: Int, pid: String) async {
        guard hasMore, !isLoadingMore, let last = replies.last else { return }
        isLoadingMore = true
        do {
            let page = try await HupuAPI.shared.fetchSubReplies(tid: tid, pid: pid, maxPid: last.id)
            let known = Set(replies.map(\.id))
            replies.append(contentsOf: page.replies.filter { !known.contains($0.id) })
            hasMore = page.hasMore && !page.replies.isEmpty
        } catch {
            hasMore = false
        }
        isLoadingMore = false
    }
}

/// Native sheet listing the sub-replies of one reply. Sub-replies that
/// themselves have replies push another level via NavigationLink.
struct SubRepliesView: View {
    let tid: Int
    let parent: Reply

    var body: some View {
        NavigationStack {
            SubRepliesContentView(tid: tid, parent: parent, showsDoneButton: true)
        }
    }
}

struct SubRepliesContentView: View {
    @EnvironmentObject private var theme: ThemeStore
    let tid: Int
    let parent: Reply
    var showsDoneButton: Bool = false
    @StateObject private var model = SubRepliesViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var loadMoreTick = 0
    @State private var doneTick = 0

    var body: some View {
            Group {
                if model.isLoading && model.replies.isEmpty {
                    LoadingStateView()
                } else if let error = model.errorMessage, model.replies.isEmpty {
                    ErrorStateView(message: error) {
                        Task { await model.load(tid: tid, pid: parent.id) }
                    }
                } else {
                    List {
                        Section {
                            ReplyRowView(tid: tid, reply: parent, highlighted: false)
                                .cardRow(top: 8, bottom: 4)
                                .allowsHitTesting(false)
                        } header: {
                            CardSectionHeader(title: "原回复", systemImage: "text.bubble.fill")
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                        }

                        Section {
                            if model.replies.isEmpty {
                                ContentUnavailableView("暂无回复", systemImage: "bubble.right")
                                    .cardRow(top: 4, bottom: 4)
                            } else {
                                ForEach(Array(model.replies.enumerated()), id: \.element.id) { index, reply in
                                    subReplyRow(reply)
                                        .staggeredEntrance(id: "sub-\(tid)-\(parent.id)-\(reply.id)", index: index)
                                        .cardRow(top: 4, bottom: 4)
                                }
                                if model.hasMore {
                                    loadMoreRow
                                        .cardRow(top: 4, bottom: 12)
                                }
                            }
                        } header: {
                            CardSectionHeader(title: "全部回复",
                                              systemImage: "bubble.left.and.bubble.right.fill",
                                              trailing: "\(parent.replyCount.formatted()) 条")
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                        }
                    }
                    .groupedList()
                }
            }
            .navigationTitle("\(parent.replyCount.formatted()) 条回复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") {
                            doneTick += 1
                            dismiss()
                        }
                    }
                }
            }
            .haptic(.impact(weight: .light), trigger: loadMoreTick)
            .haptic(.impact(weight: .light), trigger: doneTick)
            .task { await model.load(tid: tid, pid: parent.id) }
    }

    @ViewBuilder
    private func subReplyRow(_ reply: Reply) -> some View {
        if reply.replyCount > 0 {
            // Whole card is the link label (full-size tap target).
            // No tap gesture/haptic here: navigation correctness first,
            // and inner image buttons in the card keep their own taps.
            NavigationLink {
                SubRepliesContentView(tid: tid, parent: reply)
            } label: {
                SubReplyRowView(reply: reply)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.springyCard)
        } else {
            SubReplyRowView(reply: reply)
        }
    }

    private var loadMoreRow: some View {
        Button {
            Task { await loadMoreWithHaptic() }
        } label: {
            HStack {
                Spacer()
                LoadMoreCapsuleView(title: "加载更多回复", isLoading: model.isLoadingMore)
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.springyCard(scale: 0.97))
        .onAppear {
            Task { await loadMoreWithHaptic() }
        }
    }

    private func loadMoreWithHaptic() async {
        let before = model.replies.count
        await model.loadMore(tid: tid, pid: parent.id)
        if model.replies.count > before {
            loadMoreTick += 1
        }
    }
}

/// Compact native row for one sub-reply inside the sheet.
struct SubReplyRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let reply: Reply

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ProfileTapTarget(ref: reply.puid.map {
                    UserRef(puid: $0, nickname: reply.username,
                            avatarURL: reply.avatarURL)
                }) {
                    HStack(spacing: 9) {
                        if reply.avatarURL != nil {
                            AvatarView(url: reply.avatarURL, size: 30)
                        } else {
                            InitialAvatarView(name: reply.username, size: 30)
                        }
                        Text(reply.username)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if reply.isOP {
                            BadgeView(text: "楼主")
                        }
                    }
                }
                Spacer()
            }

            if let quoteUser = reply.quoteUsername, !reply.quoteBlocks.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(theme.accent.opacity(0.55))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("引用 \(quoteUser)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ContentBlocksView(blocks: reply.quoteBlocks)
                            .opacity(0.8)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.insetBackground,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            ContentBlocksView(blocks: reply.blocks)

            HStack(spacing: 18) {
                CountLabel(value: reply.lightCount,
                           systemImage: reply.lightCount > 0 ? "lightbulb.fill" : "lightbulb",
                           color: reply.lightCount > 0 ? theme.accent : Color.secondary)
                if reply.replyCount > 0 {
                    ViewRepliesCapsuleView(count: reply.replyCount)
                }
                Spacer()
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
    }
}
