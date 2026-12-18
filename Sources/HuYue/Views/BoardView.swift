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

    // MARK: - Board-scoped search
    //
    // The search endpoint ignores its topicId parameter (verified
    // 2026-12-18), so this scans global search pages and keeps
    // results whose fid equals this board's topicId. Pages are
    // fetched in parallel batches of 4 until enough matches are
    // collected or the scan budget runs out; loadMoreSearch
    // continues scanning from where it stopped.

    @Published var searchResults: [SearchThreadItem] = []
    @Published var isSearching = false
    @Published var isLoadingMoreSearch = false
    @Published var searchError: String?
    @Published var searchExhausted = false

    private var searchKeyword = ""
    private var nextSearchPage = 1
    private var searchHasNextPage = true

    func search(keyword: String, boardId: Int) async {
        self.boardId = boardId
        searchKeyword = keyword
        searchResults = []
        searchError = nil
        searchExhausted = false
        nextSearchPage = 1
        searchHasNextPage = true
        isSearching = true
        await scanSearchPages(target: 12, budget: 12)
        isSearching = false
    }

    func loadMoreSearch() async {
        guard !isSearching, !isLoadingMoreSearch, !searchExhausted else { return }
        isLoadingMoreSearch = true
        await scanSearchPages(target: searchResults.count + 12, budget: 12)
        isLoadingMoreSearch = false
    }

    private func scanSearchPages(target: Int, budget: Int) async {
        var scanned = 0
        while searchResults.count < target, scanned < budget, searchHasNextPage {
            let batch = min(4, budget - scanned)
            let startPage = nextSearchPage
            let keyword = searchKeyword
            let pages: [(Int, HupuAPI.SearchPage?)] = await withTaskGroup(
                of: (Int, HupuAPI.SearchPage?).self
            ) { group in
                for offset in 0..<batch {
                    let page = startPage + offset
                    group.addTask {
                        (page, try? await HupuAPI.shared.searchThreads(
                            keyword: keyword, page: page))
                    }
                }
                var collected: [(Int, HupuAPI.SearchPage?)] = []
                for await result in group { collected.append(result) }
                return collected.sorted { $0.0 < $1.0 }
            }
            var anySuccess = false
            for (_, page) in pages {
                scanned += 1
                nextSearchPage += 1
                guard let page else { continue }
                anySuccess = true
                let known = Set(searchResults.map(\.id))
                searchResults += page.items.filter {
                    $0.fid == boardId && !known.contains($0.id)
                }
                if !page.hasNextPage || page.items.isEmpty {
                    searchHasNextPage = false
                }
            }
            if !anySuccess {
                searchError = "搜索失败，检查网络后重试"
                searchHasNextPage = false
            }
        }
        searchExhausted = !searchHasNextPage
    }
}

struct BoardView: View {
    let board: Board
    @StateObject private var model = BoardViewModel()
    @State private var selectedThread: ThreadSummary?
    @State private var selectedSearchItem: SearchThreadItem?
    @State private var searchQuery = ""
    @State private var submittedKeyword = ""
    @State private var loadMoreTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    private var isSearchMode: Bool { !submittedKeyword.isEmpty }

    var body: some View {
        Group {
            if isSearchMode {
                searchResultsList
            } else if model.isLoading && model.threads.isEmpty {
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
        .searchable(text: $searchQuery,
                    prompt: "搜索「\(board.name)」内帖子")
        .onSubmit(of: .search) {
            let keyword = searchQuery.trimmingCharacters(in: .whitespaces)
            guard !keyword.isEmpty else { return }
            submittedKeyword = keyword
            Task { await model.search(keyword: keyword, boardId: board.id) }
        }
        .onChange(of: searchQuery) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                submittedKeyword = ""
            }
        }
        .navigationDestination(item: $selectedThread) { thread in
            ThreadView(tid: thread.id, title: thread.title)
        }
        .navigationDestination(item: $selectedSearchItem) { item in
            ThreadView(tid: item.id, title: item.title)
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

    private var searchResultsList: some View {
        List {
            Section {
                if model.isSearching && model.searchResults.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在「\(board.name)」内搜索「\(submittedKeyword)」…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .cardStyle(padding: 18)
                    .cardRow(top: 8, bottom: 8)
                } else if let error = model.searchError, model.searchResults.isEmpty {
                    VStack(spacing: 10) {
                        Label(error, systemImage: "wifi.slash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("重试") {
                            Task {
                                await model.search(keyword: submittedKeyword,
                                                   boardId: board.id)
                            }
                        }
                        .prominentActionButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .cardStyle(padding: 18)
                    .cardRow(top: 8, bottom: 8)
                } else if model.searchResults.isEmpty {
                    ContentUnavailableView(
                        "「\(board.name)」内没找到「\(submittedKeyword)」",
                        systemImage: "magnifyingglass",
                        description: Text(model.searchExhausted
                            ? "换个关键词试试"
                            : "已扫描的结果里没有，点下方继续搜索更多")
                    )
                    .cardStyle(padding: 8)
                    .fadeInOnAppear()
                    .cardRow(top: 8, bottom: 8)
                } else {
                    ForEach(Array(model.searchResults.enumerated()), id: \.element.id) { index, item in
                        CardLink(selection: $selectedSearchItem, value: item) {
                            SearchResultRowView(item: item, showForum: false)
                        }
                        .staggeredEntrance(id: "board-search-\(item.id)", index: index)
                        .cardRow(top: 4, bottom: 4)
                        .onAppear {
                            if item.id == model.searchResults.last?.id {
                                Task {
                                    let before = model.searchResults.count
                                    await model.loadMoreSearch()
                                    if model.searchResults.count > before {
                                        loadMoreTick += 1
                                    }
                                }
                            }
                        }
                    }
                }

                if model.isLoadingMoreSearch {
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
                } else if model.searchExhausted && !model.isSearching {
                    Text(model.searchResults.isEmpty
                         ? "— 已搜索全部结果 —"
                         : "— 没有更多了 —")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .cardRow(top: 8, bottom: 16)
                } else if !model.isSearching {
                    Button {
                        Task { await model.loadMoreSearch() }
                    } label: {
                        Text("继续搜索更多")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .prominentActionButtonStyle()
                    .cardRow(top: 8, bottom: 16)
                }
            } header: {
                CardSectionHeader(title: "搜索结果",
                                  systemImage: "magnifyingglass",
                                  trailing: model.searchResults.isEmpty
                                      ? nil : "\(model.searchResults.count) 条")
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
            }
        }
        .groupedList()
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
