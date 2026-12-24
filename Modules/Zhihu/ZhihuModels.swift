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

public struct ZhihuAuthorSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var name: String = ""
    public var headline: String? = nil
    public var avatarURL: URL? = nil
    public var profileKey: String? = nil  // url_token，匿名 nil
    public var badgeText: String? = nil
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
    public init() {}
}

public struct ZhihuBodyBlock: Hashable, Sendable {
    public enum Kind: Sendable { case text, image }
    public var kind: Kind
    public var text: String? = nil
    public var imageURL: URL? = nil
    public var imageWidth: Int? = nil
    public var imageHeight: Int? = nil
    public init(text: String) { kind = .text; self.text = text }
    public init(imageURL: URL, width: Int? = nil, height: Int? = nil) {
        kind = .image; self.imageURL = imageURL
        imageWidth = width; imageHeight = height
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
