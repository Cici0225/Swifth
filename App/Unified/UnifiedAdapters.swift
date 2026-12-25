import Foundation
import Synchronization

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
    /// batch17 楼中楼：子回复展开。传整帖+整评论（贴吧需
    /// thread/forum/post、微博需作者/owner、X 需 owner）。
    var supportsChildComments: Bool { get }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage
    /// batch18（反馈14）：带排序的评论分页。默认转发无排序版；
    /// 微博/知乎覆盖映射 hot 与非 hot，贴吧/X 无服务端排序
    /// 沿用默认（UI 档位切换只重拉，不假装服务端排序）。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?,
                      sort: UnifiedCommentSort) async throws -> CommentsPage
    /// batch18（反馈15）：发表评论。无接口平台默认抛 unsupported，
    /// UI 如实提示，不假装发送成功。
    func postComment(post: UnifiedPost, text: String) async throws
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
    var supportsChildComments: Bool { false }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage
    {
        throw UnifiedError.unsupported("该平台暂不支持展开回复")
    }
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?,
                      sort: UnifiedCommentSort) async throws -> CommentsPage
    {
        try await commentsPage(postID: postID, routeOwner: routeOwner,
                               authorID: authorID, cursor: cursor)
    }
    func postComment(post: UnifiedPost, text: String) async throws {
        throw UnifiedError.unsupported("该平台暂不支持在 Swifth 内发表评论")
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


/// batch17 热评第一进程内缓存：feed 预取与详情回填共用，
/// 刷新/切 tab/详情返回不重复请求。失败短缓存防锤接口。
enum UnifiedHotCommentCache {
    private struct Entry: Sendable { var hot: UnifiedHotComment?; var expires: Date }
    // run42 编译修：static var + NSLock 在 Swift 6 严格并发下
    // 仍报 nonisolated global shared mutable state，改 Mutex
    // （与贴吧 TiebaContentFilter 既有修法一致），语义不变。
    private static let entries = Mutex<[String: Entry]>([:])
    private static func key(for post: UnifiedPost) -> String {
        "\(post.id.platform.rawValue)|\(post.routeOwner)|\(post.id.rawID)"
    }
    static func lookup(_ post: UnifiedPost) -> (hit: Bool, hot: UnifiedHotComment?) {
        entries.withLock { dict in
            guard let e = dict[key(for: post)], e.expires > Date() else { return (false, nil) }
            return (true, e.hot)
        }
    }
    static func store(_ hot: UnifiedHotComment?, for post: UnifiedPost, ttl: TimeInterval = 600) {
        entries.withLock { dict in
            if dict.count > 500 {
                let now = Date()
                dict = dict.filter { $0.value.expires > now }
                if dict.count > 500 { dict.removeAll() }
            }
            dict[key(for: post)] = Entry(hot: hot, expires: Date().addingTimeInterval(ttl))
        }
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
        await feed(mode: mode, cursor: nil)
    }

    /// batch18（反馈16/20）：聚合分页保存各平台各自游标
    /// （JSON 编码进聚合 cursor），单源失败只降级该平台；
    /// 返回前按平台过滤，串流不冒充。
    func feed(mode: FeedMode, cursor: String?) async -> FeedPage {
        let savedCursors: [String: String] = cursor.flatMap {
            $0.data(using: .utf8)
        }.flatMap {
            try? JSONDecoder().decode([String: String].self, from: $0)
        } ?? [:]
        // 首屏 cursor=nil 全拉；分页时只拉还有游标的平台，
        // 无游标平台本页不再重复拉取。
        let isPaging = cursor != nil
        // batch17：三平台并发拉取（此前串行 await 叠加延迟）。
        let platforms = [UnifiedPlatform.weibo, .tieba, .zhihu]
            .filter { !(mode == .following && $0 == .tieba) }
        let results = await withTaskGroup(
            of: (UnifiedPlatform, [UnifiedPost], String?, String?).self
        ) { group in
            for platform in platforms {
                if isPaging, savedCursors[platform.rawValue] == nil {
                    continue
                }
                guard let provider = providers[platform] else {
                    group.addTask { (platform, [], "\(platform.rawValue)未接入", nil) }
                    continue
                }
                let platformCursor = savedCursors[platform.rawValue]
                group.addTask {
                    do {
                        let page = try await provider.feed(
                            mode: mode, cursor: platformCursor)
                        return (platform,
                                page.posts.filter { $0.id.platform == platform },
                                nil, page.nextCursor)
                    } catch {
                        return (platform, [], "\(platform.rawValue)加载失败", nil)
                    }
                }
            }
            var collected: [(UnifiedPlatform, [UnifiedPost], String?, String?)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        var all: [UnifiedPost] = []
        var notes: [String] = []
        var nextCursors: [String: String] = [:]
        for platform in platforms {
            guard let result = results.first(where: { $0.0 == platform }) else { continue }
            all += result.1
            if let note = result.2 { notes.append(note) }
            if let next = result.3 { nextCursors[platform.rawValue] = next }
        }
        all.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        let encodedCursor = nextCursors.isEmpty ? nil
            : (try? JSONEncoder().encode(nextCursors))
                .flatMap { String(data: $0, encoding: .utf8) }
        return FeedPage(posts: all, nextCursor: encodedCursor,
                        degradedNote: notes.isEmpty ? nil : notes.joined(separator: "、"))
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
