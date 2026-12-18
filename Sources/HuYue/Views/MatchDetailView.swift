import SwiftUI

@MainActor
final class MatchDetailViewModel: ObservableObject {
    @Published var teams: [TeamRatings] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    /// Hottest comments aggregated from the most-commented players,
    /// labelled with the player they belong to.
    @Published var hotComments: [HotMatchComment] = []

    struct HotMatchComment: Identifiable {
        let player: PlayerRating
        let comment: MatchComment
        var id: String { "\(player.id)-\(comment.id)" }
    }

    func load(match: Match) async {
        isLoading = true
        errorMessage = nil
        do {
            teams = try await HupuAPI.shared.fetchRatings(match: match)
            await loadHotComments()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadHotComments() async {
        let candidates = teams.flatMap(\.players)
            .filter { $0.bizType != nil && $0.bizNo != nil && $0.commentCount > 0 }
            .sorted { $0.commentCount > $1.commentCount }
            .prefix(3)
        var aggregated: [HotMatchComment] = []
        for player in candidates {
            guard let bizType = player.bizType, let bizNo = player.bizNo else { continue }
            if let comments = try? await HupuAPI.shared.fetchHotMatchComments(bizType: bizType, bizNo: bizNo) {
                aggregated.append(contentsOf: comments.prefix(2).map {
                    HotMatchComment(player: player, comment: $0)
                })
            }
        }
        hotComments = aggregated.sorted { $0.comment.lightCount > $1.comment.lightCount }
    }
}

struct MatchDetailView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var history: HistoryStore
    let match: Match
    @StateObject private var model = MatchDetailViewModel()
    @State private var selectedPlayer: PlayerRating?
    @State private var retryTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        List {
            headerCard
                .staggeredEntrance(id: "match-header-\(match.id)", index: 0)
                .cardRow(top: 8, bottom: 6)

            ratingsSection
            commentsSection
        }
        .groupedList()
        .navigationTitle("比赛详情")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await model.load(match: match)
            if model.errorMessage == nil {
                refreshSuccessTick += 1
            } else {
                refreshErrorTick += 1
            }
        }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
        .haptic(.impact(weight: .light), trigger: retryTick)
        .sheet(item: $selectedPlayer) { player in
            PlayerCommentsView(player: player)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            history.recordMatch(match)
            if model.teams.isEmpty { await model.load(match: match) }
        }
    }

    // MARK: - Ratings

    @ViewBuilder
    private var ratingsSection: some View {
        if model.isLoading && model.teams.isEmpty {
            Section {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .cardStyle(padding: 20)
                .cardRow(top: 4, bottom: 4)
            } header: {
                ratingsHeader
            }
        } else if let error = model.errorMessage, model.teams.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label(error, systemImage: "star.slash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("重试") {
                        retryTick += 1
                        Task { await model.load(match: match) }
                    }
                    .prominentActionButtonStyle()
                }
                .cardStyle(padding: 16)
                .cardRow(top: 4, bottom: 4)
            } header: {
                ratingsHeader
            }
        } else if model.teams.isEmpty {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "star")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("暂无评分数据")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .cardStyle(padding: 20)
                .cardRow(top: 4, bottom: 4)
            } header: {
                ratingsHeader
            }
        } else {
            ForEach(model.teams) { team in
                Section {
                    ForEach(Array(team.players.enumerated()), id: \.element.id) { index, player in
                        playerRow(rank: index + 1, player: player)
                            .staggeredEntrance(id: "match-player-\(player.id)", index: index + 1)
                            .cardRow(top: 3, bottom: 3)
                    }
                } header: {
                    CardSectionHeader(title: "\(team.teamName) · 评分",
                                      systemImage: "chart.bar.fill",
                                      trailing: "\(team.players.count) 人")
                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                }
            }
        }
    }

    private var ratingsHeader: some View {
        CardSectionHeader(title: "赛后评分", systemImage: "star.fill")
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
    }

    // MARK: - Match comments (hottest, per player)

    @ViewBuilder
    private var commentsSection: some View {
        if !model.teams.isEmpty {
            Section {
                if model.hotComments.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("暂无热门评论，点球员可看他的全部评论")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .cardStyle(padding: 20)
                    .cardRow(top: 4, bottom: 12)
                } else {
                    ForEach(Array(model.hotComments.enumerated()), id: \.element.id) { index, item in
                        Button {
                            selectedPlayer = item.player
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    BadgeView(text: item.player.name, systemImage: "person.fill")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.tertiary)
                                }
                                MatchCommentRowView(comment: item.comment, showsCard: false)
                            }
                            .cardStyle(padding: 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.springyCard)
                        .staggeredEntrance(id: "match-hot-\(item.id)", index: index + 1)
                        .cardRow(top: 3, bottom: 3)
                    }
                }
            } header: {
                CardSectionHeader(title: "赛事评论",
                                  systemImage: "bubble.left.and.bubble.right.fill",
                                  trailing: "热门")
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
            }
        }
    }

    // MARK: - Header

    private var headerCard: some View {
        VStack(spacing: 14) {
            if let intro = match.introduction, !intro.isEmpty {
                Text(intro)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
            HStack(alignment: .center, spacing: 8) {
                teamColumn(name: match.homeName, logo: match.homeLogo)
                VStack(spacing: 6) {
                    Text("\(match.homeScore ?? "—") : \(match.awayScore ?? "—")")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    MatchStatusPill(match: match, onGradient: true)
                    if let date = match.startDate {
                        Text(date, format: .dateTime.month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity)
                teamColumn(name: match.awayName, logo: match.awayLogo)
            }
            if let count = match.scoreCountText, !count.isEmpty {
                Label(count, systemImage: "star.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .liquidGlassCapsule(tint: Color.white.opacity(0.22))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(theme.accentGradient,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: theme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
    }

    private func teamColumn(name: String, logo: URL?) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(Color.white)
                TeamLogoView(url: logo, size: 52, showsBackdrop: false)
            }
            .frame(width: 64, height: 64)
            .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: 92)
    }

    // MARK: - Player row

    @ViewBuilder
    private func playerRow(rank: Int, player: PlayerRating) -> some View {
        if player.bizType != nil && player.bizNo != nil {
            Button {
                selectedPlayer = player
            } label: {
                playerRowContent(rank: rank, player: player)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.springyCard)
        } else {
            playerRowContent(rank: rank, player: player)
        }
    }

    private func playerRowContent(rank: Int, player: PlayerRating) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? theme.accent : Color.secondary)
                .frame(width: 24, height: 24)
                .background(rank <= 3 ? theme.accent.opacity(0.13) : Theme.insetBackground,
                            in: Circle())
            if player.avatarURL != nil {
                AvatarView(url: player.avatarURL, size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(player.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let detail = player.detailText, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if player.commentCount > 0 {
                    Label("\(player.commentCount.formatted()) 条评论", systemImage: "bubble.right.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(theme.accent)
                }
            }
            Spacer()
            HStack(spacing: 3) {
                if let value = player.scoreValue, value >= 9 {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                }
                Text(player.scoreText)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(Motion.snappy, value: player.scoreText)
            }
            .foregroundStyle(scoreColor(player.scoreValue))
            .frame(minWidth: 58)
            .padding(.vertical, 6)
            .flatTint(in: RoundedRectangle(cornerRadius: 10, style: .continuous),
                      tint: scoreColor(player.scoreValue).opacity(0.18))
            if player.bizType != nil {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
        }
        .cardStyle(padding: 12)
    }

    /// Rating tiers are semantic and stay fixed regardless of theme color.
    private func scoreColor(_ value: Double?) -> Color {
        guard let value else { return .secondary }
        switch value {
        case 9...: return .red
        case 8..<9: return .orange
        case 6..<8: return .green
        default: return .gray
        }
    }
}

// MARK: - Comment row

struct MatchCommentRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let comment: MatchComment
    var showsCard: Bool = true

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ProfileTapTarget(ref: comment.puid.map {
                    UserRef(puid: $0, nickname: comment.username,
                            avatarURL: comment.avatarURL)
                }) {
                    HStack(spacing: 9) {
                        if comment.avatarURL != nil {
                            AvatarView(url: comment.avatarURL, size: 32)
                        } else {
                            InitialAvatarView(name: comment.username, size: 32)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(comment.username)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                if let date = comment.dateText, !date.isEmpty {
                                    Text(date)
                                }
                                if let ip = comment.ipLocation, !ip.isEmpty {
                                    Text(ip)
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if comment.score > 0 {
                    BadgeView(text: "\(comment.score) 分", systemImage: "star.fill", color: .orange)
                }
            }

            if let parentUser = comment.parentUsername,
               let parentContent = comment.parentContent, !parentContent.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(theme.accent.opacity(0.55))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("引用 \(parentUser)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(parentContent)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.insetBackground,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if !comment.content.isEmpty {
                Text(comment.content)
                    .font(.body)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !comment.imageURLs.isEmpty {
                ContentBlocksView(blocks: comment.imageURLs.map { ContentBlock.image(ContentImage(url: $0)) })
            }

            HStack(spacing: 18) {
                CountLabel(value: comment.lightCount,
                           systemImage: comment.lightCount > 0 ? "lightbulb.fill" : "lightbulb",
                           color: comment.lightCount > 0 ? theme.accent : Color.secondary)
                if comment.subCommentCount > 0 {
                    ViewRepliesCapsuleView(count: comment.subCommentCount)
                } else {
                    Label("0", systemImage: "bubble.right")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.caption.weight(.medium))
        }

        if showsCard {
            content.cardStyle(padding: 14)
        } else {
            content
        }
    }
}

// MARK: - Player comments sheet

@MainActor
final class PlayerCommentsViewModel: ObservableObject {
    enum Mode: String, CaseIterable {
        case latest = "最新"
        case hottest = "最亮"
    }

    @Published var mode: Mode = .hottest
    @Published var comments: [MatchComment] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var hasMore = false
    @Published var errorMessage: String?
    private var cursor: Int64?

    func load(player: PlayerRating) async {
        guard let bizType = player.bizType, let bizNo = player.bizNo else { return }
        isLoading = true
        errorMessage = nil
        cursor = nil
        do {
            switch mode {
            case .hottest:
                comments = try await HupuAPI.shared.fetchHotMatchComments(bizType: bizType, bizNo: bizNo)
                hasMore = false
            case .latest:
                let page = try await HupuAPI.shared.fetchMatchComments(bizType: bizType, bizNo: bizNo, cursor: nil)
                comments = page.comments
                cursor = page.cursor
                hasMore = page.hasMore
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func loadMore(player: PlayerRating) async {
        guard mode == .latest, hasMore, !isLoadingMore,
              let bizType = player.bizType, let bizNo = player.bizNo else { return }
        isLoadingMore = true
        do {
            let page = try await HupuAPI.shared.fetchMatchComments(bizType: bizType, bizNo: bizNo, cursor: cursor)
            let known = Set(comments.map(\.id))
            comments.append(contentsOf: page.comments.filter { !known.contains($0.id) })
            cursor = page.cursor
            hasMore = page.hasMore && !page.comments.isEmpty
        } catch {
            hasMore = false
        }
        isLoadingMore = false
    }
}

struct PlayerCommentsView: View {
    let player: PlayerRating
    @StateObject private var model = PlayerCommentsViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var doneTick = 0
    @State private var loadMoreTick = 0

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading && model.comments.isEmpty {
                    LoadingStateView()
                } else if let error = model.errorMessage, model.comments.isEmpty {
                    ErrorStateView(message: error) {
                        Task { await model.load(player: player) }
                    }
                } else {
                    List {
                        Section {
                            Picker("排序", selection: $model.mode) {
                                ForEach(PlayerCommentsViewModel.Mode.allCases, id: \.self) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .padding(6)
                            .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 2, trailing: 16))
                        }

                        Section {
                            if model.comments.isEmpty {
                                ContentUnavailableView("暂无评论", systemImage: "bubble.right")
                                    .cardRow(top: 4, bottom: 12)
                            } else {
                                ForEach(Array(model.comments.enumerated()), id: \.element.id) { index, comment in
                                    commentRow(comment)
                                        .staggeredEntrance(
                                            id: "pc-\(player.id)-\(model.mode.rawValue)-\(comment.id)",
                                            index: index)
                                        .cardRow(top: 3, bottom: 3)
                                }
                                if model.hasMore {
                                    loadMoreRow
                                        .cardRow(top: 4, bottom: 12)
                                }
                            }
                        } header: {
                            CardSectionHeader(title: "\(player.name) 的评论",
                                              systemImage: "bubble.left.and.bubble.right.fill",
                                              trailing: player.commentCount > 0
                                                  ? "\(player.commentCount.formatted()) 条" : nil)
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                        }
                    }
                    .groupedList()
                    .animation(Motion.elegant, value: model.comments.map(\.id))
                }
            }
            .navigationTitle(player.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        doneTick += 1
                        dismiss()
                    }
                }
            }
            .haptic(.impact(weight: .light), trigger: doneTick)
            .haptic(.impact(weight: .light), trigger: loadMoreTick)
            .haptic(.selection, trigger: model.mode)
            .task { await model.load(player: player) }
            .onChange(of: model.mode) { _, _ in
                Task { await model.load(player: player) }
            }
        }
    }

    @ViewBuilder
    private func commentRow(_ comment: MatchComment) -> some View {
        if comment.subCommentCount > 0 {
            NavigationLink {
                SubMatchCommentsView(player: player, parent: comment)
            } label: {
                MatchCommentRowView(comment: comment)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.springyCard)
        } else {
            MatchCommentRowView(comment: comment)
        }
    }

    private var loadMoreRow: some View {
        Button {
            Task { await loadMoreWithHaptic() }
        } label: {
            HStack {
                Spacer()
                LoadMoreCapsuleView(title: "加载更多评论", isLoading: model.isLoadingMore)
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.springyCard(scale: 0.97))
        .onAppear {
            Task { await loadMoreWithHaptic() }
        }
    }

    private func loadMoreWithHaptic() async {
        let before = model.comments.count
        await model.loadMore(player: player)
        if model.comments.count > before {
            loadMoreTick += 1
        }
    }
}

// MARK: - Sub-comments （楼中楼）

@MainActor
final class SubMatchCommentsViewModel: ObservableObject {
    @Published var comments: [MatchComment] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var hasMore = false
    @Published var errorMessage: String?
    private var cursor: Int64?
    private var loadedOnce = false

    func load(player: PlayerRating, parent: MatchComment) async {
        guard !loadedOnce, let bizType = player.bizType, let bizNo = player.bizNo else { return }
        loadedOnce = true
        isLoading = true
        errorMessage = nil
        do {
            let page = try await HupuAPI.shared.fetchSubMatchComments(
                bizType: bizType, bizNo: bizNo, parentCommentId: parent.id, cursor: nil)
            comments = page.comments
            cursor = page.cursor
            hasMore = page.hasMore
        } catch {
            errorMessage = error.localizedDescription
            loadedOnce = false
        }
        isLoading = false
    }

    func loadMore(player: PlayerRating, parent: MatchComment) async {
        guard hasMore, !isLoadingMore,
              let bizType = player.bizType, let bizNo = player.bizNo else { return }
        isLoadingMore = true
        do {
            let page = try await HupuAPI.shared.fetchSubMatchComments(
                bizType: bizType, bizNo: bizNo, parentCommentId: parent.id, cursor: cursor)
            let known = Set(comments.map(\.id))
            comments.append(contentsOf: page.comments.filter { !known.contains($0.id) })
            cursor = page.cursor
            hasMore = page.hasMore && !page.comments.isEmpty
        } catch {
            hasMore = false
        }
        isLoadingMore = false
    }
}

struct SubMatchCommentsView: View {
    let player: PlayerRating
    let parent: MatchComment
    @StateObject private var model = SubMatchCommentsViewModel()
    @State private var loadMoreTick = 0

    var body: some View {
        Group {
            if model.isLoading && model.comments.isEmpty {
                LoadingStateView()
            } else if let error = model.errorMessage, model.comments.isEmpty {
                ErrorStateView(message: error) {
                    Task { await model.load(player: player, parent: parent) }
                }
            } else {
                List {
                    Section {
                        MatchCommentRowView(comment: parent)
                            .cardRow(top: 8, bottom: 4)
                            .allowsHitTesting(false)
                    } header: {
                        CardSectionHeader(title: "原评论", systemImage: "text.bubble.fill")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }

                    Section {
                        if model.comments.isEmpty {
                            ContentUnavailableView("暂无回复", systemImage: "bubble.right")
                                .cardRow(top: 4, bottom: 12)
                        } else {
                            ForEach(Array(model.comments.enumerated()), id: \.element.id) { index, comment in
                                subRow(comment)
                                    .staggeredEntrance(id: "smc-\(parent.id)-\(comment.id)", index: index)
                                    .cardRow(top: 3, bottom: 3)
                            }
                            if model.hasMore {
                                loadMoreRow
                                    .cardRow(top: 4, bottom: 12)
                            }
                        }
                    } header: {
                        CardSectionHeader(title: "全部回复",
                                          systemImage: "bubble.left.and.bubble.right.fill",
                                          trailing: "\(parent.subCommentCount.formatted()) 条")
                            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                    }
                }
                .groupedList()
            }
        }
        .navigationTitle("\(parent.subCommentCount.formatted()) 条回复")
        .navigationBarTitleDisplayMode(.inline)
        .haptic(.impact(weight: .light), trigger: loadMoreTick)
        .task { await model.load(player: player, parent: parent) }
    }

    @ViewBuilder
    private func subRow(_ comment: MatchComment) -> some View {
        if comment.subCommentCount > 0 {
            NavigationLink {
                SubMatchCommentsView(player: player, parent: comment)
            } label: {
                MatchCommentRowView(comment: comment)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.springyCard)
        } else {
            MatchCommentRowView(comment: comment)
        }
    }

    private var loadMoreRow: some View {
        Button {
            Task { await loadMoreWithHaptic() }
        } label: {
            HStack {
                Spacer()
                LoadMoreCapsuleView(title: "加载更多回复", isLoading: model.isLoadingMore)
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.springyCard(scale: 0.97))
        .onAppear {
            Task { await loadMoreWithHaptic() }
        }
    }

    private func loadMoreWithHaptic() async {
        let before = model.comments.count
        await model.loadMore(player: player, parent: parent)
        if model.comments.count > before {
            loadMoreTick += 1
        }
    }
}
