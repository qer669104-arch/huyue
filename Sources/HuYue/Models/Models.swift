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

enum ContentBlock: Identifiable, Hashable {
    case text(String)
    case image(URL)
    case video(VideoInfo)
    var id: String {
        switch self {
        case .text(let s): return "t:" + s
        case .image(let u): return "i:" + u.absoluteString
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
}

struct ThreadDetail {
    let tid: Int
    let title: String
    let boardName: String?
    let authorName: String?
    let blocks: [ContentBlock]
    let lightReplies: [Reply]
    let replies: [Reply]
    let totalReplies: Int
    var url: URL { URL(string: "https://m.hupu.com/bbs/\(tid).html")! }
}

enum League: String, CaseIterable, Identifiable {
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

struct Match: Identifiable, Hashable {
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
