import Foundation

// 知乎模块边界模型（批次3）：对照 Swift Modules/Zhihu
// ZhihuShell.swift DTO + Models/Models.swift + AccountStore 逐行核对后
// 收敛。Swift 6 Sendable；发布字段不迁移（写回答/发想法/发评论已砍，
// 评论只读+点赞）。账号顺序：统一层账号区微博/贴吧/知乎/X，知乎第三。

public enum ZhihuFeedSurface: String, Sendable, CaseIterable {
    case home, following, discover, hot
}

public struct ZhihuPage<Item: Sendable>: Sendable {
    public var items: [Item]
    public var nextCursor: String?
    public var hasMore: Bool
    public init(items: [Item], nextCursor: String? = nil, hasMore: Bool = false) {
        self.items = items; self.nextCursor = nextCursor; self.hasMore = hasMore
    }
}

/// batch32：我关注的问题（members/{token}/following-questions）。
public struct ZhihuFollowedQuestion: Identifiable, Hashable, Sendable {
    public var id: String = ""
    public var title: String = ""
    public var answerCount: Int = 0
    public var followerCount: Int = 0
    public init() {}
}

public struct ZhihuAuthorSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var name: String = ""
    public var headline: String? = nil
    public var avatarURL: URL? = nil
    public var profileKey: String? = nil  // url_token，匿名 nil
    public var badgeText: String? = nil
    public init() {}
}

/// batch37：作者主页资料（Core people 此前未暴露）。
public struct ZhihuAuthorProfile: Hashable, Sendable {
    public var author = ZhihuAuthorSummary()
    public var bio: String = ""
    public var followingCount: Int = 0
    public var followerCount: Int = 0
    public var postsCount: Int = 0
    public var isFollowing: Bool = false
    public init() {}
}

public struct ZhihuItemSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""            // "answer:123" 形态
    public var kindLabel: String = ""
    public var title: String = ""
    public var excerpt: String = ""
    public var author = ZhihuAuthorSummary()
    public var createdAt: Date? = nil
    public var imageURLs: [URL] = []
    public var voteupCount: Int = 0
    public var commentCount: Int = 0
    public var answerCount: Int = 0
    public var followerCount: Int = 0
    public var actionText: String? = nil
    public var metricText: String? = nil  // 热榜热度
    public var topics: [String] = []      // 仅问题详情真话题
    // batch14 独有功能：回答所属问题（连续阅读/关注问题）、
    // zvideo 的视频标识（播放解析），feed 阶段即带出，
    // 统一详情不必再猜。
    public var questionID: String? = nil
    public var videoID: String? = nil
    public init() {}
}

public struct ZhihuBodyBlock: Hashable, Sendable {
    public enum Kind: Sendable { case text, image, video }
    public var kind: Kind
    public var text: String? = nil
    public var imageURL: URL? = nil
    public var imageWidth: Int? = nil
    public var imageHeight: Int? = nil
    // batch14：正文视频块。play_info 需要 videoID + 所属内容
    // id/类型（旧 VideoPlayback 同口径）；directVideoURL 为
    // 正文直接给出的 mp4 地址时用，不再走 play_info。
    public var videoID: String? = nil
    public var contentID: String? = nil
    public var contentType: String? = nil
    public var directVideoURL: URL? = nil
    public init(text: String) { kind = .text; self.text = text }
    public init(imageURL: URL, width: Int? = nil, height: Int? = nil) {
        kind = .image; self.imageURL = imageURL
        imageWidth = width; imageHeight = height
    }
    public init(videoID: String, contentID: String, contentType: String,
                coverURL: URL? = nil) {
        kind = .video; self.videoID = videoID
        self.contentID = contentID; self.contentType = contentType
        imageURL = coverURL
    }
    public init(directVideoURL: URL, coverURL: URL? = nil) {
        kind = .video; self.directVideoURL = directVideoURL
        imageURL = coverURL
    }
}

public struct ZhihuDetailSummary: Sendable {
    public var summary = ZhihuItemSummary()
    public var bodyText: String = ""
    public var blocks: [ZhihuBodyBlock] = []
    public var voteState: Int = 0         // 1赞同/-1反对/0未表态
    public var isLoggedIn: Bool = false
    public var isFavorited: Bool = false
    public var favoriteCount: Int = 0
    public var questionID: String? = nil
    public var related: [ZhihuItemSummary] = []
    // batch14：问题关注态（仅问题详情有值，nil=未知，不假装
    // 未关注）；relatedNextCursor 供连续阅读续拉回答列表。
    public var isFollowingQuestion: Bool? = nil
    public var relatedNextCursor: String? = nil
    public init() {}
}

/// batch14 本机阅读历史一条（旧 HistoryView「本机」页；
/// 写入早已在 detail 落地，本批补读/删/清空出口）。
public struct ZhihuLocalHistoryEntry: Hashable, Sendable, Identifiable {
    public var id: String          // "answer:123" 形态
    public var kindLabel: String
    public var title: String
    public var excerpt: String
    public var authorName: String?
    public var avatarURL: URL?
    public var readAt: Date
    public init(id: String, kindLabel: String, title: String,
                excerpt: String, authorName: String?,
                avatarURL: URL?, readAt: Date) {
        self.id = id; self.kindLabel = kindLabel; self.title = title
        self.excerpt = excerpt; self.authorName = authorName
        self.avatarURL = avatarURL; self.readAt = readAt
    }
}

/// batch14 知乎在线浏览历史一条（旧 OnlineHistoryEntry；
/// 账号功能，未登录抛 notLoggedIn）。contentToken/contentType
/// 为删除接口的配对键，原样透传不拼 id。
public struct ZhihuOnlineHistoryEntry: Hashable, Sendable, Identifiable {
    public var contentToken: String
    public var contentType: String
    public var title: String
    public var summary: String
    public var authorName: String?
    public var detailText: String
    public var webURL: URL?
    public var readAt: Date?
    public var id: String { "\(contentType):\(contentToken)" }
    public init(contentToken: String, contentType: String, title: String,
                summary: String, authorName: String?, detailText: String,
                webURL: URL?, readAt: Date?) {
        self.contentToken = contentToken; self.contentType = contentType
        self.title = title; self.summary = summary
        self.authorName = authorName; self.detailText = detailText
        self.webURL = webURL; self.readAt = readAt
    }
}

/// batch14 收藏夹浏览（旧 PeopleViews CollectionsView 的
/// CollectionInfo；与收藏切换用的 ZhihuFavoriteFolder 不同，
/// 那个带 isFavorited，这个是夹本身的元信息）。
public struct ZhihuCollectionInfo: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var description: String
    public var itemCount: Int
    public var followerCount: Int
    public var isPublic: Bool
    public init(id: String, title: String, description: String,
                itemCount: Int, followerCount: Int, isPublic: Bool) {
        self.id = id; self.title = title; self.description = description
        self.itemCount = itemCount; self.followerCount = followerCount
        self.isPublic = isPublic
    }
}

/// batch14 屏蔽名单快照（旧 AccountViews BlocklistView；
/// 数据在 ZhihuAppSettings 本机存储，过滤早已生效，
/// 本批补编辑出口）。
public struct ZhihuBlockedUserSummary: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct ZhihuBlocklist: Hashable, Sendable {
    public var keywords: [String] = []
    public var users: [ZhihuBlockedUserSummary] = []
    public init() {}
}

public struct ZhihuCommentSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var author = ZhihuAuthorSummary()
    public var text: String = ""
    public var imageURL: URL? = nil
    public var likeCount: Int = 0
    public var liked: Bool = false
    public var createdAt: Date? = nil
    public var replyToName: String? = nil
    public var authorTag: String? = nil
    public var children: [ZhihuCommentSummary] = []
    public var childCount: Int = 0
    public init() {}
}

public struct ZhihuAccountSummary: Hashable, Sendable {
    public var id: String? = nil
    public var name: String? = nil
    public var headline: String? = nil
    public var avatarURL: URL? = nil
    public var profileKey: String? = nil
    public var isLoggedIn: Bool { id != nil }
    public init() {}
}

public struct ZhihuFavoriteFolder: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var isPublic: Bool
    public var itemCount: Int
    public var isFavorited: Bool
    public init(id: String, title: String, isPublic: Bool,
                itemCount: Int, isFavorited: Bool) {
        self.id = id; self.title = title; self.isPublic = isPublic
        self.itemCount = itemCount; self.isFavorited = isFavorited
    }
}

public enum ZhihuError: Error, Sendable {
    case unsupported(String)
    case notLoggedIn
    case network(String)
    case verificationRequired(URL?)
}

// batch14：给 UI 一句人话。旧写法 ZhihuError 不是
// LocalizedError，localizedDescription 只会给出无意义的
// 系统串，账号功能失败时用户看不懂（假失败感）。
extension ZhihuError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupported(let message): return message
        case .notLoggedIn: return "请先登录知乎账号"
        case .network(let message): return message
        case .verificationRequired: return "知乎要求完成人机验证，请完成验证后重试"
        }
    }
}
