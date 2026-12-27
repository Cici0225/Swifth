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
    // batch43：RSS 为统一层第五来源（本地订阅，
    // 无账号）；社交四平台专属处用 socialCases，
    // 不把 RSS 混进账号/聚合/全局搜索。
    case rss = "RSS"
    static let socialCases: [UnifiedPlatform] =
        [.weibo, .tieba, .zhihu, .x]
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

enum RichTextSegment: Hashable, Sendable {
    case plain(String)
    case link(text: String, url: URL?)
    case mention(String)
    case topic(String)
    /// batch50：表情段带图片 URL 行内渲染；
    /// text 保留 [表情] 原文（plainText/复制/
    /// 翻译保护口径不变），url 缺失渲染回落文字。
    case emoticon(text: String, url: URL?)

    var text: String {
        switch self {
        case .plain(let t), .mention(let t), .topic(let t),
             .emoticon(let t, _): return t
        case .link(let t, _): return t
        }
    }
}

/// batch50：自定义 Codable 保旧快照解码——旧版
/// emoticon 只有一个 String 关联值（合成编码
/// {"emoticon":{"_0":"[滑稽]"}}），新版多 url；
/// 其余 case 形状不变同合成口径手写。
extension RichTextSegment: Codable {
    private enum CodingKeys: String, CodingKey {
        case plain, link, mention, topic, emoticon
    }
    private struct LinkPayload: Codable {
        var text: String
        var url: URL?
    }
    private struct EmoticonPayload: Codable {
        var text: String
        var url: URL?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try c.decodeIfPresent(
            [String: String].self, forKey: .plain) {
            self = .plain(value["_0"] ?? "")
        } else if let payload = try c.decodeIfPresent(
            LinkPayload.self, forKey: .link) {
            self = .link(text: payload.text, url: payload.url)
        } else if let value = try c.decodeIfPresent(
            [String: String].self, forKey: .mention) {
            self = .mention(value["_0"] ?? "")
        } else if let value = try c.decodeIfPresent(
            [String: String].self, forKey: .topic) {
            self = .topic(value["_0"] ?? "")
        } else if let payload = try? c.decode(
            EmoticonPayload.self, forKey: .emoticon) {
            self = .emoticon(text: payload.text, url: payload.url)
        } else if let value = try c.decodeIfPresent(
            [String: String].self, forKey: .emoticon) {
            self = .emoticon(text: value["_0"] ?? "", url: nil)
        } else {
            self = .plain("")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .plain(let t):
            try c.encode(["_0": t], forKey: .plain)
        case .link(let t, let url):
            try c.encode(LinkPayload(text: t, url: url),
                         forKey: .link)
        case .mention(let t):
            try c.encode(["_0": t], forKey: .mention)
        case .topic(let t):
            try c.encode(["_0": t], forKey: .topic)
        case .emoticon(let t, let url):
            try c.encode(EmoticonPayload(text: t, url: url),
                         forKey: .emoticon)
        }
    }
}

struct RichText: Hashable, Sendable, Codable {
    var segments: [RichTextSegment]
    var plainText: String { segments.map(\.text).joined() }
    /// batch35：正文话题段去重保序（卡片标签兜底/话题
    /// 全量映射共用，不再各处 compactMap 只取 first）。
    var topicTexts: [String] {
        var seen = Set<String>()
        return segments.compactMap { segment -> String? in
            guard case .topic(let text) = segment,
                  seen.insert(text.lowercased()).inserted
            else { return nil }
            return text
        }
    }
    var isEmpty: Bool { plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(segments: [RichTextSegment]) { self.segments = segments }
    init(plain text: String) { segments = text.isEmpty ? [] : [.plain(text)] }

    /// 轻量切分链接/@提及/#话题#；平台特有标记由适配器预处理。
    init(parsing text: String) {
        guard !text.isEmpty else { segments = []; return }
        // batch34（反馈2）：标签正则扩 Unicode 字母/数字
        // （日文假名/韩文/带音标拉丁此前全漏，X 标签
        // 正文里也不显蓝、正文兜底也抓不到）。
        // batch35（反馈2 根因）：raw string 里写 \\p 是
        // 双反斜杠，ICU 读成字面反斜杠+p，#tag 永远
        // 匹配不上（微博 #话题# 靠前一分支才正常）；
        // raw string 内须单反斜杠 \p{L}。
        let pattern = #"(https?://[^\s]+)|(@[^\s@#：:，。；;、]+)|(#[^#\s]+#)|(#[\p{L}\p{N}_]+)"#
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

/// batch27（真机反馈10）：统一投票卡数据（微博先行，
/// 其余平台有投票字段时同形状注入）。票数缺失 nil 隐藏，
/// 不编造；只展示不投票（写操作未定案不假装可投）。
struct UnifiedPoll: Hashable, Sendable, Codable {
    struct Option: Hashable, Sendable, Codable, Identifiable {
        var text: String
        var votes: Int? = nil
        var id: String { text }
    }
    var title: String? = nil
    var options: [Option] = []
    var totalVotes: Int? = nil
    var note: String? = nil
    var resolvedTotal: Int? {
        if let totalVotes, totalVotes > 0 { return totalVotes }
        let sum = options.compactMap(\.votes).reduce(0, +)
        return sum > 0 ? sum : nil
    }
}

/// batch47（反馈2）：X 长文 Article 卡数据。全文
/// 拿到时 blocks 为正文块（文字/图片混排，详情走
/// bodyBlocks 同口径）；拿不到全文时 blocks 为空，
/// 卡片/详情只显标题摘要+原文链接，不编造正文。
struct UnifiedArticleRef: Hashable, Sendable, Codable {
    var articleID: String? = nil
    var title: String? = nil
    var summary: String? = nil
    var coverURL: URL? = nil
    var coverWidth: Int? = nil
    var coverHeight: Int? = nil
    var url: URL? = nil
    var blocks: [UnifiedBodyBlock] = []
    /// batch49（反馈1）：全文完整度（可选保旧快照
    /// 解码）；false=只有截断预览，详情已补拉。
    var fullTextComplete: Bool? = nil
    var hasFullText: Bool {
        blocks.contains { $0.kind == .text
            && !($0.text ?? "").isEmpty }
    }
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
    // batch27（反馈10）：投票卡，nil 不占位。
    var poll: UnifiedPoll? = nil
    // batch42（反馈9）：X Space 卡（直播/录制回放），
    // nil 不占位；播放走 videoRef 解析回放流。
    var space: UnifiedSpaceRef? = nil
    // batch47（反馈2）：X 文章卡，nil 不占位。
    var article: UnifiedArticleRef? = nil
    var isSensitive: Bool { media.contains(where: \.isSensitive) }

    func freshPushCopy() -> UnifiedPost {
        var copy = self
        copy.pushID = UUID().uuidString
        return copy
    }

    /// batch20（反馈18 残影）：列表行 NavigationLink 值必须
    /// 跨重绘稳定。freshPushCopy 每帧新 UUID 会让链接值
    /// 逐帧变化、整列 diff 失效，快速滚动时卡片重叠残影。
    /// 行链接用 feedIdentity 作稳定 pushID（同帖同值，
    /// 详情仍可重复进入：push 后返回再点是新导航动作）。
    func stablePushCopy() -> UnifiedPost {
        var copy = self
        copy.pushID = feedIdentity
        return copy
    }
}

/// batch18（反馈9）：详情路由值。整卡 .top、评论键 .comments，
/// 详情首帧一次性滚到评论头。
struct UnifiedPostRoute: Hashable, Sendable, Identifiable {
    enum Anchor: Hashable, Sendable { case top, comments }
    var post: UnifiedPost
    var anchor: Anchor = .top
    /// batch41：路由状态 item 目的地身份（同帖评论键
    /// 与整卡锚点不同，身份须区分）。
    var id: String {
        "\(post.pushID ?? post.feedIdentity):\(anchor)"
    }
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

/// batch42（反馈9）：X Space 卡数据。videoRef 格式
/// "xspace|<owner>|<spaceID>"，统一层只透传，
/// X Provider 解析 AudioSpaceById+回放流。
struct UnifiedSpaceRef: Hashable, Sendable, Codable {
    var spaceID: String
    var title: String? = nil
    /// 服务端状态原文（Running/Ended 等），未知 nil。
    var state: String? = nil
    var videoRef: String
    var stateLabel: String {
        switch state?.lowercased() {
        case "running", "live": return "直播中"
        case "ended", "complete", "completed": return "录制回放"
        case "notstarted", "scheduled": return "未开始"
        default: return "Space 回放"
        }
    }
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
        case .tieba, .x, .rss:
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
