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
    /// batch19（真机反馈10）：本页因任务取消而无结果。
    /// 模型收到后静默保留已有内容，不报错、不清空。
    var isCancelled = false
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
    /// batch59（反馈7）：四平台均真接口（同步开时调；
    /// 同步关时 UnifiedActionModel 只存本地夹不调本方法）。
    func setCollected(postID: UnifiedPostID, routeOwner: String,
                      collected: Bool) async throws
    /// 收藏是否需登录：四平台真接口 true，RSS 本地 false。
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
    /// batch36（阶段2）：作者资料/发布/联系人（默认占位）。
    func authorProfileInfo(author: UnifiedAuthor, routeOwner: String)
        async -> UnifiedAuthorProfile
    func authorFeedPage(author: UnifiedAuthor, routeOwner: String,
                        cursor: String?) async throws -> FeedPage
    func contacts(author: UnifiedAuthor, routeOwner: String,
                  kind: UnifiedContactKind, cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    /// batch37：发私信（用户点按触发；无接口平台抛
    /// unsupported 如实说明，草稿仍可存本机）。
    func sendDirectMessage(author: UnifiedAuthor, routeOwner: String,
                           text: String) async throws
    /// batch59（反馈7）：平台收藏列表（账号收藏夹内容）。
    /// 无接口平台默认抛 unsupported，收藏页如实标注失败，
    /// 不拿本地收藏冒充平台收藏。
    func platformFavoritesPage(cursor: String?) async throws -> FeedPage
    /// batch59（反馈8）：屏蔽/取消屏蔽作者真接口（只对
    /// 屏蔽人；屏蔽信息/话题恒本地）。无接口默认抛错。
    func setAuthorBlocked(_ author: UnifiedAuthor, routeOwner: String,
                          blocked: Bool) async throws
    /// batch59（反馈8）：平台屏蔽列表。拉不到抛错，
    /// 「我的屏蔽」如实标注，不编造名单。
    func blockedAuthorsPage(cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    /// batch59（反馈6）：本地关注主题的最新帖流（微博话题/
    /// X 标签/知乎问题/贴吧吧）。默认走平台搜索，各
    /// Provider 按主题语义覆盖查询形态。
    func topicFeedPage(name: String) async throws -> FeedPage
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
    /// batch36（阶段2）：作者资料/作者发布/联系人列表。
    /// 默认如实占位（贴吧/知乎 Core 未暴露），微博/X 覆盖真接口。
    func authorProfileInfo(author: UnifiedAuthor, routeOwner: String)
        async -> UnifiedAuthorProfile
    {
        UnifiedAuthorProfile(
            author: author,
            note: "\(platform.rawValue)作者资料接口未接入，统计暂缺")
    }
    func authorFeedPage(author: UnifiedAuthor, routeOwner: String,
                        cursor: String?) async throws -> FeedPage {
        FeedPage(degradedNote: "\(platform.rawValue)作者发布接口未接入")
    }
    func contacts(author: UnifiedAuthor, routeOwner: String,
                  kind: UnifiedContactKind, cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        throw UnifiedError.unsupported(
            "\(platform.rawValue)\(kind.rawValue)列表接口未接入")
    }
    func sendDirectMessage(author: UnifiedAuthor, routeOwner: String,
                           text: String) async throws {
        throw UnifiedError.unsupported(
            "\(platform.rawValue)私信接口未接入，暂时不能发送")
    }
    func platformFavoritesPage(cursor: String?) async throws -> FeedPage {
        throw UnifiedError.unsupported(
            "\(platform.rawValue)收藏列表接口未接入")
    }
    func setAuthorBlocked(_ author: UnifiedAuthor, routeOwner: String,
                          blocked: Bool) async throws {
        throw UnifiedError.unsupported(
            "\(platform.rawValue)屏蔽接口未接入")
    }
    func blockedAuthorsPage(cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        throw UnifiedError.unsupported(
            "\(platform.rawValue)屏蔽列表接口未接入")
    }
    func topicFeedPage(name: String) async throws -> FeedPage {
        try await search(query: name)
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
        case .rss: return RSSProvider()
        }
    }
}

/// batch16-b（反馈5）+ batch59（反馈7）：本地收藏态
/// 键集。同步关时是本地收藏回显；同步开时作平台
/// 收藏态回显缓存（平台映射多不带收藏态）。本地
/// 持久化（UserDefaults 键集合，键=UnifiedPostID.key），
/// 映射层读回 isCollected；只存 id 不存正文，整帖
/// 本地收藏夹另见 UnifiedLocalStore。
/// batch33 补充：本地喜欢（同步开关关时点赞只存本机，
/// 不发平台写请求、不要求登录）。
enum UnifiedLocalLikes {
    private static let defaultsKey = "unified.localLikes.v1"
    static func isLiked(_ postID: UnifiedPostID) -> Bool {
        Set(UserDefaults.standard.stringArray(
            forKey: defaultsKey) ?? []).contains(postID.key)
    }
    static func setLiked(_ postID: UnifiedPostID, liked: Bool) {
        var keys = Set(UserDefaults.standard.stringArray(
            forKey: defaultsKey) ?? [])
        if liked { keys.insert(postID.key) } else { keys.remove(postID.key) }
        UserDefaults.standard.set(Array(keys), forKey: defaultsKey)
    }
}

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


/// batch36（阶段2补充1）：本地关注作者（关注同步关时
/// 只存本机，含作者快照供联系人列表/主页回显）。
enum UnifiedLocalFollows {
    struct Record: Codable, Hashable, Sendable {
        var platform: UnifiedPlatform
        var author: UnifiedAuthor
    }
    private static let defaultsKey = "unified.localFollows.v1"
    static func all() -> [Record] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let records = try? JSONDecoder().decode(
                [Record].self, from: data) else { return [] }
        return records
    }
    static func isFollowing(_ platform: UnifiedPlatform,
                            authorID: String) -> Bool {
        all().contains {
            $0.platform == platform && $0.author.id == authorID
        }
    }
    static func setFollowing(_ platform: UnifiedPlatform,
                             author: UnifiedAuthor, following: Bool) {
        var records = all().filter {
            !($0.platform == platform && $0.author.id == author.id)
        }
        if following {
            records.insert(Record(platform: platform, author: author),
                           at: 0)
        }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

/// batch36（阶段2补充1）+ batch59（反馈9）：本地评论
/// 只存本机回显（本应用不支持发评论，无评论同步）。
enum UnifiedLocalComments {
    struct Record: Codable, Hashable, Sendable, Identifiable {
        var id: String
        var postKey: String
        var text: String
        var createdAt: Date
    }
    private static let defaultsKey = "unified.localComments.v1"
    static func all() -> [Record] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let records = try? JSONDecoder().decode(
                [Record].self, from: data) else { return [] }
        return records
    }
    static func comments(for post: UnifiedPost) -> [Record] {
        all().filter { $0.postKey == post.id.key }
    }
    @discardableResult
    static func add(post: UnifiedPost, text: String) -> Record {
        let record = Record(id: UUID().uuidString,
                            postKey: post.id.key, text: text,
                            createdAt: Date())
        var records = all()
        records.insert(record, at: 0)
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
        return record
    }
    static func delete(id: String) {
        let records = all().filter { $0.id != id }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

/// batch36（阶段2）：统一作者资料（主页统计行）。
/// 计数缺失 nil 隐藏不填 0；note 如实标注接口缺口。
struct UnifiedAuthorProfile: Sendable {
    var author: UnifiedAuthor
    var bio: String? = nil
    var followingCount: Int? = nil
    var followersCount: Int? = nil
    var postsCount: Int? = nil
    var isFollowing: Bool? = nil
    var note: String? = nil
}

enum UnifiedContactKind: String, CaseIterable, Sendable {
    case following = "关注"
    case followers = "粉丝"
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
    /// batch19（真机反馈10）：取消类错误统一识别
    /// （CancellationError / URLError.cancelled / 各 Core
    /// 的 cancelled 文案），调用方静默处理不展示。
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError,
           urlError.code == .cancelled { return true }
        let raw = error.localizedDescription
        return raw.contains("CancellationError") || raw == "操作已取消"
    }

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

/// batch59（反馈6）：首页关注合并本地关注。本地关注作者
/// （关注同步关时存本机的）拉其发布流、本地关注主题
/// （微博话题/X 标签/知乎问题/贴吧吧）拉主题流最新帖，
/// 与平台关注流按时间合并去重。并发限量（同时 4 源、
/// 总源上限、每源取最新数条），单源失败只丢该源、
/// 不拖垮主 feed；去重按 platform+id（X 用原帖 id，
/// 转发条目身份不重复上屏）。
enum UnifiedLocalFollowingFeed {
    /// 每源最多取的最新帖数（合并后按时间排，
    /// 太多会把平台关注流挤出首屏）。
    private static let postsPerSource = 5
    /// 总源上限（作者+主题），防本地关注过多时扇出爆炸；
    /// 超出按存储顺序截断（最近关注在前）。
    private static let maxSources = 40
    private static let maxConcurrent = 4

    private struct Source: Sendable {
        var platform: UnifiedPlatform
        var fetch: @Sendable () async -> [UnifiedPost]
    }

    /// 去重键：platform+id；X 条目 id 形如 entry|original，
    /// 只认原帖 id。
    static func dedupKey(_ post: UnifiedPost) -> String {
        if post.id.platform == .x {
            let original = post.id.rawID.split(separator: "|")
                .last.map(String.init) ?? post.id.rawID
            return "X:\(original)"
        }
        return post.id.key
    }

    /// 合并多路帖子：去重（先到为准）+ 按时间倒序。
    static func merged(_ groups: [[UnifiedPost]]) -> [UnifiedPost] {
        var seen = Set<String>()
        var all: [UnifiedPost] = []
        for post in groups.flatMap({ $0 })
        where seen.insert(dedupKey(post)).inserted {
            all.append(post)
        }
        all.sort {
            ($0.createdAt ?? .distantPast)
                > ($1.createdAt ?? .distantPast)
        }
        return all
    }

    /// 拉指定平台的本地关注最新帖。platforms 决定范围：
    /// 聚合传微博/贴吧/知乎（X 不进聚合，AGENTS 硬规则），
    /// 单平台只传该平台。
    static func posts(
        providers: [UnifiedPlatform: any PlatformContentProvider],
        platforms: [UnifiedPlatform]
    ) async -> [UnifiedPost] {
        var sources: [Source] = []
        var seenAuthors = Set<String>()
        for record in UnifiedLocalFollows.all()
        where platforms.contains(record.platform) {
            guard let provider = providers[record.platform],
                  seenAuthors.insert(
                    "\(record.platform.rawValue):\(record.author.id)")
                    .inserted else { continue }
            let author = record.author
            let platform = record.platform
            sources.append(Source(platform: platform) {
                let page = try? await provider.authorFeedPage(
                    author: author, routeOwner: "", cursor: nil)
                return Array((page?.posts ?? [])
                    .filter { $0.id.platform == platform }
                    .prefix(postsPerSource))
            })
        }
        for platform in platforms {
            guard let provider = providers[platform] else { continue }
            var seenTopics = Set<String>()
            for name in UnifiedLocalTopicStore.topics(platform)
            where seenTopics.insert(name).inserted {
                sources.append(Source(platform: platform) {
                    let page = try? await provider.topicFeedPage(
                        name: name)
                    return Array((page?.posts ?? [])
                        .filter { $0.id.platform == platform }
                        .prefix(postsPerSource))
                })
            }
        }
        sources = Array(sources.prefix(maxSources))
        guard !sources.isEmpty else { return [] }
        // 并发限量：任务组窗口滑动，任一源失败回空数组。
        let groups = await withTaskGroup(
            of: [UnifiedPost].self
        ) { group in
            var iterator = sources.makeIterator()
            for _ in 0..<min(maxConcurrent, sources.count) {
                if let source = iterator.next() {
                    group.addTask { await source.fetch() }
                }
            }
            var collected: [[UnifiedPost]] = []
            for await posts in group {
                collected.append(posts)
                if let source = iterator.next() {
                    group.addTask { await source.fetch() }
                }
            }
            return collected
        }
        if Task.isCancelled { return [] }
        return merged(groups)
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
        await feed(mode: mode, cursor: cursor, onPartial: nil)
    }

    /// batch24（真机反馈2）：增量聚合。每平台一返回就经
    /// onPartial 先上屏（已按时间排序的当前并集），不等
    /// 最慢平台；最终页仍整批返回校准游标/降级标注。
    /// 重活（过滤/排序）在本非隔离函数后台执行，
    /// 不占主线程，点选切换不被加载阻塞。
    func feed(mode: FeedMode, cursor: String?,
              onPartial: (@Sendable ([UnifiedPost]) -> Void)?) async -> FeedPage {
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
        // batch59（反馈6）：关注首屏同时拉本地关注作者/
        // 主题最新帖（含贴吧本地关注，贴吧无平台关注流
        // 也拉）；分页不重复拉本地，避免重复上屏。
        let localProviders = providers
        async let localPosts: [UnifiedPost] =
            (mode == .following && cursor == nil)
            ? UnifiedLocalFollowingFeed.posts(
                providers: localProviders,
                platforms: [.weibo, .tieba, .zhihu])
            : []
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
                        // batch19（反馈10）：取消不算该平台失败。
                        if UnifiedErrorMessage.isCancellation(error) {
                            return (platform, [], nil, nil)
                        }
                        return (platform, [], "\(platform.rawValue)加载失败", nil)
                    }
                }
            }
            var collected: [(UnifiedPlatform, [UnifiedPost], String?, String?)] = []
            for await result in group {
                collected.append(result)
                if let onPartial, cursor == nil {
                    // batch60（反馈7）：增量上屏同混排
                    // 规则（推荐轮转保序/关注按时间）。
                    let partial = Self.merged(
                        platforms.map { platform in
                            collected.first {
                                $0.0 == platform
                            }?.1 ?? []
                        }, mode: mode)
                    if !partial.isEmpty { onPartial(partial) }
                }
            }
            return collected
        }
        var groups: [[UnifiedPost]] = []
        var notes: [String] = []
        var nextCursors: [String: String] = [:]
        for platform in platforms {
            guard let result = results.first(where: { $0.0 == platform }) else {
                groups.append([])
                continue
            }
            groups.append(result.1)
            if let note = result.2 { notes.append(note) }
            if let next = result.3 { nextCursors[platform.rawValue] = next }
        }
        var all = Self.merged(groups, mode: mode)
        // batch59（反馈6）：本地关注帖并入平台关注流，
        // 去重按 platform+id、按时间排序。本地拉取失败
        // 已在合并器内逐源吞掉，不影响主 feed 与降级标注。
        let local = await localPosts
        if !local.isEmpty {
            all = UnifiedLocalFollowingFeed.merged([all, local])
        }
        // batch19（反馈10）：整批被取消且无任何结果，
        // 回取消页让模型保留已有内容，不显暂无内容。
        if Task.isCancelled, all.isEmpty {
            return FeedPage(isCancelled: true)
        }
        let encodedCursor = nextCursors.isEmpty ? nil
            : (try? JSONEncoder().encode(nextCursors))
                .flatMap { String(data: $0, encoding: .utf8) }
        return FeedPage(posts: all, nextCursor: encodedCursor,
                        degradedNote: notes.isEmpty ? nil : notes.joined(separator: "、"))
    }

    /// batch60（反馈7）：聚合混排。推荐不是时间线
    /// ——保留各平台内部算法顺序，微博/贴吧/知乎
    /// 轮流各一条（某平台先耗尽其余继续轮转），
    /// 分页每页同规则续排、比例恒定；关注流按
    /// 时间合并。去重按 platform+id。
    static func merged(_ groups: [[UnifiedPost]],
                       mode: FeedMode) -> [UnifiedPost] {
        var seen = Set<String>()
        func fresh(_ post: UnifiedPost) -> Bool {
            seen.insert(post.id.key).inserted
        }
        if mode == .following {
            return groups.flatMap { $0 }.filter(fresh).sorted {
                ($0.createdAt ?? .distantPast)
                    > ($1.createdAt ?? .distantPast)
            }
        }
        var result: [UnifiedPost] = []
        var indices = [Int](repeating: 0, count: groups.count)
        var remaining = groups.reduce(0) { $0 + $1.count }
        while remaining > 0 {
            for group in groups.indices {
                while indices[group] < groups[group].count {
                    let post = groups[group][indices[group]]
                    indices[group] += 1
                    remaining -= 1
                    if fresh(post) {
                        result.append(post)
                        break
                    }
                }
            }
        }
        return result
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
