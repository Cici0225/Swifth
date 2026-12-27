import Foundation

// 微博/X 模块边界模型（批次4）：对照 Swift Modules/Weibo
// WeiboContentInterface.swift（852行）+ XContentInterface.swift（505行）
// DTO 逐行核对后收敛。Swift 6 Sendable 值类型（旧 DTO 为 final class
// + quoted 递归，改为 Box 递归）。发布字段不迁移：发微博/发评论/
// 转发评论/xPublish/makeComposeViewController 已砍；点赞、X 转发
// （repost 非发布新帖，旧仓保留）保留。账号顺序：微博第一、X 第四。
// X 不进聚合混排、未勾选零请求（协议层由 Provider 保证）。

public struct WeiboMediaSummary: Hashable, Sendable {
    public enum Kind: Sendable, Hashable { case image, video, livePhoto }
    public var kind: Kind = .image
    public var url: URL
    public var thumbnailURL: URL? = nil
    public var width: Int? = nil
    public var height: Int? = nil
    public var durationSeconds: Int? = nil
    public var isSensitive: Bool = false
    public init(url: URL) { self.url = url }
}

public final class WeiboPostBox: @unchecked Sendable, Hashable {
    public let post: WeiboPostSummary
    public init(_ post: WeiboPostSummary) { self.post = post }
    public static func == (l: WeiboPostBox, r: WeiboPostBox) -> Bool { l.post == r.post }
    public func hash(into h: inout Hasher) { h.combine(post.id) }
}

/// batch27：微博投票边界模型（选项+票数，缺失 nil）。
public struct WeiboPollSummary: Hashable, Sendable {
    public struct Option: Hashable, Sendable {
        public var text: String = ""
        public var votes: Int? = nil
        public init() {}
    }
    public var title: String? = nil
    public var options: [Option] = []
    public var totalVotes: Int? = nil
    public init() {}
}

public struct WeiboPostSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var owner: String = ""          // 账号宿主标识，写操作路由
    public var authorID: String = ""
    public var authorName: String = ""
    public var authorAvatarURL: URL? = nil
    public var authorVerified: Bool = false
    public var authorFollowing: Bool = false
    public var createdAt: Date? = nil
    public var text: String = ""
    public var sourceText: String? = nil
    public var region: String? = nil
    public var media: [WeiboMediaSummary] = []
    public var repostsCount: Int = 0
    public var commentsCount: Int = 0
    public var likesCount: Int = 0
    public var liked: Bool = false
    public var quoted: WeiboPostBox? = nil  // 转发原帖
    /// batch12 H12：detail 网络失败回退列表缓存时标注降级，
    /// UI 须明示「缓存内容」，不得冒充详情成功。
    public var cacheNote: String? = nil
    public var isAd: Bool = false
    public var isPinned: Bool = false
    public var poll: WeiboPollSummary? = nil
    /// batch28：疑似投票未解析形状（诊断用）。
    public var pollDiagShape: String? = nil
    public init() {}
}

public struct WeiboPage<Item: Sendable>: Sendable {
    public var items: [Item]
    public var nextCursor: String?
    public var hasMore: Bool
    public init(items: [Item], nextCursor: String? = nil, hasMore: Bool = false) {
        self.items = items; self.nextCursor = nextCursor; self.hasMore = hasMore
    }
}

public final class WeiboCommentBox: @unchecked Sendable, Hashable {
    public let comment: WeiboCommentSummary
    public init(_ c: WeiboCommentSummary) { comment = c }
    public static func == (l: WeiboCommentBox, r: WeiboCommentBox) -> Bool { l.comment == r.comment }
    public func hash(into h: inout Hasher) { h.combine(comment.id) }
}

public struct WeiboCommentSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var authorID: String = ""
    public var authorName: String = ""
    public var authorAvatarURL: URL? = nil
    public var createdAt: Date? = nil
    public var text: String = ""
    public var sourceText: String? = nil
    public var imageURLs: [URL] = []
    public var likesCount: Int = 0
    public var liked: Bool = false
    public var children: [WeiboCommentBox] = []
    public var childCount: Int = 0
    public init() {}
}

/// batch12 H9：与内部 NoticeKind 四路对齐。旧边界四类
/// （comments/mentions/likes/followers）与内部四路
/// （comments/mentionStatuses/mentionComments/likes）不对齐：
/// mentions 双路合并单 cursor 必重复/漏项，followers 无接口
/// 恒 unsupported 却展示 tab。现拆 @我的微博/@我的评论
/// 两类各自单 cursor 分页，followers 移除（无接口不展示）。
public enum WeiboNoticeKind: String, CaseIterable, Sendable, Hashable {
    case comments, mentionStatuses, mentionComments, likes
    public var label: String {
        switch self {
        case .comments: return "评论"
        case .mentionStatuses: return "@我的微博"
        case .mentionComments: return "@我的评论"
        case .likes: return "赞"
        }
    }
}

public struct WeiboNoticeSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var kind: WeiboNoticeKind = .comments
    public var actorID: String = ""
    public var actorName: String = ""
    public var actorAvatarURL: URL? = nil
    public var createdAt: Date? = nil
    public var summary: String = ""
    public var targetPost: WeiboPostBox? = nil
    public init() {}
}

public struct WeiboHotItem: Hashable, Sendable, Identifiable {
    public var word: String = ""
    public var query: String = ""
    public var rank: Int? = nil
    public var heat: Int64? = nil
    public var badge: String? = nil
    public var isPinned: Bool = false
    public var poll: WeiboPollSummary? = nil
    public var id: String { "\(isPinned ? "pin" : "\(rank ?? 0)"):\(query)" }
    public init() {}
}

public struct WeiboAuthorSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var name: String = ""
    public var avatarURL: URL? = nil
    public var verified: Bool = false
    public var description: String? = nil
    public var location: String? = nil
    public var verifiedReason: String? = nil
    public var coverURL: URL? = nil
    public var followersCount: Int? = nil
    public var followingCount: Int? = nil
    public var postsCount: Int? = nil
    public var following: Bool = false
    public init() {}
}

public struct WeiboAccountSummary: Hashable, Sendable {
    public var id: String? = nil
    public var name: String? = nil
    public var avatarURL: URL? = nil
    /// batch12 H17：未读总数进边界模型（旧 refreshUnread
    /// 结果无字段承载，调用也无可见效果）。key 为
    /// WeiboNoticeKind.rawValue。
    public var unreadTotal: Int = 0
    public var unreadCounts: [String: Int] = [:]
    public var isLoggedIn: Bool { id != nil }
    public init() {}
}

// MARK: - X（同模块，账号第四；敏感媒体逐条点显语义保留）

public final class XPostBox: @unchecked Sendable, Hashable {
    public let post: XPostSummary
    public init(_ post: XPostSummary) { self.post = post }
    public static func == (l: XPostBox, r: XPostBox) -> Bool { l.post == r.post }
    public func hash(into h: inout Hasher) { h.combine(post.id) }
}

/// batch47（反馈2）：X 长文 Article 边界模型。
/// blocks 为全文正文块（文字/图片），拿不到全文
/// 时为空，只带标题摘要封面与原文链接。
public struct XArticleBlockSummary: Hashable, Sendable {
    public var text: String? = nil
    public var imageURL: URL? = nil
    public var imageWidth: Int? = nil
    public var imageHeight: Int? = nil
    public init() {}
}

public struct XArticleSummary: Hashable, Sendable {
    public var articleID: String? = nil
    public var title: String? = nil
    public var summary: String? = nil
    public var coverURL: URL? = nil
    public var coverWidth: Int? = nil
    public var coverHeight: Int? = nil
    public var url: URL? = nil
    public var blocks: [XArticleBlockSummary] = []
    /// batch49（反馈1）：全文是否完整（plain_text
    /// 到达才完整，截断预览为 false）。
    public var fullTextComplete = false
    public init() {}
}

public struct XPostSummary: Hashable, Sendable, Identifiable {
    /// batch12 H14：id 为条目 id（转发外层 id，列表身份），
    /// originalID 为原帖 id（详情/点赞/转发打原帖）。
    /// 旧投影 id=originalID，同一原帖被多人转发时 id 碰撞、
    /// repostedByID 丢失。非转发条目两者相等。
    public var id: String = ""
    public var entryID: String = ""
    public var originalID: String = ""
    public var repostedByID: String? = nil
    public var owner: String = ""
    public var authorID: String = ""
    public var authorName: String = ""
    public var handle: String = ""
    public var authorAvatarURL: URL? = nil
    public var createdAt: Date? = nil
    public var text: String = ""
    public var media: [WeiboMediaSummary] = []
    public var repliesCount: Int = 0
    public var repostsCount: Int = 0
    public var likesCount: Int = 0
    public var liked: Bool = false
    public var reposted: Bool = false
    public var quoted: XPostBox? = nil
    public var repostedByName: String? = nil
    public var replyToID: String? = nil
    public var replyToHandles: [String] = []
    public var isSensitive: Bool = false
    public var isPinned: Bool = false
    /// batch33：entities 权威标签（含 #）。
    public var hashtags: [String] = []
    public var poll: WeiboPollSummary? = nil
    /// batch42（反馈9）：Space 卡 id/标题/状态。
    public var spaceID: String? = nil
    public var spaceTitle: String? = nil
    public var spaceState: String? = nil
    /// batch47（反馈2）：X 文章卡。
    public var article: XArticleSummary? = nil
    public init() {}
}

public struct XConversationSummary: Sendable {
    public var post: XPostSummary? = nil
    public var ancestors: [XPostSummary] = []
    public var replies: [XPostSummary] = []
    public var nextCursor: String? = nil
    public var hasMore: Bool = false
    public init() {}
}

public struct XAuthorSummary: Hashable, Sendable, Identifiable {
    public var id: String = ""
    public var name: String = ""
    public var handle: String = ""
    public var avatarURL: URL? = nil
    public var coverURL: URL? = nil
    public var description: String? = nil
    public var location: String? = nil
    public var followersCount: Int? = nil
    public var followingCount: Int? = nil
    public var postsCount: Int? = nil
    public var following: Bool = false
    public var followsMe: Bool = false
    public var verified: Bool = false
    public var isProtected: Bool = false
    public var isSelf: Bool = false
    public var isRequested: Bool = false
    public init() {}
}

public struct XAccountSummary: Hashable, Sendable {
    public var id: String? = nil
    public var name: String? = nil
    public var handle: String? = nil
    public var avatarURL: URL? = nil
    public var owner: String = ""
    public var isLoggedIn: Bool { id != nil }
    public init() {}
}

public enum WeiboError: Error, Sendable {
    case unsupported(String)
    case notLoggedIn
    case network(String)
    /// 微博要求先过安全验证（验证码）；关联值为验证页 URL
    /// 字符串（内部 WeiboCoreError.captchaRequired 的 URL 透传），
    /// UI 可据此给「去验证」入口，不再与网络错误混为一类。
    case captchaRequired(String?)
    /// 请求太频繁被限流（418/429/432）；关联值为可直接展示
    /// 的中文文案，UI 可给「稍后重试」而非误报网络失败。
    case rateLimited(String)
}

// run47 微博错误2：给 UI 一句人话。旧写法 WeiboError 不是
// LocalizedError，localizedDescription 只会给出无意义的系统串
// （WeiboModule.WeiboError error 2.），验证码/限流/API 拒绝/
// 真网络四类全被压成 network 且文案被吞。照知乎 ZhihuError
// （batch14）写法补 LocalizedError。
extension WeiboError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupported(let message):
            return message.isEmpty ? "微博暂不支持此操作" : message
        case .notLoggedIn:
            return "请先登录微博账号"
        case .network(let message):
            return message.isEmpty ? "网络连接失败，请检查网络" : message
        case .captchaRequired:
            return "微博要求完成安全验证，请完成验证后重试"
        case .rateLimited(let message):
            return message.isEmpty ? "请求太频繁，请稍后再试" : message
        }
    }
}

/// batch16-c 微博话题统计（阅读/讨论）：源自 statuses/search 的
/// topicHeads（Data 层 Topic 此前只在搜索结果里、未出模块）。
public struct WeiboTopicSummary: Hashable, Sendable {
    public var name: String = ""
    public var summary: String? = nil
    public var imageURL: URL? = nil
    public var reads: Int64? = nil
    public var mentions: Int64? = nil
    public init() {}
}
