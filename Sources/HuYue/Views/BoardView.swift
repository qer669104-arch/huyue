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
                    ForEach(model.threads) { thread in
                        NavigationLink(value: thread) {
                            ThreadRowView(thread: thread)
                        }
                        .onAppear {
                            if thread.id == model.threads.last?.id {
                                Task { await model.loadMore() }
                            }
                        }
                    }
                    if model.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if !model.hasMore && !model.threads.isEmpty {
                        Text("没有更多了")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(board.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ThreadSummary.self) { thread in
            ThreadView(tid: thread.id, title: thread.title)
        }
        .refreshable { await model.load(boardId: board.id) }
        .task {
            if model.threads.isEmpty { await model.load(boardId: board.id) }
        }
    }
}

struct ThreadRowView: View {
    let thread: ThreadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                if thread.isVideo {
                    Image(systemName: "play.rectangle.fill")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .padding(.top, 3)
                }
                if thread.isVote {
                    Image(systemName: "chart.bar.fill")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .padding(.top, 3)
                }
                Text(thread.title)
                    .font(.body)
                    .lineLimit(3)
            }
            HStack(spacing: 12) {
                Text(thread.username)
                if !thread.timeText.isEmpty {
                    Text(thread.timeText)
                }
                Spacer()
                Label("\(thread.recommendNum)", systemImage: "hand.thumbsup")
                Label("\(thread.replies)", systemImage: "bubble.right")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
