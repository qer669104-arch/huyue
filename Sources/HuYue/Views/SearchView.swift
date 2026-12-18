import SwiftUI

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var hotWords: [String] = []
    @Published var allBoards: [Board] = []

    func load() async {
        if hotWords.isEmpty {
            hotWords = (try? await HupuAPI.shared.fetchHotWords()) ?? []
        }
        if allBoards.isEmpty {
            let categories = (try? await HupuAPI.shared.fetchBoards()) ?? []
            allBoards = categories.flatMap(\.boards)
        }
    }

    func matchedBoards(for query: String) -> [Board] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        return allBoards.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    // MARK: - Global thread search

    @Published var results: [SearchThreadItem] = []
    @Published var isSearching = false
    @Published var isLoadingMore = false
    @Published var searchError: String?
    @Published var totalCount = 0

    private var keyword = ""
    private var page = 1
    private var hasNextPage = false

    var canLoadMore: Bool { hasNextPage && !isSearching && !isLoadingMore }

    func search(keyword: String) async {
        self.keyword = keyword
        page = 1
        results = []
        searchError = nil
        totalCount = 0
        isSearching = true
        do {
            let result = try await HupuAPI.shared.searchThreads(keyword: keyword, page: 1)
            results = result.items
            hasNextPage = result.hasNextPage
            totalCount = result.totalCount
        } catch {
            searchError = error.localizedDescription
            hasNextPage = false
        }
        isSearching = false
    }

    func loadMore() async {
        guard canLoadMore else { return }
        isLoadingMore = true
        page += 1
        do {
            let result = try await HupuAPI.shared.searchThreads(keyword: keyword, page: page)
            let known = Set(results.map(\.id))
            results += result.items.filter { !known.contains($0.id) }
            hasNextPage = result.hasNextPage
        } catch {
            page -= 1
        }
        isLoadingMore = false
    }
}

struct SearchView: View {
    @EnvironmentObject private var theme: ThemeStore
    @StateObject private var model = SearchViewModel()
    @State private var query = ""
    @State private var submittedKeyword = ""
    @State private var selectedBoard: Board?
    @State private var selectedItem: SearchThreadItem?
    @State private var hotWordTapTick = 0
    @State private var loadMoreTick = 0

    var body: some View {
        NavigationStack {
            List {
                if !submittedKeyword.isEmpty {
                    threadResultsSection
                }

                let matched = model.matchedBoards(for: query)
                if !matched.isEmpty {
                    Section {
                        ForEach(Array(matched.enumerated()), id: \.element.id) { index, board in
                            CardLink(selection: $selectedBoard, value: board) {
                                BoardRowView(board: board)
                            }
                            .staggeredEntrance(id: "search-board-\(board.id)", index: index)
                            .cardRow(top: 4, bottom: 4)
                        }
                    } header: {
                        CardSectionHeader(title: "专区", systemImage: "square.grid.2x2.fill",
                                          trailing: "\(matched.count) 个")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }
                } else if submittedKeyword.isEmpty
                            && !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        ContentUnavailableView(
                            "没有找到「\(query)」专区",
                            systemImage: "magnifyingglass",
                            description: Text("按回车搜索帖子，或试试专区名的关键词")
                        )
                        .cardStyle(padding: 8)
                        .fadeInOnAppear()
                        .cardRow(top: 8, bottom: 8)
                    }
                }

                if query.isEmpty && !model.hotWords.isEmpty {
                    Section {
                        ForEach(Array(model.hotWords.enumerated()), id: \.offset) { index, word in
                            HotWordRow(index: index, word: word) {
                                hotWordTapTick += 1
                                query = word
                                submitSearch(word)
                            }
                            .staggeredEntrance(id: "search-hot-\(word)", index: index)
                            .cardRow(top: 3, bottom: 3)
                        }
                    } header: {
                        CardSectionHeader(title: "热门搜索", systemImage: "flame.fill")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }
                }
            }
            .groupedList()
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "搜索帖子或专区")
            .onSubmit(of: .search) {
                submitSearch(query)
            }
            .onChange(of: query) { _, newValue in
                if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                    submittedKeyword = ""
                }
            }
            .navigationDestination(item: $selectedBoard) { board in
                BoardView(board: board)
            }
            .navigationDestination(item: $selectedItem) { item in
                ThreadView(tid: item.id, title: item.title)
            }
            .haptic(.impact(weight: .light), trigger: hotWordTapTick)
            .haptic(.impact(weight: .light), trigger: loadMoreTick)
            .task { await model.load() }
        }
    }

    private func submitSearch(_ raw: String) {
        let keyword = raw.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return }
        submittedKeyword = keyword
        Task { await model.search(keyword: keyword) }
    }

    private var threadResultsSection: some View {
        Section {
            if model.isSearching && model.results.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在搜索「\(submittedKeyword)」…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .cardStyle(padding: 18)
                .cardRow(top: 8, bottom: 8)
            } else if let error = model.searchError, model.results.isEmpty {
                VStack(spacing: 10) {
                    Label(error, systemImage: "wifi.slash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("重试") { submitSearch(submittedKeyword) }
                        .prominentActionButtonStyle()
                }
                .frame(maxWidth: .infinity)
                .cardStyle(padding: 18)
                .cardRow(top: 8, bottom: 8)
            } else if model.results.isEmpty {
                ContentUnavailableView(
                    "没找到「\(submittedKeyword)」相关帖子",
                    systemImage: "magnifyingglass",
                    description: Text("换个关键词试试")
                )
                .cardStyle(padding: 8)
                .fadeInOnAppear()
                .cardRow(top: 8, bottom: 8)
            } else {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                    CardLink(selection: $selectedItem, value: item) {
                        SearchResultRowView(item: item)
                    }
                    .staggeredEntrance(id: "search-thread-\(item.id)", index: index)
                    .cardRow(top: 4, bottom: 4)
                    .onAppear {
                        if item.id == model.results.last?.id {
                            Task {
                                let before = model.results.count
                                await model.loadMore()
                                if model.results.count > before {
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
                } else if !model.canLoadMore {
                    Text("— 没有更多了 —")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .cardRow(top: 8, bottom: 16)
                }
            }
        } header: {
            CardSectionHeader(title: "帖子",
                              systemImage: "doc.text.magnifyingglass",
                              trailing: model.totalCount > 0
                                  ? "约 \(model.totalCount.formatted()) 条" : nil)
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
        }
    }
}

/// One hot-search row, extracted so the List body stays cheap to
/// type-check.
private struct HotWordRow: View {
    let index: Int
    let word: String
    let action: () -> Void
    @EnvironmentObject private var theme: ThemeStore

    private var rankTint: Color {
        index < 3 ? theme.accent : Color.secondary.opacity(0.08)
    }

    private var rankTextColor: Color {
        index < 3 ? Color.white : Color.secondary
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(verbatim: String(index + 1))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(rankTextColor)
                    .frame(width: 26, height: 26)
                    .flatTint(in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                              tint: rankTint)
                Text(word)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                if index < 3 {
                    Image(systemName: "flame.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .cardStyle(padding: 12)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.springyCard)
    }
}
