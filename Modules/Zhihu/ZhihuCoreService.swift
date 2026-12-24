import Foundation

// 知乎核心链路协议（批次3）：对照 ZhihuContentInterface.swift
// feedPage/searchPage/detail/commentsPage/childComments/vote/
// favoriteFolders/setFavorite/authorProfile/setFollowing 签名收敛。
// 无发布接口：postComment/createFavoriteFolder 不迁移（收藏只切换
// 已有收藏夹）。实现由 Core（ZhihuClient/API/Signature/AccountStore）
// 迁入后提供；本批次落协议+账号宿主+如实占位。

public protocol ZhihuCoreService: Sendable {
    func accountSummary() async -> ZhihuAccountSummary
    func validateLogin() async throws -> ZhihuAccountSummary
    func logout() async throws

    func feed(surface: ZhihuFeedSurface, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary>
    func search(query: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary>
    func detail(id: String) async throws -> ZhihuDetailSummary
    func comments(id: String, cursor: String?, hot: Bool) async throws -> ZhihuPage<ZhihuCommentSummary>
    func childComments(commentID: String) async throws -> [ZhihuCommentSummary]

    // 写操作仅用户点击触发。
    func setVote(id: String, state: Int) async throws -> Int?
    func setCommentLiked(commentID: String, liked: Bool) async throws
    func favoriteFolders(id: String) async throws -> [ZhihuFavoriteFolder]
    func setFavorite(id: String, folderID: String, add: Bool) async throws
    func setFollowingAuthor(profileKey: String, following: Bool) async throws
}

/// 账号宿主：对照 AccountStore（@MainActor @Observable 单例 +
/// z_c0 cookie 判定登录），Swift6 化为 actor 只存快照；凭据/cookie
/// 由 Core 迁入后独立存储，不入仓、不进统一层。
public actor ZhihuAccountHost {
    public static let shared = ZhihuAccountHost()
    private var summary = ZhihuAccountSummary()
    private var observers: [UUID: @Sendable (ZhihuAccountSummary) -> Void] = [:]
    public init() {}
    public func current() -> ZhihuAccountSummary { summary }
    public func update(_ s: ZhihuAccountSummary) {
        summary = s
        for o in observers.values { o(s) }
    }
    public func clear() { update(ZhihuAccountSummary()) }
    @discardableResult
    public func addObserver(_ o: @escaping @Sendable (ZhihuAccountSummary) -> Void) -> UUID {
        let id = UUID(); observers[id] = o; return id
    }
    public func removeObserver(_ id: UUID) { observers[id] = nil }
}

public struct UnavailableZhihuCoreService: ZhihuCoreService {
    public init() {}
    private var error: ZhihuError { .unsupported("知乎核心接口迁入中") }
    public func accountSummary() async -> ZhihuAccountSummary {
        await ZhihuAccountHost.shared.current()
    }
    public func validateLogin() async throws -> ZhihuAccountSummary { throw error }
    public func logout() async throws { await ZhihuAccountHost.shared.clear() }
    public func feed(surface: ZhihuFeedSurface, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        if surface == .following { throw ZhihuError.notLoggedIn }
        throw error
    }
    public func search(query: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> { throw error }
    public func detail(id: String) async throws -> ZhihuDetailSummary { throw error }
    public func comments(id: String, cursor: String?, hot: Bool) async throws -> ZhihuPage<ZhihuCommentSummary> { throw error }
    public func childComments(commentID: String) async throws -> [ZhihuCommentSummary] { throw error }
    public func setVote(id: String, state: Int) async throws -> Int? { throw error }
    public func setCommentLiked(commentID: String, liked: Bool) async throws { throw error }
    public func favoriteFolders(id: String) async throws -> [ZhihuFavoriteFolder] { throw error }
    public func setFavorite(id: String, folderID: String, add: Bool) async throws { throw error }
    public func setFollowingAuthor(profileKey: String, following: Bool) async throws { throw error }
}
