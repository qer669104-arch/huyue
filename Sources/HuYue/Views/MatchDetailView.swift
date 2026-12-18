import SwiftUI

@MainActor
final class MatchDetailViewModel: ObservableObject {
    @Published var teams: [TeamRatings] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(match: Match) async {
        isLoading = true
        errorMessage = nil
        do {
            teams = try await HupuAPI.shared.fetchRatings(match: match)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct MatchDetailView: View {
    let match: Match
    @StateObject private var model = MatchDetailViewModel()
    @State private var retryTick = 0
    @State private var refreshSuccessTick = 0
    @State private var refreshErrorTick = 0

    var body: some View {
        List {
            headerCard
                .cardRow(top: 8, bottom: 6)

            if model.isLoading {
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
            } else if let error = model.errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(error, systemImage: "star.slash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("重试") {
                            retryTick += 1
                            Task { await model.load(match: match) }
                        }
                        .buttonStyle(.borderedProminent)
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
        .task {
            if model.teams.isEmpty { await model.load(match: match) }
        }
    }

    private var ratingsHeader: some View {
        CardSectionHeader(title: "赛后评分", systemImage: "star.fill")
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
    }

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
                    .background(Color.white.opacity(0.22), in: Capsule())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Theme.accentGradient,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Theme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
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

    private func playerRow(rank: Int, player: PlayerRating) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? Theme.accent : Color.secondary)
                .frame(width: 24, height: 24)
                .background(rank <= 3 ? Theme.accent.opacity(0.13) : Theme.insetBackground,
                            in: Circle())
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
            }
            .foregroundStyle(scoreColor(player.scoreValue))
            .frame(minWidth: 58)
            .padding(.vertical, 6)
            .background(scoreColor(player.scoreValue).opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .cardStyle(padding: 12)
    }

    private func scoreColor(_ value: Double?) -> Color {
        guard let value else { return .secondary }
        switch value {
        case 9...: return .red
        case 8..<9: return Theme.accent
        case 6..<8: return .green
        default: return .gray
        }
    }
}
