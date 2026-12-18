import SwiftUI

@MainActor
final class UserProfileViewModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case threads = "发帖"
        case replies = "回复"
    }

    @Published var profile: UserProfile?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var tab: Tab = .threads

    func load(puid: String) async {
        isLoading = true
        errorMessage = nil
        do {
            profile = try await HupuAPI.shared.fetchUserProfile(puid: puid)
        } catch {
            if profile == nil { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}

/// Read-only profile of another user: header stats plus their recent
/// threads / replies from the mobile-web SSR page. No follow action
/// (read-only client); toolbar shares the profile link.
struct UserProfileView: View {
    @EnvironmentObject private var theme: ThemeStore
    let ref: UserRef
    @StateObject private var model = UserProfileViewModel()
    @State private var selectedThread: ThreadSummary?
    @State private var shareTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        Group {
            if model.isLoading && model.profile == nil {
                LoadingStateView()
            } else if let error = model.errorMessage, model.profile == nil {
                ErrorStateView(message: error) {
                    Task { await model.load(puid: ref.puid) }
                }
            } else if let profile = model.profile {
                List {
                    headerCard(profile)
                        .staggeredEntrance(id: "profile-header-\(profile.puid)", index: 0)
                        .cardRow(top: 8, bottom: 6)

                    Section {
                        Picker("内容", selection: $model.tab) {
                            ForEach(UserProfileViewModel.Tab.allCases, id: \.self) { tab in
                                Text(tabTitle(tab, profile: profile)).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(6)
                        .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                    }

                    switch model.tab {
                    case .threads:
                        threadsSection(profile)
                    case .replies:
                        repliesSection(profile)
                    }
                }
                .groupedList()
                .animation(Motion.elegant, value: model.tab)
            }
        }
        .navigationTitle(model.profile?.nickname ?? ref.nickname)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: ref.url) {
                    Image(systemName: "square.and.arrow.up")
                }
                .simultaneousGesture(TapGesture().onEnded { shareTick += 1 })
            }
        }
        .navigationDestination(item: $selectedThread) { thread in
            ThreadView(tid: thread.id, title: thread.title)
        }
        .refreshable {
            await model.load(puid: ref.puid)
            if model.errorMessage == nil {
                refreshSuccessTick += 1
            } else {
                refreshErrorTick += 1
            }
        }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
        .haptic(.impact(weight: .light), trigger: shareTick)
        .haptic(.selection, trigger: model.tab)
        .task {
            if model.profile == nil { await model.load(puid: ref.puid) }
        }
    }

    private func tabTitle(_ tab: UserProfileViewModel.Tab,
                          profile: UserProfile) -> String {
        switch tab {
        case .threads: return "发帖 \(profile.threadCount.formatted())"
        case .replies: return "回复 \(profile.replyCount.formatted())"
        }
    }

    // MARK: - Header

    private func headerCard(_ profile: UserProfile) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                AvatarView(url: profile.avatarURL ?? ref.avatarURL,
                           size: 72, maxPixelSize: 320)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(profile.nickname)
                            .font(.title3.bold())
                            .lineLimit(1)
                        if let level = profile.levelText, !level.isEmpty {
                            BadgeView(text: level,
                                      color: profile.levelColorHex
                                          .flatMap { Color(hex: $0) } ?? theme.accent)
                        }
                    }
                    let meta = [profile.locationText, profile.regTimeText]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                    if !meta.isEmpty {
                        Text(meta.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            HStack(spacing: 0) {
                statItem(value: profile.followCount, label: "关注")
                statItem(value: profile.followerCount, label: "粉丝")
                statItem(value: profile.lightCount, label: "获赞")
                if let reputation = profile.reputation {
                    statItem(value: reputation, label: "声望")
                }
            }
            .padding(.vertical, 10)
            .background(Theme.insetBackground,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Theme.cardBackground
                if let back = profile.headerBackURL {
                    RemoteImageView(url: back, maxPixelSize: 800) {
                        Color.clear
                    }
                    .opacity(0.35)
                }
                LinearGradient(colors: [theme.accent.opacity(0.14), Color.clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        )
    }

    private func statItem(value: Int, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value.formatted())
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Threads

    @ViewBuilder
    private func threadsSection(_ profile: UserProfile) -> some View {
        Section {
            if profile.threads.isEmpty {
                ContentUnavailableView("暂无发帖", systemImage: "doc.text")
                    .cardRow(top: 4, bottom: 12)
            } else {
                ForEach(Array(profile.threads.enumerated()), id: \.element.id) { index, thread in
                    CardLink(selection: $selectedThread,
                             value: summary(for: thread, profile: profile)) {
                        threadRow(thread)
                    }
                    .staggeredEntrance(id: "profile-thread-\(thread.id)", index: index + 1)
                    .cardRow(top: 4, bottom: 4)
                }
                if profile.threadCount > profile.threads.count {
                    footerNote("仅显示最近 \(profile.threads.count) 条发帖")
                }
            }
        } header: {
            CardSectionHeader(title: "发帖",
                              systemImage: "doc.text.fill",
                              trailing: "\(profile.threadCount.formatted()) 条")
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
        }
    }

    private func summary(for thread: UserThreadItem,
                         profile: UserProfile) -> ThreadSummary {
        ThreadSummary(id: thread.id,
                      title: thread.title,
                      username: profile.nickname,
                      replies: thread.replies,
                      recommendNum: thread.recommendNum,
                      timeText: thread.timeText,
                      isVideo: thread.isVideo,
                      isVote: false)
    }

    private func threadRow(_ thread: UserThreadItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if let board = thread.boardName, !board.isEmpty {
                    BadgeView(text: board)
                }
                if thread.isVideo {
                    BadgeView(text: "视频", systemImage: "play.fill", color: .blue)
                }
                Spacer()
                if !thread.timeText.isEmpty {
                    Text(thread.timeText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            Text(thread.title)
                .font(.body.weight(.semibold))
                .lineSpacing(2)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let summary = thread.summary, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 18) {
                CountLabel(value: thread.lights,
                           systemImage: thread.lights > 0 ? "lightbulb.fill" : "lightbulb",
                           color: thread.lights > 0 ? theme.accent : Color.secondary)
                CountLabel(value: thread.replies, systemImage: "bubble.right",
                           color: .secondary)
                if thread.recommendNum > 0 {
                    CountLabel(value: thread.recommendNum,
                               systemImage: "hand.thumbsup.fill",
                               color: theme.accent)
                }
                Spacer()
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
    }

    // MARK: - Replies

    @ViewBuilder
    private func repliesSection(_ profile: UserProfile) -> some View {
        Section {
            if profile.replies.isEmpty {
                ContentUnavailableView("暂无回复", systemImage: "bubble.right")
                    .cardRow(top: 4, bottom: 12)
            } else {
                ForEach(Array(profile.replies.enumerated()), id: \.element.id) { index, reply in
                    CardLink(selection: $selectedThread,
                             value: summary(for: reply, profile: profile)) {
                        replyRow(reply)
                    }
                    .staggeredEntrance(id: "profile-reply-\(reply.id)", index: index + 1)
                    .cardRow(top: 4, bottom: 4)
                }
                if profile.replyCount > profile.replies.count {
                    footerNote("仅显示最近 \(profile.replies.count) 条回复")
                }
            }
        } header: {
            CardSectionHeader(title: "回复",
                              systemImage: "bubble.left.and.bubble.right.fill",
                              trailing: "\(profile.replyCount.formatted()) 条")
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
        }
    }

    private func summary(for reply: UserReplyItem,
                         profile: UserProfile) -> ThreadSummary {
        ThreadSummary(id: reply.tid,
                      title: reply.threadTitle,
                      username: profile.nickname,
                      replies: 0,
                      recommendNum: 0,
                      timeText: reply.timeText ?? "",
                      isVideo: false,
                      isVote: false)
    }

    private func replyRow(_ reply: UserReplyItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.accent)
                Text(reply.threadTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            if let quoteUser = reply.quoteUsername,
               let quoteContent = reply.quoteContent, !quoteContent.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(theme.accent.opacity(0.55))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("引用 \(quoteUser)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(quoteContent)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.insetBackground,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if !reply.content.isEmpty {
                Text(reply.content)
                    .font(.body)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 18) {
                CountLabel(value: reply.lightCount,
                           systemImage: reply.lightCount > 0 ? "lightbulb.fill" : "lightbulb",
                           color: reply.lightCount > 0 ? theme.accent : Color.secondary)
                if reply.replyCount > 0 {
                    CountLabel(value: reply.replyCount, systemImage: "bubble.right",
                               color: .secondary)
                }
                Spacer()
                if let time = reply.timeText, !time.isEmpty {
                    Text(time)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
    }

    private func footerNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .cardRow(top: 8, bottom: 16)
    }
}
