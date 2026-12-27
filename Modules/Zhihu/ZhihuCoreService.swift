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

    // batch14 独有功能迁入（REVIEW-XIAOBAI 独有段：修好不删）。
    // 账号要求如实抛错：在线历史/我的收藏夹/关注问题未登录
    // 抛 notLoggedIn，不返回空列表假成功；本机历史与屏蔽
    // 名单是本机数据，不要求登录。
    func localHistory() async -> [ZhihuLocalHistoryEntry]
    func removeLocalHistory(id: String) async
    func clearLocalHistory() async
    func onlineHistory(cursor: String?) async throws -> ZhihuPage<ZhihuOnlineHistoryEntry>
    func deleteOnlineHistory(contentToken: String, contentType: String) async throws
    /// profileKey nil = 我的收藏夹（须登录）；非 nil = TA 的
    /// 公开收藏夹（游客可试，私密/无权限由服务端报错透传）。
    func collections(profileKey: String?, cursor: String?) async throws -> ZhihuPage<ZhihuCollectionInfo>
    func collectionItems(collectionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary>
    /// 解析可播放 mp4 地址（最高码率）；解析不到抛错，
    /// 不返回网页地址冒充可播放。
    func videoPlaybackURL(videoID: String, contentID: String, contentType: String) async throws -> URL
    func setFollowingQuestion(questionID: String, following: Bool) async throws
    /// 问题回答列表（连续阅读续拉）；cursor 为 paging.next。
    func questionAnswers(questionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary>
    func blocklist() async -> ZhihuBlocklist
    func addBlockedKeyword(_ keyword: String) async throws
    func removeBlockedKeyword(_ keyword: String) async
    func blockAuthor(id: String, name: String) async throws
    func unblockAuthor(id: String) async
    /// batch32：热搜词（搜索热榜知乎段，旧 hotSearchWords）。
    func hotSearchWords() async throws -> [String]
    /// batch32：我关注的问题（关注页知乎段，须登录）。
    func followedQuestions() async throws -> [ZhihuFollowedQuestion]
    /// batch37：作者资料/发布/联系人/私信（Core people/
    /// memberContent 已有，联系人/私信走网页端点）。
    func authorProfile(profileKey: String) async throws -> ZhihuAuthorProfile
    func authorPosts(profileKey: String, cursor: String?)
        async throws -> ZhihuPage<ZhihuItemSummary>
    func contacts(profileKey: String, followers: Bool, cursor: String?)
        async throws -> ZhihuPage<ZhihuAuthorSummary>
    func sendDirectMessage(receiverID: String, text: String) async throws
}

public extension ZhihuCoreService {
    func hotSearchWords() async throws -> [String] {
        throw ZhihuError.unsupported("知乎热搜接口未接入")
    }
    func followedQuestions() async throws -> [ZhihuFollowedQuestion] {
        throw ZhihuError.unsupported("知乎关注问题接口未接入")
    }
    func authorProfile(profileKey: String) async throws -> ZhihuAuthorProfile {
        throw ZhihuError.unsupported("知乎作者资料接口未接入")
    }
    func authorPosts(profileKey: String, cursor: String?)
        async throws -> ZhihuPage<ZhihuItemSummary> {
        throw ZhihuError.unsupported("知乎作者发布接口未接入")
    }
    func contacts(profileKey: String, followers: Bool, cursor: String?)
        async throws -> ZhihuPage<ZhihuAuthorSummary> {
        throw ZhihuError.unsupported("知乎联系人列表接口未接入")
    }
    func sendDirectMessage(receiverID: String, text: String) async throws {
        throw ZhihuError.unsupported("知乎私信接口未接入")
    }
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
    // batch14：占位实现同样如实抛错/空，不假成功。
    public func localHistory() async -> [ZhihuLocalHistoryEntry] { [] }
    public func removeLocalHistory(id: String) async {}
    public func clearLocalHistory() async {}
    public func onlineHistory(cursor: String?) async throws -> ZhihuPage<ZhihuOnlineHistoryEntry> { throw ZhihuError.notLoggedIn }
    public func deleteOnlineHistory(contentToken: String, contentType: String) async throws { throw ZhihuError.notLoggedIn }
    public func collections(profileKey: String?, cursor: String?) async throws -> ZhihuPage<ZhihuCollectionInfo> { throw error }
    public func collectionItems(collectionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> { throw error }
    public func videoPlaybackURL(videoID: String, contentID: String, contentType: String) async throws -> URL { throw error }
    public func setFollowingQuestion(questionID: String, following: Bool) async throws { throw ZhihuError.notLoggedIn }
    public func questionAnswers(questionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> { throw error }
    public func blocklist() async -> ZhihuBlocklist { ZhihuBlocklist() }
    public func addBlockedKeyword(_ keyword: String) async throws { throw error }
    public func removeBlockedKeyword(_ keyword: String) async {}
    public func blockAuthor(id: String, name: String) async throws { throw error }
    public func unblockAuthor(id: String) async {}
}
