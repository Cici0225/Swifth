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
    var id: String { url.absoluteString }
    var aspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return Double(width) / Double(height)
    }
    var displayURL: URL { thumbnailURL ?? url }
}

struct UnifiedBodyBlock: Hashable, Sendable, Codable {
    enum Kind: String, Hashable, Sendable, Codable { case text, image }
    var kind: Kind
    var text: String? = nil
    var media: UnifiedMedia? = nil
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
}

struct UnifiedSourceRef: Hashable, Sendable, Codable {
    var name: String
    var rawID: String? = nil
    var avatarURL: URL? = nil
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
    var isSensitive: Bool { media.contains(where: \.isSensitive) }

    func freshPushCopy() -> UnifiedPost {
        var copy = self
        copy.pushID = UUID().uuidString
        return copy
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
}

/// 账号宿主快照（账号类唯一落点的数据侧；登录态各平台独立存储）。
struct UnifiedAccount: Identifiable, Hashable, Sendable {
    let platform: UnifiedPlatform
    var author: UnifiedAuthor? = nil
    var isLoggedIn: Bool { author != nil }
    var id: String { platform.rawValue }
}
