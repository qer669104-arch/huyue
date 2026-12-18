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
    @EnvironmentObject private var theme: ThemeStore
    @StateObject private var model = ForumHomeViewModel()
    @State private var selectedBoard: Board?
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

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
                        headerBanner
                            .staggeredEntrance(id: "forum-banner", index: 0)
                            .cardRow(top: 8, bottom: 6)

                        ForEach(model.categories) { category in
                            Section {
                                ForEach(Array(category.boards.enumerated()), id: \.element.id) { index, board in
                                    CardLink(selection: $selectedBoard, value: board) {
                                        BoardRowView(board: board)
                                    }
                                    .staggeredEntrance(id: "forum-board-\(board.id)", index: index + 1)
                                    .cardRow(top: 4, bottom: 4)
                                }
                            } header: {
                                CardSectionHeader(
                                    title: category.name,
                                    systemImage: categoryIcon(for: category.name),
                                    trailing: "\(category.boards.count) 个专区"
                                )
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                            }
                        }
                    }
                    .groupedList()
                }
            }
            .navigationTitle("论坛")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("历史记录")
                }
            }
            .navigationDestination(item: $selectedBoard) { board in
                BoardView(board: board)
            }
            .refreshable {
                await model.load()
                if model.errorMessage == nil {
                    refreshSuccessTick += 1
                } else {
                    refreshErrorTick += 1
                }
            }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
            .task {
                if model.categories.isEmpty { await model.load() }
            }
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "basketball.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                             tint: Color.white.opacity(0.18))
            VStack(alignment: .leading, spacing: 3) {
                Text("虎阅")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text("步行街 · 赛事评分 · 只读刷帖")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.accentGradient,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: theme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
    }

    private func categoryIcon(for name: String) -> String {
        if name.contains("篮球") || name.contains("NBA") || name.contains("CBA") {
            return "basketball.fill"
        }
        if name.contains("足球") || name.contains("英超") || name.contains("欧冠") {
            return "soccerball"
        }
        if name.contains("电竞") || name.contains("游戏") || name.contains("英雄联盟") {
            return "gamecontroller.fill"
        }
        if name.contains("影视") || name.contains("电影") || name.contains("综艺") {
            return "film.fill"
        }
        if name.contains("数码") || name.contains("科技") || name.contains("手机") {
            return "cpu.fill"
        }
        if name.contains("汽车") || name.contains("车") {
            return "car.fill"
        }
        if name.contains("音乐") {
            return "music.note"
        }
        if name.contains("情感") || name.contains("生活") {
            return "heart.fill"
        }
        if name.contains("健身") || name.contains("运动") || name.contains("跑步") {
            return "figure.run"
        }
        if name.contains("综合") || name.contains("步行街") || name.contains("社区") {
            return "bubble.left.and.bubble.right.fill"
        }
        return "square.grid.2x2.fill"
    }
}

struct BoardRowView: View {
    let board: Board

    var body: some View {
        HStack(spacing: 12) {
            BoardLogoView(board: board, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(board.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let count = board.countText, !count.isEmpty {
                    Label("\(count) 关注", systemImage: "person.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
        .cardStyle(padding: 12)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
