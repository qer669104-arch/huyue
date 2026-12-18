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

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    if let intro = match.introduction {
                        Text(intro)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .center) {
                        teamColumn(name: match.homeName, logo: match.homeLogo)
                        VStack(spacing: 4) {
                            Text("\(match.homeScore ?? "—") : \(match.awayScore ?? "—")")
                                .font(.largeTitle.bold())
                            Text(match.statusText)
                                .font(.caption.bold())
                                .foregroundStyle(match.isCompleted ? Color.secondary : Color.orange)
                            if let date = match.startDate {
                                Text(date, format: .dateTime.month().day().hour().minute())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        teamColumn(name: match.awayName, logo: match.awayLogo)
                    }
                    if let count = match.scoreCountText, !count.isEmpty {
                        Label(count, systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }

            if model.isLoading {
                Section("赛后评分") {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            } else if let error = model.errorMessage {
                Section("赛后评分") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).foregroundStyle(.secondary)
                        Button("重试") {
                            Task { await model.load(match: match) }
                        }
                    }
                }
            } else {
                ForEach(model.teams) { team in
                    Section("\(team.teamName) · 评分") {
                        ForEach(team.players) { player in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(player.name)
                                    if let detail = player.detailText {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(player.scoreText)
                                    .font(.title3.bold())
                                    .foregroundStyle(scoreColor(player.scoreValue))
                                    .frame(minWidth: 52)
                                    .padding(.vertical, 4)
                                    .background(scoreColor(player.scoreValue).opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("比赛详情")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(match: match) }
        .task {
            if model.teams.isEmpty { await model.load(match: match) }
        }
    }

    private func teamColumn(name: String, logo: URL?) -> some View {
        VStack(spacing: 8) {
            TeamLogoView(url: logo, size: 56)
            Text(name)
                .font(.headline)
                .lineLimit(1)
        }
        .frame(width: 96)
    }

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
