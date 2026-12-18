import WidgetKit
import SwiftUI

// MARK: - Shared theme

enum WidgetTheme {
    static let appGroup = "group.com.hannah.huyue"
    static let defaultHex = "FF6B00"

    /// Theme color chosen in the app, shared via App Group defaults.
    /// Falls back to Hupu orange when the suite is unavailable (e.g.
    /// free-certificate signing stripped the App Group capability).
    static var accent: Color {
        let hex = UserDefaults(suiteName: appGroup)?
            .string(forKey: "themeColorHex") ?? defaultHex
        return Color(hex: hex) ?? Color(hex: defaultHex)!
    }

    /// Ambient backdrop matching the app: grouped base with a soft
    /// theme-tinted glow washing down from the top.
    @ViewBuilder
    static var background: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [accent.opacity(0.24), accent.opacity(0.05)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [accent.opacity(0.22), Color.clear],
                           center: UnitPoint(x: 0.5, y: -0.1),
                           startRadius: 0, endRadius: 260)
        }
    }
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

// MARK: - Glass chip styling

/// Liquid Glass chip: native glassEffect on iOS 26, translucent
/// material + hairline highlight fallback on earlier systems.
struct GlassChip: ViewModifier {
    var cornerRadius: CGFloat = 12
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                )
        }
    }

    @available(iOS 26.0, *)
    private var glass: Glass {
        if let tint { return .regular.tint(tint.opacity(0.35)) }
        return .regular
    }
}

extension View {
    func glassChip(cornerRadius: CGFloat = 12, tint: Color? = nil) -> some View {
        modifier(GlassChip(cornerRadius: cornerRadius, tint: tint))
    }
}

// MARK: - Networking helpers (guest endpoints, duplicated minimal)

enum WidgetNet {
    static func getJSON(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        let object = try JSONSerialization.jsonObject(with: data)
        return object as? [String: Any] ?? [:]
    }

    static func dict(_ value: Any?) -> [String: Any] { value as? [String: Any] ?? [:] }
    static func array(_ value: Any?) -> [Any] { value as? [Any] ?? [] }
    static func str(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }
    static func int(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }
    static func double(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }
}

// MARK: - Cache (last good data, in App Group suite if available)

enum WidgetCache {
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: WidgetTheme.appGroup) ?? .standard
    }

    static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

// MARK: - 今日赛事

struct WidgetMatch: Codable, Identifiable {
    var id: String
    var league: String
    var homeName: String
    var awayName: String
    var homeScore: String?
    var awayScore: String?
    var statusText: String
    var isLive: Bool
    var isCompleted: Bool
    var startTime: Double // seconds since 1970, 0 if unknown

    var startDate: Date? { startTime > 0 ? Date(timeIntervalSince1970: startTime) : nil }
}

struct MatchEntry: TimelineEntry {
    var date: Date
    var matches: [WidgetMatch]
    var failed: Bool = false
}

struct MatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> MatchEntry {
        MatchEntry(date: Date(), matches: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (MatchEntry) -> Void) {
        if context.isPreview {
            completion(MatchEntry(date: Date(), matches: Self.sample))
            return
        }
        Task { completion(await Self.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MatchEntry>) -> Void) {
        Task {
            let entry = await Self.entry()
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    static var sample: [WidgetMatch] {
        [
            WidgetMatch(id: "s1", league: "NBA", homeName: "湖人", awayName: "勇士",
                        homeScore: "108", awayScore: "102", statusText: "已结束",
                        isLive: false, isCompleted: true, startTime: 0),
            WidgetMatch(id: "s2", league: "NBA", homeName: "凯尔特人", awayName: "尼克斯",
                        homeScore: nil, awayScore: nil, statusText: "未开始",
                        isLive: false, isCompleted: false,
                        startTime: Date().timeIntervalSince1970 + 3600)
        ]
    }

    static func entry() async -> MatchEntry {
        do {
            let matches = try await fetch()
            WidgetCache.save(matches, key: "widgetMatches")
            return MatchEntry(date: Date(), matches: matches)
        } catch {
            if let cached = WidgetCache.load([WidgetMatch].self, key: "widgetMatches"),
               !cached.isEmpty {
                return MatchEntry(date: Date(), matches: cached)
            }
            return MatchEntry(date: Date(), matches: [], failed: true)
        }
    }

    /// Merges NBA + CBA + 英超 schedules: live first, then upcoming by
    /// start time, then most recent finished.
    static func fetch() async throws -> [WidgetMatch] {
        let leagues: [(id: String, name: String)] = [
            ("nba", "NBA"), ("cba", "CBA"), ("epl", "英超")
        ]
        var all: [WidgetMatch] = []
        var lastError: Error?
        for league in leagues {
            do {
                all += try await fetchLeague(league.id, name: league.name)
            } catch {
                lastError = error
            }
        }
        if all.isEmpty, let lastError { throw lastError }

        let now = Date().timeIntervalSince1970
        let live = all.filter { $0.isLive }
            .sorted { $0.startTime < $1.startTime }
        let upcoming = all.filter { !$0.isLive && !$0.isCompleted && $0.startTime >= now - 3600 }
            .sorted { $0.startTime < $1.startTime }
        let recent = all.filter { $0.isCompleted }
            .sorted { $0.startTime > $1.startTime }
        var seen = Set<String>()
        return (live + upcoming + recent).filter { seen.insert($0.id).inserted }
    }

    static func fetchLeague(_ businessId: String, name: String) async throws -> [WidgetMatch] {
        var components = URLComponents(
            string: "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5")!
        components.queryItems = [
            URLQueryItem(name: "businessType", value: "common"),
            URLQueryItem(name: "businessId", value: businessId),
            URLQueryItem(name: "datasource", value: "navigation")
        ]
        let root = try await WidgetNet.getJSON(components.url!)
        let days = WidgetNet.array(WidgetNet.dict(root["result"])["dayGameData"])
        var matches: [WidgetMatch] = []
        for rawDay in days {
            let day = WidgetNet.dict(rawDay)
            for raw in WidgetNet.array(day["matchData"]) {
                let m = WidgetNet.dict(raw)
                guard let matchId = WidgetNet.str(m["matchId"]) else { continue }
                let members = WidgetNet.array(WidgetNet.dict(m["againstInfo"])["memberInfos"])
                guard members.count >= 2 else { continue }
                let home = WidgetNet.dict(members[0])
                let away = WidgetNet.dict(members[1])
                let status = WidgetNet.str(m["matchStatus"]) ?? ""
                let statusDesc = WidgetNet.str(m["matchStatusDesc"]) ?? status
                let completed = status == "COMPLETED"
                let notStarted = status == "NOTSTARTED"
                var start: Double = 0
                if let ms = WidgetNet.double(m["matchStartTimeStamp"]) {
                    start = ms / 1000
                }
                matches.append(WidgetMatch(
                    id: businessId + "-" + matchId,
                    league: name,
                    homeName: WidgetNet.str(home["memberName"]) ?? "主队",
                    awayName: WidgetNet.str(away["memberName"]) ?? "客队",
                    homeScore: WidgetNet.str(home["memberBaseScore"]),
                    awayScore: WidgetNet.str(away["memberBaseScore"]),
                    statusText: statusDesc,
                    isLive: !completed && !notStarted,
                    isCompleted: completed,
                    startTime: start
                ))
            }
        }
        return matches
    }
}

struct MatchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: MatchEntry

    private var limit: Int {
        switch family {
        case .systemSmall: return 1
        case .systemLarge: return 5
        default: return 3
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if entry.matches.isEmpty {
                Spacer()
                Text(entry.failed ? "暂时拿不到赛程，稍后再试" : "暂无比赛")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.matches.prefix(limit)) { match in
                    matchRow(match)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) { WidgetTheme.background }
        .widgetURL(URL(string: "huyue://match"))
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "sportscourt.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(WidgetTheme.accent)
            Text("今日赛事")
                .font(.caption.weight(.bold))
            Spacer()
            if entry.matches.contains(where: { $0.isLive }) {
                HStack(spacing: 3) {
                    Circle().fill(Color.red).frame(width: 6, height: 6)
                    Text("直播中").font(.caption2.weight(.semibold)).foregroundStyle(Color.red)
                }
            }
        }
    }

    private func matchRow(_ match: WidgetMatch) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.homeName).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(match.awayName).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if match.isCompleted || match.isLive {
                    Text(match.homeScore ?? "-")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                    Text(match.awayScore ?? "-")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                } else if let date = match.startDate {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(WidgetTheme.accent)
                    Text(date, format: .dateTime.month().day())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 2) {
                Text(match.league)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(WidgetTheme.accent)
                Text(match.isLive ? "进行中" : match.statusText)
                    .font(.caption2)
                    .foregroundStyle(match.isLive ? Color.red : Color.secondary)
                    .lineLimit(1)
            }
            .frame(width: 44)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .glassChip(cornerRadius: 14)
    }
}

struct MatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HuYueMatchWidget", provider: MatchProvider()) { entry in
            MatchWidgetView(entry: entry)
        }
        .configurationDisplayName("今日赛事")
        .description("NBA、CBA、英超的直播、即将开始与最近结束的比赛")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 步行街热帖

struct WidgetThread: Codable, Identifiable {
    var id: Int
    var title: String
    var username: String
    var replies: Int
}

struct ThreadEntry: TimelineEntry {
    var date: Date
    var threads: [WidgetThread]
    var failed: Bool = false
}

struct ThreadProvider: TimelineProvider {
    func placeholder(in context: Context) -> ThreadEntry {
        ThreadEntry(date: Date(), threads: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ThreadEntry) -> Void) {
        if context.isPreview {
            completion(ThreadEntry(date: Date(), threads: Self.sample))
            return
        }
        Task { completion(await Self.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ThreadEntry>) -> Void) {
        Task {
            let entry = await Self.entry()
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    static var sample: [WidgetThread] {
        [
            WidgetThread(id: 1, title: "步行街今日热帖标题示例", username: "虎扑JR", replies: 368),
            WidgetThread(id: 2, title: "另一条热门讨论", username: "虎扑JR", replies: 265),
            WidgetThread(id: 3, title: "大家都在聊什么", username: "虎扑JR", replies: 257)
        ]
    }

    static func entry() async -> ThreadEntry {
        do {
            let threads = try await fetch()
            WidgetCache.save(threads, key: "widgetThreads")
            return ThreadEntry(date: Date(), threads: threads)
        } catch {
            if let cached = WidgetCache.load([WidgetThread].self, key: "widgetThreads"),
               !cached.isEmpty {
                return ThreadEntry(date: Date(), threads: cached)
            }
            return ThreadEntry(date: Date(), threads: [], failed: true)
        }
    }

    /// First two pages of 步行街主干道 (topicId=1), hottest by replies.
    static func fetch() async throws -> [WidgetThread] {
        var threads: [WidgetThread] = []
        var cursor = ""
        for page in 1...2 {
            var components = URLComponents(string: "https://m.hupu.com/api/v2/bbs/topicThreads")!
            components.queryItems = [
                URLQueryItem(name: "topicId", value: "1"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "cursor", value: cursor)
            ]
            let root = try await WidgetNet.getJSON(components.url!)
            let data = WidgetNet.dict(root["data"])
            for raw in WidgetNet.array(data["topicThreads"]) {
                let t = WidgetNet.dict(raw)
                guard let tid = WidgetNet.int(t["tid"]),
                      let title = WidgetNet.str(t["title"]) else { continue }
                threads.append(WidgetThread(
                    id: tid,
                    title: title,
                    username: WidgetNet.str(t["username"]) ?? "虎扑JR",
                    replies: WidgetNet.int(t["replies"]) ?? 0
                ))
            }
            cursor = WidgetNet.str(data["nextCursor"]) ?? ""
            if cursor.isEmpty { break }
        }
        if threads.isEmpty { throw URLError(.badServerResponse) }
        var seen = Set<Int>()
        return threads
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.replies > $1.replies }
    }
}

struct ThreadWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: ThreadEntry

    private var limit: Int { family == .systemLarge ? 6 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "flame.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.red)
                Text("步行街热帖")
                    .font(.caption.weight(.bold))
                Spacer()
            }
            if entry.threads.isEmpty {
                Spacer()
                Text(entry.failed ? "暂时拿不到热帖，稍后再试" : "暂无热帖")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(Array(entry.threads.prefix(limit).enumerated()), id: \.element.id) { index, thread in
                    threadRow(rank: index + 1, thread: thread)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) { WidgetTheme.background }
        .widgetURL(URL(string: "huyue://board/1"))
    }

    private func threadRow(rank: Int, thread: WidgetThread) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(rank)")
                .font(.caption.weight(.heavy).monospacedDigit())
                .foregroundStyle(rank <= 3 ? Color.white : Color.secondary)
                .frame(width: 20, height: 20)
                .background(rank <= 3 ? WidgetTheme.accent : Color.secondary.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(family == .systemLarge ? 2 : 1)
                HStack(spacing: 6) {
                    Text(thread.username)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 2) {
                        Image(systemName: "bubble.right.fill").font(.caption2)
                        Text("\(thread.replies)").font(.caption2.monospacedDigit())
                    }
                    .foregroundStyle(WidgetTheme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .glassChip(cornerRadius: 14)
    }
}

struct ThreadWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HuYueThreadWidget", provider: ThreadProvider()) { entry in
            ThreadWidgetView(entry: entry)
        }
        .configurationDisplayName("步行街热帖")
        .description("步行街主干道回复最多的帖子")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Bundle

@main
struct HuYueWidgetBundle: WidgetBundle {
    var body: some Widget {
        MatchWidget()
        ThreadWidget()
    }
}
