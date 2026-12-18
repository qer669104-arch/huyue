import SwiftUI

@MainActor
final class BoardViewModel: ObservableObject {
    @Published var threads: [ThreadSummary] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?

    private var page = 1
    private var cursor: String?
    private var boardId: Int = 0

    func load(boardId: Int) async {
        self.boardId = boardId
        page = 1
        cursor = nil
        isLoading = true
        errorMessage = nil
        do {
            let result = try await HupuAPI.shared.fetchThreads(boardId: boardId, page: 1, cursor: nil)
            threads = result.threads
            cursor = result.nextCursor
        } catch {
            if threads.isEmpty { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }

    func loadMore() async {
        guard let cursor, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        page += 1
        do {
            let result = try await HupuAPI.shared.fetchThreads(boardId: boardId, page: page, cursor: cursor)
            let known = Set(threads.map(\.id))
            threads += result.threads.filter { !known.contains($0.id) }
            self.cursor = result.nextCursor
        } catch {
            page -= 1
        }
        isLoadingMore = false
    }

    var hasMore: Bool { cursor != nil }
}

struct BoardView: View {
    let board: Board
    @StateObject private var model = BoardViewModel()
    @State private var selectedThread: ThreadSummary?
    @State private var loadMoreTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        Group {
            if model.isLoading && model.threads.isEmpty {
                LoadingStateView()
            } else if let error = model.errorMessage, model.threads.isEmpty {
                ErrorStateView(message: error) {
                    Task { await model.load(boardId: board.id) }
                }
            } else {
                List {
                    boardHeader
                        .staggeredEntrance(id: "board-header-\(board.id)", index: 0)
                        .cardRow(top: 8, bottom: 6)

                    ForEach(Array(model.threads.enumerated()), id: \.element.id) { index, thread in
                        CardLink(selection: $selectedThread, value: thread) {
                            ThreadRowView(thread: thread)
                        }
                        .staggeredEntrance(id: "board-thread-\(thread.id)", index: index + 1)
                        .cardRow(top: 4, bottom: 4)
                        .onAppear {
                            if thread.id == model.threads.last?.id {
                                Task {
                                    let before = model.threads.count
                                    await model.loadMore()
                                    if model.threads.count > before {
                                        loadMoreTick += 1
                                    }
                                }
                            }
                        }
                    }
                    if model.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .liquidGlassCapsule()
                            Spacer()
                        }
                        .cardRow(top: 8, bottom: 12)
                    } else if !model.hasMore && !model.threads.isEmpty {
                        Text("— 没有更多了 —")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .cardRow(top: 8, bottom: 16)
                    }
                }
                .groupedList()
            }
        }
        .navigationTitle(board.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedThread) { thread in
            ThreadView(tid: thread.id, title: thread.title)
        }
        .refreshable {
            await model.load(boardId: board.id)
            if model.errorMessage == nil {
                refreshSuccessTick += 1
            } else {
                refreshErrorTick += 1
            }
        }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
        .haptic(.impact(weight: .light), trigger: loadMoreTick)
        .task {
            if model.threads.isEmpty { await model.load(boardId: board.id) }
        }
    }

    private var boardHeader: some View {
        HStack(spacing: 12) {
            BoardLogoView(board: board, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(board.name)
                    .font(.headline)
                if let count = board.countText, !count.isEmpty {
                    Label("\(count) 关注", systemImage: "person.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("下拉刷新 · 上滑加载更多")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .cardStyle(padding: 14)
    }
}

struct ThreadRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let thread: ThreadSummary

    private var isHot: Bool { thread.replies >= 200 || thread.recommendNum >= 1000 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Author line
            HStack(spacing: 8) {
                InitialAvatarView(name: thread.username, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(thread.username)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !thread.timeText.isEmpty {
                        Text(thread.timeText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isHot {
                    BadgeView(text: "热帖", systemImage: "flame.fill", color: .red)
                }
                if thread.isVideo {
                    BadgeView(text: "视频", systemImage: "play.fill", color: .blue)
                }
                if thread.isVote {
                    BadgeView(text: "投票", systemImage: "chart.bar.fill", color: .purple)
                }
            }

            // Title
            Text(thread.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            // Meta line
            HStack(spacing: 16) {
                CountLabel(value: thread.recommendNum,
                           systemImage: thread.recommendNum > 0 ? "hand.thumbsup.fill" : "hand.thumbsup",
                           color: thread.recommendNum >= 100 ? theme.accent : Color.secondary)
                CountLabel(value: thread.replies,
                           systemImage: "bubble.right.fill",
                           color: thread.replies >= 200 ? Color.red : Color.secondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
