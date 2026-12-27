import Foundation

// 微博/X 核心链路协议（批次4）：对照 WeiboContentInterface /
// XContentInterface 静态接口签名收敛为协议注入。
// 砍掉：postComment、xPublish、makeComposeViewController、
// composeRequest（发布全部不迁移）。保留：点赞、X 转发、关注、
// 本地收藏（微博无收藏真接口，Provider 层标注本地收藏）。
// X 通知/私信/收藏无接口如实占位，不借微博会话。
// 实现由 Tidemeld Core/Data（API/Model/Net/Session）迁入后提供；
// 本批次落协议+双账号宿主+如实占位。protocol/x-web.json 运行时
// 资源按 Bundle.main 读取（Core 迁入时接入）。

public protocol WeiboCoreService: Sendable {
    func accountSummary() async -> WeiboAccountSummary
    func validateLogin() async throws -> WeiboAccountSummary
    func logout() async throws
    func refreshUnread() async

    func recommendPage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary>
    func homePage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary>
    func searchPage(query: String, cursor: String?) async throws -> WeiboPage<WeiboPostSummary>
    func hotSearchItems() async throws -> [WeiboHotItem]
    // batch16-c：话题阅读/讨论统计（topicHeads 接线）。
    func topicSummary(name: String) async throws -> WeiboTopicSummary?
    func detail(id: String, owner: String) async throws -> WeiboPostSummary
    func commentsPage(statusID: String, authorID: String,
                      cursor: String?, hot: Bool) async throws -> WeiboPage<WeiboCommentSummary>
    func commentRepliesPage(commentID: String, authorID: String,
                            cursor: String?) async throws -> WeiboPage<WeiboCommentSummary>
    func noticesPage(kind: WeiboNoticeKind,
                     cursor: String?) async throws -> WeiboPage<WeiboNoticeSummary>
    func authorProfile(uid: String?, screenName: String?) async throws -> WeiboAuthorSummary
    func authorPostsPage(uid: String, cursor: String?) async throws -> WeiboPage<WeiboPostSummary>
    /// batch36（阶段2）：关注/粉丝联系人列表（内部
    /// fetchRelationships 已有，此前未暴露服务层）。
    func relationshipsPage(uid: String, fans: Bool, cursor: String?)
        async throws -> WeiboPage<WeiboAuthorSummary>

    // 写操作仅用户点击触发；无发评论/发微博。
    func setLiked(id: String, liked: Bool) async throws
    func setCommentLiked(id: String, liked: Bool) async throws
    func setFollowing(uid: String, following: Bool) async throws -> Bool

    // batch12 H8：带来源账号 owner 的重载，写操作/评论不得
    // 落错账号。owner 形如 "weibo:<uid>"，空串=当前账号
    //（微博主会话有明确当前账号语义）。默认实现转发无
    // owner 版，供占位实现沿用；Live 必须真按 owner 路由。
    func commentsPage(statusID: String, authorID: String, owner: String,
                      cursor: String?, hot: Bool) async throws -> WeiboPage<WeiboCommentSummary>
    func commentRepliesPage(commentID: String, authorID: String, owner: String,
                            cursor: String?) async throws -> WeiboPage<WeiboCommentSummary>
    func setLiked(id: String, owner: String, liked: Bool) async throws
    func setCommentLiked(id: String, owner: String, liked: Bool) async throws
    func setFollowing(uid: String, owner: String, following: Bool) async throws -> Bool
    /// batch37：发私信（m.weibo.cn 网页端点）。
    func sendDirectMessage(uid: String, owner: String, text: String) async throws
    /// batch59（反馈7）：账号收藏列表（m.weibo.cn 收藏
    /// 容器防御式解析，cursor=页码）。失败抛错如实标注。
    func favoritesPage(cursor: String?, owner: String)
        async throws -> WeiboPage<WeiboPostSummary>
    /// batch59（反馈7）：收藏/取消收藏真接口
    /// （weibo.com ajax statuses createFavorites/
    /// destoryFavorites，m.weibo.cn 兜底）。
    func setCollected(id: String, owner: String, collected: Bool) async throws
    /// batch59（反馈8）：拉黑/取消拉黑（复用 Core 已有
    /// changeUserRelationship blocking 通道并回读确认）。
    func setBlocked(uid: String, owner: String, blocked: Bool) async throws
    /// batch59（反馈8）：平台拉黑列表。无已确认端点时
    /// 抛 unsupported，「我的屏蔽」如实标注拉不到。
    func blockedUsersPage(cursor: String?, owner: String)
        async throws -> WeiboPage<WeiboAuthorSummary>
}

public extension WeiboCoreService {
    func sendDirectMessage(uid: String, owner: String, text: String) async throws {
        throw WeiboError.unsupported("微博私信接口未接入")
    }
    func favoritesPage(cursor: String?, owner: String)
        async throws -> WeiboPage<WeiboPostSummary>
    { throw WeiboError.unsupported("微博收藏列表接口未接入") }
    func setCollected(id: String, owner: String, collected: Bool) async throws {
        throw WeiboError.unsupported("微博收藏接口未接入")
    }
    func setBlocked(uid: String, owner: String, blocked: Bool) async throws {
        throw WeiboError.unsupported("微博拉黑接口未接入")
    }
    func blockedUsersPage(cursor: String?, owner: String)
        async throws -> WeiboPage<WeiboAuthorSummary>
    { throw WeiboError.unsupported("微博拉黑列表接口未接入") }
    func relationshipsPage(uid: String, fans: Bool, cursor: String?)
        async throws -> WeiboPage<WeiboAuthorSummary>
    { throw WeiboError.unsupported("微博联系人列表未接入") }
    func topicSummary(name: String) async throws -> WeiboTopicSummary? { nil }
    func commentsPage(statusID: String, authorID: String, owner: String,
                      cursor: String?, hot: Bool) async throws -> WeiboPage<WeiboCommentSummary> {
        try await commentsPage(statusID: statusID, authorID: authorID, cursor: cursor, hot: hot)
    }
    func commentRepliesPage(commentID: String, authorID: String, owner: String,
                            cursor: String?) async throws -> WeiboPage<WeiboCommentSummary> {
        try await commentRepliesPage(commentID: commentID, authorID: authorID, cursor: cursor)
    }
    func setLiked(id: String, owner: String, liked: Bool) async throws {
        try await setLiked(id: id, liked: liked)
    }
    func setCommentLiked(id: String, owner: String, liked: Bool) async throws {
        try await setCommentLiked(id: id, liked: liked)
    }
    func setFollowing(uid: String, owner: String, following: Bool) async throws -> Bool {
        try await setFollowing(uid: uid, following: following)
    }
}

public protocol XCoreService: Sendable {
    func accountSummary() async -> XAccountSummary
    func validateLogin() async throws -> XAccountSummary
    func logout() async throws

    // 推荐=为你 HomeTimeline，关注=HomeLatestTimeline，均真接口。
    func forYouPage(cursor: String?) async throws -> WeiboPage<XPostSummary>
    func homePage(cursor: String?) async throws -> WeiboPage<XPostSummary>
    func searchPage(query: String, cursor: String?) async throws -> WeiboPage<XPostSummary>
    func trendWords() async throws -> [String]
    func detail(id: String, owner: String) async throws -> XConversationSummary
    func repliesPage(id: String, owner: String,
                     cursor: String?) async throws -> WeiboPage<XPostSummary>
    func authorProfile(authorID: String, handle: String?, owner: String) async throws -> XAuthorSummary
    func authorPostsPage(authorID: String, owner: String,
                         cursor: String?) async throws -> WeiboPage<XPostSummary>
    /// batch36（阶段2）：Following/Followers 联系人列表。
    func relationshipsPage(authorID: String, followers: Bool,
                           owner: String, cursor: String?)
        async throws -> WeiboPage<XAuthorSummary>

    // 写操作仅用户点击触发；无 xPublish/回复/引用发布。
    func setLiked(id: String, owner: String, liked: Bool) async throws
    func setReposted(id: String, owner: String, reposted: Bool) async throws
    func setFollowing(authorID: String, owner: String, following: Bool) async throws
    /// batch37：发私信（网页 dm/new2 端点）。
    func sendDirectMessage(authorID: String, owner: String, text: String) async throws
    /// batch42（反馈9）：Space 直播/录制回放流解析。
    func spacePlaybackURL(spaceID: String, owner: String) async throws -> URL
    /// batch59（反馈7）：Bookmarks GraphQL 收藏列表。
    func bookmarksPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XPostSummary>
    /// batch59（反馈7）：CreateBookmark/DeleteBookmark。
    func setBookmarked(id: String, owner: String, bookmarked: Bool) async throws
    /// batch59（反馈8）：Block（复用 Core 已有
    /// changeRelationship .block 通道并回读确认）。
    func setBlocked(authorID: String, owner: String, blocked: Bool) async throws
    /// batch59（反馈8）：平台拉黑列表（blocks/list）。
    func blockedUsersPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XAuthorSummary>
}

/// 微博账号宿主（账号区第一）：actor 只存快照，凭据由 Core 独立存储。
public actor WeiboAccountHost {
    public static let shared = WeiboAccountHost()
    private var summary = WeiboAccountSummary()
    private var observers: [UUID: @Sendable (WeiboAccountSummary) -> Void] = [:]
    public init() {}
    public func current() -> WeiboAccountSummary { summary }
    public func update(_ s: WeiboAccountSummary) {
        summary = s
        for o in observers.values { o(s) }
    }
    public func clear() { update(WeiboAccountSummary()) }
    @discardableResult
    public func addObserver(_ o: @escaping @Sendable (WeiboAccountSummary) -> Void) -> UUID {
        let id = UUID(); observers[id] = o; return id
    }
    public func removeObserver(_ id: UUID) { observers[id] = nil }
}

/// X 账号宿主（账号区第四）：与微博登录态独立，互不借用会话。
public actor XAccountHost {
    public static let shared = XAccountHost()
    private var summary = XAccountSummary()
    private var observers: [UUID: @Sendable (XAccountSummary) -> Void] = [:]
    public init() {}
    public func current() -> XAccountSummary { summary }
    public func update(_ s: XAccountSummary) {
        summary = s
        for o in observers.values { o(s) }
    }
    public func clear() { update(XAccountSummary()) }
    @discardableResult
    public func addObserver(_ o: @escaping @Sendable (XAccountSummary) -> Void) -> UUID {
        let id = UUID(); observers[id] = o; return id
    }
    public func removeObserver(_ id: UUID) { observers[id] = nil }
}

public struct UnavailableWeiboCoreService: WeiboCoreService {
    public init() {}
    private var error: WeiboError { .unsupported("微博核心接口迁入中") }
    public func accountSummary() async -> WeiboAccountSummary {
        await WeiboAccountHost.shared.current()
    }
    public func validateLogin() async throws -> WeiboAccountSummary { throw error }
    public func logout() async throws { await WeiboAccountHost.shared.clear() }
    public func refreshUnread() async {}
    public func recommendPage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary> { throw error }
    public func homePage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary> {
        if await !accountSummary().isLoggedIn { throw WeiboError.notLoggedIn }
        throw error
    }
    public func searchPage(query: String, cursor: String?) async throws -> WeiboPage<WeiboPostSummary> { throw error }
    public func hotSearchItems() async throws -> [WeiboHotItem] { throw error }
    public func detail(id: String, owner: String) async throws -> WeiboPostSummary { throw error }
    public func commentsPage(statusID: String, authorID: String, cursor: String?, hot: Bool) async throws -> WeiboPage<WeiboCommentSummary> { throw error }
    public func commentRepliesPage(commentID: String, authorID: String, cursor: String?) async throws -> WeiboPage<WeiboCommentSummary> { throw error }
    public func noticesPage(kind: WeiboNoticeKind, cursor: String?) async throws -> WeiboPage<WeiboNoticeSummary> {
        if await !accountSummary().isLoggedIn { throw WeiboError.notLoggedIn }
        throw error
    }
    public func authorProfile(uid: String?, screenName: String?) async throws -> WeiboAuthorSummary { throw error }
    public func authorPostsPage(uid: String, cursor: String?) async throws -> WeiboPage<WeiboPostSummary> { throw error }
    public func setLiked(id: String, liked: Bool) async throws { throw error }
    public func setCommentLiked(id: String, liked: Bool) async throws { throw error }
    public func setFollowing(uid: String, following: Bool) async throws -> Bool { throw error }
}

public struct UnavailableXCoreService: XCoreService {
    public init() {}
    private var error: WeiboError { .unsupported("X 核心接口迁入中") }
    public func accountSummary() async -> XAccountSummary {
        await XAccountHost.shared.current()
    }
    public func validateLogin() async throws -> XAccountSummary { throw error }
    public func logout() async throws { await XAccountHost.shared.clear() }
    public func forYouPage(cursor: String?) async throws -> WeiboPage<XPostSummary> {
        if await !accountSummary().isLoggedIn { throw WeiboError.notLoggedIn }
        throw error
    }
    public func homePage(cursor: String?) async throws -> WeiboPage<XPostSummary> {
        if await !accountSummary().isLoggedIn { throw WeiboError.notLoggedIn }
        throw error
    }
    public func searchPage(query: String, cursor: String?) async throws -> WeiboPage<XPostSummary> { throw error }
    public func trendWords() async throws -> [String] { throw error }
    public func detail(id: String, owner: String) async throws -> XConversationSummary { throw error }
    public func repliesPage(id: String, owner: String, cursor: String?) async throws -> WeiboPage<XPostSummary> { throw error }
    public func authorProfile(authorID: String, handle: String?, owner: String) async throws -> XAuthorSummary { throw error }
    public func authorPostsPage(authorID: String, owner: String, cursor: String?) async throws -> WeiboPage<XPostSummary> { throw error }
    public func setLiked(id: String, owner: String, liked: Bool) async throws { throw error }
    public func setReposted(id: String, owner: String, reposted: Bool) async throws { throw error }
    public func setFollowing(authorID: String, owner: String, following: Bool) async throws { throw error }
}

public extension XCoreService {
    func relationshipsPage(authorID: String, followers: Bool,
                           owner: String, cursor: String?)
        async throws -> WeiboPage<XAuthorSummary>
    { throw WeiboError.unsupported("X 联系人列表未接入") }
    func sendDirectMessage(authorID: String, owner: String, text: String) async throws {
        throw WeiboError.unsupported("X 私信接口未接入")
    }
    func spacePlaybackURL(spaceID: String, owner: String)
        async throws -> URL
    { throw WeiboError.unsupported("X Space 回放未接入") }
    func bookmarksPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XPostSummary>
    { throw WeiboError.unsupported("X 收藏列表接口未接入") }
    func setBookmarked(id: String, owner: String, bookmarked: Bool) async throws {
        throw WeiboError.unsupported("X 收藏接口未接入")
    }
    func setBlocked(authorID: String, owner: String, blocked: Bool) async throws {
        throw WeiboError.unsupported("X 拉黑接口未接入")
    }
    func blockedUsersPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XAuthorSummary>
    { throw WeiboError.unsupported("X 拉黑列表接口未接入") }
}
