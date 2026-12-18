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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("联赛", selection: $league) {
                    ForEach(League.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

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
                                    Section(day.title) {
                                        ForEach(day.matches) { match in
                                            NavigationLink(value: match) {
                                                MatchRowView(match: match)
                                            }
                                        }
                                    }
                                    .id(day.id)
                                }
                            }
                            .listStyle(.insetGrouped)
                            .onAppear { scrollToToday(proxy: proxy) }
                            .onChange(of: model.days) { _, _ in scrollToToday(proxy: proxy) }
                        }
                    }
                }
            }
            .navigationTitle("赛事")
            .navigationDestination(for: Match.self) { match in
                MatchDetailView(match: match)
            }
            .refreshable { await model.load(league: league, force: true) }
            .task(id: league) { await model.load(league: league) }
        }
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

struct MatchRowView: View {
    let match: Match

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(match.introduction ?? match.league.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(match.statusText)
                    .font(.caption.bold())
                    .foregroundStyle(match.isCompleted ? Color.secondary : Color.orange)
                if let date = match.startDate {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            teamRow(name: match.homeName, logo: match.homeLogo, score: match.homeScore,
                    isWinner: isWinner(home: true))
            teamRow(name: match.awayName, logo: match.awayLogo, score: match.awayScore,
                    isWinner: isWinner(home: false))
            if let count = match.scoreCountText, !count.isEmpty {
                HStack {
                    Spacer()
                    Label(count, systemImage: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func teamRow(name: String, logo: URL?, score: String?, isWinner: Bool) -> some View {
        HStack(spacing: 10) {
            TeamLogoView(url: logo, size: 30)
            Text(name)
                .font(isWinner ? .body.bold() : .body)
            Spacer()
            Text(score ?? "—")
                .font(.title3.bold())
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
