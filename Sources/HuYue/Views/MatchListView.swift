import SwiftUI

@MainActor
final class MatchListViewModel: ObservableObject {
    @Published var days: [MatchDay] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var cache: [League: [MatchDay]] = [:]

    func load(league: League, force: Bool = false) async {
        if !force, let cached = cache[league] {
            days = cached
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await HupuAPI.shared.fetchSchedule(league: league)
            cache[league] = result
            days = result
        } catch {
            if days.isEmpty { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}

struct MatchListView: View {
    @State private var league: League = .nba
    @StateObject private var model = MatchListViewModel()
    @State private var selectedMatch: Match?
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("联赛", selection: $league) {
                    ForEach(League.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Group {
                    if model.isLoading && model.days.isEmpty {
                        LoadingStateView()
                    } else if let error = model.errorMessage, model.days.isEmpty {
                        ErrorStateView(message: error) {
                            Task { await model.load(league: league, force: true) }
                        }
                    } else {
                        ScrollViewReader { proxy in
                            List {
                                ForEach(model.days) { day in
                                    Section {
                                        ForEach(day.matches) { match in
                                            CardLink(selection: $selectedMatch, value: match) {
                                                MatchRowView(match: match)
                                            }
                                            .cardRow(top: 4, bottom: 4)
                                        }
                                    } header: {
                                        CardSectionHeader(
                                            title: day.title,
                                            systemImage: "calendar",
                                            trailing: isToday(day) ? "今天" : nil
                                        )
                                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                                    }
                                    .id(day.id)
                                }
                            }
                            .groupedList()
                            .onAppear { scrollToToday(proxy: proxy) }
                            .onChange(of: model.days) { _, _ in scrollToToday(proxy: proxy) }
                        }
                    }
                }
            }
            .background(Theme.groupedBackground)
            .navigationTitle("赛事")
            .navigationDestination(item: $selectedMatch) { match in
                MatchDetailView(match: match)
            }
            .refreshable {
                await model.load(league: league, force: true)
                if model.errorMessage == nil {
                    refreshSuccessTick += 1
                } else {
                    refreshErrorTick += 1
                }
            }
        .haptic(.success, trigger: refreshSuccessTick)
        .haptic(.error, trigger: refreshErrorTick)
            .haptic(.selection, trigger: league)
            .task(id: league) { await model.load(league: league) }
        }
    }

    private func isToday(_ day: MatchDay) -> Bool {
        guard let date = day.matches.first?.startDate else { return false }
        return Calendar.current.isDateInToday(date)
    }

    private func scrollToToday(proxy: ScrollViewProxy) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let target = model.days.first { day in
            guard let date = day.matches.first?.startDate else { return false }
            return calendar.startOfDay(for: date) >= today
        } ?? model.days.last
        if let target {
            proxy.scrollTo(target.id, anchor: .top)
        }
    }
}

/// Status pill: finished = gray, live (started, not finished) = red dot,
/// upcoming = accent soft.
struct MatchStatusPill: View {
    let match: Match
    var onGradient: Bool = false

    private var isLive: Bool {
        guard !match.isCompleted, let date = match.startDate else { return false }
        return date <= Date()
    }

    var body: some View {
        HStack(spacing: 4) {
            if isLive {
                Circle()
                    .fill(onGradient ? Color.white : Color.red)
                    .frame(width: 6, height: 6)
            }
            Text(match.statusText)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(background, in: Capsule())
    }

    private var foreground: Color {
        if onGradient { return .white }
        if match.isCompleted { return .secondary }
        return isLive ? Color.red : Theme.accent
    }

    private var background: Color {
        if onGradient { return Color.white.opacity(0.22) }
        if match.isCompleted { return Color.secondary.opacity(0.12) }
        return isLive ? Color.red.opacity(0.12) : Theme.accent.opacity(0.13)
    }
}

struct MatchRowView: View {
    let match: Match

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Label(match.introduction ?? match.league.title,
                      systemImage: match.league.isEsports ? "gamecontroller.fill" : "sportscourt.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                MatchStatusPill(match: match)
                if let date = match.startDate {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            teamRow(name: match.homeName, logo: match.homeLogo, score: match.homeScore,
                    isWinner: isWinner(home: true))
            teamRow(name: match.awayName, logo: match.awayLogo, score: match.awayScore,
                    isWinner: isWinner(home: false))

            if let count = match.scoreCountText, !count.isEmpty {
                HStack(spacing: 8) {
                    Label(count, systemImage: "star.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accent)
                    Spacer()
                    Text("看评分")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
            }
        }
        .cardStyle(padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func teamRow(name: String, logo: URL?, score: String?, isWinner: Bool) -> some View {
        HStack(spacing: 10) {
            TeamLogoView(url: logo, size: 34)
            Text(name)
                .font(isWinner ? .body.weight(.semibold) : .body)
                .foregroundStyle(isWinner ? Color.primary : Color.secondary)
                .lineLimit(1)
            if isWinner {
                Image(systemName: "crown.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
            }
            Spacer()
            Text(score ?? "—")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(isWinner ? Color.primary : Color.secondary)
        }
    }

    private func isWinner(home: Bool) -> Bool {
        guard match.isCompleted,
              let h = Double(match.homeScore ?? ""),
              let a = Double(match.awayScore ?? "") else { return false }
        return home ? h > a : a > h
    }
}
