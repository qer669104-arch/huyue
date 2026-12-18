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

/// 专区页: official-Hupu-style layout (left category rail + right
/// board grid) in Apple-native dress — ambient background, glass
/// selection pill sliding between categories, springy cells.
/// Categories/boards come from m.hupu.com/zone SSR (guest-verified
/// 2026-12-18: 热门/步行街/NBA/CBA/国际足球/中国足球/综合体育/
/// 影视娱乐/游戏/二次元/装备/数码/汽车/站务管理） plus a built-in
/// 英雄联盟 category (the SSR payload lacks it; boards verified
/// individually — see HupuAPI.insertingLeagueOfLegends).
/// No 广场/关注 tabs: followed-board data isn't verified, and a
/// fake 关注 tab would be worse than none.
struct ForumHomeView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = ForumHomeViewModel()
    @State private var selectedBoard: Board?
    @State private var showSearch = false
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0
    /// Last selected category, restored on next launch.
    @AppStorage("forumSelectedCategoryId") private var storedCategoryId = ""
    @Namespace private var railNamespace

    private var selectedCategory: BoardCategory? {
        model.categories.first(where: { $0.id == storedCategoryId })
            ?? model.categories.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading {
                    LoadingStateView()
                } else if let error = model.errorMessage {
                    ErrorStateView(message: error) {
                        Task { await model.load() }
                    }
                } else if model.categories.isEmpty {
                    ContentUnavailableView(
                        "暂无专区",
                        systemImage: "square.grid.2x2",
                        description: Text("下拉刷新试试")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AmbientBackgroundView())
                } else {
                    categoryBrowser
                }
            }
            .navigationTitle("专区")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索")
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("历史记录")
                }
            }
            .sheet(isPresented: $showSearch) {
                SearchView()
                    .presentationDragIndicator(.visible)
            }
            .navigationDestination(item: $selectedBoard) { board in
                BoardView(board: board)
            }
            .task {
                if model.categories.isEmpty { await model.load() }
            }
        }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
        .haptic(.selection, trigger: storedCategoryId)
    }

    // MARK: - Rail + grid

    private var categoryBrowser: some View {
        HStack(spacing: 0) {
            categoryRail
            Divider()
            boardGrid
        }
        .background(AmbientBackgroundView())
    }

    private var categoryRail: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(model.categories) { category in
                        categoryRow(category)
                            .id(category.id)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
            }
            .frame(width: 96)
            .background(Color.primary.opacity(0.035))
            .onAppear {
                if let selected = selectedCategory {
                    proxy.scrollTo(selected.id, anchor: .center)
                }
            }
        }
    }

    private func categoryRow(_ category: BoardCategory) -> some View {
        let isSelected = category.id == selectedCategory?.id
        return Button {
            withAnimation(reduceMotion ? Motion.fade : Motion.springy) {
                storedCategoryId = category.id
            }
        } label: {
            HStack(spacing: 6) {
                Capsule()
                    .fill(isSelected ? theme.accent : Color.clear)
                    .frame(width: 3, height: 16)
                Text(category.name)
                    .font(.subheadline.weight(isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    Capsule()
                        .fill(theme.accent.opacity(0.14))
                        .overlay(
                            Capsule().strokeBorder(
                                theme.accent.opacity(0.28), lineWidth: 1)
                        )
                        .matchedGeometryEffect(
                            id: "categorySelectionPill",
                            in: railNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var boardGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                Color.clear
                    .frame(height: 0)
                    .id("boardGridTop")
                if let category = selectedCategory {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(category.name)
                            .font(.title2.bold())
                            .foregroundStyle(.primary)
                        Text("\(category.boards.count) 个专区")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ],
                        spacing: 12
                    ) {
                        ForEach(category.boards) { board in
                            BoardGridCell(board: board) {
                                selectedBoard = board
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 24)
                .id(category.id)
                .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .refreshable {
                await model.load()
                if model.errorMessage == nil {
                    refreshSuccessTick += 1
                } else {
                    refreshErrorTick += 1
                }
            }
            .onChange(of: storedCategoryId) { _, _ in
                proxy.scrollTo("boardGridTop", anchor: .top)
            }
        }
    }
}

/// One board in the 3-column grid: logo, name, heat/follower count.
/// Flat card fill + hairline only — no per-cell glass/shadow/pulse,
/// so a 52-board category scrolls clean.
private struct BoardGridCell: View {
    let board: Board
    let action: () -> Void
    @State private var tapTick = 0

    private var heatText: String? {
        guard let count = board.countText,
              !count.isEmpty, count != "0" else { return nil }
        return count
    }

    var body: some View {
        Button {
            tapTick += 1
            action()
        } label: {
            VStack(spacing: 7) {
                BoardLogoView(board: board, size: 54)
                Text(board.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(minHeight: 32, alignment: .top)
                if let heatText {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.orange)
                        Text(heatText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } else {
                    // Keep row heights even when a board has no count.
                    Text(" ")
                        .font(.caption2)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(
                Theme.cardBackground,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55),
                                     Color.primary.opacity(0.05),
                                     Color.primary.opacity(0.09)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.springyCard(scale: 0.94))
        .haptic(.impact(weight: .light), trigger: tapTick)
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
