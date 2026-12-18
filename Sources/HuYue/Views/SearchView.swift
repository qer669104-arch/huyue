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
    @State private var selectedBoard: Board?
    @State private var hotWordTapTick = 0

    var body: some View {
        NavigationStack {
            List {
                let matched = model.matchedBoards(for: query)
                if !matched.isEmpty {
                    Section {
                        ForEach(matched) { board in
                            CardLink(selection: $selectedBoard, value: board) {
                                BoardRowView(board: board)
                            }
                            .cardRow(top: 4, bottom: 4)
                        }
                    } header: {
                        CardSectionHeader(title: "专区", systemImage: "square.grid.2x2.fill",
                                          trailing: "\(matched.count) 个")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }
                } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        ContentUnavailableView(
                            "没有找到「\(query)」专区",
                            systemImage: "magnifyingglass",
                            description: Text("试试专区名的关键词，比如「步行街」「NBA」")
                        )
                        .cardStyle(padding: 8)
                        .cardRow(top: 8, bottom: 8)
                    }
                }

                if query.isEmpty && !model.hotWords.isEmpty {
                    Section {
                        ForEach(Array(model.hotWords.enumerated()), id: \.offset) { index, word in
                            Button {
                                hotWordTapTick += 1
                                query = word
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\(index + 1)")
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(index < 3 ? Color.white : Color.secondary)
                                        .frame(width: 26, height: 26)
                                        .background(index < 3 ? Theme.accent : Theme.insetBackground,
                                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                            .buttonStyle(.plain)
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
            .searchable(text: $query, prompt: "搜索专区")
            .navigationDestination(item: $selectedBoard) { board in
                BoardView(board: board)
            }
            .haptic(.impact(weight: .light), trigger: hotWordTapTick)
            .task { await model.load() }
        }
    }
}
