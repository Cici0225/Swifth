import Foundation

// 平台内容接口（批次1协议先行）：对照 Swift/App/UnifiedAdapters.swift，
// 旧适配器直接依赖四平台模块类型；新仓改为协议注入，批次2贴吧、
// 批次3知乎、批次4微博/X 各自实现 PlatformContentProvider 并注册。
// 无发布接口（发布功能已砍掉）。

struct FeedPage: Sendable {
    var posts: [UnifiedPost] = []
    var nextCursor: String? = nil
    var degradedNote: String? = nil
}

/// batch16-b（反馈5）：评论分页页。旧协议 comments 只回数组、
/// 丢弃各 Core page 的 nextCursor，详情页无法分页；新入口
/// commentsPage 带回游标，hasMore 以 nextCursor 非空为准。
struct CommentsPage: Sendable {
    var comments: [UnifiedComment] = []
    var nextCursor: String? = nil
}

protocol PlatformContentProvider: Sendable {
    var platform: UnifiedPlatform { get }
    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage
    func detail(postID: UnifiedPostID) async throws -> UnifiedPost
    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment]
    func search(query: String) async throws -> FeedPage
    func account() async -> UnifiedAccount
    // 写操作仅用户点击触发；无接口平台抛 UnifiedError.unsupported，如实占位。
    func setLiked(postID: UnifiedPostID, liked: Bool) async throws
    func setCollected(postID: UnifiedPostID, collected: Bool) async throws
    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws

    // batch12 H8：带来源帖 routeOwner/authorID 的重载。
    // 统一详情页持有 UnifiedPost，必须把 post.routeOwner 与
    // post.author.id 透传进来；旧协议只有 postID，Provider
    // 只能硬编码空串，多账号写操作落错账号。默认实现转发
    // 无 owner 版（知乎/贴吧单账号平台沿用），微博/X 覆盖
    // 真路由。无 owner 的旧入口保留兼容，但微博/X 在
    // 多账号且无 owner 时如实抛错、不猜账号。
    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws
    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws

    // batch16-b（反馈5/6/8）接线补齐：
    /// 评论分页（带游标）。默认转发旧 comments 且 nextCursor=nil
    /// （单页）；四平台 Provider 均已覆盖真分页。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    /// 收藏带 routeOwner（多账号路由）；默认转发无 owner 版。
    /// 微博/X 无收藏真接口，覆盖为本地收藏（UnifiedLocalFavorites）。
    func setCollected(postID: UnifiedPostID, routeOwner: String,
                      collected: Bool) async throws
    /// 收藏是否需登录：本地收藏（微博/X）false，其余 true。
    var collectRequiresLogin: Bool { get }
    /// 评论点赞是否真接线：贴吧 Core 无楼层赞签名，false 时
    /// UI 只显示赞数不给按钮，不假装可点。
    var supportsCommentLike: Bool { get }
    func setCommentLiked(commentID: String, routeOwner: String,
                         liked: Bool) async throws
    /// 视频播放地址解析（反馈8）：direct 直链默认实现，
    /// 知乎覆盖走 play_info。解析不到抛错，UI 如实显示。
    func resolveVideoURL(ref: String) async throws -> URL
}

extension PlatformContentProvider {
    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    {
        try await detail(postID: postID)
    }
    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    {
        try await comments(postID: postID, cursor: cursor)
    }
    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws {
        try await setLiked(postID: postID, liked: liked)
    }
    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws
    {
        try await setFollowingAuthor(author, following: following)
    }
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    {
        CommentsPage(comments: try await comments(
            postID: postID, routeOwner: routeOwner,
            authorID: authorID, cursor: cursor))
    }
    func setCollected(postID: UnifiedPostID, routeOwner: String,
                      collected: Bool) async throws
    {
        try await setCollected(postID: postID, collected: collected)
    }
    var collectRequiresLogin: Bool { true }
    var supportsCommentLike: Bool { false }
    func setCommentLiked(commentID: String, routeOwner: String,
                         liked: Bool) async throws
    {
        throw UnifiedError.unsupported("该平台暂不支持评论点赞")
    }
    func resolveVideoURL(ref: String) async throws -> URL {
        let parts = ref.split(separator: "|", maxSplits: 1).map(String.init)
        if parts.first == "direct", parts.count == 2,
           let url = URL(string: parts[1]),
           url.scheme == "http" || url.scheme == "https" {
            return url
        }
        throw UnifiedError.unsupported("视频地址不可用")
    }
}

/// batch16-b（反馈8）：直链 videoRef 构造。仅当 URL 路径
/// 明确是可播流（mp4/m3u8/mov）才给 direct ref；封面图/
/// 网页地址返回 nil，播放器如实报地址不可用，
/// 不拿封面冒充视频（微博无 stream 时 url 回退封面、
/// 贴吧 webURL 回退网页，均为此情形）。
enum UnifiedVideoRef {
    static func direct(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "m3u8", "mov"].contains(ext) else { return nil }
        return "direct|\(url.absoluteString)"
    }
}

/// batch16-b：统一层按平台取 Provider 的唯一注册表。
/// 此前 Provider 只在 HomePage 私有 source 里构造，详情/卡片
/// 拿不到 provider 导致评论/点赞/收藏全是空闭包（反馈5 根因）。
/// 与 HomePage 注册表同构（四真 Provider）；HomePage 未改，
/// 两处构造的是同类型新实例，登录态在各 Core 共享存储，
/// 不依赖实例状态——例外贴吧 firstPostID 缓存为实例级，
/// 详情页先调 detail() 在同一实例登记后再写操作（见详情页）。
enum UnifiedProviderRegistry {
    static func provider(for platform: UnifiedPlatform)
        -> any PlatformContentProvider
    {
        switch platform {
        case .weibo: return WeiboProvider()
        case .tieba: return TiebaProvider()
        case .zhihu: return ZhihuProvider()
        case .x: return XProvider()
        }
    }
}

/// batch16-b（反馈5）：微博/X 本地收藏。两平台无收藏真接口
/// （旧仓亦本地收藏夹），此前 setCollected 如实抛占位错、
/// 按钮点了必失败。本地持久化收藏态（UserDefaults 键集合，
/// 键=UnifiedPostID.key），映射层读回 isCollected；
/// 只存 id 不存正文，收藏列表页不在本批范围。
enum UnifiedLocalFavorites {
    private static let defaultsKey = "unified.localFavorites.v1"
    private static let lock = NSLock()

    static func isCollected(_ postID: UnifiedPostID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storedKeys().contains(postID.key)
    }

    static func setCollected(_ postID: UnifiedPostID, collected: Bool) {
        lock.lock(); defer { lock.unlock() }
        var keys = storedKeys()
        if collected { keys.insert(postID.key) } else { keys.remove(postID.key) }
        UserDefaults.standard.set(Array(keys), forKey: defaultsKey)
    }

    private static func storedKeys() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [])
    }
}

enum UnifiedError: Error, Sendable {
    case unsupported(String)
    case notLoggedIn(UnifiedPlatform)
    case network(String)
}

extension UnifiedError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unsupported(let message): return message
        case .notLoggedIn(let platform):
            return "未登录\(platform.rawValue)，请先在「我的」登录"
        case .network(let message): return message
        }
    }
}

/// batch16-b：写操作/加载错误统一文案。Core 错误多为
/// LocalizedError；未登录类错误（描述含未登录/notLoggedIn/
/// 401/unauthorized）统一提示去「我的」登录，不把原始
/// 英文/状态码直接甩给用户，其余保留原描述便于排查。
enum UnifiedErrorMessage {
    static func text(for error: Error, platform: UnifiedPlatform) -> String {
        if let unified = error as? UnifiedError {
            return unified.errorDescription ?? "操作失败"
        }
        let raw = error.localizedDescription
        let lowered = raw.lowercased()
        if raw.contains("未登录") || lowered.contains("notloggedin")
            || lowered.contains("not logged in")
            || lowered.contains("unauthorized") || raw.contains("401") {
            return "未登录\(platform.rawValue)，请先在「我的」登录后重试"
        }
        return raw.isEmpty ? "操作失败，请重试" : raw
    }
}

/// 聚合数据源：混排微博/贴吧/知乎，X 不进聚合（独立入口/可选搜索位）。
/// 未注册平台跳过并标注降级，不编造内容。
struct AggregateFeedSource: Sendable {
    var providers: [UnifiedPlatform: any PlatformContentProvider] = [:]

    func feed(mode: FeedMode) async -> FeedPage {
        var all: [UnifiedPost] = []
        var notes: [String] = []
        for platform in [UnifiedPlatform.weibo, .tieba, .zhihu] {
            // batch16-d（E-04）：贴吧无关注流接口，聚合关注流
            // 跳过贴吧且不报降级，避免恒显「贴吧加载失败」；
            // 贴吧单选关注页空态在 HomePage.feed。
            if mode == .following, platform == .tieba { continue }
            guard let provider = providers[platform] else {
                notes.append("\(platform.rawValue)未接入")
                continue
            }
            do {
                all += try await provider.feed(mode: mode, cursor: nil).posts
            } catch {
                notes.append("\(platform.rawValue)加载失败")
            }
        }
        all.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        return FeedPage(posts: all, degradedNote: notes.isEmpty ? nil : notes.joined(separator: "、"))
    }
}

/// 批次1占位 provider：四平台入口可达、如实占位，批次2-4 逐个替换。
struct PlaceholderProvider: PlatformContentProvider {
    let platform: UnifiedPlatform
    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        FeedPage(degradedNote: "\(platform.rawValue)批次接入中")
    }
    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        throw UnifiedError.unsupported("详情批次接入中")
    }
    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] { [] }
    func search(query: String) async throws -> FeedPage { FeedPage() }
    func account() async -> UnifiedAccount { UnifiedAccount(platform: platform) }
    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        throw UnifiedError.unsupported("点赞批次接入中")
    }
    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        throw UnifiedError.unsupported("收藏批次接入中")
    }
    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        throw UnifiedError.unsupported("关注批次接入中")
    }
}
