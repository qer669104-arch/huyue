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

    /// Explicit adaptive text colors. Widget content must never rely
    /// on implicit foreground styles: with a custom container
    /// background the system does not guarantee contrast, and an
    /// earlier build rendered as a blank tinted rectangle.
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)

    /// Ambient backdrop matching the app: grouped base with a soft
    /// theme-tinted glow washing down from the top. Kept light so
    /// dark text stays readable in light mode.
    @ViewBuilder
    static var background: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [accent.opacity(0.16), accent.opacity(0.03)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [accent.opacity(0.14), Color.clear],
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

// MARK: - Row styling (flat fills only)

/// Flat glass-look row: translucent solid fill + hairline highlight.
/// Deliberately NOT glassEffect — native glass inside a widget
/// extension rendered the whole content layer invisible on device
/// (blank tinted rectangle), so widgets use plain fills.
struct FlatRow: ViewModifier {
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.85),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5)
            )
    }
}

extension View {
    func flatRow(cornerRadius: CGFloat = 14) -> some View {
        modifier(FlatRow(cornerRadius: cornerRadius))
    }
}

// MARK: - Networking helpers (guest endpoints, duplicated minimal)

enum WidgetNet {
    static func getJSON(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 10)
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

/// Runs `work` with a hard timeout so a timeline provider can never
/// hang waiting on the network (a hung provider leaves the widget
/// blank). Returns nil on timeout.
func withTimeout<T>(_ seconds: Double, _ work: @escaping () async -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await work() }
        group.addTask {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

// MARK: - Cache (last good data, widget's own defaults first)

/// Cache lives in the widget extension's own standard defaults so it
/// survives even when free-certificate signing strips the App Group.
/// App Group suite is mirrored/read as a secondary location.
enum WidgetCache {
    private static var stores: [UserDefaults] {
        var result: [UserDefaults] = [.standard]
        if let suite = UserDefaults(suiteName: WidgetTheme.appGroup) {
            result.append(suite)
        }
        return result
    }

    static func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        for store in stores { store.set(data, forKey: key) }
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        for store in stores {
            if let data = store.data(forKey: key),
               let value = try? JSONDecoder().decode(type, from: data) {
                return value
            }
        }
        return nil
    }
}

// MARK: - Shared header / empty state

struct WidgetHeader: View {
    var icon: String
    var iconColor: Color
    var title: String
    var liveBadge: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(iconColor)
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(WidgetTheme.primaryText)
            Text("· 虎阅")
                .font(.caption2)
                .foregroundStyle(WidgetTheme.secondaryText)
            Spacer()
            if liveBadge {
                HStack(spacing: 3) {
                    Circle().fill(Color.red).frame(width: 6, height: 6)
                    Text("直播中").font(.caption2.weight(.semibold)).foregroundStyle(Color.red)
                }
            }
        }
    }
}

struct WidgetEmptyState: View {
    var message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Image(systemName: "arrow.clockwise")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WidgetTheme.accent)
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(WidgetTheme.primaryText)
            Text("点按打开虎阅，稍后会自动刷新")
                .font(.caption2)
                .foregroundStyle(WidgetTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        // Snapshots must answer immediately: cache or sample, no network.
        if context.isPreview {
            completion(MatchEntry(date: Date(), matches: Self.sample))
            return
        }
        if let cached = WidgetCache.load([WidgetMatch].self, key: "widgetMatches"),
           !cached.isEmpty {
            completion(MatchEntry(date: Date(), matches: cached))
        } else {
            completion(MatchEntry(date: Date(), matches: Self.sample))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MatchEntry>) -> Void) {
        Task {
            let entry = await withTimeout(12) { await Self.entry() }
                ?? Self.fallbackEntry()
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    static func fallbackEntry() -> MatchEntry {
        if let cached = WidgetCache.load([WidgetMatch].self, key: "widgetMatches"),
           !cached.isEmpty {
            return MatchEntry(date: Date(), matches: cached)
        }
        return MatchEntry(date: Date(), matches: [], failed: true)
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
            if matches.isEmpty { return fallbackEntry() }
            WidgetCache.save(matches, key: "widgetMatches")
            return MatchEntry(date: Date(), matches: matches)
        } catch {
            return fallbackEntry()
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
            WidgetHeader(icon: "sportscourt.fill",
                         iconColor: WidgetTheme.accent,
                         title: "今日赛事",
                         liveBadge: entry.matches.contains(where: { $0.isLive }))
            if entry.matches.isEmpty {
                WidgetEmptyState(message: entry.failed ? "暂时无法加载赛程" : "暂无比赛")
            } else {
                ForEach(entry.matches.prefix(limit)) { match in
                    matchRow(match)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .containerBackground(for: .widget) { WidgetTheme.background }
        .widgetURL(URL(string: "huyue://match"))
    }

    private func matchRow(_ match: WidgetMatch) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.homeName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(WidgetTheme.primaryText)
                    .lineLimit(1)
                Text(match.awayName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(WidgetTheme.primaryText)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if match.isCompleted || match.isLive {
                    Text(match.homeScore ?? "-")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(WidgetTheme.primaryText)
                    Text(match.awayScore ?? "-")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(WidgetTheme.primaryText)
                } else if let date = match.startDate {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(WidgetTheme.accent)
                    Text(date, format: .dateTime.month().day())
                        .font(.caption2)
                        .foregroundStyle(WidgetTheme.secondaryText)
                }
            }
            VStack(spacing: 2) {
                Text(match.league)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(WidgetTheme.accent)
                Text(match.isLive ? "进行中" : match.statusText)
                    .font(.caption2)
                    .foregroundStyle(match.isLive ? Color.red : WidgetTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(width: 44)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .flatRow(cornerRadius: 14)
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
        .contentMarginsDisabled()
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
        if let cached = WidgetCache.load([WidgetThread].self, key: "widgetThreads"),
           !cached.isEmpty {
            completion(ThreadEntry(date: Date(), threads: cached))
        } else {
            completion(ThreadEntry(date: Date(), threads: Self.sample))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ThreadEntry>) -> Void) {
        Task {
            let entry = await withTimeout(12) { await Self.entry() }
                ?? Self.fallbackEntry()
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    static func fallbackEntry() -> ThreadEntry {
        if let cached = WidgetCache.load([WidgetThread].self, key: "widgetThreads"),
           !cached.isEmpty {
            return ThreadEntry(date: Date(), threads: cached)
        }
        return ThreadEntry(date: Date(), threads: [], failed: true)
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
            if threads.isEmpty { return fallbackEntry() }
            WidgetCache.save(threads, key: "widgetThreads")
            return ThreadEntry(date: Date(), threads: threads)
        } catch {
            return fallbackEntry()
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
            WidgetHeader(icon: "flame.fill",
                         iconColor: Color.red,
                         title: "步行街热帖")
            if entry.threads.isEmpty {
                WidgetEmptyState(message: entry.failed ? "暂时无法加载热帖" : "暂无热帖")
            } else {
                ForEach(Array(entry.threads.prefix(limit).enumerated()), id: \.element.id) { index, thread in
                    threadRow(rank: index + 1, thread: thread)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .containerBackground(for: .widget) { WidgetTheme.background }
        .widgetURL(URL(string: "huyue://board/1"))
    }

    private func threadRow(rank: Int, thread: WidgetThread) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(rank)")
                .font(.caption.weight(.heavy).monospacedDigit())
                .foregroundStyle(rank <= 3 ? Color.white : WidgetTheme.secondaryText)
                .frame(width: 20, height: 20)
                .background(rank <= 3 ? WidgetTheme.accent : Color(uiColor: .tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(WidgetTheme.primaryText)
                    .lineLimit(family == .systemLarge ? 2 : 1)
                HStack(spacing: 6) {
                    Text(thread.username)
                        .font(.caption2)
                        .foregroundStyle(WidgetTheme.secondaryText)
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
        .flatRow(cornerRadius: 14)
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
        .contentMarginsDisabled()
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
