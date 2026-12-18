import Foundation

struct BoardCategory: Identifiable, Hashable {
    let id: String
    let name: String
    let boards: [Board]
}

struct Board: Identifiable, Hashable {
    let id: Int          // topicId
    let name: String
    let logoURL: URL?
    let countText: String?
}

struct ThreadSummary: Identifiable, Hashable {
    let id: Int          // tid
    let title: String
    let username: String
    let replies: Int
    let recommendNum: Int
    let timeText: String
    let isVideo: Bool
    let isVote: Bool
    var url: URL { URL(string: "https://m.hupu.com/bbs/\(id).html")! }
}

/// A playable video embedded in post content. `url` is a signed mp4
/// stream (auth_key expires after a few hours, but it is re-fetched
/// fresh every time the thread page loads).
struct VideoInfo: Hashable {
    let url: URL
    let posterURL: URL?
    let durationSeconds: Int?
    let width: Int?
    let height: Int?
}

/// An image inside post content, with original pixel dimensions when
/// known. Hupu CDN URLs embed them (`..._w_1440_h_2643_.jpg`,
/// stickers `..._o_w_160_h_160_...`), which lets us size stickers
/// small and reserve aspect-ratio space before the image loads.
struct ContentImage: Hashable {
    let url: URL
    let width: Int?
    let height: Int?

    init(url: URL, width: Int? = nil, height: Int? = nil) {
        self.url = url
        if let width, let height, width > 0, height > 0 {
            self.width = width
            self.height = height
        } else if let dims = Self.dimensions(in: url) {
            self.width = dims.0
            self.height = dims.1
        } else {
            self.width = nil
            self.height = nil
        }
    }

    var aspectRatio: CGFloat? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return CGFloat(width) / CGFloat(height)
    }

    /// Meme stickers / emoticons: small originals (official stickers
    /// are ~100–300px) or editor-asset paths. Displayed small and
    /// left-aligned instead of full card width.
    var isSticker: Bool {
        if url.path.contains("/editor/") { return true }
        guard let width, let height else { return false }
        return max(width, height) <= 360
    }

    private static func dimensions(in url: URL) -> (Int, Int)? {
        let s = url.absoluteString
        guard let range = s.range(of: "_w_[0-9]+_h_[0-9]+",
                                  options: .regularExpression) else { return nil }
        let parts = s[range].split(separator: "_").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }
}

/// User-selectable in-content image size （我的 → 阅读 → 图片大小）.
/// App background style （我的 → 外观 → 背景风格）.
enum BackgroundStyleOption: String, CaseIterable, Identifiable {
    case ambient, pure, deep
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ambient: return "氛围渐变"
        case .pure: return "纯净"
        case .deep: return "深邃"
        }
    }
}

enum ImageSizeOption: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: return "小"
        case .medium: return "适中"
        case .large: return "大"
        }
    }
    /// Max display width for stickers/emoticons.
    var stickerWidth: CGFloat {
        switch self {
        case .small: return 90
        case .medium: return 120
        case .large: return 150
        }
    }
    /// Max display height for regular content images (taller = cropped
    /// with a 长图 badge, tap for full image).
    var imageHeightCap: CGFloat {
        switch self {
        case .small: return 320
        case .medium: return 420
        case .large: return 560
        }
    }
    /// Max height for inline video poster/player.
    var videoHeightCap: CGFloat {
        switch self {
        case .small: return 420
        case .medium: return 520
        case .large: return 640
        }
    }
}

enum ContentBlock: Identifiable, Hashable {
    case text(String)
    case image(ContentImage)
    case video(VideoInfo)
    var id: String {
        switch self {
        case .text(let s): return "t:" + s
        case .image(let i): return "i:" + i.url.absoluteString
        case .video(let v): return "v:" + v.url.absoluteString
        }
    }
}

struct Reply: Identifiable, Hashable {
    let id: String       // pid
    let username: String
    let avatarURL: URL?
    let blocks: [ContentBlock]
    let lightCount: Int
    let replyCount: Int
    let timeText: String?
    let isOP: Bool
    let quoteUsername: String?
    let quoteBlocks: [ContentBlock]
    /// Author puid for profile navigation (user.puid in SSR/API JSON).
    var puid: String? = nil
    var quotePuid: String? = nil
}

struct ThreadDetail {
    let tid: Int
    let title: String
    let boardName: String?
    let authorName: String?
    var authorPuid: String? = nil
    let blocks: [ContentBlock]
    let lightReplies: [Reply]
    let replies: [Reply]
    let totalReplies: Int
    var url: URL { URL(string: "https://m.hupu.com/bbs/\(tid).html")! }
}

enum League: String, CaseIterable, Identifiable, Codable {
    case nba = "nba"
    case cba = "cba"
    case epl = "epl"
    case lol = "lol"
    case valorant = "val"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nba: return "NBA"
        case .cba: return "CBA"
        case .epl: return "英超"
        case .lol: return "英雄联盟"
        case .valorant: return "无畏契约"
        }
    }
    var isEsports: Bool { self == .lol || self == .valorant }
}

struct MatchDay: Identifiable, Hashable {
    let id: String       // dateBlock
    let title: String
    let matches: [Match]
}

struct Match: Identifiable, Hashable, Codable {
    let id: String       // matchId
    let league: League
    let homeName: String
    let awayName: String
    let homeLogo: URL?
    let awayLogo: URL?
    let homeScore: String?
    let awayScore: String?
    let statusText: String
    let isCompleted: Bool
    let startDate: Date?
    let introduction: String?
    let scoreCountText: String?
    /// Score-tree key from the schedule payload (`scoreItemKey`), e.g.
    /// basketball_match / 9291. Ratings and comments hang off this node.
    let scoreBizType: String?
    let scoreBizNo: String?
    let homeTeamId: String?
    let awayTeamId: String?
}

struct PlayerRating: Identifiable, Hashable {
    let id: String
    let name: String
    let scoreText: String
    let scoreValue: Double?
    let detailText: String?
    /// Score-tree node key for this player; comments live under it.
    var bizType: String? = nil
    var bizNo: String? = nil
    var avatarURL: URL? = nil
    var commentCount: Int = 0
    var hotComment: String? = nil
}

/// One comment under a score-tree node (player / coach / referee).
struct MatchComment: Identifiable, Hashable {
    let id: String            // commentId
    let username: String
    let avatarURL: URL?
    let content: String
    let imageURLs: [URL]
    let lightCount: Int
    let subCommentCount: Int
    /// The score this commenter gave the player (0 = none).
    let score: Int
    let dateText: String?
    let ipLocation: String?
    let parentUsername: String?
    let parentContent: String?
    /// commentUserId, which is the author's puid (verified: profile
    /// page for that id shows the same nickname).
    var puid: String? = nil
    var parentPuid: String? = nil
}

// MARK: - User profile

/// Minimal identity needed to push a profile page.
struct UserRef: Identifiable, Hashable {
    let puid: String
    let nickname: String
    var avatarURL: URL? = nil
    var id: String { puid }
    var url: URL { URL(string: "https://m.hupu.com/user/\(puid)")! }
}

struct UserProfile {
    let puid: String
    let nickname: String
    let avatarURL: URL?
    let headerBackURL: URL?
    let levelText: String?        // bbsUserLevelDesc, e.g. Lv.4
    let levelColorHex: String?    // bbsUserLevelColor
    let followCount: Int          // 关注
    let followerCount: Int        // 粉丝
    let lightCount: Int           // 获赞 be_light_count
    let reputation: Int?          // 声望
    let locationText: String?
    let regTimeText: String?      // 加入虎扑 N 天
    let threadCount: Int          // bbs_msg_count
    let replyCount: Int           // bbs_post_count
    let threads: [UserThreadItem]
    let replies: [UserReplyItem]
    var url: URL { URL(string: "https://m.hupu.com/user/\(puid)")! }
}

struct UserThreadItem: Identifiable, Hashable {
    let id: Int                   // tid
    let title: String
    let boardName: String?
    let summary: String?
    let replies: Int
    let lights: Int
    let recommendNum: Int
    let timeText: String
    let isVideo: Bool
}

struct UserReplyItem: Identifiable, Hashable {
    let id: String                // pid
    let tid: Int
    let threadTitle: String
    let content: String
    let lightCount: Int
    let replyCount: Int
    let timeText: String?
    let quoteUsername: String?
    let quoteContent: String?
    var quotePuid: String? = nil
}

/// One result from the global thread search
/// (`/api/v2/search2?type=posts`). `fid` is the board topicId
/// (verified: 恋爱区 fid 6 = topicId 6, 篮球资讯 502 = 502), which
/// is how board-scoped search filters these results.
struct SearchThreadItem: Identifiable, Hashable {
    let id: Int                   // tid
    let title: String
    let username: String
    let replies: Int
    let recommendNum: Int
    let lights: Int
    let forumName: String?
    let fid: Int?
    let isVideo: Bool
    let summary: String?
    let timeText: String
}

struct TeamRatings: Identifiable, Hashable {
    let id: String
    let teamName: String
    let players: [PlayerRating]
}

enum AppError: LocalizedError {
    case network(String)
    case parse(String)
    case empty(String)
    var errorDescription: String? {
        switch self {
        case .network(let s), .parse(let s), .empty(let s): return s
        }
    }
}
