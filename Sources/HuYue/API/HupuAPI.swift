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
        return Self.insertingLeagueOfLegends(into: result)
    }

    /// The zone SSR payload has no 英雄联盟 category (verified
    /// 2026-12-18), but the official app has one, so it's built in
    /// here and merged into the rail after 影视娱乐 (official order).
    /// Every board below was verified guest-side on 2026-12-18:
    /// name/logo/heat count from https://m.hupu.com/zone/{topicId}
    /// SSR `zoneData` (all cateId 40; heat counts matched the
    /// official app screenshot), and each topicId confirmed to load
    /// threads via /api/v2/bbs/topicThreads. Heat counts are that
    /// day's snapshot; logos are stable CDN URLs. If the SSR ever
    /// starts returning the category itself, the built-in copy is
    /// skipped.
    private static func insertingLeagueOfLegends(
        into categories: [BoardCategory]
    ) -> [BoardCategory] {
        guard !categories.contains(where: { $0.name == "英雄联盟" }) else {
            return categories
        }
        // (topicId, name, logo, heat count snapshot 2026-12-18)
        let raw: [(Int, String, String, Int)] = [
            (85, "英雄联盟", "https://i1.hoopchina.com.cn/marketing-activity/25318-tby5pw.png", 654366),
            (817, "IG专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-r8sb5n.png", 22),
            (814, "BLG专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-d8d4is.png", 64),
            (828, "T1专区", "https://i5.hoopchina.com.cn/marketing-activity/25318-epwv6a.png", 188),
            (824, "TES专区", "https://i1.hoopchina.com.cn/marketing-activity/25318-rqkcpc.png", 24),
            (818, "JDG专区", "https://i1.hoopchina.com.cn/marketing-activity/25318-ffngce.png", 4),
            (812, "WBG专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-gqaopq.png", 9),
            (813, "AL专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-jmozfm.png", 7),
            (829, "GEN专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-qtmi3m.png", 2),
            (815, "LNG专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-77ayi3.png", 1),
            (811, "EDG专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-1r0ddb.png", 4),
            (823, "RNG专区", "https://i5.hoopchina.com.cn/marketing-activity/25318-k6w1rm.png", 12),
            (827, "WE专区", "https://i1.hoopchina.com.cn/marketing-activity/25318-8oqf1l.png", 5),
            (830, "DK专区", "https://i1.hoopchina.com.cn/marketing-activity/25318-or7snd.png", 2),
            (831, "KT专区", "https://i1.hoopchina.com.cn/marketing-activity/25318-snvjp6.png", 1),
            (816, "FPX专区", "https://i5.hoopchina.com.cn/marketing-activity/25318-4brons.png", 0),
            (821, "OMG专区", "https://i5.hoopchina.com.cn/marketing-activity/25318-veex66.png", 6),
            (820, "NIP专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-23w6qr.png", 0),
            (819, "LGD专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-ciwv3l.png", 1),
            (825, "TT专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-nke0qt.png", 2),
            (826, "UP专区", "https://i3.hoopchina.com.cn/marketing-activity/25318-uwyo8v.png", 3),
            (822, "LOL话题讨论", "https://i5.hoopchina.com.cn/newsPost/2651-2sra7mrc-upload-1777622941603-3.png", 135)
        ]
        let boards = raw.map { id, name, logo, count in
            Board(id: id, name: name, logoURL: URL(string: logo),
                  countText: count > 0 ? Self.heatText(count) : nil)
        }
        let lol = BoardCategory(id: "40-英雄联盟", name: "英雄联盟",
                                boards: boards)
        var merged = categories
        if let index = merged.firstIndex(where: { $0.name == "影视娱乐" }) {
            merged.insert(lol, at: index + 1)
        } else if let index = merged.firstIndex(where: { $0.name == "游戏" }) {
            merged.insert(lol, at: index)
        } else {
            merged.append(lol)
        }
        return merged
    }

    /// Heat count formatting matching the zone SSR strings
    /// ("65.4万" for large counts, plain integer for small ones).
    private static func heatText(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        return "\(count)"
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

    // MARK: - Forum: thread search

    struct SearchPage {
        let items: [SearchThreadItem]
        let hasNextPage: Bool
        let totalCount: Int
    }

    /// Global thread search, the same endpoint the mobile search page
    /// uses (`/api/v2/search2?keyword=&puid=0&type=posts&topicId=0
    /// &page=`), verified guest-accessible 2026-12-18. Note: the
    /// `topicId` parameter is IGNORED by the server (topicId=1 and
    /// topicId=0 returned byte-identical results), so board-scoped
    /// search filters by each result's `fid` (= board topicId)
    /// client-side while scanning pages.
    func searchThreads(keyword: String, page: Int) async throws -> SearchPage {
        var components = URLComponents(string: "https://m.hupu.com/api/v2/search2")!
        components.queryItems = [
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "puid", value: "0"),
            URLQueryItem(name: "type", value: "posts"),
            URLQueryItem(name: "topicId", value: "0"),
            URLQueryItem(name: "page", value: String(page))
        ]
        let root = try await getJSON(components.url!)
        let result = Self.dict(Self.dict(root["data"])["result"])
        let items: [SearchThreadItem] = Self.array(result["data"]).compactMap { raw in
            let t = Self.dict(raw)
            guard let tid = Self.int(t["id"]), let title = Self.str(t["title"]) else { return nil }
            return SearchThreadItem(
                id: tid,
                title: title,
                username: Self.str(t["username"]) ?? "虎扑JR",
                replies: Self.int(t["replies"]) ?? 0,
                recommendNum: Self.int(t["recNum"]) ?? 0,
                lights: Self.int(t["lights"]) ?? 0,
                forumName: Self.str(t["forum_name"]),
                fid: Self.int(t["fid"]),
                isVideo: (Self.int(t["isMovie"]) ?? 0) != 0 || (t["movie"] as? Bool) == true,
                summary: Self.plainText(Self.str(t["content"])),
                timeText: Self.relativeTimeText(epoch: Self.int(t["addtime"]))
            )
        }
        return SearchPage(
            items: items,
            hasNextPage: (Self.int(result["hasNextPage"]) ?? 0) != 0,
            totalCount: Self.int(result["count"]) ?? items.count
        )
    }

    /// Strips HTML tags (search summaries wrap the keyword in
    /// `<font color=...>`) and collapses whitespace.
    static func plainText(_ html: String?) -> String? {
        guard let html, !html.isEmpty else { return nil }
        let stripped = html.replacingOccurrences(
            of: "<[^>]+>", with: "", options: .regularExpression)
        let collapsed = stripped
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    static func relativeTimeText(epoch: Int?) -> String {
        guard let epoch, epoch > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时前" }
        if seconds < 86400 * 30 { return "\(Int(seconds / 86400))天前" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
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
        var blocks = Self.parseHTML(Self.str(desc["desc"]) ?? "")
        // Video threads carry the video outside the HTML desc (which is
        // often just "<p></p>" or a short caption): threadData.data
        // .video_info = {src (signed mp4), img (poster), duration,
        // width, height}. Verified guest-accessible 2026-12-18; the
        // stream needs no Referer/UA headers and supports range
        // requests, so AVPlayer plays it directly.
        if let video = Self.parseVideoInfo(threadData["video_info"]),
           !blocks.contains(.video(video)) {
            blocks.insert(.video(video), at: 0)
        }

        let repliesData = Self.dict(props["initialRepliesData"])
        let light = Self.array(repliesData["lightReplies"]).compactMap { Self.parseReply($0) }
        let initial = Self.array(repliesData["initialReplies"]).compactMap { Self.parseReply($0) }

        return ThreadDetail(
            tid: tid,
            title: title,
            boardName: Self.str(basic["topicName"]),
            authorName: Self.str(author["name"]),
            authorPuid: Self.str(author["puid"]),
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
            timeText: str(r["createDt"]) ?? str(r["create_time"]),
            isOP: (int(r["is_lz"]) ?? 0) == 1,
            quoteUsername: str(quote["username"]),
            quoteBlocks: parseHTML(str(quote["content"]) ?? ""),
            puid: str(user["puid"]),
            quotePuid: str(quote["puid"])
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
            timeText: str(user["createDt"]) ?? str(r["createDt"]),
            isOP: (r["lz"] as? Bool) ?? ((int(r["is_lz"]) ?? 0) == 1),
            quoteUsername: str(quote["username"]) ?? str(quoteUser["username"]),
            quoteBlocks: parseHTML(str(quote["content"]) ?? ""),
            puid: str(user["puid"]),
            quotePuid: str(quote["puid"]) ?? str(quoteUser["puid"])
        )
    }

    // MARK: - HTML content parsing

    /// Parses a `video_info` dictionary (threadData.data.video_info).
    static func parseVideoInfo(_ raw: Any?) -> VideoInfo? {
        let info = dict(raw)
        guard let src = str(info["src"]), let streamURL = url(src) else { return nil }
        return VideoInfo(
            url: streamURL,
            posterURL: url(info["img"]) ?? url(info["cover_url"]),
            durationSeconds: int(info["duration"]),
            width: int(info["width"]),
            height: int(info["height"])
        )
    }

    /// Splits Hupu post HTML into ordered text / image / video blocks.
    /// OP videos usually arrive via video_info (see fetchThread), but
    /// replies can embed <video> tags, so handle those here too — this
    /// covers replies and sub-replies through the same path.
    static func parseHTML(_ html: String) -> [ContentBlock] {
        guard !html.isEmpty else { return [] }
        var blocks: [ContentBlock] = []
        var rest = html
        let mediaPattern = "<img[^>]*>|<video[^>]*>(?:[\\s\\S]*?</video>)?"
        while let range = rest.range(of: mediaPattern, options: [.regularExpression, .caseInsensitive]) {
            let before = String(rest[..<range.lowerBound])
            appendText(before, to: &blocks)
            let tag = String(rest[range])
            if tag.lowercased().hasPrefix("<video") {
                let src = attribute("src", in: tag)
                    ?? attribute("data-src", in: tag)
                    ?? sourceAttribute(in: tag)
                if let src, let streamURL = url(src) {
                    blocks.append(.video(VideoInfo(
                        url: streamURL,
                        posterURL: attribute("poster", in: tag).flatMap { url($0) },
                        durationSeconds: nil,
                        width: attribute("width", in: tag).flatMap { Int($0) },
                        height: attribute("height", in: tag).flatMap { Int($0) }
                    )))
                }
            } else if let src = attribute("data-origin", in: tag) ?? attribute("src", in: tag),
                      let url = url(src) {
                // Dimensions from attrs when present; ContentImage
                // falls back to the _w_N_h_N_ embedded in CDN URLs.
                blocks.append(.image(ContentImage(
                    url: url,
                    width: attribute("width", in: tag).flatMap { Int($0) },
                    height: attribute("height", in: tag).flatMap { Int($0) }
                )))
            }
            rest = String(rest[range.upperBound...])
        }
        appendText(rest, to: &blocks)
        return blocks
    }

    /// src of a nested <source> element inside a <video>…</video> chunk.
    private static func sourceAttribute(in tag: String) -> String? {
        guard let range = tag.range(of: "<source[^>]*>",
                                    options: [.regularExpression, .caseInsensitive]) else { return nil }
        return attribute("src", in: String(tag[range]))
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
                    scoreCountText: Self.str(m["scoreCountText"]),
                    scoreBizType: Self.str(Self.dict(m["scoreItemKey"])["outBizType"]),
                    scoreBizNo: Self.str(Self.dict(m["scoreItemKey"])["outBizNo"]),
                    homeTeamId: Self.str(home["memberId"]),
                    awayTeamId: Self.str(away["memberId"])
                )
            }
            guard !matches.isEmpty else { return nil }
            return MatchDay(id: title + "-" + (matches.first?.id ?? ""), title: title, matches: matches)
        }
        if result.isEmpty { throw AppError.empty("暂无赛程数据") }
        return result
    }

    // MARK: - Matches: player ratings & comments (score tree)

    /// Verified guest-accessible 2026-12-18 against a finished NBA match
    /// 开拓者 108:100 步行者， basketball_match/9291: the official H5
    /// score page (bbs-genericscore) talks to
    /// games.mobileapi.hupu.com/1/8.0.99/bplcommentapi. The match node
    /// itself cannot be commented on; each player/coach/referee child
    /// node carries scoreAvg, scorePersonCount, commentCount and its own
    /// comment list. Cookie header is attached by get() when signed in.
    private static let scoreAPIBase =
        "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi"

    private func scoreAPI(_ path: String, _ query: [URLQueryItem]) async throws -> [String: Any] {
        var components = URLComponents(string: Self.scoreAPIBase + path)!
        components.queryItems = query
        let root = try await getJSON(components.url!)
        guard Self.int(root["code"]) == 1 else {
            throw AppError.network(Self.str(root["msg"]) ?? "评分接口返回异常")
        }
        return root
    }

    private struct ScoreNode {
        let bizType: String
        let bizNo: String
        let name: String
        let scoreAvg: Double?
        let scoreCount: Int
        let commentCount: Int
        let avatarURL: URL?
        let detailText: String?
        let teamId: String?
        let type: String?
        let hotComment: String?
    }

    private func fetchScoreChildren(bizType: String, bizNo: String) async throws -> [ScoreNode] {
        var nodes: [ScoreNode] = []
        var page = 1
        var total = Int.max
        while nodes.count < total && page <= 3 {
            let root = try await scoreAPI("/bpl/score_tree/getCurAndSubNodeByBizKey", [
                URLQueryItem(name: "relation", value: "CHILD"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: "50"),
                URLQueryItem(name: "outBizType", value: bizType),
                URLQueryItem(name: "outBizNo", value: bizNo)
            ])
            let pageResult = Self.dict(Self.dict(root["data"])["pageResult"])
            total = Self.int(pageResult["totalCount"]) ?? 0
            let rows = Self.array(pageResult["data"])
            if rows.isEmpty { break }
            nodes.append(contentsOf: rows.compactMap { Self.parseScoreNode($0) })
            page += 1
        }
        return nodes
    }

    private static func parseScoreNode(_ raw: Any) -> ScoreNode? {
        let node = dict(dict(raw)["node"])
        guard let bizType = str(node["bizType"]),
              let bizNo = str(node["bizId"]),
              let name = str(node["name"]) else { return nil }
        let info = dict(node["infoJson"])
        func infoFirst(_ key: String) -> String? {
            if let list = info[key] as? [Any] { return str(list.first) }
            return str(info[key])
        }
        let desc = infoFirst("desc")
        let count = int(node["scorePersonCount"]) ?? 0
        var detailParts: [String] = []
        if let desc, !desc.isEmpty { detailParts.append(desc) }
        if count > 0 { detailParts.append("\(count.formatted()) 人评分") }
        let hot = array(node["hotCommentModels"]).first
            .map { str(dict($0)["commentContent"]) } ?? nil
        return ScoreNode(
            bizType: bizType,
            bizNo: bizNo,
            name: name,
            scoreAvg: double(node["scoreAvg"]),
            scoreCount: count,
            commentCount: int(node["commentCount"]) ?? 0,
            avatarURL: url(array(node["image"]).first),
            detailText: detailParts.isEmpty ? nil : detailParts.joined(separator: " · "),
            teamId: infoFirst("teamId"),
            type: infoFirst("type"),
            hotComment: hot
        )
    }

    private func rating(from node: ScoreNode, matchId: String) -> PlayerRating {
        PlayerRating(
            id: "\(matchId)-\(node.bizType)-\(node.bizNo)",
            name: node.name,
            scoreText: node.scoreAvg.map { String(format: "%.1f", $0) } ?? "—",
            scoreValue: node.scoreAvg,
            detailText: node.detailText,
            bizType: node.bizType,
            bizNo: node.bizNo,
            avatarURL: node.avatarURL,
            commentCount: node.commentCount,
            hotComment: node.hotComment
        )
    }

    func fetchRatings(match: Match) async throws -> [TeamRatings] {
        if let bizType = match.scoreBizType, let bizNo = match.scoreBizNo {
            let teams = try await fetchScoreTreeRatings(match: match, bizType: bizType, bizNo: bizNo)
            if !teams.isEmpty { return teams }
        }
        if match.league == .lol {
            return try await fetchLolRatings(match: match)
        }
        throw AppError.empty("这场比赛暂无评分数据")
    }

    private func fetchScoreTreeRatings(match: Match, bizType: String, bizNo: String) async throws -> [TeamRatings] {
        let children = try await fetchScoreChildren(bizType: bizType, bizNo: bizNo)
        guard !children.isEmpty else { return [] }

        // Esports brackets nest one level deeper (match -> map/BO -> players):
        // children with no scores at all are containers, drill into each.
        if children.allSatisfy({ $0.scoreCount == 0 }) && children.count <= 8 {
            var sections: [TeamRatings] = []
            for container in children {
                let players = try await fetchScoreChildren(bizType: container.bizType, bizNo: container.bizNo)
                let rated = players.filter { $0.scoreCount > 0 || $0.commentCount > 0 }
                if !rated.isEmpty {
                    sections.append(TeamRatings(
                        id: "\(match.id)-\(container.bizType)-\(container.bizNo)",
                        teamName: container.name,
                        players: rated.map { rating(from: $0, matchId: match.id) }
                    ))
                }
            }
            return sections
        }

        let home = children.filter { $0.teamId != nil && $0.teamId == match.homeTeamId }
        let away = children.filter { $0.teamId != nil && $0.teamId == match.awayTeamId }
        let rest = children.filter { node in
            node.teamId == nil || (node.teamId != match.homeTeamId && node.teamId != match.awayTeamId)
        }
        var teams: [TeamRatings] = []
        if !home.isEmpty {
            teams.append(TeamRatings(id: "\(match.id)-home", teamName: match.homeName,
                                     players: home.map { rating(from: $0, matchId: match.id) }))
        }
        if !away.isEmpty {
            teams.append(TeamRatings(id: "\(match.id)-away", teamName: match.awayName,
                                     players: away.map { rating(from: $0, matchId: match.id) }))
        }
        if home.isEmpty && away.isEmpty {
            // Unknown team mapping: keep server order in one section.
            let rated = children.filter { $0.scoreCount > 0 || $0.commentCount > 0 }
            if !rated.isEmpty {
                teams.append(TeamRatings(id: "\(match.id)-all", teamName: "全部评分",
                                         players: rated.map { rating(from: $0, matchId: match.id) }))
            }
        } else if !rest.isEmpty {
            teams.append(TeamRatings(id: "\(match.id)-staff", teamName: "教练与裁判",
                                     players: rest.map { rating(from: $0, matchId: match.id) }))
        }
        return teams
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

    // MARK: - Matches: comments

    struct MatchCommentPage {
        let comments: [MatchComment]
        let cursor: Int64?
        let hasMore: Bool
        let total: Int
    }

    /// Latest comments under one score node. Cursor is the publishTime
    /// (ms) returned by the previous page; nil starts from now.
    func fetchMatchComments(bizType: String, bizNo: String, cursor: Int64?) async throws -> MatchCommentPage {
        let publishTime = cursor ?? Int64(Date().timeIntervalSince1970 * 1000)
        let root = try await scoreAPI("/bpl/comment/list/primarySingleRow", [
            URLQueryItem(name: "publishTime", value: String(publishTime)),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "outBizNo", value: bizNo),
            URLQueryItem(name: "outBizType", value: bizType),
            URLQueryItem(name: "clientCode", value: ""),
            URLQueryItem(name: "cid", value: "")
        ])
        return Self.parseCommentPage(root)
    }

    /// Hottest （亮了） comments under one score node (top 5, no paging).
    func fetchHotMatchComments(bizType: String, bizNo: String) async throws -> [MatchComment] {
        let root = try await scoreAPI("/bpl/comment/list/primarySingleRow/hottest", [
            URLQueryItem(name: "outBizType", value: bizType),
            URLQueryItem(name: "outBizNo", value: bizNo),
            URLQueryItem(name: "clientCode", value: ""),
            URLQueryItem(name: "cid", value: "")
        ])
        return Self.array(root["data"]).compactMap { Self.parseMatchComment($0) }
    }

    /// Replies to one comment （楼中楼）, latest first, cursor-paged.
    func fetchSubMatchComments(bizType: String, bizNo: String,
                               parentCommentId: String, cursor: Int64?) async throws -> MatchCommentPage {
        let publishTime = cursor ?? Int64(Date().timeIntervalSince1970 * 1000)
        let root = try await scoreAPI("/bpl/comment/list/primarySingleRow/subCommentList", [
            URLQueryItem(name: "publishTime", value: String(publishTime)),
            URLQueryItem(name: "outBizNo", value: bizNo),
            URLQueryItem(name: "outBizType", value: bizType),
            URLQueryItem(name: "queryType", value: "latest"),
            URLQueryItem(name: "parentCommentId", value: parentCommentId),
            URLQueryItem(name: "pageSize", value: "20"),
            URLQueryItem(name: "clientCode", value: ""),
            URLQueryItem(name: "cid", value: "")
        ])
        return Self.parseCommentPage(root)
    }

    private static func parseCommentPage(_ root: [String: Any]) -> MatchCommentPage {
        let data = dict(root["data"])
        let comments = array(data["comments"]).compactMap { parseMatchComment($0) }
        let cursorValue = (dict(data["cursor"])["publishTime"] as? NSNumber)?.int64Value
        return MatchCommentPage(
            comments: comments,
            cursor: cursorValue,
            hasMore: (data["hasMore"] as? Bool) ?? false,
            total: int(data["commentCount"]) ?? comments.count
        )
    }

    static func parseMatchComment(_ raw: Any) -> MatchComment? {
        let c = dict(raw)
        guard let id = str(c["commentId"]) else { return nil }
        let images: [URL] = array(c["commentContentImages"]).compactMap { item in
            let entry = dict(item)
            guard str(entry["commentContentType"]) == "IMAGE" else { return nil }
            return url(entry["commentContent"])
        }
        let parentId = str(c["parentCommentId"])
        let hasParent = parentId != nil && parentId != "0"
        return MatchComment(
            id: id,
            username: str(c["commentUserName"]) ?? "虎扑JR",
            avatarURL: url(c["commentUserHeadImg"]),
            content: decodeEntities(str(c["commentContent"]) ?? ""),
            imageURLs: images,
            lightCount: int(c["lightCount"]) ?? 0,
            subCommentCount: int(c["subCommentCount"]) ?? 0,
            score: int(c["score"]) ?? 0,
            dateText: str(c["commentDate"]),
            ipLocation: str(c["ipLocation"]),
            parentUsername: hasParent ? str(c["parentCommentUserName"]) : nil,
            parentContent: hasParent ? str(c["parentCommentContent"]).map { decodeEntities($0) } : nil,
            puid: str(c["commentUserId"]),
            parentPuid: hasParent ? str(c["parentCommentUserId"]) : nil
        )
    }

    // MARK: - User profile

    /// Verified guest-accessible 2026-12-18: GET m.hupu.com/user/{puid}
    /// SSR pageProps carries userInfoData (nickname, header, level,
    /// follow/be_follow/be_light counts, location_str, reg_time_str,
    /// bbs_msg_count = thread count, bbs_post_count = reply count),
    /// threadList (recent threads) and replyList (latest 20 replies).
    /// No pagination endpoint exists on the mobile web page (page
    /// params are ignored; "more" pushes to the official app), so the
    /// profile shows exactly what SSR returns and says so in the UI
    /// when counts exceed the returned lists.
    func fetchUserProfile(puid: String) async throws -> UserProfile {
        let props = try await pageProps(URL(string: "https://m.hupu.com/user/\(puid)")!)
        let info = Self.dict(props["userInfoData"])
        guard let nickname = Self.str(info["nickname"]) else {
            throw AppError.empty("没有获取到用户信息")
        }

        let threads: [UserThreadItem] = Self.array(props["threadList"]).compactMap { raw in
            let t = Self.dict(raw)
            guard let tid = Self.int(t["tid"]),
                  let title = Self.str(t["title"]) else { return nil }
            return UserThreadItem(
                id: tid,
                title: title,
                boardName: Self.str(t["topic_name"]),
                summary: Self.str(t["summary"]),
                replies: Self.int(t["replies"]) ?? 0,
                lights: Self.int(t["lights"]) ?? 0,
                recommendNum: Self.int(t["recommend_num"]) ?? 0,
                timeText: Self.epochText(t["create_time"]),
                isVideo: Self.str(t["type"]) == "video"
            )
        }

        let replies: [UserReplyItem] = Self.array(props["replyList"]).compactMap { raw in
            let r = Self.dict(raw)
            guard let pid = Self.str(r["pid"]),
                  let tid = Self.int(r["tid"]) else { return nil }
            let quote = Self.dict(r["quoteInfo"])
            let quoteContent = Self.str(quote["content"])
            return UserReplyItem(
                id: pid,
                tid: tid,
                threadTitle: Self.str(r["title"]) ?? "帖子详情",
                content: Self.decodeEntities(Self.str(r["content"]) ?? ""),
                lightCount: Self.int(r["lightCount"]) ?? 0,
                replyCount: Self.int(r["replyReplyNum"]) ?? 0,
                timeText: Self.str(r["formatTime"]),
                quoteUsername: Self.str(quote["username"]),
                quoteContent: quoteContent.map {
                    Self.plainText($0)
                },
                quotePuid: Self.str(quote["puid"])
            )
        }

        return UserProfile(
            puid: Self.str(info["puid"]) ?? puid,
            nickname: nickname,
            avatarURL: Self.url(info["header"]),
            headerBackURL: Self.url(info["header_back"]),
            levelText: Self.str(info["bbsUserLevelDesc"]),
            levelColorHex: Self.str(info["bbsUserLevelColor"]),
            followCount: Self.int(info["follow_count"]) ?? 0,
            followerCount: Self.int(info["be_follow_count"]) ?? 0,
            lightCount: Self.int(info["be_light_count"]) ?? 0,
            reputation: Self.int(Self.dict(info["reputation"])["value"]),
            locationText: Self.str(info["location_str"]) ?? Self.str(info["location"]),
            regTimeText: Self.str(info["reg_time_str"]),
            threadCount: Self.int(info["bbs_msg_count"]) ?? threads.count,
            replyCount: Self.int(info["bbs_post_count"]) ?? replies.count,
            threads: threads,
            replies: replies
        )
    }

    /// Epoch seconds -> "2026-12-18" style date text (empty if absent).
    static func epochText(_ value: Any?) -> String {
        guard let seconds = double(value), seconds > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    /// Strips HTML tags for quote previews.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(
            of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
