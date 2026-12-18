import SwiftUI

@MainActor
final class ForumHomeViewModel: ObservableObject {
    @Published var categories: [BoardCategory] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load() async {
        if categories.isEmpty { isLoading = true }
        errorMessage = nil
        do {
            categories = try await HupuAPI.shared.fetchBoards()
        } catch {
            if categories.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}

struct ForumHomeView: View {
    @StateObject private var model = ForumHomeViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading {
                    LoadingStateView()
                } else if let error = model.errorMessage {
                    ErrorStateView(message: error) {
                        Task { await model.load() }
                    }
                } else {
                    List {
                        ForEach(model.categories) { category in
                            Section(category.name) {
                                ForEach(category.boards) { board in
                                    NavigationLink(value: board) {
                                        HStack(spacing: 12) {
                                            AvatarView(url: board.logoURL, size: 38)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(board.name)
                                                if let count = board.countText {
                                                    Text("\(count) 关注")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("论坛")
            .navigationDestination(for: Board.self) { board in
                BoardView(board: board)
            }
            .refreshable { await model.load() }
            .task {
                if model.categories.isEmpty { await model.load() }
            }
        }
    }
}
