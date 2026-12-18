import Foundation

/// One browsing-history entry: a viewed thread or match. Matches
/// carry the full `Match` payload so the detail page can reopen
/// exactly as from the schedule list.
struct HistoryEntry: Identifiable, Codable, Hashable {
    enum Kind: String, Codable {
        case thread
        case match
    }

    let kind: Kind
    /// tid as string for threads, matchId for matches.
    let itemId: String
    let title: String
    /// Thread: author · board. Match: league · status.
    let subtitle: String
    var viewedAt: Date
    var match: Match? = nil

    var id: String { "\(kind.rawValue)-\(itemId)" }
}

/// Local browsing history, persisted as JSON in UserDefaults.
/// Capped at 200 entries, deduped by item (re-viewing moves the
/// entry to the front). Recording honors the 记录浏览历史 setting
/// （我的 → 历史记录）, read straight from UserDefaults so callers
/// don't need the settings object.
@MainActor
final class HistoryStore: ObservableObject {
    static let enabledKey = "historyEnabled"
    private static let storageKey = "browsingHistory"
    private static let cap = 200

    @Published private(set) var entries: [HistoryEntry] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func recordThread(tid: Int, title: String, author: String?, boardName: String?) {
        guard isEnabled else { return }
        let parts = [author, boardName].compactMap { $0 }.filter { !$0.isEmpty }
        insert(HistoryEntry(
            kind: .thread,
            itemId: String(tid),
            title: title,
            subtitle: parts.joined(separator: " · "),
            viewedAt: Date()
        ))
    }

    func recordMatch(_ match: Match) {
        guard isEnabled else { return }
        let score: String
        if let home = match.homeScore, let away = match.awayScore,
           !home.isEmpty, !away.isEmpty {
            score = " \(home):\(away)"
        } else {
            score = ""
        }
        insert(HistoryEntry(
            kind: .match,
            itemId: match.id,
            title: "\(match.homeName) vs \(match.awayName)\(score)",
            subtitle: "\(match.league.title) · \(match.statusText)",
            viewedAt: Date(),
            match: match
        ))
    }

    func remove(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearAll() {
        entries = []
        save()
    }

    private func insert(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > Self.cap {
            entries = Array(entries.prefix(Self.cap))
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
