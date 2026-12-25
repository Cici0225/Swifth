import Foundation

// 统一内容模型（批次1）：对照 Swift/App/UnifiedModel.swift 逐行核对后重写。
// 零平台依赖：UI 只认这里的类型；平台数据经 UnifiedAdapters 的
// PlatformContentProvider 协议转成 UnifiedPost（批次2-4 接入）。
// 发布功能已砍掉：模型不含发帖/草稿字段。

enum UnifiedPlatform: String, CaseIterable, Hashable, Sendable, Codable {
    case weibo = "微博"
    case tieba = "贴吧"
    case zhihu = "知乎"
    case x = "X"
}

enum FeedMode: String, CaseIterable, Hashable, Sendable {
    case recommend
    case following
    var label: String { self == .recommend ? "推荐" : "关注" }
}

struct UnifiedPostID: Hashable, Sendable, Codable {
    let platform: UnifiedPlatform
    let rawID: String
    var key: String { "\(platform.rawValue):\(rawID)" }
}

enum RichTextSegment: Hashable, Sendable, Codable {
    case plain(String)
    case link(text: String, url: URL?)
    case mention(String)
    case topic(String)
    case emoticon(String)

    var text: String {
        switch self {
        case .plain(let t), .mention(let t), .topic(let t), .emoticon(let t): return t
        case .link(let t, _): return t
        }
    }
}

struct RichText: Hashable, Sendable, Codable {
    var segments: [RichTextSegment]
    var plainText: String { segments.map(\.text).joined() }
    var isEmpty: Bool { plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(segments: [RichTextSegment]) { self.segments = segments }
    init(plain text: String) { segments = text.isEmpty ? [] : [.plain(text)] }

    /// 轻量切分链接/@提及/#话题#；平台特有标记由适配器预处理。
    init(parsing text: String) {
        guard !text.isEmpty else { segments = []; return }
        let pattern = #"(https?://[^\s]+)|(@[^\s@#：:，。；;、]+)|(#[^#\s]+#)|(#[A-Za-z0-9_\u4e00-\u9fff]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            segments = [.plain(text)]; return
        }
        var result: [RichTextSegment] = []
        var cursor = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            if cursor < range.lowerBound {
                result.append(.plain(String(text[cursor..<range.lowerBound])))
            }
            let token = String(text[range])
            if token.hasPrefix("http") {
                result.append(.link(text: token, url: URL(string: token)))
            } else if token.hasPrefix("@") {
                result.append(.mention(token))
            } else {
                result.append(.topic(token))
            }
            cursor = range.upperBound
        }
        if cursor < text.endIndex { result.append(.plain(String(text[cursor...]))) }
        segments = result.isEmpty ? [.plain(text)] : result
    }
}

struct UnifiedAuthor: Hashable, Sendable, Codable {
    var id: String = ""
    var name: String = ""
    var handle: String? = nil
    var avatarURL: URL? = nil
    var isVerified: Bool = false
    var badgeText: String? = nil
    /// 贴吧 portrait（关注/取关标识），其余平台 nil。
    var portrait: String? = nil
}

struct UnifiedMedia: Hashable, Sendable, Identifiable, Codable {
    enum Kind: String, Hashable, Sendable, Codable { case image, video, livePhoto }
    var kind: Kind = .image
    var url: URL
    var thumbnailURL: URL? = nil
    var width: Int? = nil
    var height: Int? = nil
    var isSensitive: Bool = false
    var durationSeconds: Int? = nil
    // batch16-b（反馈8 视频）：播放解析键，格式同
    // UnifiedBodyBlock.videoRef（"direct|<mp4/m3u8 URL>" 或
    // "zhihu|<videoID>|<contentID>|<contentType>"）。
    // kind=.video 时 url 语义不一（微博/X 为 mp4 直链、
    // 知乎为封面图），统一层只认 videoRef 播放，url/thumbnail
    // 只作封面；videoRef=nil 表示无可播地址，UI 如实报错
    // 不拿封面冒充视频。旧 Codable 数据缺字段解码为 nil。
    var videoRef: String? = nil
    var id: String { url.absoluteString }
    var aspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return Double(width) / Double(height)
    }
    var displayURL: URL { thumbnailURL ?? url }
}

struct UnifiedBodyBlock: Hashable, Sendable, Codable {
    // batch14：video 正文块（知乎独有先行，media 为封面，
    // videoRef 为平台播放解析键，格式由 Provider 定义：
    // "zhihu|<videoID>|<contentID>|<contentType>" 或
    // "direct|<mp4 URL>"；统一层只透传不解析平台语义）。
    enum Kind: String, Hashable, Sendable, Codable { case text, image, video }
    var kind: Kind
    var text: String? = nil
    var media: UnifiedMedia? = nil
    var videoRef: String? = nil
}

struct UnifiedCounts: Hashable, Sendable, Codable {
    var comments: Int? = nil
    var reposts: Int? = nil
    var likes: Int? = nil
    var upvotes: Int? = nil
    var views: Int? = nil
    var answers: Int? = nil
    var followers: Int? = nil
    var favorites: Int? = nil
}

struct UnifiedViewerState: Hashable, Sendable, Codable {
    var isLiked: Bool = false
    var isReposted: Bool = false
    var vote: Int = 0
    var isFollowingAuthor: Bool = false
    var isCollected: Bool = false
    // batch14：问题关注态（知乎；nil=未知，不假装未关注）。
    var isFollowingQuestion: Bool? = nil
}

/// batch16-b（反馈7 热评）：卡片下方热评第一条。
/// 数据无则 nil、卡片不占位，禁止编造。batch17：feed
/// summary 无热评字段，改由 UnifiedFeedModel 有界预取评论
/// 首屏选条（pick）+ 进程内缓存；详情回填同口径。
struct UnifiedHotComment: Hashable, Sendable, Codable {
    var authorName: String
    var text: String
    var likeCount: Int? = nil
}

struct UnifiedSourceRef: Hashable, Sendable, Codable {
    var name: String
    var rawID: String? = nil
    var avatarURL: URL? = nil
}

/// batch16-c 详情正文下话题卡数据：四平台同一形状，
/// 统计缺失一律 nil 隐藏、绝不填 0；无主题帖 topics 为空不占位。
/// 微博 name=话题名 reads/discussions 后补接线；X name=#标签
/// subtitle=其余标签（只显不可点）；知乎 name=问题标题
/// answers/followers；贴吧 name=吧名 rawID=forumID（进吧），
/// members/posts 暂无帖内数据、nil 隐藏。
struct UnifiedTopicRef: Hashable, Sendable, Codable, Identifiable {
    var name: String
    var rawID: String? = nil
    var subtitle: String? = nil
    var avatarURL: URL? = nil
    var reads: Int64? = nil
    var discussions: Int64? = nil
    var answers: Int? = nil
    var followers: Int? = nil
    var members: Int? = nil
    var posts: Int? = nil
    var id: String { rawID ?? name }
}

struct UnifiedRepostContext: Hashable, Sendable, Codable {
    var author: UnifiedAuthor
    var text: RichText? = nil
    var createdAt: Date? = nil
}

final class UnifiedPostBox: @unchecked Sendable, Hashable, Codable {
    let post: UnifiedPost
    init(_ post: UnifiedPost) { self.post = post }
    static func == (lhs: UnifiedPostBox, rhs: UnifiedPostBox) -> Bool { lhs.post == rhs.post }
    func hash(into hasher: inout Hasher) { hasher.combine(post.id) }
    convenience init(from decoder: Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(UnifiedPost.self))
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(post)
    }
}

struct UnifiedPost: Identifiable, Hashable, Sendable, Codable {
    let id: UnifiedPostID
    var routeOwner: String = ""
    var author: UnifiedAuthor
    var createdAt: Date? = nil
    var title: String? = nil
    var body: RichText
    var media: [UnifiedMedia] = []
    var bodyBlocks: [UnifiedBodyBlock]? = nil
    var quoted: UnifiedPostBox? = nil
    var repostContext: UnifiedRepostContext? = nil
    var counts = UnifiedCounts()
    var viewerState = UnifiedViewerState()
    var source: UnifiedSourceRef? = nil
    var kindLabel: String? = nil
    var actionText: String? = nil
    var seq: Int = 0
    var pushID: String? = nil
    // batch14：知乎回答所属问题（连续阅读/关注问题）与
    // 独立视频播放解析键（同 UnifiedBodyBlock.videoRef 格式）。
    var questionID: String? = nil
    var videoRef: String? = nil
    // batch16-b（反馈7）：热评第一条，nil 不占位。
    var hotComment: UnifiedHotComment? = nil
    // batch16-c：详情顶栏下行杂项（时间后拼设备/IP/地区/来源，
    // 无则 nil 只显时间）与话题卡（空=不显示不占位）。
    var metaText: String? = nil
    var topics: [UnifiedTopicRef] = []
    var isSensitive: Bool { media.contains(where: \.isSensitive) }

    func freshPushCopy() -> UnifiedPost {
        var copy = self
        copy.pushID = UUID().uuidString
        return copy
    }
}

/// batch18（反馈9）：详情路由值。整卡 .top、评论键 .comments，
/// 详情首帧一次性滚到评论头。
struct UnifiedPostRoute: Hashable, Sendable {
    enum Anchor: Hashable, Sendable { case top, comments }
    var post: UnifiedPost
    var anchor: Anchor = .top
}

/// batch18（反馈14）：统一评论排序档位。平台接口不能区分的
/// 档位由 Provider 如实映射/合并，不在 UI 假装。
enum UnifiedCommentSort: String, CaseIterable, Hashable, Sendable {
    case `default` = "默认"
    case latest = "最新"
    case hot = "热门"
}

extension UnifiedPost {
    /// batch18（反馈18）：ForEach 身份含 routeOwner，与去重键一致，
    /// 同帖不同 owner 不撞身份。
    var feedIdentity: String { "\(id.key)|\(routeOwner)" }
}

struct UnifiedComment: Identifiable, Hashable, Sendable, Codable {
    let id: String
    var author: UnifiedAuthor
    var body: RichText
    var createdAt: Date? = nil
    var counts = UnifiedCounts()
    var viewerState = UnifiedViewerState()
    var replies: [UnifiedComment] = []
    var floorLabel: String? = nil
    // batch16-c：回复对象名（知乎 replyToName 等，有则显
    // 「回复 @x」）；回复数走 counts.comments，缺失隐藏。
    var replyToName: String? = nil
}

extension UnifiedHotComment {
    /// 由已加载的热评第一条构造（详情评论 hot 排序第一条）；
    /// 空文本/空用户名返回 nil，不编造。
    init?(comment: UnifiedComment) {
        let text = comment.body.plainText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = comment.author.name
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !name.isEmpty else { return nil }
        self.init(authorName: name, text: text,
                  likeCount: comment.counts.likes)
    }

    /// batch17 选条：微博/知乎 commentsPage 本身热排取首条
    /// 可渲染者；贴吧楼层升序、X 回复串序无服务端热排，
    /// 取首屏页内赞最高一条近似（并列取靠前），不冒充全帖热评。
    static func pick(from comments: [UnifiedComment],
                     platform: UnifiedPlatform) -> UnifiedHotComment? {
        let renderable = comments.compactMap { UnifiedHotComment(comment: $0) }
        switch platform {
        case .weibo, .zhihu: return renderable.first
        case .tieba, .x:
            return renderable.max { ($0.likeCount ?? 0) < ($1.likeCount ?? 0) }
        }
    }
}

/// 账号宿主快照（账号类唯一落点的数据侧；登录态各平台独立存储）。
struct UnifiedAccount: Identifiable, Hashable, Sendable {
    let platform: UnifiedPlatform
    var author: UnifiedAuthor? = nil
    var isLoggedIn: Bool { author != nil }
    var id: String { platform.rawValue }
}
