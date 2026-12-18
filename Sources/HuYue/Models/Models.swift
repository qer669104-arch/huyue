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

enum ContentBlock: Identifiable, Hashable {
    case text(String)
    case image(URL)
    var id: String {
        switch self {
        case .text(let s): return "t:" + s
        case .image(let u): return "i:" + u.absoluteString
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
}

struct PlayerRating: Identifiable, Hashable {
    let id: String
    let name: String
    let scoreText: String
    let scoreValue: Double?
    let detailText: String?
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
