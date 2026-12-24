import Foundation

// 贴吧核心链路服务协议（批次2）：账号登录态 / 吧列表 / 帖子列表 /
// 详情 / 评论（含楼中楼）/ 搜索。无发布接口（发帖/回帖/草稿已砍），
// 无签到/消息/社交（延后，台账登记）。
// 实现由 TiebaPure Core（Auth/Network + Protobuf 生成代码）迁入后
// 提供；本批次先落协议与账号状态宿主，引用闭环可编译。

public protocol TiebaCoreService: Sendable {
    func accountSummary() async -> TiebaAccountSummary
    func validateLogin() async throws -> TiebaAccountSummary
    func logout() async throws

    func followedForums() async throws -> [TiebaForumSummary]
    func forumThreads(forumID: Int64, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>
    func aggregateThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>
    func followingForumsThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>

    func threadDetail(threadID: Int64) async throws -> TiebaThreadDetail
    func threadPosts(threadID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost>
    func subposts(threadID: Int64, postID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost>

    func searchThreads(keyword: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>

    // 写操作仅用户点击触发；无接口如实抛 unsupported，不编造。
    func setThreadLiked(threadID: Int64, liked: Bool) async throws
    func setThreadCollected(threadID: Int64, collected: Bool) async throws
    func setFollowingAuthor(portrait: String, following: Bool) async throws
}

/// 账号登录态宿主：对照 TiebaRuntime.shared + AccountStore 的单例共享
/// 与 accountDidChange 语义，Swift 6 化为 actor；只存账号快照，
/// 凭据/cookie 由 Core/Auth 迁入后独立存储，不入仓、不进统一层。
public actor TiebaAccountHost {
    public static let shared = TiebaAccountHost()
    private var summary = TiebaAccountSummary()
    private var observers: [UUID: @Sendable (TiebaAccountSummary) -> Void] = [:]

    public init() {}

    public func current() -> TiebaAccountSummary { summary }

    public func update(_ newSummary: TiebaAccountSummary) {
        summary = newSummary
        for observer in observers.values { observer(newSummary) }
    }

    public func clear() { update(TiebaAccountSummary()) }

    @discardableResult
    public func addObserver(_ observer: @escaping @Sendable (TiebaAccountSummary) -> Void) -> UUID {
        let id = UUID()
        observers[id] = observer
        return id
    }

    public func removeObserver(_ id: UUID) { observers[id] = nil }
}

/// 未接入实现：Core 文件迁入前如实占位（GitHub 429 限流期间
/// 字段级核对未完成，见 MIGRATION-2 台账），不编造数据。
public struct UnavailableTiebaCoreService: TiebaCoreService {
    public init() {}
    private var error: TiebaError { .unsupported("贴吧核心接口迁入中") }

    public func accountSummary() async -> TiebaAccountSummary {
        await TiebaAccountHost.shared.current()
    }
    public func validateLogin() async throws -> TiebaAccountSummary { throw error }
    public func logout() async throws { await TiebaAccountHost.shared.clear() }
    public func followedForums() async throws -> [TiebaForumSummary] { [] }
    public func forumThreads(forumID: Int64, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> { throw error }
    public func aggregateThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> { throw error }
    public func followingForumsThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> { throw TiebaError.notLoggedIn }
    public func threadDetail(threadID: Int64) async throws -> TiebaThreadDetail { throw error }
    public func threadPosts(threadID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> { throw error }
    public func subposts(threadID: Int64, postID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> { throw error }
    public func searchThreads(keyword: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> { throw error }
    public func setThreadLiked(threadID: Int64, liked: Bool) async throws { throw error }
    public func setThreadCollected(threadID: Int64, collected: Bool) async throws { throw error }
    public func setFollowingAuthor(portrait: String, following: Bool) async throws { throw error }
}
