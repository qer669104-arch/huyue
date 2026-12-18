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
}

struct SearchView: View {
    @StateObject private var model = SearchViewModel()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                let matched = model.matchedBoards(for: query)
                if !matched.isEmpty {
                    Section("专区") {
                        ForEach(matched) { board in
                            NavigationLink(value: board) {
                                HStack(spacing: 12) {
                                    AvatarView(url: board.logoURL, size: 34)
                                    Text(board.name)
                                }
                            }
                        }
                    }
                } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        ContentUnavailableView(
                            "没有找到「\(query)」专区",
                            systemImage: "magnifyingglass",
                            description: Text("试试专区名的关键词，比如「步行街」「NBA」")
                        )
                    }
                }

                if query.isEmpty && !model.hotWords.isEmpty {
                    Section("热门搜索") {
                        ForEach(model.hotWords, id: \.self) { word in
                            Button {
                                query = word
                            } label: {
                                HStack {
                                    Image(systemName: "flame")
                                        .foregroundStyle(.orange)
                                    Text(word).foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "搜索专区")
            .navigationDestination(for: Board.self) { board in
                BoardView(board: board)
            }
            .task { await model.load() }
        }
    }
}
