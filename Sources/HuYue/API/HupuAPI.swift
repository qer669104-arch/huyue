import Foundation

/// Read-only access to Hupu's public mobile web (Next.js SSR) and match APIs.
/// All parsing is defensive: every field is optional and type-tolerant.
final class HupuAPI {
    static let shared = HupuAPI()
    private let session: URLSession
    var cookieProvider: () -> String? = { nil }

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        session = URLSession(configuration: config)
    }

    private static let mobileUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    // MARK: - Transport

    private func get(_ url: URL, acceptJSON: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.mobileUA, forHTTPHeaderField: "User-Agent")
        if acceptJSON {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        if let cookie = cookieProvider(), !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw AppError.network("服务器返回 \(http.statusCode)，稍后再试")
            }
            return data
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.network("网络请求失败：\(error.localizedDescription)")
        }
    }

    private func getJSON(_ url: URL) async throws -> [String: Any] {
        let data = try await get(url, acceptJSON: true)
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else {
            throw AppError.parse("数据解析失败，接口可能已变化")
        }
        return dict
    }

    /// Extracts `props.pageProps` from a Next.js SSR page.
    private func pageProps(_ url: URL) async throws -> [String: Any] {
        let data = try await get(url)
        guard let html = String(data: data, encoding: .utf8),
              let json = Self.extractNextData(html),
              let props = json["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any] else {
            throw AppError.parse("页面数据解析失败，接口可能已变化")
        }
        return pageProps
    }

    static func extractNextData(_ html: String) -> [String: Any]? {
        guard let start = html.range(of: "<script id=\"__NEXT_DATA__\""),
              let tagEnd = html.range(of: ">", range: start.upperBound..<html.endIndex),
              let end = html.range(of: "</script>", range: tagEnd.upperBound..<html.endIndex) else {
            return nil
        }
        let jsonText = String(html[tagEnd.upperBound..<end.lowerBound])
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return obj as? [String: Any]
    }

    // MARK: - Tolerant value helpers

    static func str(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s.isEmpty ? nil : s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }

    static func url(_ value: Any?) -> URL? {
        guard var s = str(value) else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst(7) }
        return URL(string: s)
    }

    static func dict(_ value: Any?) -> [String: Any] { value as? [String: Any] ?? [:] }
    static func array(_ value: Any?) -> [Any] { value as? [Any] ?? [] }

    // MARK: - Forum: boards

    func fetchBoards() async throws -> [BoardCategory] {
        let props = try await pageProps(URL(string: "https://m.hupu.com/zone")!)
        let categories = Self.array(props["data"])
        let result: [BoardCategory] = categories.compactMap { item in
            let cat = Self.dict(item)
            guard let name = Self.str(cat["name"]) else { return nil }
            let boards: [Board] = Self.array(cat["topicList"]).compactMap { raw in
                let topic = Self.dict(raw)
                guard let id = Self.int(topic["topicId"]),
                      let topicName = Self.str(topic["topicName"]) else { return nil }
                return Board(id: id, name: topicName,
                             logoURL: Self.url(topic["topicLogo"]),
                             countText: Self.str(topic["count"]))
            }
            guard !boards.isEmpty else { return nil }
            return BoardCategory(id: "\(Self.int(cat["categoryId"]) ?? 0)-\(name)",
                                 name: name, boards: boards)
        }
        if result.isEmpty { throw AppError.empty("没有获取到专区列表") }
        return result
    }

    // MARK: - Forum: thread list

    struct ThreadPage {
        let threads: [ThreadSummary]
        let nextCursor: String?
    }

    func fetchThreads(boardId: Int, page: Int, cursor: String?) async throws -> ThreadPage {
        var components = URLComponents(string: "https://m.hupu.com/api/v2/bbs/topicThreads")!
        components.queryItems = [
            URLQueryItem(name: "topicId", value: String(boardId)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "cursor", value: cursor ?? "")
        ]
        let root = try await getJSON(components.url!)
        let data = Self.dict(root["data"])
        let threads: [ThreadSummary] = Self.array(data["topicThreads"]).compactMap { raw in
            let t = Self.dict(raw)
            guard let tid = Self.int(t["tid"]), let title = Self.str(t["title"]) else { return nil }
            return ThreadSummary(
                id: tid,
                title: title,
                username: Self.str(t["username"]) ?? "虎扑JR",
                replies: Self.int(t["replies"]) ?? 0,
                recommendNum: Self.int(t["recommendNum"]) ?? 0,
                timeText: Self.str(t["time"]) ?? "",
                isVideo: (t["isVideo"] as? Bool) ?? false,
                isVote: (t["isVote"] as? Bool) ?? false
            )
        }
        let next = Self.str(data["nextCursor"])
        return ThreadPage(threads: threads, nextCursor: (next?.isEmpty == false) ? next : nil)
    }

    // MARK: - Forum: thread detail

    func fetchThread(tid: Int) async throws -> ThreadDetail {
        let props = try await pageProps(URL(string: "https://m.hupu.com/bbs/\(tid).html")!)
        let threadInfo = Self.dict(props["threadInfo"])
        let desc = Self.dict(threadInfo["t_desc"])
        let threadData = Self.dict(Self.dict(props["threadData"])["data"])
        let basic = Self.dict(threadData["basicInfo"])
        let author = Self.dict(basic["author"])

        let title = Self.str(desc["title"]) ?? "帖子详情"
        let blocks = Self.parseHTML(Self.str(desc["desc"]) ?? "")

        let repliesData = Self.dict(props["initialRepliesData"])
        let light = Self.array(repliesData["lightReplies"]).compactMap { Self.parseReply($0) }
        let initial = Self.array(repliesData["initialReplies"]).compactMap { Self.parseReply($0) }

        return ThreadDetail(
            tid: tid,
            title: title,
            boardName: Self.str(basic["topicName"]),
            authorName: Self.str(author["name"]),
            blocks: blocks,
            lightReplies: light,
            replies: initial,
            totalReplies: Self.int(threadData["replies"]) ?? initial.count
        )
    }

    static func parseReply(_ raw: Any) -> Reply? {
        let r = dict(raw)
        guard let pid = str(r["pid"]) else { return nil }
        let user = dict(r["user"])
        let quote = dict(r["quote_info"])
        return Reply(
            id: pid,
            username: str(user["username"]) ?? "虎扑JR",
            avatarURL: url(user["header"]),
            blocks: parseHTML(str(r["content"]) ?? ""),
            lightCount: int(r["light"]) ?? 0,
            replyCount: int(r["replies"]) ?? 0,
            timeText: str(r["create_time"]),
            isOP: (int(r["is_lz"]) ?? 0) == 1,
            quoteUsername: str(quote["username"]),
            quoteBlocks: parseHTML(str(quote["content"]) ?? "")
        )
    }

    // MARK: - Forum: sub-replies （楼中楼）

    struct SubReplyPage {
        let replies: [Reply]
        let hasMore: Bool
    }

    /// Verified guest-accessible 2026-12-18:
    /// GET /api/v2/bbs-reply-detail/{tid}-{pid}[?maxpid={lastPid}]
    /// returns data.replies (20 per page, pid ascending); pass the last
    /// pid as maxpid for the next page. Cookie header is attached by get()
    /// when the user is signed in, same as every other request.
    func fetchSubReplies(tid: Int, pid: String, maxPid: String?) async throws -> SubReplyPage {
        var components = URLComponents(string: "https://m.hupu.com/api/v2/bbs-reply-detail/\(tid)-\(pid)")!
        if let maxPid, !maxPid.isEmpty {
            components.queryItems = [URLQueryItem(name: "maxpid", value: maxPid)]
        }
        let root = try await getJSON(components.url!)
        let data = Self.dict(root["data"])
        let replies = Self.array(data["replies"]).compactMap { Self.parseSubReply($0) }
        // Full page (20) means there may be more; a short/empty page ends it.
        return SubReplyPage(replies: replies, hasMore: replies.count >= 20)
    }

    static func parseSubReply(_ raw: Any) -> Reply? {
        let r = dict(raw)
        guard let pid = str(r["pid"]) else { return nil }
        let user = dict(r["user"])
        // Quote shape differs from the SSR payload; parse tolerantly.
        let quote = dict(r["quote"] ?? r["quote_info"])
        let quoteUser = dict(quote["user"])
        return Reply(
            id: pid,
            username: str(user["username"]) ?? "虎扑JR",
            avatarURL: url(user["header"]),
            blocks: parseHTML(str(r["content"]) ?? ""),
            lightCount: int(r["lights"]) ?? int(r["light"]) ?? 0,
            replyCount: int(r["replies"]) ?? 0,
            timeText: nil,
            isOP: (r["lz"] as? Bool) ?? ((int(r["is_lz"]) ?? 0) == 1),
            quoteUsername: str(quote["username"]) ?? str(quoteUser["username"]),
            quoteBlocks: parseHTML(str(quote["content"]) ?? "")
        )
    }

    // MARK: - HTML content parsing

    /// Splits Hupu post HTML into ordered text / image blocks.
    static func parseHTML(_ html: String) -> [ContentBlock] {
        guard !html.isEmpty else { return [] }
        var blocks: [ContentBlock] = []
        var rest = html
        let imgPattern = "<img[^>]*>"
        while let range = rest.range(of: imgPattern, options: .regularExpression) {
            let before = String(rest[..<range.lowerBound])
            appendText(before, to: &blocks)
            let tag = String(rest[range])
            if let src = attribute("data-origin", in: tag) ?? attribute("src", in: tag),
               let url = url(src) {
                blocks.append(.image(url))
            }
            rest = String(rest[range.upperBound...])
        }
        appendText(rest, to: &blocks)
        return blocks
    }

    private static func appendText(_ html: String, to blocks: inout [ContentBlock]) {
        var text = html
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: "\n\n")
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            blocks.append(.text(trimmed))
        }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\(name)\\s*=\\s*\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[range])
    }

    static func decodeEntities(_ text: String) -> String {
        var result = text
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"),
            ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")
        ]
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }

    // MARK: - Search

    func fetchHotWords() async throws -> [String] {
        let props = try await pageProps(URL(string: "https://m.hupu.com/search")!)
        let list = Self.array(Self.dict(props["hotInfo"])["list"])
        return list.compactMap { Self.str(Self.dict($0)["showName"]) ?? Self.str(Self.dict($0)["name"]) }
    }

    // MARK: - Matches: schedule

    func fetchSchedule(league: League) async throws -> [MatchDay] {
        var components = URLComponents(string: "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5")!
        components.queryItems = [
            URLQueryItem(name: "businessType", value: "common"),
            URLQueryItem(name: "businessId", value: league.rawValue),
            URLQueryItem(name: "datasource", value: "navigation")
        ]
        let root = try await getJSON(components.url!)
        let days = Self.array(Self.dict(root["result"])["dayGameData"])
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")

        let result: [MatchDay] = days.compactMap { rawDay in
            let day = Self.dict(rawDay)
            let title = Self.str(day["dateBlock"]) ?? ""
            let matches: [Match] = Self.array(day["matchData"]).compactMap { raw in
                let m = Self.dict(raw)
                guard let matchId = Self.str(m["matchId"]) else { return nil }
                let members = Self.array(Self.dict(m["againstInfo"])["memberInfos"])
                guard members.count >= 2 else { return nil }
                let home = Self.dict(members[0])
                let away = Self.dict(members[1])
                let status = Self.str(m["matchStatus"]) ?? ""
                var start: Date?
                if let ms = Self.double(m["matchStartTimeStamp"]) {
                    start = Date(timeIntervalSince1970: ms / 1000)
                } else if let dateText = Self.str(m["matchStartDate"]) {
                    start = formatter.date(from: dateText)
                }
                return Match(
                    id: matchId,
                    league: league,
                    homeName: Self.str(home["memberName"]) ?? "主队",
                    awayName: Self.str(away["memberName"]) ?? "客队",
                    homeLogo: Self.url(home["memberLogo"]),
                    awayLogo: Self.url(away["memberLogo"]),
                    homeScore: Self.str(home["memberBaseScore"]),
                    awayScore: Self.str(away["memberBaseScore"]),
                    statusText: Self.str(m["matchStatusDesc"]) ?? status,
                    isCompleted: status == "COMPLETED",
                    startDate: start,
                    introduction: Self.str(m["matchIntroduction"]),
                    scoreCountText: Self.str(m["scoreCountText"])
                )
            }
            guard !matches.isEmpty else { return nil }
            return MatchDay(id: title + "-" + (matches.first?.id ?? ""), title: title, matches: matches)
        }
        if result.isEmpty { throw AppError.empty("暂无赛程数据") }
        return result
    }

    // MARK: - Matches: player ratings

    func fetchRatings(match: Match) async throws -> [TeamRatings] {
        if match.league == .lol {
            return try await fetchLolRatings(match: match)
        }
        return try await fetchCommonRatings(match: match)
    }

    private func fetchLolRatings(match: Match) async throws -> [TeamRatings] {
        var components = URLComponents(string: "https://games.mobileapi.hupu.com/1/8.2.58/player/v1/lol/getAllPlayerScore")!
        components.queryItems = [URLQueryItem(name: "matchId", value: match.id)]
        let root = try await getJSON(components.url!)
        let data = Self.dict(root["data"])
        let info = Self.dict(data["matchInfo"])
        let entries = Self.array(data["teamScoreInfo"])
        let teams: [TeamRatings] = entries.enumerated().compactMap { index, raw in
            let entry = Self.dict(raw)
            let isHome = (entry["home"] as? Bool) ?? (index == 0)
            let side = isHome ? "home" : "away"
            let teamName = Self.str(info["team\(side)_name"])
                ?? (isHome ? match.homeName : match.awayName)
            let players: [PlayerRating] = Self.array(entry["playerInfo"]).compactMap { rawPlayer in
                let p = Self.dict(rawPlayer)
                guard let name = Self.str(p["playerName"]) else { return nil }
                let value = Self.double(p["playerScore"])
                let num = Self.int(p["playerScoreNum"])
                let location = Self.str(p["playerLocation"])
                var detailParts: [String] = []
                if let location { detailParts.append(location) }
                if let num { detailParts.append("\(num) 人评分") }
                return PlayerRating(
                    id: "\(match.id)-\(name)",
                    name: name,
                    scoreText: value.map { String(format: "%.1f", $0) } ?? "—",
                    scoreValue: value,
                    detailText: detailParts.isEmpty ? nil : detailParts.joined(separator: " · ")
                )
            }
            guard !players.isEmpty else { return nil }
            return TeamRatings(id: "\(match.id)-\(side)", teamName: teamName, players: players)
        }
        if teams.isEmpty { throw AppError.empty("这场比赛暂无评分数据") }
        return teams
    }

    /// Best-effort: this endpoint currently returns a null result in guest
    /// testing, but the response shape below is the documented one; parsing
    /// is tolerant so it lights up if/when data flows again.
    private func fetchCommonRatings(match: Match) async throws -> [TeamRatings] {
        var components = URLComponents(string: "https://match-api.hupu.com/1/8.2.58/matchallapi/queryMatchAllScoreInfo")!
        components.queryItems = [
            URLQueryItem(name: "businessType", value: "common_match"),
            URLQueryItem(name: "matchId", value: match.id)
        ]
        let root = try await getJSON(components.url!)
        guard let result = root["result"] as? [String: Any] else {
            throw AppError.empty("这场比赛暂无评分数据（接口未返回）")
        }
        let basics = Self.array(result["memberBasicInfos"])
        let scoreRows = Self.array(result["memberScoreInfos"])
        var teams: [TeamRatings] = []
        for index in 0..<max(basics.count, scoreRows.count, 2) {
            let basic = index < basics.count ? Self.dict(basics[index]) : [:]
            let fallbackName = index == 0 ? match.homeName : match.awayName
            var players: [PlayerRating] = []
            if index < scoreRows.count {
                collectPlayers(Self.dict(scoreRows[index]), matchId: match.id, into: &players)
            }
            if !players.isEmpty {
                teams.append(TeamRatings(
                    id: "\(match.id)-team\(index)",
                    teamName: Self.str(basic["memberName"]) ?? fallbackName,
                    players: players
                ))
            }
        }
        if teams.isEmpty { throw AppError.empty("这场比赛暂无评分数据") }
        return teams
    }

    private func collectPlayers(_ node: [String: Any], matchId: String, into players: inout [PlayerRating]) {
        if let name = Self.str(node["memberName"]) ?? Self.str(node["playerName"]),
           let score = Self.str(node["memberAllAvgScore"]) ?? Self.str(node["playerScore"]) {
            players.append(PlayerRating(
                id: "\(matchId)-\(name)-\(players.count)",
                name: name,
                scoreText: score,
                scoreValue: Double(score),
                detailText: Self.str(node["memberScoreCount"]).map { "\($0) 人评分" }
            ))
        }
        for key in ["children", "subNodes", "playerInfos", "members", "list"] {
            for child in Self.array(node[key]) {
                collectPlayers(Self.dict(child), matchId: matchId, into: &players)
            }
        }
    }
}
