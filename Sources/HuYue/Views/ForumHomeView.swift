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
/// board grid) in Apple-native dress — ambient background showing
/// through a frosted glass rail, a real Liquid Glass selection
/// pill sliding between categories, glass-look grid cards with
/// staggered entrances on every category switch.
/// Categories/boards come from m.hupu.com/zone SSR (guest-verified
/// 2026-12-18: 热门/步行街/NBA/CBA/国际足球/中国足球/综合体育/
/// 影视娱乐/游戏/二次元/装备/数码/汽车/站务管理） plus a built-in
/// 英雄联盟 category (the SSR payload lacks it; boards verified
/// individually — see HupuAPI.insertingLeagueOfLegends).
/// No 广场/关注 tabs: followed-board data isn't verified, and a
/// fake 关注 tab would be worse than none.
///
/// Glass discipline (learned the hard way in fix18): real
/// `glassEffect` only ever sits on non-interactive background
/// shapes behind content — never on buttons, never inside a
/// GlassEffectContainer wrapping tappable elements, which swallows
/// taps on iOS 26. Repeated grid cells use material + tint +
/// gradient hairline for the glass look without per-cell
/// glassEffect scroll cost.
struct ForumHomeView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = ForumHomeViewModel()
    @State private var selectedBoard: Board?
    @State private var showSearch = false
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0
    /// Drives the grid's staggered entrance; reset on every
    /// category switch so cells cascade in again.
    @State private var gridEntered = false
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
            boardGrid
        }
        .background(AmbientBackgroundView())
        .onAppear {
            DispatchQueue.main.async { gridEntered = true }
        }
    }

    // MARK: Category rail

    private var categoryRail: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(model.categories) { category in
                        categoryRow(category)
                            .id(category.id)
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 7)
            }
            // 108pt: four-character names （国际足球/英雄联盟/
            // 站务管理） fit on one line at subheadline without
            // truncation; the old 96pt rail clipped them.
            .frame(width: 108)
            .background {
                // Frosted glass panel: ambient gradient glows
                // through, hairline edge instead of a hard divider.
                ZStack(alignment: .trailing) {
                    Rectangle().fill(.ultraThinMaterial)
                    Rectangle()
                        .fill(LinearGradient(
                            colors: [theme.accent.opacity(0.07),
                                     Color.clear],
                            startPoint: .top, endPoint: .center))
                    Rectangle()
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.35),
                                     Color.primary.opacity(0.07),
                                     Color.primary.opacity(0.04)],
                            startPoint: .top, endPoint: .bottom))
                        .frame(width: 1)
                }
            }
            .onAppear {
                if let selected = selectedCategory {
                    proxy.scrollTo(selected.id, anchor: .center)
                }
            }
            .onChange(of: storedCategoryId) { _, newValue in
                withAnimation(reduceMotion ? Motion.fade : Motion.elegant) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func categoryRow(_ category: BoardCategory) -> some View {
        let isSelected = category.id == selectedCategory?.id
        return Button {
            // Reset cells to pre-entrance instantly so the new
            // category cascades in instead of flashing then fading.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { gridEntered = false }
            withAnimation(reduceMotion ? Motion.fade : Motion.springy) {
                storedCategoryId = category.id
            }
            DispatchQueue.main.async { gridEntered = true }
        } label: {
            HStack(spacing: 6) {
                Capsule()
                    .fill(LinearGradient(
                        colors: [theme.accent, theme.accentDeep],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: 3, height: isSelected ? 17 : 0)
                    .opacity(isSelected ? 1 : 0)
                Text(category.name)
                    .font(.subheadline.weight(isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    // Real Liquid Glass, background layer only:
                    // the shape is non-interactive and sits behind
                    // the label, so taps reach the Button.
                    Capsule()
                        .fill(Color.clear)
                        .liquidGlass(in: Capsule(),
                                     tint: theme.accent.opacity(0.20))
                        .overlay(
                            Capsule().strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.65),
                                             theme.accent.opacity(0.30)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 1)
                        )
                        .shadow(color: theme.accent.opacity(0.22),
                                radius: 8, x: 0, y: 3)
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

    // MARK: Board grid

    private var boardGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                Color.clear
                    .frame(height: 0)
                    .id("boardGridTop")
                if let category = selectedCategory {
                    VStack(alignment: .leading, spacing: 16) {
                        categoryHeader(category)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)
                            ],
                            spacing: 12
                        ) {
                            ForEach(
                                Array(category.boards.enumerated()),
                                id: \.element.id
                            ) { index, board in
                                BoardGridCell(board: board) {
                                    selectedBoard = board
                                }
                                .opacity(gridEntered ? 1 : 0)
                                .offset(y: gridEntered || reduceMotion ? 0 : 16)
                                .scaleEffect(
                                    gridEntered || reduceMotion ? 1 : 0.96)
                                .animation(
                                    cellEntranceAnimation(index: index),
                                    value: gridEntered)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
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

    private func cellEntranceAnimation(index: Int) -> Animation {
        if reduceMotion { return Motion.fade }
        // 30ms stagger, capped so deep categories don't drag.
        return Motion.elegant.delay(Double(min(index, 11)) * 0.03)
    }

    private func categoryHeader(_ category: BoardCategory) -> some View {
        HStack(alignment: .center, spacing: 10) {
            // Glass accent bar beside the title.
            Capsule()
                .fill(Color.clear)
                .frame(width: 5, height: 26)
                .liquidGlass(in: Capsule(),
                             tint: theme.accent.opacity(0.55))
                .overlay(
                    Capsule().fill(LinearGradient(
                        colors: [theme.accent, theme.accentDeep],
                        startPoint: .top, endPoint: .bottom))
                        .opacity(0.85)
                )
            Text(category.name)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .id("title-\(category.id)")
                .transition(.opacity.combined(with: .offset(y: 6)))
            // Board-count glass capsule (background layer only).
            Text("\(category.boards.count) 个专区")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background {
                    Capsule()
                        .fill(Color.clear)
                        .liquidGlass(in: Capsule(),
                                     tint: theme.accent.opacity(0.12))
                }
            Spacer()
        }
        .animation(reduceMotion ? Motion.fade : Motion.elegant,
                   value: category.id)
    }
}

/// One board in the 3-column grid: logo, name, heat/follower count
/// in a theme-tinted capsule. Glass-look card — translucent
/// material fill with a light wash, gradient hairline with top
/// highlight, soft ambient shadow. Deliberately no per-cell
/// `glassEffect` (scroll cost, tap-swallowing risk); real glass
/// lives on the rail pill and header elements.
private struct BoardGridCell: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme
    let board: Board
    let action: () -> Void
    @State private var tapTick = 0

    private var heatText: String? {
        guard let count = board.countText,
              !count.isEmpty, count != "0" else { return nil }
        return count
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    var body: some View {
        Button {
            tapTick += 1
            action()
        } label: {
            VStack(spacing: 8) {
                BoardLogoView(board: board, size: 54)
                    .shadow(color: Color.black.opacity(
                        colorScheme == .dark ? 0.35 : 0.12),
                        radius: 6, x: 0, y: 3)
                Text(board.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(minHeight: 32, alignment: .top)
                heatCapsule
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    cardShape.fill(.ultraThinMaterial)
                    // Light wash from the top, theme-tinted corner
                    // glow — the "liquid" sheen over the material.
                    cardShape.fill(LinearGradient(
                        colors: [Color.white.opacity(
                                    colorScheme == .dark ? 0.10 : 0.45),
                                 Color.clear],
                        startPoint: .top, endPoint: .center))
                    cardShape.fill(RadialGradient(
                        colors: [theme.accent.opacity(
                                    colorScheme == .dark ? 0.16 : 0.10),
                                 Color.clear],
                        center: UnitPoint(x: 0.15, y: 0),
                        startRadius: 0, endRadius: 130))
                }
            }
            .overlay(
                cardShape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(
                                    colorScheme == .dark ? 0.28 : 0.70),
                                 Color.primary.opacity(0.05),
                                 Color.primary.opacity(0.10)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(
                        colorScheme == .dark ? 0.30 : 0.07),
                    radius: 10, x: 0, y: 4)
            .contentShape(cardShape)
        }
        .buttonStyle(.springyCard(scale: 0.94))
        .haptic(.impact(weight: .light), trigger: tapTick)
    }

    @ViewBuilder
    private var heatCapsule: some View {
        if let heatText {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                    .font(.caption2)
                    .foregroundStyle(theme.accent)
                Text(heatText)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(theme.accent.opacity(0.13)))
                    .overlay(
                        Capsule().strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55),
                                         theme.accent.opacity(0.22)],
                                startPoint: .top, endPoint: .bottom),
                            lineWidth: 1)
                    )
            }
        } else {
            // Keep row heights even when a board has no count.
            Text(" ")
                .font(.caption2)
                .padding(.vertical, 3)
        }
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
