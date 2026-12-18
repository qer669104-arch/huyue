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
                Picker("联赛", selection: Binding(
                    get: { league },
                    set: { newValue in
                        withAnimation(Motion.elegant) { league = newValue }
                    }
                )) {
                    ForEach(League.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(6)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                                        ForEach(Array(day.matches.enumerated()), id: \.element.id) { index, match in
                                            CardLink(selection: $selectedMatch, value: match) {
                                                MatchRowView(match: match)
                                            }
                                            .staggeredEntrance(id: "match-\(match.id)", index: index)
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
                .id(league)
                .transition(.opacity)
                .animation(Motion.elegant, value: league)
            }
            .background(AmbientBackgroundView())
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
    @EnvironmentObject private var theme: ThemeStore
    let match: Match
    var onGradient: Bool = false

    private var isLive: Bool {
        guard !match.isCompleted, let date = match.startDate else { return false }
        return date <= Date()
    }

    var body: some View {
        HStack(spacing: 4) {
            if isLive {
                LiveDotView(color: onGradient ? Color.white : Color.red)
            }
            Text(match.statusText)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        // Real glass only on the single gradient header; in match
        // rows a flat tint avoids per-row glassEffect cost.
        .modifier(MatchPillBackground(onGradient: onGradient, tint: background))
    }

    private var foreground: Color {
        if onGradient { return .white }
        if match.isCompleted { return .secondary }
        return isLive ? Color.red : theme.accent
    }

    private var background: Color {
        if onGradient { return Color.white.opacity(0.22) }
        if match.isCompleted { return Color.secondary.opacity(0.12) }
        return isLive ? Color.red.opacity(0.12) : theme.accent.opacity(0.13)
    }
}

struct MatchRowView: View {
    @EnvironmentObject private var theme: ThemeStore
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
                        .foregroundStyle(theme.accent)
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
                .contentTransition(.numericText())
                .animation(Motion.snappy, value: score)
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


private struct MatchPillBackground: ViewModifier {
    let onGradient: Bool
    let tint: Color

    func body(content: Content) -> some View {
        if onGradient {
            content.liquidGlassCapsule(tint: tint)
        } else {
            content.flatTintCapsule(tint: tint)
        }
    }
}
