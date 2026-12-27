import Foundation

// 贴吧模块公开模型（批次2核心链路）。
// 对照 Swift/Modules/Tieba/TiebaEntry.swift 的 TiebaAggregateItem /
// TiebaForumSummary / TiebaAccountSummary 等 DTO 与 TiebaPure Domain
// Models（ThreadSummary/Post/ContentBlock/Forum/Account）逐行核对后
// 收敛为模块边界类型：App 统一层只经 TiebaProvider 映射，不直认
// TiebaPure 内部类型。发布相关字段（草稿/投稿）全部砍掉。

/// batch32：贴吧官方热议话题（/hottopic/browse/topicList，
/// 旧 Swift TiebaEntry.hotTopics 同端点，匿名可达）。
public struct TiebaHotTopic: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var name: String
    public var discussNum: Int
    public init(id: Int64, name: String, discussNum: Int = 0) {
        self.id = id; self.name = name; self.discussNum = discussNum
    }
}

public struct TiebaForumSummary: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    public var name: String
    public var avatarURL: URL?
    public var memberCount: Int?
    public var threadCount: Int?
    public var levelName: String
    public var isSigned: Bool

    public init(id: Int64, name: String, avatarURL: URL? = nil,
                memberCount: Int? = nil, threadCount: Int? = nil,
                levelName: String = "", isSigned: Bool = false) {
        self.id = id; self.name = name; self.avatarURL = avatarURL
        self.memberCount = memberCount; self.threadCount = threadCount
        self.levelName = levelName; self.isSigned = isSigned
    }
}

public struct TiebaAuthorSummary: Hashable, Sendable, Codable {
    public var id: Int64
    public var name: String
    public var portrait: String?
    public var avatarURL: URL?
    public var isVerified: Bool

    public init(id: Int64, name: String, portrait: String? = nil,
                avatarURL: URL? = nil, isVerified: Bool = false) {
        self.id = id; self.name = name; self.portrait = portrait
        self.avatarURL = avatarURL; self.isVerified = isVerified
    }
}

/// batch37：作者主页资料（Core userProfile 此前未暴露）。
public struct TiebaAuthorProfile: Hashable, Sendable {
    public var author: TiebaAuthorSummary
    public var intro: String
    public var followingCount: Int
    public var followerCount: Int
    public var threadCount: Int
    public var isFollowed: Bool
    public init(author: TiebaAuthorSummary, intro: String = "",
                followingCount: Int = 0, followerCount: Int = 0,
                threadCount: Int = 0, isFollowed: Bool = false) {
        self.author = author; self.intro = intro
        self.followingCount = followingCount
        self.followerCount = followerCount
        self.threadCount = threadCount; self.isFollowed = isFollowed
    }
}

public enum TiebaContentBlock: Hashable, Sendable, Codable {
    case text(String)
    case image(url: URL, thumbnailURL: URL?, width: Int?, height: Int?)
    case video(url: URL, coverURL: URL?, durationSeconds: Int?)
    case emoticon(String)
    case link(text: String, url: URL?)
}

/// batch35（反馈3 比例错乱）：帖内图片带真宽高+缩略图。
/// 此前摘要只有 imageURLs，统一层媒体无尺寸，单图网格
/// 与详情顶部图一律按 4:3 锁框 fill 裁切，宽图/竖图
/// 进吧/进帖都被放大裁边。内部 ContentBlock 本有宽高，
/// 映射层此前丢弃。
public struct TiebaThreadImage: Hashable, Sendable, Codable {
    public var url: URL
    public var thumbnailURL: URL?
    public var width: Int?
    public var height: Int?
    public init(url: URL, thumbnailURL: URL? = nil,
                width: Int? = nil, height: Int? = nil) {
        self.url = url; self.thumbnailURL = thumbnailURL
        self.width = width; self.height = height
    }
}

public struct TiebaThreadSummary: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    /// 主楼 post id（batch12，E-03）：点赞/收藏写操作必需，
    /// 映射层从内部 ThreadSummary.firstPostID（UInt64?）转换，溢出置 nil。
    public var firstPostID: Int64?
    public var forumID: Int64?
    public var forumName: String?
    public var forumAvatarURL: URL? = nil
    public var forumMemberCount: Int? = nil
    public var forumThreadCount: Int? = nil
    public var title: String?
    public var excerpt: String
    public var author: TiebaAuthorSummary
    public var createdAt: Date?
    public var replyCount: Int?
    public var viewCount: Int?
    public var likeCount: Int?
    public var isLiked: Bool
    public var isCollected: Bool
    public var imageURLs: [URL]
    /// batch35：带尺寸图片（与 imageURLs 同序同源）。
    public var images: [TiebaThreadImage] = []
    public var isPinned: Bool
    public var isFeatured: Bool

    public init(id: Int64, firstPostID: Int64? = nil,
                forumID: Int64? = nil, forumName: String? = nil,
                forumAvatarURL: URL? = nil,
                forumMemberCount: Int? = nil,
                forumThreadCount: Int? = nil,
                title: String? = nil, excerpt: String = "",
                author: TiebaAuthorSummary, createdAt: Date? = nil,
                replyCount: Int? = nil, viewCount: Int? = nil,
                likeCount: Int? = nil, isLiked: Bool = false,
                isCollected: Bool = false, imageURLs: [URL] = [],
                images: [TiebaThreadImage] = [],
                isPinned: Bool = false, isFeatured: Bool = false) {
        self.id = id; self.firstPostID = firstPostID
        self.forumID = forumID; self.forumName = forumName
        self.forumAvatarURL = forumAvatarURL
        self.forumMemberCount = forumMemberCount
        self.forumThreadCount = forumThreadCount
        self.title = title; self.excerpt = excerpt; self.author = author
        self.createdAt = createdAt; self.replyCount = replyCount
        self.viewCount = viewCount; self.likeCount = likeCount
        self.isLiked = isLiked; self.isCollected = isCollected
        self.imageURLs = imageURLs; self.images = images
        self.isPinned = isPinned
        self.isFeatured = isFeatured
    }
}

public struct TiebaPost: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    public var threadID: Int64
    public var floor: Int?
    public var author: TiebaAuthorSummary
    public var blocks: [TiebaContentBlock]
    public var createdAt: Date?
    public var likeCount: Int?
    public var isLiked: Bool
    public var subposts: [TiebaPost]
    public var subpostCount: Int = 0

    public init(id: Int64, threadID: Int64, floor: Int? = nil,
                author: TiebaAuthorSummary, blocks: [TiebaContentBlock] = [],
                createdAt: Date? = nil, likeCount: Int? = nil,
                isLiked: Bool = false, subposts: [TiebaPost] = []) {
        self.id = id; self.threadID = threadID; self.floor = floor
        self.author = author; self.blocks = blocks; self.createdAt = createdAt
        self.likeCount = likeCount; self.isLiked = isLiked; self.subposts = subposts
    }

    public var plainText: String {
        blocks.compactMap { block -> String? in
            switch block {
            case .text(let text): return text
            case .link(let text, _): return text
            case .emoticon(let name): return name
            case .image, .video: return nil
            }
        }.joined()
    }
}

public struct TiebaThreadDetail: Sendable, Codable {
    public var summary: TiebaThreadSummary
    public var firstPost: TiebaPost?
    public init(summary: TiebaThreadSummary, firstPost: TiebaPost? = nil) {
        self.summary = summary; self.firstPost = firstPost
    }
}

public struct TiebaPage<Item: Sendable>: Sendable {
    public var items: [Item]
    public var nextCursor: String?
    public var hasMore: Bool
    public init(items: [Item] = [], nextCursor: String? = nil, hasMore: Bool = false) {
        self.items = items; self.nextCursor = nextCursor; self.hasMore = hasMore
    }
}

public struct TiebaAccountSummary: Hashable, Sendable, Codable {
    public var id: Int64?
    public var name: String?
    public var portrait: String?
    public var avatarURL: URL?
    public var detail: String?
    public var isLoggedIn: Bool { name != nil || id != nil }

    public init(id: Int64? = nil, name: String? = nil, portrait: String? = nil,
                avatarURL: URL? = nil, detail: String? = nil) {
        self.id = id; self.name = name; self.portrait = portrait
        self.avatarURL = avatarURL; self.detail = detail
    }
}

public enum TiebaError: Error, Sendable, Equatable {
    case notLoggedIn
    case sessionExpired
    case network(String)
    case unsupported(String)
    case invalidCursor
}

// 给 UI 一句人话，照知乎 ZhihuError（batch14）写法：无
// LocalizedError 时 localizedDescription 只会给出无意义的
// 系统串（TiebaModule.TiebaError error N.）。原扩展在
// TiebaLiveMapping.swift 末尾，run47 核实未找到、险些重复
// 添加，现收回模型文件与枚举同处，只保留这一份 conformance。
extension TiebaError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notLoggedIn:
            return "请先登录贴吧账号"
        case .sessionExpired:
            return "贴吧登录已失效，请重新登录"
        case .network(let message):
            return message.isEmpty ? "贴吧请求失败，请稍后重试" : message
        case .unsupported(let message):
            return message.isEmpty ? "贴吧暂不支持此操作" : message
        case .invalidCursor:
            return "分页参数无效，请刷新后重试"
        }
    }
}

/// 页码 cursor 编解码：旧 aggregatePage 用页码字符串，
/// followingForumsPage 用 v1:批:偏移:pn；统一在此解析，禁止各页自拼。
public enum TiebaCursor {
    public static func page(from cursor: String?) -> Int {
        guard let cursor, let page = Int(cursor), page > 0 else { return 1 }
        return page
    }
    public static func nextPageCursor(current: Int, hasMore: Bool) -> String? {
        hasMore ? String(current + 1) : nil
    }
}

/// 图片 URL 规范化（对照 TiebaURL 职责）：http 升 https、去空白；
/// 具体尺寸参数规则待 Core 文件逐行核对后补，台账登记。
public enum TiebaImageURL {
    public static func normalized(_ raw: String?) -> URL? {
        guard var raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        if raw.hasPrefix("//") { raw = "https:" + raw }
        if raw.hasPrefix("http://") { raw = "https://" + raw.dropFirst(7) }
        return URL(string: raw)
    }
}
