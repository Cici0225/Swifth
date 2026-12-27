import Combine
import Foundation
import OSLog

/// run47 第12项调试打点：详情 PbPage forum 回填前记录原值，
/// 真机一次定性「服务端未下发」还是「下发了但被丢」。
/// Console.app 按 subsystem/category 过滤；只记公开吧信息。
private let tiebaForumCardLogger = Logger(
    subsystem: "come.swifth.com", category: "TiebaForumCard")

// 贴吧 Core 真实现（batch14 路A）：实现 TiebaCoreService 协议，
// 替代 UnavailableTiebaCoreService 占位（Provider 改构造注入本实现，
// Unavailable 下线删除，见 NOTES.md）。
//
// 装配定死（E-11/E-13/D-01）：
// - 账号真相源只有 AccountStore（Keychain 单源；旧数据迁移链按
//   VERIFY E-16 不装配，新 Bundle ID 无旧数据可迁），引擎只做内存
//   缓存投影，禁止双写。batch2 TiebaAccountHost 已删除。
// - API Session 为 ephemeral + httpCookieStorage=nil + 重定向仅
//   *.baidu.com https 的 GET/HEAD（TiebaHTTPClient.live()），凭据只
//   经请求字段/显式 Cookie 头发送，不落共享 Cookie 存储。
// - 状态收进 @MainActor 引擎（对齐知乎 ZhihuCoreEngine 形态）：
//   AccountStore/LogoutCoordinator/SessionExpirationMonitor 均
//   MainActor 隔离；TiebaAPIService 标 Sendable 后 API 值可跨域调用。
// - 登出写屏障所有者是引擎状态机（E-07）：登出开始阻断新写并等
//   在途写结束，登出成功保持阻断直至下次登录成功释放，登出失败
//   且账号仍有效时恢复，半登出（账号已清）保持阻断。
// 无发布/签到/消息接口。未编译（本机无工具链），见 NOTES.md。

public struct TiebaLiveCoreService: TiebaCoreService {
    public init() {}

    public func accountSummary() async -> TiebaAccountSummary {
        await TiebaLiveEngine.shared.accountSummary()
    }

    public func validateLogin() async throws -> TiebaAccountSummary {
        try await TiebaLiveEngine.shared.validateLogin()
    }

    public func logout() async throws {
        try await TiebaLiveEngine.shared.logout()
    }

    public func followedForums() async throws -> [TiebaForumSummary] {
        try await TiebaLiveEngine.shared.followedForums()
    }

    public func forumThreads(forumID: Int64, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.forumThreads(forumID: forumID, forumName: forumName, cursor: cursor)
    }

    public func aggregateThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.aggregateThreads(cursor: cursor)
    }

    public func followingForumsThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        // E-04 定案：Core 无关注流接口，抛 unsupported，统一层隐藏
        // following 模式；禁止扇出编造分页语义。
        throw TiebaError.unsupported("贴吧关注流未接入")
    }

    public func threadDetail(threadID: Int64) async throws -> TiebaThreadDetail {
        try await TiebaLiveEngine.shared.threadDetail(threadID: threadID)
    }

    public func threadPosts(threadID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> {
        try await TiebaLiveEngine.shared.threadPosts(threadID: threadID, cursor: cursor)
    }

    public func subposts(threadID: Int64, forumID: Int64?, postID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> {
        try await TiebaLiveEngine.shared.subposts(
            threadID: threadID, forumID: forumID, postID: postID, cursor: cursor)
    }

    public func searchThreads(keyword: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.searchThreads(keyword: keyword, cursor: cursor)
    }

    /// batch59 补充14：吧内限定搜索（fname 真限定）。
    public func searchThreads(keyword: String, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.searchThreads(
            keyword: keyword, forumName: forumName, cursor: cursor)
    }

    public func setThreadLiked(threadID: Int64, firstPostID: Int64, liked: Bool) async throws {
        try await TiebaLiveEngine.shared.setThreadLiked(
            threadID: threadID, firstPostID: firstPostID, liked: liked)
    }

    public func setThreadCollected(threadID: Int64, firstPostID: Int64, collected: Bool) async throws {
        try await TiebaLiveEngine.shared.setThreadCollected(
            threadID: threadID, firstPostID: firstPostID, collected: collected)
    }

    public func setFollowingAuthor(portrait: String, following: Bool) async throws {
        try await TiebaLiveEngine.shared.setFollowingAuthor(portrait: portrait, following: following)
    }

    public func signForum(name: String) async throws -> String {
        try await TiebaLiveEngine.shared.signForum(name: name)
    }

    public func forumFollowed(forumID: Int64,
                              forumName: String) async throws -> Bool {
        try await TiebaLiveEngine.shared.forumFollowed(
            forumID: forumID, forumName: forumName)
    }

    public func setForumFollowed(forumID: Int64, forumName: String,
                                 followed: Bool) async throws -> Bool {
        try await TiebaLiveEngine.shared.setForumFollowed(
            forumID: forumID, forumName: forumName, followed: followed)
    }

    public func authorProfile(userID: Int64, name: String,
                              portrait: String?)
        async throws -> TiebaAuthorProfile {
        try await TiebaLiveEngine.shared.authorProfile(
            userID: userID, name: name, portrait: portrait)
    }

    public func authorThreads(userID: Int64, cursor: String?)
        async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.authorThreads(
            userID: userID, cursor: cursor)
    }

    public func contacts(userID: Int64, followers: Bool,
                         cursor: String?)
        async throws -> TiebaPage<TiebaAuthorSummary> {
        try await TiebaLiveEngine.shared.contacts(
            userID: userID, followers: followers, cursor: cursor)
    }

    /// batch59（反馈7）：账号收藏列表。
    public func accountFavorites(cursor: String?)
        async throws -> TiebaPage<TiebaThreadSummary> {
        try await TiebaLiveEngine.shared.accountFavorites(
            cursor: cursor)
    }

    /// batch59（反馈8）：拉黑/取消拉黑用户。
    public func setAuthorBlocked(portrait: String?, userID: Int64,
                                 name: String, blocked: Bool) async throws {
        try await TiebaLiveEngine.shared.setAuthorBlocked(
            portrait: portrait, userID: userID,
            name: name, blocked: blocked)
    }

    /// batch32：贴吧官方热议话题榜（旧 Swift
    /// TiebaEntry.hotTopics 原样端点，匿名可达、2026-12-23
    /// 实测）；失败抛错，壳层如实显失败不冒充。
    public func hotTopics() async throws -> [TiebaHotTopic] {
        var request = URLRequest(
            url: URL(string: "https://tieba.baidu.com/hottopic/browse/topicList")!)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
            forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        struct Response: Decodable {
            struct Payload: Decodable {
                struct Bang: Decodable {
                    struct Item: Decodable {
                        let topic_id: Int64
                        let topic_name: String
                        let discuss_num: Int?
                    }
                    let topic_list: [Item]
                }
                let bang_topic: Bang
            }
            let data: Payload
        }
        return try JSONDecoder().decode(Response.self, from: data)
            .data.bang_topic.topic_list
            .map { TiebaHotTopic(id: $0.topic_id, name: $0.topic_name,
                                 discussNum: $0.discuss_num ?? 0) }
    }
}

@MainActor
final class TiebaLiveEngine {
    static let shared = TiebaLiveEngine()

    private let accountStore: AccountStore
    private let api: SessionMonitoringTiebaAPI
    private let monitor: SessionExpirationMonitor
    private var logoutCoordinator: LogoutCoordinator?
    private var cancellables: Set<AnyCancellable> = []

    /// AccountStore 的内存投影（非真相源）：loaded=false 表示尚未读过。
    private var cachedAccount: Account?
    private var accountLoaded = false
    /// 写屏障：true 时拒绝新写操作（登出中/已登出/会话过期后）。
    private var writesBlocked = false
    /// 在途写/登录校验/登录保存计数：登出与过期清理须等其结束，
    /// 防旧流程在 clear 之后把账号写回（复活已登出账号）。
    private var inFlightWrites = 0
    private var logoutInProgress = false
    /// 账号代次：登出/过期/登录切换时递增，防旧流程回写新状态。
    private var authGeneration = 0
    private var expiringSession: AccountSessionIdentity?

    private init() {
        // batch52（反馈1）：首次安装清理接线。此前
        // FreshInstallCredentialCleanup 从未调用，钥匙串
        // 残留凭据卸载重装/换 bundle 后仍被读出已登录。
        // 新容器首启：凭据创建早于容器创建即上次安装
        // 残留，清除；同 bundle 升级哨兵已在直接跳过，
        // 不误清已登录。判定失败（deferred）时凭据本
        // 进程不可读，新登录替换后才解锁并写哨兵。
        let keychain = KeychainAccountStoreService()
        let cleanup = FreshInstallCredentialCleanup(
            defaults: .standard,
            storedCredentialCreationState: {
                try keychain.storedItemCreationState()
            },
            sandboxCreationDate: {
                let documents = FileManager.default.urls(
                    for: .documentDirectory, in: .userDomainMask)[0]
                let attributes = try FileManager.default
                    .attributesOfItem(atPath: documents.path)
                guard let date = attributes[.creationDate] as? Date
                else { throw KeychainError.invalidItemAttributes }
                return date
            },
            clearStoredCredentials: {
                try keychain.deleteStoredItem()
            })
        if cleanup.runIfNeeded() == .deferred {
            accountStore = AccountStore(
                service: DeferredFreshInstallAccountStoreService(
                    keychain: keychain,
                    markCleanupCompleted: {
                        FreshInstallCredentialCleanup.markCompleted(
                            in: .standard)
                    }))
        } else {
            accountStore = AccountStore(service: keychain)
        }
        monitor = SessionExpirationMonitor()
        api = SessionMonitoringTiebaAPI(
            base: TiebaAPI(client: .live(), requestBuilder: .live()),
            monitor: monitor
        )
        monitor.expiredSessions
            .sink { [weak self] session in
                Task { @MainActor in
                    self?.handleExpiredSession(session)
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - 账号

    func accountSummary() async -> TiebaAccountSummary {
        // 协议非 throws：读不到账号（无账号/凭据损坏已清/Keychain
        // 故障）一律回未登录快照，故障细节由 validateLogin 暴露（E-12）。
        do {
            guard let account = try await loadAccount() else {
                return TiebaAccountSummary()
            }
            return TiebaLiveMapping.accountSummary(account)
        } catch {
            return TiebaAccountSummary()
        }
    }

    func validateLogin() async throws -> TiebaAccountSummary {
        guard logoutInProgress == false else { throw TiebaError.sessionExpired }
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        let account = try await requireAccount()
        let generation = authGeneration
        let refreshed: Account
        do {
            refreshed = try await api.validateLogin(cookies: BaiduCookies(
                bduss: account.bduss, stoken: account.stoken, baiduID: account.baiduID))
        } catch {
            if isSessionExpired(error) {
                await clearLocalSession(expectedSession: account.sessionIdentity, waitForMutations: false)
                throw TiebaError.sessionExpired
            }
            throw mapped(error)
        }
        guard generation == authGeneration else { throw TiebaError.sessionExpired }
        do {
            try await accountStore.save(refreshed)
        } catch {
            throw mapped(error)
        }
        cachedAccount = refreshed
        accountLoaded = true
        writesBlocked = false
        return TiebaLiveMapping.accountSummary(refreshed)
    }

    /// 登录宿主专用（内部）：WebView 拿到 Cookie 后先服务端校验、
    /// 校验通过才 save；任一步失败都不落盘、不假成功（E-06）。
    func completeLogin(cookies: BaiduCookies) async throws -> TiebaAccountSummary {
        guard logoutInProgress == false else { throw TiebaError.sessionExpired }
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        let generation = authGeneration
        let account: Account
        do {
            account = try await api.validateLogin(cookies: cookies)
        } catch {
            throw mapped(error)
        }
        // 校验期间发生了登出/过期/换号：旧登录结果不得回写。
        guard generation == authGeneration else { throw TiebaError.sessionExpired }
        do {
            try await accountStore.save(account)
        } catch {
            throw mapped(error)
        }
        authGeneration += 1
        cachedAccount = account
        accountLoaded = true
        writesBlocked = false
        return TiebaLiveMapping.accountSummary(account)
    }

    func logout() async throws {
        guard logoutInProgress == false else {
            throw TiebaError.unsupported("正在退出登录")
        }
        logoutInProgress = true
        defer { logoutInProgress = false }
        let coordinator = makeLogoutCoordinator()
        do {
            try await coordinator.logOut()
        } catch {
            // 半登出兜底（E-07）：artifact 可能已部分清除。以
            // AccountStore 实况为准：账号已没了就保持阻断并清投影，
            // 账号还在才恢复写屏障（coordinator 的 end 闭包已先行
            // 释放，此处按实况纠正）。
            accountLoaded = false
            if let remaining = (try? await loadAccount()) ?? nil {
                cachedAccount = remaining
                writesBlocked = false
            } else {
                cachedAccount = nil
                accountLoaded = true
                writesBlocked = true
                authGeneration += 1
            }
            throw mapped(error)
        }
        cachedAccount = nil
        accountLoaded = true
        // 登出成功保持阻断（coordinator 不调 end），下次登录成功释放。
        writesBlocked = true
        authGeneration += 1
    }

    private func makeLogoutCoordinator() -> LogoutCoordinator {
        if let logoutCoordinator { return logoutCoordinator }
        let coordinator = LogoutCoordinator(
            accountStore: accountStore,
            beginWriteInvalidation: { [weak self] in
                await self?.beginWriteInvalidation()
            },
            endWriteInvalidation: { [weak self] in
                self?.endWriteInvalidationAfterFailure()
            }
        )
        logoutCoordinator = coordinator
        return coordinator
    }

    private func beginWriteInvalidation() async {
        authGeneration += 1
        writesBlocked = true
        // 等在途写结束再清 artifact，避免写请求带着旧凭据在登出后
        // 落地。写请求有 Session 超时上限（30s），不会无限等；
        // 登出任务被取消时提前退出，清理步骤会抛 CancellationError。
        while inFlightWrites > 0, Task.isCancelled == false {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func endWriteInvalidationAfterFailure() {
        // 仅登出失败路径调用；logout() 的 catch 会按账号实况再纠正，
        // 半登出时重新阻断。
        writesBlocked = false
    }

    private func handleExpiredSession(_ session: AccountSessionIdentity) {
        guard SessionExpirationHandlingPolicy.shouldHandle(
            reportedSession: session,
            currentAccount: cachedAccount,
            expiringSession: expiringSession
        ) else { return }
        expiringSession = session
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.clearLocalSession(expectedSession: session)
            self.expiringSession = nil
        }
    }

    /// 会话失效的本地处置：清 Keychain 账号 + 投影 + 阻断写。
    /// 不清 URLCache.shared（E-15：会波及知乎/微博），登录 WebView
    /// 本身是非持久化 store；遗留 WebKit 数据由登出路径清理。
    private func clearLocalSession(
        expectedSession: AccountSessionIdentity? = nil,
        waitForMutations: Bool = true
    ) async {
        if waitForMutations {
            while inFlightWrites > 0, Task.isCancelled == false {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        // 等待期间若已换号登录，旧会话的过期清理不得删新账号。
        if let expectedSession,
           cachedAccount?.sessionIdentity != expectedSession {
            return
        }
        try? await accountStore.clear()
        cachedAccount = nil
        accountLoaded = true
        writesBlocked = true
        authGeneration += 1
    }

    // MARK: - 读

    func followedForums() async throws -> [TiebaForumSummary] {
        let account = try await requireAccount()
        do {
            return try await api.followedForums(account: account)
                .map(TiebaLiveMapping.forum)
        } catch {
            throw mapped(error)
        }
    }

    func signForum(name: String) async throws -> String {
        let account = try await requireAccount()
        do {
            return try await api.signForum(account: account, forumName: name)
        } catch {
            throw mapped(error)
        }
    }

    // batch33：吧关注态/关注/取关。Forum 只需 id+name
    // （id 缺失时 Core 按吧名解析 fid），其余字段不编造。
    func forumFollowed(forumID: Int64,
                       forumName: String) async throws -> Bool {
        let account = try await requireAccount()
        do {
            return try await api.forumMembership(
                account: account,
                forum: Forum(id: forumID, name: forumName,
                             displayName: forumName, avatarURL: nil,
                             memberCount: 0, threadCount: 0)).isFollowed
        } catch {
            throw mapped(error)
        }
    }

    func setForumFollowed(forumID: Int64, forumName: String,
                          followed: Bool) async throws -> Bool {
        let account = try await requireAccount()
        do {
            return try await api.setForumFollowed(
                account: account,
                forum: Forum(id: forumID, name: forumName,
                             displayName: forumName, avatarURL: nil,
                             memberCount: 0, threadCount: 0),
                followed: followed).isFollowed
        } catch {
            throw mapped(error)
        }
    }

    func forumThreads(forumID: Int64, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        let name = forumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else {
            throw TiebaError.unsupported("缺少吧名，无法加载帖子列表")
        }
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        let threads: [ThreadSummary]
        do {
            // Core forumThreads 只用吧名（forumID 仅回填映射缺失项）；
            // 有账号走 Protobuf、无账号/解码失败兜底 Form（E-18 登记）。
            threads = try await api.forumThreads(account: account, forumName: name, page: page, category: .replyTime)
        } catch {
            throw mapped(error)
        }
        let items = threads.map { thread -> TiebaThreadSummary in
            var summary = TiebaLiveMapping.threadSummary(thread)
            if summary.forumID == nil, forumID > 0 { summary.forumID = forumID }
            if summary.forumName == nil { summary.forumName = name }
            return summary
        }
        return Self.listPage(items: items, requestedPage: page)
    }

    func aggregateThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        let threads: [ThreadSummary]
        do {
            // loadType 语义上游未登记：按 forumThreads 同款约定
            // 首页=1、翻页=2（真机验证项，见 NOTES.md）。
            threads = try await api.personalizedThreads(
                account: account, page: page, loadType: page == 1 ? 1 : 2)
        } catch {
            throw mapped(error)
        }
        return Self.listPage(
            items: threads.map { TiebaLiveMapping.threadSummary($0) },
            requestedPage: page)
    }

    func threadDetail(threadID: Int64) async throws -> TiebaThreadDetail {
        guard threadID > 0 else { throw TiebaError.unsupported("帖子 ID 无效") }
        let account = try await loadAccount()
        let page: ThreadPage
        do {
            page = try await api.threadPage(account: account, threadID: threadID, page: 1, forumID: nil, postID: nil, seeLz: false, sortType: .ascending)
        } catch {
            throw mapped(error)
        }
        var summary = TiebaLiveMapping.threadSummary(page.thread, isCollected: page.isCollected)
        if summary.forumID == nil, page.forum.id > 0 { summary.forumID = page.forum.id }
        if summary.forumName == nil, page.forum.name.isEmpty == false {
            summary.forumName = page.forum.name
        }
        // run47 第12项打点：回填前记录 PbPage forum 原值与
        // feed 映射带入值，区分字段未下发/为 0/头像为空。
        tiebaForumCardLogger.debug(
            """
            threadDetail forum backfill threadID=\(threadID, privacy: .public) \
            pageForum id=\(page.forum.id, privacy: .public) \
            name=\(page.forum.name, privacy: .public) \
            avatar=\(page.forum.avatarURL?.absoluteString ?? "nil", privacy: .public) \
            memberCount=\(page.forum.memberCount, privacy: .public) \
            threadCount=\(page.forum.threadCount, privacy: .public) \
            summaryBefore avatar=\(summary.forumAvatarURL?.absoluteString ?? "nil", privacy: .public) \
            memberCount=\(summary.forumMemberCount ?? -1, privacy: .public) \
            threadCount=\(summary.forumThreadCount ?? -1, privacy: .public)
            """)
        // batch17：吧卡统计/头像详情响应已有，不再丢弃。
        if page.forum.memberCount > 0 { summary.forumMemberCount = page.forum.memberCount }
        if page.forum.threadCount > 0 { summary.forumThreadCount = page.forum.threadCount }
        if summary.forumAvatarURL == nil { summary.forumAvatarURL = page.forum.avatarURL }
        let mainPost = page.mainPost ?? page.posts.first { $0.floor == 1 }
        if summary.firstPostID == nil, let mainPost {
            summary.firstPostID = Int64(exactly: mainPost.id)
        }
        return TiebaThreadDetail(
            summary: summary,
            firstPost: mainPost.map(TiebaLiveMapping.post))
    }

    func threadPosts(threadID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> {
        guard threadID > 0 else { throw TiebaError.unsupported("帖子 ID 无效") }
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        let threadPage: ThreadPage
        do {
            threadPage = try await api.threadPage(account: account, threadID: threadID, page: page, forumID: nil, postID: nil, seeLz: false, sortType: .ascending)
        } catch {
            throw mapped(error)
        }
        // 主楼（1 楼）已在详情正文呈现，评论列表只回回复楼，避免重复。
        let items = threadPage.posts
            .filter { $0.floor != 1 } // batch17：只滤主楼，未知楼层 0 保留
            .map(TiebaLiveMapping.post)
        // ThreadPage 自带服务端 hasMore（PostMapper 由 data.page 填充），
        // 直接映射，不用条数猜（E-05 已解除部分）。
        return TiebaPage(
            items: items,
            nextCursor: TiebaCursor.nextPageCursor(current: page, hasMore: threadPage.hasMore),
            hasMore: threadPage.hasMore)
    }

    func subposts(threadID: Int64, forumID: Int64?, postID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost> {
        guard threadID > 0, postID > 0 else {
            throw TiebaError.unsupported("帖子或楼层 ID 无效")
        }
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        var resolvedForumID = forumID ?? 0
        if resolvedForumID <= 0 {
            // forumID 缺失时先取详情页拿 forum.id（多一次请求，仅缺失时），
            // 禁止传 0 编造（E-03 定案）。
            do {
                let detail = try await api.threadPage(account: account, threadID: threadID, page: 1, forumID: nil, postID: nil, seeLz: false, sortType: .ascending)
                resolvedForumID = detail.forum.id
            } catch {
                throw mapped(error)
            }
        }
        guard resolvedForumID > 0 else {
            throw TiebaError.unsupported("未能确认贴吧 ID，无法加载楼中楼")
        }
        let subposts: [Subpost]
        do {
            subposts = try await api.subposts(
                account: account,
                threadID: threadID,
                postID: UInt64(postID),
                forumID: resolvedForumID,
                page: page,
                subpostID: 0)
        } catch {
            throw mapped(error)
        }
        return Self.listPage(
            items: subposts.map { TiebaLiveMapping.subpost($0, threadID: threadID) },
            requestedPage: page)
    }

    func searchThreads(keyword: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        try await searchThreads(keyword: keyword, forumName: nil, cursor: cursor)
    }

    /// batch59 补充14：forumName 非空走吧内限定搜索
    /// （Core fname 参数），nil 为全站搜索原口径。
    func searchThreads(keyword: String, forumName: String?, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary> {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return TiebaPage() }
        let page = try Self.page(from: cursor)
        let result: SearchResultsPage
        do {
            result = try await api.searchThreads(keyword: trimmed, page: page, sortType: 5, filterType: 2, forumName: forumName, pageSize: 30)
        } catch {
            throw mapped(error)
        }
        // SearchResultsPage 自带服务端 hasMore，直接映射（E-05）。
        return TiebaPage(
            items: result.results.map(TiebaLiveMapping.threadSummary),
            nextCursor: TiebaCursor.nextPageCursor(current: page, hasMore: result.hasMore),
            hasMore: result.hasMore)
    }

    // batch37：作者主页三件套直达 Core 既有接口。
    func authorProfile(userID: Int64, name: String,
                       portrait: String?) async throws -> TiebaAuthorProfile {
        guard userID > 0 || !(portrait ?? "").isEmpty else {
            throw TiebaError.unsupported("缺少贴吧作者标识")
        }
        let account = try await loadAccount()
        do {
            let profile = try await api.userProfile(
                account: account,
                user: UserSummary(id: userID, name: name,
                                  displayName: name,
                                  portrait: portrait ?? ""))
            return TiebaAuthorProfile(
                author: TiebaLiveMapping.author(profile.user),
                intro: profile.intro,
                followingCount: profile.followingCount,
                followerCount: profile.followerCount,
                threadCount: profile.threadCount,
                isFollowed: profile.isFollowed)
        } catch { throw mapped(error) }
    }

    func authorThreads(userID: Int64, cursor: String?)
        async throws -> TiebaPage<TiebaThreadSummary> {
        guard userID > 0 else {
            throw TiebaError.unsupported("缺少贴吧作者标识")
        }
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        do {
            let result = try await api.userThreads(
                account: account, userID: userID, page: page)
            return TiebaPage(
                items: result.threads.map {
                    TiebaLiveMapping.threadSummary($0)
                },
                nextCursor: TiebaCursor.nextPageCursor(
                    current: page, hasMore: result.hasMore),
                hasMore: result.hasMore)
        } catch { throw mapped(error) }
    }

    func contacts(userID: Int64, followers: Bool, cursor: String?)
        async throws -> TiebaPage<TiebaAuthorSummary> {
        guard userID > 0 else {
            throw TiebaError.unsupported("缺少贴吧作者标识")
        }
        let page = try Self.page(from: cursor)
        let account = try await loadAccount()
        do {
            let result = try await api.userRelationships(
                account: account, userID: userID,
                kind: followers ? .followers : .following, page: page)
            return TiebaPage(
                items: result.users.map(TiebaLiveMapping.author),
                nextCursor: TiebaCursor.nextPageCursor(
                    current: page, hasMore: result.hasMore),
                hasMore: result.hasMore)
        } catch { throw mapped(error) }
    }

    // MARK: - 写（仅用户点击触发；屏障+账号+参数三重守卫）

    func setThreadLiked(threadID: Int64, firstPostID: Int64, liked: Bool) async throws {
        guard threadID > 0, firstPostID > 0 else {
            throw TiebaError.unsupported("缺少主楼 ID，请先打开帖子详情")
        }
        let account = try await requireWritableAccount()
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        do {
            // objectType=.thread 写死在实现层，不外露 Core 枚举；
            // firstPostID 满足 Core likeFields 的 postID>0 守卫。
            try await api.setPostLiked(
                account: account,
                threadID: threadID,
                postID: UInt64(firstPostID),
                objectType: .thread,
                liked: liked)
        } catch {
            throw mapped(error)
        }
    }

    func setThreadCollected(threadID: Int64, firstPostID: Int64, collected: Bool) async throws {
        guard threadID > 0, firstPostID > 0 else {
            throw TiebaError.unsupported("缺少主楼 ID，请先打开帖子详情")
        }
        let account = try await requireWritableAccount()
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        do {
            // firstPostID 作收藏标记楼层（collect_mark_pid），
            // 从主楼收藏与官方客户端行为一致。
            try await api.setAccountThreadFavorite(
                account: account,
                threadID: threadID,
                postID: UInt64(firstPostID),
                favorited: collected)
        } catch {
            throw mapped(error)
        }
    }

    /// batch59（反馈7）：账号收藏列表（Core
    /// accountThreadFavorites 已有）。收藏条目只有
    /// 标题/吧/作者名/回复数/最后回复时间，映射为
    /// 摘要帖（正文空、点开详情拉全文）；createdAt
    /// 用最后回复时间仅作列表排序参考，标注在
    /// Provider 层由收藏页说明。markedPostID 作
    /// firstPostID，取消收藏可直接走收藏写接口。
    func accountFavorites(cursor: String?)
        async throws -> TiebaPage<TiebaThreadSummary> {
        let page = try Self.page(from: cursor)
        let account = try await requireAccount()
        do {
            let result = try await api.accountThreadFavorites(
                account: account, page: page)
            let items = result.favorites.map { favorite in
                TiebaThreadSummary(
                    id: favorite.threadID,
                    firstPostID: favorite.markedPostID
                        .flatMap { Int64(exactly: $0) },
                    forumID: favorite.forumID > 0
                        ? favorite.forumID : nil,
                    forumName: favorite.forumName.isEmpty
                        ? nil : favorite.forumName,
                    title: favorite.title,
                    author: TiebaAuthorSummary(
                        id: 0, name: favorite.authorDisplayName),
                    createdAt: favorite.lastReplyAt,
                    replyCount: favorite.replyCount,
                    isCollected: true,
                    imageURLs: [])
            }
            return TiebaPage(
                items: items,
                nextCursor: TiebaCursor.nextPageCursor(
                    current: page, hasMore: result.hasMore),
                hasMore: result.hasMore)
        } catch { throw mapped(error) }
    }

    /// batch59（反馈8）：拉黑/取消拉黑（防御式多候选
    /// 端点在 TiebaSocialAPI，全部失败如实抛错）。
    func setAuthorBlocked(portrait: String?, userID: Int64,
                          name: String, blocked: Bool) async throws {
        let account = try await requireWritableAccount()
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        do {
            try await api.setUserBlocked(
                account: account, portrait: portrait,
                userID: userID, name: name, blocked: blocked)
        } catch {
            throw mapped(error)
        }
    }

    func setFollowingAuthor(portrait: String, following: Bool) async throws {
        let trimmed = portrait.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            throw TiebaError.unsupported("贴吧关注需要 portrait")
        }
        let account = try await requireWritableAccount()
        inFlightWrites += 1
        defer { inFlightWrites -= 1 }
        do {
            try await api.setUserFollowed(account: account, portrait: trimmed, followed: following)
        } catch {
            throw mapped(error)
        }
    }

    // MARK: - 内部工具

    /// 读账号投影/真相源。凭据损坏（store 已自清）按未登录处理；
    /// Keychain 等存储故障如实抛错，不冒充未登录掩盖故障（E-12）。
    private func loadAccount() async throws -> Account? {
        if accountLoaded { return cachedAccount }
        do {
            let account = try await accountStore.load()
            cachedAccount = account
            accountLoaded = true
            return account
        } catch let storeError as AccountStoreError where storeError == .invalidCredentials {
            cachedAccount = nil
            accountLoaded = true
            return nil
        } catch {
            throw mapped(error)
        }
    }

    private func requireAccount() async throws -> Account {
        guard let account = try await loadAccount() else {
            throw TiebaError.notLoggedIn
        }
        return account
    }

    private func requireWritableAccount() async throws -> Account {
        let account = try await requireAccount()
        guard writesBlocked == false else {
            throw TiebaError.sessionExpired
        }
        return account
    }

    private func isSessionExpired(_ error: Error) -> Bool {
        if let apiError = error as? TiebaAPIError, case .sessionExpired = apiError {
            return true
        }
        return false
    }

    /// CancellationError 原样上抛，其余统一映射 TiebaError。
    private func mapped(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return CancellationError()
        }
        return TiebaLiveMapping.mapError(error)
    }

    /// cursor 严格解析：nil=首页，非法值抛 invalidCursor，
    /// 不用 TiebaCursor.page 的静默回首页掩盖调用方 bug。
    private static func page(from cursor: String?) throws -> Int {
        guard let cursor else { return 1 }
        guard let page = Int(cursor), page > 0 else {
            throw TiebaError.invalidCursor
        }
        return page
    }

    /// 无服务端 hasMore 的列表（forumThreads/personalized/subposts，
    /// Core 只回数组且经内容过滤，E-05 未解除部分）：以「本页非空」
    /// 为 hasMore 启发式。代价：末页后多请求一次空页才停；整页被
    /// 过滤时提前停。禁止用条数<页大小判末页（过滤后必误判）。
    private static func listPage<Item: Sendable>(items: [Item], requestedPage: Int) -> TiebaPage<Item> {
        let hasMore = items.isEmpty == false
        return TiebaPage(
            items: items,
            nextCursor: TiebaCursor.nextPageCursor(current: requestedPage, hasMore: hasMore),
            hasMore: hasMore)
    }
}
