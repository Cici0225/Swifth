import Foundation

// 微博/X Core 真实实现（批次10）：旧仓 App/AppGraph.swift 的装配与
// App/WeiboContentInterface.swift、App/XContentInterface.swift 的取数/
// 投影逻辑收敛到本文件，去掉原生 UI 宿主（Router/Toasts/Compose/
// LoginPage/AccountsPage 等一律不迁，登录宿主待统一账号页接入）与
// 发布入口（postComment/xPublish/makeComposeViewController 不迁）。
// Core/Data 内部文件按原目录迁入（Core/、Data/），内部错误类型
// 改名 WeiboCoreError 避免与边界层公开 WeiboError 冲突，出口统一
// 映射为公开 WeiboError。protocol/x-web.json 按 Bundle.main 读取
// （推送批在 project.yml 把它放进 App 包根，见 weibo-verify.md）。

// MARK: - 装配（原 AppGraph.create，去 UI 控制器）

@MainActor
final class WeiboCoreGraph {
    static let shared = WeiboCoreGraph()

    let settings: SettingsController
    let session: SessionController
    let api: WeiboAPI
    let webCookies: WebCookies
    let images: ImageLoader
    let accounts: AccountManager
    let xAPI: XWebAPI
    let guestAPI: GuestWeiboAPI
    /// batch11：x-web.json 缺失/不可解析时的显式错误。旧行为
    /// 静默以空 spec 启动，X 每个请求才以「接口配置不可用」
    /// 含糊失败；现在 X 入口（xContext）直接抛此错误，
    /// project.yml 已把 protocol/x-web.json 放进 App 包根。
    let xSpecError: String?

    /// 其它微博账号的隔离会话（原 AppGraph.forAccount 的 Core 部分，
    /// 去掉 Router/页面图，只保留 session+api 与 cookie 回写）。
    private var scopedSessions: [String: (Int, SessionController, WeiboAPI)] = [:]
    /// 聚合/列表取到的 Status 缓存（原 ShellBridge.aggregateStatuses，
    /// 上限 500，详情取数失败时回退投影）。
    /// batch12 H12：key 带 owner（"owner|statusID"），旧版只按
    /// status id，跨账号串数据。
    private var statusCache: [String: Status] = [:]
    private var statusCacheOrder: [String] = []
    /// batch12 H13：validateLogin 校验过的头像/昵称缓存。
    /// StoredSession 的 Account 只有 uid+screenName，旧
    /// publish 不写 avatar、X name/handle 同值，且
    /// accountSummary 会把 validate 填的头像盖回 nil。
    private var validatedWeiboAvatar: (uid: String, url: URL?)?
    private var validatedXProfile: (uid: String, name: String?, avatarURL: URL?)?

    // 未读角标（原 UI/Notifications/UnreadNoticesController 逻辑，
    // 去 @Observable UI 绑定；只在用户打开/刷新时查，不轮询）。
    private(set) var unread = UnreadNotices()
    private var unreadCheckedAt: ContinuousClock.Instant?
    private var unreadChecking = false
    private var unreadReadDuringCheck: Set<NoticeKind> = []
    private var unreadGeneration = 0

    private init() {
        let settings = SettingsController(storage: DefaultsSettingsStorage())
        self.settings = settings
        let sessionStorage = KeychainSessionStorage()
        sessionStorage.dropLeftovers()
        let accountStorage = KeychainAccountStorage()
        accountStorage.dropLeftovers()
        let throttle = RequestThrottle()
        let httpFor = { (jar: WeiboCookieJar) in WeiboHTTP(jar: jar, throttle: throttle) }
        let webCookies = WebKitCookies()
        self.webCookies = webCookies
        let session = SessionController(
            restored: sessionStorage.load(), storage: sessionStorage, webCookies: webCookies,
            renewer: WebPageSessionRenewer(webCookies: webCookies), httpFor: httpFor)
        self.session = session
        self.api = WeiboAPI(http: httpFor(session.jar)) { [weak session] sentAt in
            await session?.renewOrExpire(sentAt: sentAt) ?? false
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let images = ImageLoader(
            directory: caches.appendingPathComponent("image_cache"),
            limitMB: settings.settings.imageCacheLimitMB)
        self.images = images
        // 原 ImageLoader.shared 定义在 UI 侧（WeiboImage），统一图片
        // 管线不走它，故不迁该静态入口；实例保留供设置快照/清缓存。
        settings.onChange = { [images] settings in
            images.setLimit(mb: settings.imageCacheLimitMB)
        }
        self.guestAPI = GuestWeiboAPI(
            http: httpFor(WeiboCookieJar()),
            prepare: { try await prepareGuestCookies() })
        let specData = Bundle.main.url(forResource: "x-web", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
        let parsedSpec = specData.flatMap(JSON.parse)
        if let parsedSpec, parsedSpec["operations"]?.object?.isEmpty == false {
            self.xSpecError = nil
            self.xAPI = XWebAPI(spec: parsedSpec, throttle: throttle)
        } else {
            self.xSpecError = "X 接口配置缺失（x-web.json 未入 App 包根），请检查打包配置"
            self.xAPI = XWebAPI(spec: .object([:]), throttle: throttle)
        }
        self.accounts = AccountManager(
            storage: accountStorage, weibo: session, web: webCookies)
        session.onUidChange { [weak self] _ in
            guard let self else { return }
            self.unreadGeneration += 1
            self.unreadCheckedAt = nil
            self.unread = UnreadNotices()
            Task { await self.publishAccountSummaries() }
        }
        Task { await publishAccountSummaries() }
    }

    /// 当前账号快照（微博第一、X 第四，互不借会话）。
    /// batch12 H13：同步直读 Graph 状态构造快照，不经 Host
    /// 中转（Host 仅作观察者广播，首调读未发布快照误判
    /// 未登录的旧路径已不在 accountSummary 上）。
    func accountSummaries() -> (WeiboAccountSummary, XAccountSummary) {
        var weibo = WeiboAccountSummary()
        if let account = session.account {
            weibo.id = account.uid
            weibo.name = account.screenName ?? account.uid
            if validatedWeiboAvatar?.uid == account.uid {
                weibo.avatarURL = validatedWeiboAvatar?.url
            }
            weibo.unreadTotal = unread.total
            weibo.unreadCounts = Dictionary(
                uniqueKeysWithValues: unread.counts.map {
                    (Self.noticeKind($0.key).rawValue, $0.value)
                })
        }
        var x = XAccountSummary()
        if let account = accounts.accounts.first(where: { $0.platform == .x && !$0.expired }) {
            x.id = account.session.account.uid
            // screenName 是 handle 不是昵称：昵称只用校验过的，
            // 无则 nil（旧版 name=handle 同值冒充昵称）。
            x.handle = account.session.account.screenName
            if validatedXProfile?.uid == account.session.account.uid {
                x.name = validatedXProfile?.name
                x.avatarURL = validatedXProfile?.avatarURL
            }
            x.owner = account.id
        }
        return (weibo, x)
    }

    static func noticeKind(_ kind: NoticeKind) -> WeiboNoticeKind {
        switch kind {
        case .comments: return .comments
        case .mentionStatuses: return .mentionStatuses
        case .mentionComments: return .mentionComments
        case .likes: return .likes
        }
    }

    func rememberValidatedWeibo(uid: String, avatarURL: URL?) {
        validatedWeiboAvatar = (uid, avatarURL)
    }

    func rememberValidatedX(uid: String, name: String?, avatarURL: URL?) {
        validatedXProfile = (uid, name, avatarURL)
    }

    /// 账号快照同步到 batch4 账号宿主。
    func publishAccountSummaries() async {
        let (weibo, x) = accountSummaries()
        await WeiboAccountHost.shared.update(weibo)
        await XAccountHost.shared.update(x)
    }

    func cache(_ statuses: [Status], owner: String) {
        for status in statuses {
            let key = "\(owner)|\(status.id)"
            if statusCache[key] == nil { statusCacheOrder.append(key) }
            statusCache[key] = status
        }
        while statusCacheOrder.count > 500 {
            statusCache.removeValue(forKey: statusCacheOrder.removeFirst())
        }
    }

    func cachedStatus(_ id: String, owner: String) -> Status? {
        statusCache["\(owner)|\(id)"]
    }

    /// owner 为空时解析为当前微博账号标识（无登录为 ""），
    /// 供缓存 key 与投影 routeOwner 使用，不再回空串。
    func resolvedWeiboOwner(_ owner: String) -> String {
        if !owner.isEmpty { return owner }
        return session.state.uid.map { "weibo:\($0)" } ?? ""
    }

    /// owner 为空/当前账号用主 api；其它未过期微博账号用隔离会话 api。
    /// run47 微博错误2：owner 为空且主会话无 uid（游客推荐流
    /// 进详情/评论、或未登录点赞等）时，主 api 没有登录态，
    /// 旧行为直接返回主 api 打 weibo.com/ajax/*，空/访客
    /// cookie 易吃验证码/403 且文案被吞成 error 2。现明确抛
    /// sessionExpired（出口 mapWeiboError 转 notLoggedIn，
    /// UI 引导登录）；已登录路径（owner 为空+有 uid、owner
    /// 为当前账号、owner 为隔离账号）行为不变。游客详情/
    /// 评论若要免登录看，需另接 m.weibo.cn 游客端点，不在此
    /// 冒充。注意：仅有隔离账号登录、主会话未登录时 owner
    /// 为空同样抛错——旧行为拿无登录态主 api 本就打不通，
    /// 调用方应透传 routeOwner 走隔离会话。
    func api(forOwner owner: String) throws -> WeiboAPI {
        if owner.isEmpty {
            guard session.state.uid != nil else {
                throw WeiboCoreError.sessionExpired
            }
            return api
        }
        if owner == session.state.uid.map({ "weibo:\($0)" }) {
            return api
        }
        guard let account = accounts.find(owner),
            account.platform == .weibo, !account.expired
        else { throw WeiboCoreError.api("来源账号不可用") }
        if let cached = scopedSessions[owner], cached.0 == account.revision {
            if cached.1.jar.toCookies() != account.session.cookies {
                cached.1.jar.replaceAll(account.session.cookies)
            }
            return cached.2
        }
        let storage = ScopedSessionStorage(initial: account.session) { [weak self] stored in
            Task { @MainActor in
                guard let self,
                    self.accounts.find(owner)?.revision == account.revision
                else { return }
                if let stored {
                    self.accounts.updateCookies(owner, cookies: stored.cookies)
                } else {
                    self.accounts.expire(owner)
                }
            }
        }
        let scoped = session.isolated(account.session, storage: storage)
        let scopedAPI = scoped.apiForSession()
        scopedSessions[owner] = (account.revision, scoped, scopedAPI)
        return scopedAPI
    }

    /// 当前 X 账号；无则抛错，不借微博会话。
    /// batch12 H8：owner 为空时仅当恰有一个未过期 X 账号才
    /// 用它，多账号时如实抛错要求透传 routeOwner，旧版取
    /// 第一个未过期账号，写操作可能落错账号还假成功。
    func xAccount(owner: String = "") throws -> SocialAccount {
        let account: SocialAccount?
        if owner.isEmpty {
            let candidates = accounts.accounts.filter { $0.platform == .x && !$0.expired }
            guard candidates.count <= 1 else {
                throw WeiboCoreError.api("有多个 X 账号，缺少来源账号标识，操作已取消")
            }
            account = candidates.first
        } else {
            account = accounts.find(owner)
        }
        guard let account, account.platform == .x, !account.expired else {
            throw WeiboCoreError.api("请先登录 X")
        }
        return account
    }

    /// X 取数上下文：账号 + api + cookie 回写回调（同步取，网络调用
    /// 在 MainActor 外执行；回写带 revision 守卫，账号已切换/移除
    /// 时不回写）。
    func xContext(owner: String = "") throws
        -> (SocialAccount, XWebAPI, @Sendable (Cookies) async -> Void)
    {
        if let xSpecError { throw WeiboCoreError.api(xSpecError) }
        let account = try xAccount(owner: owner)
        let accountID = account.id
        let revision = account.revision
        let onCookies: @Sendable (Cookies) async -> Void = { cookies in
            await MainActor.run {
                let graph = WeiboCoreGraph.shared
                if graph.accounts.find(accountID)?.revision == revision {
                    graph.accounts.updateCookies(accountID, cookies: cookies)
                }
            }
        }
        return (account, xAPI, onCookies)
    }

    /// X 会话过期时标记该账号 expired（revision 未变才标）。
    func expireXAccount(_ account: SocialAccount) {
        if accounts.find(account.id)?.revision == account.revision {
            accounts.expire(account.id)
            // batch12 H13/H17：过期后主动发布新快照，
            // Host 观察者不靠下一次 accountSummary 才更新。
            Task { await publishAccountSummaries() }
        }
    }

    // MARK: 未读（原 UnreadNoticesController）

    func refreshUnread(minInterval: Duration = .seconds(60)) async {
        guard case .signedIn = session.state, !unreadChecking else { return }
        let now = ContinuousClock.now
        if let unreadCheckedAt, now - unreadCheckedAt < minInterval { return }
        unreadCheckedAt = now
        unreadChecking = true
        unreadReadDuringCheck = []
        let generation = unreadGeneration
        defer { unreadChecking = false }
        do {
            let fresh = try await api.fetchUnreadNotices()
            guard generation == unreadGeneration else { return }
            unread = unread.merging(fresh, excluding: unreadReadDuringCheck)
        } catch {
            devLog("unread notices: \(WeiboCoreError.of(error))")
        }
    }

    func markUnreadRead(_ kind: NoticeKind) {
        if unreadChecking { unreadReadDuringCheck.insert(kind) }
        if unread.has(kind) { unread = unread.without(kind) }
    }
}

private final class ScopedSessionStorage: SessionStorage, Sendable {
    let initial: StoredSession
    let update: @Sendable (StoredSession?) -> Void
    init(initial: StoredSession, update: @escaping @Sendable (StoredSession?) -> Void) {
        self.initial = initial
        self.update = update
    }
    func load() -> StoredSession? { initial }
    func save(_ session: StoredSession) { update(session) }
    func clear() { update(nil) }
}

// MARK: - 错误映射与纯文本投影

/// 内部 WeiboCoreError → 边界层公开 WeiboError；取消原样透传。
/// run47 微博错误2：验证码/限流保留各自类别，不再与真网络/
/// API 拒绝一起压进 .network，UI 才能区分安全验证/请求太
/// 频繁并给对应入口。
func mapWeiboError(_ error: Error) -> Error {
    if error is CancellationError { return error }
    if let core = error as? WeiboCoreError {
        switch core {
        case .sessionExpired: return WeiboError.notLoggedIn
        case .cancelled: return CancellationError()
        case .captchaRequired(let url):
            return WeiboError.captchaRequired(url.absoluteString)
        case .rateLimited:
            return WeiboError.rateLimited(core.message)
        case .network, .api:
            return WeiboError.network(core.message)
        }
    }
    if error is URLError { return WeiboError.network("网络连接失败，请检查网络") }
    return error
}

/// Status/Comment 的 HTML 正文 → 一行纯文本（原 UI StatusTextParser
/// 的 plainStatusText 语义：表情变 [name]、换行变空格、链接取标签、
/// 「展开」标记去掉；富文本分段渲染归统一层，不迁 TextSegment）。
func plainStatusText(_ text: String) -> String {
    func render(_ node: HTMLNode) -> String {
        switch node {
        case .text(let text):
            return text
        case .element(let element):
            switch element.name {
            case "br":
                return " "
            case "img":
                return element.has("alt") ? element.attr("alt") : element.attr("title")
            case "span" where element.hasClass("expand"):
                return ""
            default:
                return element.children.map(render).joined()
            }
        }
    }
    return parseHTMLFragment(text).map(render).joined()
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
}

// MARK: - DTO 投影（原 Weibo/XContentInterface 的 dto(of:)）

enum WeiboProjection {
    static func media(_ pic: PicInfo, sensitive: Bool = false) -> WeiboMediaSummary {
        let variant = pic.variant(for: 800)
        var media = WeiboMediaSummary(
            url: URL(string: variant.url) ?? URL(string: "about:blank")!)
        media.kind = pic.type == .livePhoto ? .livePhoto : .image
        media.thumbnailURL = URL(string: pic.variant(for: 400).url)
        media.width = variant.width > 0 ? variant.width : nil
        media.height = variant.height > 0 ? variant.height : nil
        media.isSensitive = sensitive
        return media
    }

    static func media(_ video: VideoInfo, sensitive: Bool = false) -> WeiboMediaSummary {
        let cover = video.coverURL.flatMap { URL(string: $0) }
        let stream = video.streamURLs.first.flatMap { URL(string: $0) }
        var media = WeiboMediaSummary(
            url: stream ?? cover ?? URL(string: "about:blank")!)
        media.kind = .video
        media.thumbnailURL = cover
        if let aspect = video.aspectRatio {
            media.width = Int(aspect * 1000)
            media.height = 1000
        }
        media.durationSeconds = video.duration
        media.isSensitive = sensitive
        return media
    }

    static func media(_ mixed: MixedMedia, sensitive: Bool = false) -> WeiboMediaSummary {
        switch mixed {
        case .pic(let pic): return media(pic, sensitive: sensitive)
        case .video(let video): return media(video, sensitive: sensitive)
        }
    }

    static func post(_ status: Status, owner: String) -> WeiboPostSummary {
        var summary = WeiboPostSummary()
        summary.id = status.id
        summary.owner = owner
        summary.authorID = status.user?.id ?? ""
        summary.authorName = status.user?.screenName ?? ""
        summary.authorAvatarURL = status.user?.avatarURL.flatMap { URL(string: $0) }
        summary.authorVerified = status.user?.verifiedType != nil
        summary.authorFollowing = status.user?.following == true
        summary.createdAt = status.createdAt
        summary.text = plainStatusText(status.text)
        summary.sourceText = status.source
        summary.region = status.region
        if status.mixedMedia.isEmpty {
            summary.media = status.pics.map { media($0) }
            if let video = status.video { summary.media.append(media(video)) }
        } else {
            summary.media = status.mixedMedia.map { media($0) }
        }
        summary.repostsCount = status.repostsCount
        summary.commentsCount = status.commentsCount
        summary.likesCount = status.likesCount
        summary.liked = status.liked
        summary.quoted = status.retweeted.map { WeiboPostBox(post($0, owner: owner)) }
        summary.isAd = status.isAd
        summary.isPinned = status.pinned
        if let poll = status.poll {
            var summaryPoll = WeiboPollSummary()
            summaryPoll.title = poll.title
            summaryPoll.totalVotes = poll.totalVotes
            summaryPoll.options = poll.options.map { option in
                var o = WeiboPollSummary.Option()
                o.text = option.text
                o.votes = option.votes
                return o
            }
            summary.poll = summaryPoll
        }
        summary.pollDiagShape = status.pollDiagShape
        return summary
    }

    static func comment(_ comment: Comment) -> WeiboCommentSummary {
        var summary = WeiboCommentSummary()
        summary.id = comment.id
        summary.authorID = comment.user?.id ?? ""
        summary.authorName = comment.user?.screenName ?? ""
        summary.authorAvatarURL = comment.user?.avatarURL.flatMap { URL(string: $0) }
        summary.createdAt = comment.createdAt
        summary.text = plainStatusText(comment.text)
        summary.sourceText = comment.source
        summary.imageURLs = comment.pics.compactMap {
            URL(string: $0.variant(for: 400).url)
        }
        summary.likesCount = comment.likesCount
        summary.liked = comment.liked
        summary.children = comment.replies.map { WeiboCommentBox(self.comment($0)) }
        summary.childCount = comment.replyCount
        return summary
    }

    static func author(_ profile: UserProfile, ownUID: String?) -> WeiboAuthorSummary {
        var summary = WeiboAuthorSummary()
        summary.id = profile.user.id
        summary.name = profile.user.screenName
        summary.avatarURL = profile.user.avatarURL.flatMap { URL(string: $0) }
        summary.verified = profile.user.verifiedType != nil
        summary.description = profile.description
        summary.location = profile.location
        summary.verifiedReason = profile.verifiedReason
        summary.coverURL = profile.coverURL.flatMap { URL(string: $0) }
        summary.followersCount = profile.followersCount.map { Int(clamping: $0) }
        summary.followingCount = profile.friendsCount.map { Int(clamping: $0) }
        summary.postsCount = profile.statusesCount.map { Int(clamping: $0) }
        summary.following = profile.following
        _ = ownUID  // 边界模型无 isSelf/followsMe 字段，统一层以账号 id 比对
        return summary
    }

    static func hotItem(_ item: HotSearchItem, pinned: Bool) -> WeiboHotItem {
        var summary = WeiboHotItem()
        summary.word = item.word
        summary.query = item.query
        summary.rank = item.rank
        summary.heat = item.heat
        summary.badge = item.badge
        summary.isPinned = pinned
        return summary
    }

    static func xPost(_ post: XPost, owner: String) -> XPostSummary {
        var summary = XPostSummary()
        // batch12 H14：条目 id 与原帖 id 双字段，转发者 id 不丢。
        summary.id = post.id
        summary.entryID = post.id
        summary.originalID = post.originalID
        summary.repostedByID = post.repostedByID
        summary.owner = owner
        summary.authorID = post.authorID ?? ""
        summary.authorName = post.author
        summary.handle = post.handle
        summary.authorAvatarURL = post.avatar.flatMap { URL(string: $0) }
        summary.createdAt = post.createdAt
        summary.text = post.text
        summary.media = post.media.map { media($0, sensitive: post.sensitive) }
        summary.repliesCount = post.metrics.replies
        summary.repostsCount = post.metrics.reposts
        summary.likesCount = post.metrics.likes
        summary.liked = post.metrics.liked
        summary.reposted = post.metrics.reposted
        summary.quoted = post.quote.map { XPostBox(xPost($0.post, owner: owner)) }
        summary.repostedByName = post.repostedBy
        summary.replyToID = post.replyTo
        summary.replyToHandles = post.replyToHandles
        summary.isSensitive = post.sensitive
        summary.isPinned = post.pinned
        summary.hashtags = post.hashtags
        summary.spaceID = post.spaceID
        summary.spaceTitle = post.spaceTitle
        summary.spaceState = post.spaceState
        // batch47（反馈2）：X 文章透传边界模型。
        if let article = post.article {
            var summaryArticle = XArticleSummary()
            summaryArticle.articleID = article.articleID
            summaryArticle.title = article.title
            summaryArticle.summary = article.summary
            summaryArticle.coverURL =
                article.coverURL.flatMap(URL.init(string:))
            summaryArticle.coverWidth = article.coverWidth
            summaryArticle.coverHeight = article.coverHeight
            summaryArticle.url =
                article.url.flatMap(URL.init(string:))
            summaryArticle.fullTextComplete =
                article.fullTextComplete
            summaryArticle.blocks = article.blocks.map { block in
                var b = XArticleBlockSummary()
                b.text = block.text
                b.imageURL =
                    block.imageURL.flatMap(URL.init(string:))
                b.imageWidth = block.imageWidth
                b.imageHeight = block.imageHeight
                return b
            }
            summary.article = summaryArticle
        }
        return summary
    }

    static func xAuthor(_ profile: XUserProfile, ownUID: String) -> XAuthorSummary {
        var summary = XAuthorSummary()
        summary.id = profile.user.id ?? ""
        summary.name = profile.user.name ?? profile.user.handle ?? ""
        summary.handle = profile.user.handle ?? ""
        summary.avatarURL = profile.user.avatar.flatMap { URL(string: $0) }
        summary.coverURL = profile.coverURL.flatMap { URL(string: $0) }
        summary.description = profile.description
        summary.location = profile.location
        summary.followersCount = profile.followers.map { Int(clamping: $0) }
        summary.followingCount = profile.following.map { Int(clamping: $0) }
        summary.postsCount = profile.posts.map { Int(clamping: $0) }
        summary.following = profile.followed
        summary.followsMe = profile.followsYou
        summary.verified = profile.verified
        summary.isProtected = profile.protected
        summary.isSelf = profile.user.id == ownUID
        return summary
    }
}

// MARK: - 微博真实服务

public struct LiveWeiboCoreService: WeiboCoreService {
    public init() {}

    public func accountSummary() async -> WeiboAccountSummary {
        let summary = await MainActor.run {
            WeiboCoreGraph.shared.accountSummaries().0
        }
        await WeiboAccountHost.shared.update(summary)
        return summary
    }

    public func validateLogin() async throws -> WeiboAccountSummary {
        do {
            let (api, uid) = try await MainActor.run { () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                guard let uid = graph.session.state.uid else {
                    throw WeiboCoreError.sessionExpired
                }
                return (graph.api, uid)
            }
            // batch11：用需鉴权的 fetchCurrentAccount（weibo.com
            // 首页 $CONFIG，游客抛 sessionExpired）校验，并与
            // 本地 session uid 比对；旧实现只查公开资料
            // fetchProfile，过期会话也会判有效。头像不在
            // $CONFIG 里，summary 不带 avatarURL（与
            // accountSummary 口径一致）。
            let account = try await api.fetchCurrentAccount()
            guard account.uid == uid else {
                throw WeiboCoreError.sessionExpired
            }
            var summary = WeiboAccountSummary()
            summary.id = account.uid
            summary.name = account.screenName ?? account.uid
            // batch31（补充2）：头像不在 $CONFIG，校验时
            // 顺带拉公开资料头像记入 Graph 缓存，accountSummary
            // 此后带头像（此前 rememberValidatedWeibo 无调用方）。
            if let profile = try? await api.fetchProfile(uid: account.uid),
               let avatar = profile.user.avatarURL.flatMap(URL.init(string:)) {
                summary.avatarURL = avatar
                await MainActor.run {
                    WeiboCoreGraph.shared.rememberValidatedWeibo(
                        uid: account.uid, avatarURL: avatar)
                }
            }
            await WeiboAccountHost.shared.update(summary)
            return summary
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func logout() async throws {
        let session = await MainActor.run { WeiboCoreGraph.shared.session }
        await session.logout()
        _ = await accountSummary()
    }

    /// batch11 登录宿主接线（骨架，未真机验证）：网页登录宿主
    /// 收集 Cookie 后调用，completeLogin 内部以
    /// fetchCurrentAccount 校验（游客 SUB 不算登录），校验
    /// 通过才落 session；失败原样抛错，宿主不得假成功。
    /// cookies 按站点分组：["weibo.com": [...], "weibo.cn": [...]]。
    public func login(cookies: [String: [String: String]]) async throws
        -> WeiboAccountSummary
    {
        do {
            let session = await MainActor.run { WeiboCoreGraph.shared.session }
            try await session.completeLogin(cookies)
            let summary = await MainActor.run {
                WeiboCoreGraph.shared.accountSummaries().0
            }
            await WeiboAccountHost.shared.update(summary)
            guard summary.isLoggedIn else { throw WeiboError.notLoggedIn }
            return summary
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func refreshUnread() async {
        let graph = await MainActor.run { WeiboCoreGraph.shared }
        await graph.refreshUnread()
        // batch12 H17：刷新后发布带 unread 的快照，
        // 结果有字段承载且观察者可见。
        _ = await accountSummary()
    }

    /// 关注流：必须登录走 friendstimeline 分页。batch11：
    /// 未登录如实抛 notLoggedIn，不再回退游客推荐首屏冒充
    /// 关注流（游客内容只走 recommendPage）。
    public func homePage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary> {
        do {
            let (api, uid) = try await MainActor.run { () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                guard let uid = graph.session.state.uid else {
                    throw WeiboCoreError.sessionExpired
                }
                return (graph.api, uid)
            }
            let page = try await api.fetchHomeTimeline(uid: uid, maxId: cursor)
            await MainActor.run { WeiboCoreGraph.shared.cache(page.items, owner: "weibo:\(uid)") }
            return WeiboPage(
                items: page.items.map {
                    WeiboProjection.post($0, owner: "weibo:\(uid)")
                },
                nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// 推荐流：已登录走 hottimeline（假游标截断在 API 层）；游客同上。
    public func recommendPage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary> {
        do {
            let (api, uid) = await MainActor.run {
                (WeiboCoreGraph.shared.api, WeiboCoreGraph.shared.session.state.uid)
            }
            if let uid {
                let page = try await api.fetchHotTimeline(maxId: cursor)
                await MainActor.run { WeiboCoreGraph.shared.cache(page.items, owner: "weibo:\(uid)") }
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.post($0, owner: "weibo:\(uid)")
                    },
                    nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
            }
            return try await guestPage(cursor: cursor)
        } catch {
            throw mapWeiboError(error)
        }
    }

    private func guestPage(cursor: String?) async throws -> WeiboPage<WeiboPostSummary> {
        guard cursor == nil else {
            return WeiboPage(items: [], nextCursor: nil, hasMore: false)
        }
        let guestAPI = await MainActor.run { WeiboCoreGraph.shared.guestAPI }
        let page = try await guestAPI.fetchTimeline()
        await MainActor.run { WeiboCoreGraph.shared.cache(page.items, owner: "") }
        return WeiboPage(
            items: page.items.map { WeiboProjection.post($0, owner: "") },
            nextCursor: nil, hasMore: false)
    }

    public func searchPage(query: String, cursor: String?) async throws
        -> WeiboPage<WeiboPostSummary>
    {
        do {
            let (api, uid) = try await MainActor.run { () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                guard let uid = graph.session.state.uid else {
                    throw WeiboCoreError.api("登录后可搜索微博")
                }
                return (graph.api, uid)
            }
            let pageNumber = max(1, Int(cursor ?? "1") ?? 1)
            let results = try await api.searchStatuses(query, page: pageNumber)
            await MainActor.run {
                WeiboCoreGraph.shared.cache(results.statuses.items, owner: "weibo:\(uid)")
            }
            return WeiboPage(
                items: results.statuses.items.map {
                    WeiboProjection.post($0, owner: "weibo:\(uid)")
                },
                nextCursor: results.statuses.nextCursor,
                hasMore: results.statuses.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    // batch16-c：话题统计接线——复用 statuses/search 的
    // topicHeads（此前 SearchResults.topic 被 searchPage 丢弃）。
    // 需登录会话，与 searchPage 同门槛；查不到返回 nil 隐藏统计。
    public func topicSummary(name: String) async throws -> WeiboTopicSummary? {
        let trimmed = name.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard !trimmed.isEmpty else { return nil }
        do {
            let api = try await MainActor.run { () throws -> WeiboAPI in
                let graph = WeiboCoreGraph.shared
                guard graph.session.state.uid != nil else {
                    throw WeiboCoreError.api("登录后可看话题统计")
                }
                return graph.api
            }
            let results = try await api.searchStatuses("#\(trimmed)#", page: 1)
            guard let topic = results.topic else { return nil }
            var summary = WeiboTopicSummary()
            summary.name = topic.name
            summary.summary = topic.summary
            summary.imageURL = topic.imageURL.flatMap(URL.init(string:))
            summary.reads = topic.reads
            summary.mentions = topic.mentions
            return summary
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func hotSearchItems() async throws -> [WeiboHotItem] {
        do {
            let api = await MainActor.run { WeiboCoreGraph.shared.api }
            let hot = try await api.fetchHotSearch()
            return hot.pinned.map { WeiboProjection.hotItem($0, pinned: true) }
                + hot.items.map { WeiboProjection.hotItem($0, pinned: false) }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func detail(id: String, owner: String) async throws -> WeiboPostSummary {
        do {
            let resolvedOwner = await MainActor.run {
                WeiboCoreGraph.shared.resolvedWeiboOwner(owner)
            }
            // batch12 H12：来源账号不可用/会话过期/验证码/
            // 限流一律如实抛错，不回退缓存掩盖；仅网络类
            // 错误回退同 owner 的列表缓存并标注降级。
            // 旧版任意失败回退不分账号缓存，跨账号串数据、
            // 把列表截断版当详情、掩盖登录过期。
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            do {
                let status = try await api.fetchStatus(id)
                await MainActor.run {
                    WeiboCoreGraph.shared.cache([status], owner: resolvedOwner)
                }
                return WeiboProjection.post(status, owner: resolvedOwner)
            } catch {
                let isNetworkFailure: Bool
                if let core = error as? WeiboCoreError {
                    isNetworkFailure = core == .network
                } else {
                    isNetworkFailure = error is URLError
                }
                guard isNetworkFailure else { throw error }
                let cached: Status? = await MainActor.run {
                    WeiboCoreGraph.shared.cachedStatus(id, owner: resolvedOwner)
                }
                guard let cached else { throw error }
                var summary = WeiboProjection.post(cached, owner: resolvedOwner)
                summary.cacheNote = "网络失败，显示缓存内容"
                return summary
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func commentsPage(
        statusID: String, authorID: String, cursor: String?, hot: Bool
    ) async throws -> WeiboPage<WeiboCommentSummary> {
        try await commentsPage(
            statusID: statusID, authorID: authorID, owner: "",
            cursor: cursor, hot: hot)
    }

    /// batch12 H8：按来源账号路由；authorID 为空时从同
    /// owner 缓存帖补作者 uid，补不到如实抛错，不再把
    /// uid="" 打给 buildComments 碰运气。
    public func commentsPage(
        statusID: String, authorID: String, owner: String,
        cursor: String?, hot: Bool
    ) async throws -> WeiboPage<WeiboCommentSummary> {
        do {
            let (api, resolvedAuthorID) = try await MainActor.run {
                () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                let resolvedOwner = graph.resolvedWeiboOwner(owner)
                var author = authorID
                if author.isEmpty {
                    author = graph.cachedStatus(statusID, owner: resolvedOwner)?
                        .user?.id ?? ""
                }
                guard !author.isEmpty else {
                    throw WeiboCoreError.api("缺少作者标识，无法加载评论")
                }
                return (try graph.api(forOwner: owner), author)
            }
            let page = try await api.fetchComments(
                statusId: statusID, authorId: resolvedAuthorID,
                order: hot ? .hot : .time, maxId: cursor)
            return WeiboPage(
                items: page.items.map(WeiboProjection.comment),
                nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func commentRepliesPage(
        commentID: String, authorID: String, cursor: String?
    ) async throws -> WeiboPage<WeiboCommentSummary> {
        try await commentRepliesPage(
            commentID: commentID, authorID: authorID, owner: "", cursor: cursor)
    }

    public func commentRepliesPage(
        commentID: String, authorID: String, owner: String, cursor: String?
    ) async throws -> WeiboPage<WeiboCommentSummary> {
        do {
            guard !authorID.isEmpty else {
                throw WeiboCoreError.api("缺少作者标识，无法加载楼中楼")
            }
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            let page = try await api.fetchReplies(
                commentId: commentID, authorId: authorID, maxId: cursor)
            return WeiboPage(
                items: page.items.map(WeiboProjection.comment),
                nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// 四类通知与内部 NoticeKind 四路一一对齐（batch12 H9）：
    /// 评论 / @我的微博 / @我的评论 / 赞，各自单路单 cursor
    /// 分页。旧版 mentions 双路合并共用一个 cursor、nextCursor
    /// 只取一路，续拉必重复/漏项；followers 无接口恒
    /// unsupported 却展示 tab，现已从边界枚举移除。
    /// 取列表即在微博侧标已读，本地未读同步清掉对应类。
    public func noticesPage(kind: WeiboNoticeKind, cursor: String?) async throws
        -> WeiboPage<WeiboNoticeSummary>
    {
        do {
            let (api, uid) = try await MainActor.run { () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                guard let uid = graph.session.state.uid else {
                    throw WeiboCoreError.api("登录后可查看消息")
                }
                return (graph.api, uid)
            }
            let owner = "weibo:\(uid)"
            let page: WeiboPage<WeiboNoticeSummary>
            switch kind {
            case .comments:
                let raw = try await api.fetchCommentNotices(maxId: cursor)
                page = WeiboPage(
                    items: raw.items.map {
                        Self.notice($0, kind: kind, owner: owner)
                    },
                    nextCursor: raw.nextCursor, hasMore: raw.nextCursor != nil)
                await MainActor.run {
                    WeiboCoreGraph.shared.markUnreadRead(.comments)
                }
            case .mentionComments:
                let raw = try await api.fetchMentionComments(maxId: cursor)
                page = WeiboPage(
                    items: raw.items.map {
                        Self.notice($0, kind: kind, owner: owner)
                    },
                    nextCursor: raw.nextCursor, hasMore: raw.nextCursor != nil)
                await MainActor.run {
                    WeiboCoreGraph.shared.markUnreadRead(.mentionComments)
                }
            case .mentionStatuses:
                let raw = try await api.fetchMentionStatuses(maxId: cursor)
                await MainActor.run {
                    WeiboCoreGraph.shared.cache(raw.items, owner: owner)
                }
                page = WeiboPage(
                    items: raw.items.map { status in
                        var notice = WeiboNoticeSummary()
                        notice.id = status.id
                        notice.kind = kind
                        notice.actorID = status.user?.id ?? ""
                        notice.actorName = status.user?.screenName ?? ""
                        notice.actorAvatarURL = status.user?.avatarURL
                            .flatMap { URL(string: $0) }
                        notice.createdAt = status.createdAt
                        notice.summary = plainStatusText(status.text)
                        notice.targetPost = WeiboPostBox(
                            WeiboProjection.post(status, owner: owner))
                        return notice
                    },
                    nextCursor: raw.nextCursor, hasMore: raw.nextCursor != nil)
                await MainActor.run {
                    WeiboCoreGraph.shared.markUnreadRead(.mentionStatuses)
                }
            case .likes:
                let raw = try await api.fetchLikeNotices(maxId: cursor)
                page = WeiboPage(
                    items: raw.items.map { notice in
                        var summary = WeiboNoticeSummary()
                        summary.id = notice.id
                        summary.kind = kind
                        summary.actorID = notice.user?.id ?? ""
                        summary.actorName = notice.user?.screenName ?? ""
                        summary.actorAvatarURL = notice.user?.avatarURL
                            .flatMap { URL(string: $0) }
                        summary.createdAt = notice.createdAt
                        summary.summary = notice.comment.map {
                            "赞了你的评论：\(plainStatusText($0.text))"
                        } ?? "赞了你的微博"
                        summary.targetPost = notice.status.map {
                            WeiboPostBox(WeiboProjection.post($0, owner: owner))
                        }
                        return summary
                    },
                    nextCursor: raw.nextCursor, hasMore: raw.nextCursor != nil)
                await MainActor.run {
                    WeiboCoreGraph.shared.markUnreadRead(.likes)
                }
            }
            return page
        } catch {
            throw mapWeiboError(error)
        }
    }

    private static func notice(
        _ notice: CommentNotice, kind: WeiboNoticeKind, owner: String
    ) -> WeiboNoticeSummary {
        var summary = WeiboNoticeSummary()
        summary.id = notice.id
        summary.kind = kind
        summary.actorID = notice.comment.user?.id ?? ""
        summary.actorName = notice.comment.user?.screenName ?? ""
        summary.actorAvatarURL = notice.comment.user?.avatarURL
            .flatMap { URL(string: $0) }
        summary.createdAt = notice.comment.createdAt
        summary.summary = plainStatusText(notice.comment.text)
        summary.targetPost = notice.status.map {
            WeiboPostBox(WeiboProjection.post($0, owner: owner))
        }
        return summary
    }

    public func authorProfile(uid: String?, screenName: String?) async throws
        -> WeiboAuthorSummary
    {
        do {
            let (api, ownUID) = await MainActor.run {
                (WeiboCoreGraph.shared.api, WeiboCoreGraph.shared.session.state.uid)
            }
            let cleanUID = uid?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanName = screenName?
                .trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
            guard (cleanUID?.isEmpty == false) || (cleanName?.isEmpty == false) else {
                throw WeiboCoreError.api("缺少作者标识")
            }
            let profile = try await api.fetchProfile(
                uid: cleanUID?.isEmpty == false ? cleanUID : nil,
                screenName: cleanUID?.isEmpty == false ? nil : cleanName)
            return WeiboProjection.author(profile, ownUID: ownUID)
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func authorPostsPage(uid: String, cursor: String?) async throws
        -> WeiboPage<WeiboPostSummary>
    {
        do {
            let (api, ownUID) = await MainActor.run {
                (WeiboCoreGraph.shared.api, WeiboCoreGraph.shared.session.state.uid)
            }
            let pageNumber = max(1, Int(cursor ?? "1") ?? 1)
            let page = try await api.fetchUserStatuses(uid: uid, page: pageNumber)
            let owner = ownUID.map { "weibo:\($0)" } ?? ""
            await MainActor.run { WeiboCoreGraph.shared.cache(page.items, owner: owner) }
            return WeiboPage(
                items: page.items.map { WeiboProjection.post($0, owner: owner) },
                nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func relationshipsPage(uid: String, fans: Bool,
                                  cursor: String?)
        async throws -> WeiboPage<WeiboAuthorSummary>
    {
        do {
            let (api, ownUID) = await MainActor.run {
                (WeiboCoreGraph.shared.api, WeiboCoreGraph.shared.session.state.uid)
            }
            let pageNumber = max(1, Int(cursor ?? "1") ?? 1)
            let page = try await api.fetchRelationships(
                uid: uid, fans: fans, page: pageNumber)
            return WeiboPage(
                items: page.items.map {
                    WeiboProjection.author($0, ownUID: ownUID)
                },
                nextCursor: page.nextCursor,
                hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    // 写操作仅用户点击触发；无发评论/发微博/微博转发。
    // batch12 H8：owner 版按来源账号隔离会话路由，
    // 无 owner 版转发当前账号（主会话语义明确）。
    public func setLiked(id: String, liked: Bool) async throws {
        try await setLiked(id: id, owner: "", liked: liked)
    }

    public func setLiked(id: String, owner: String, liked: Bool) async throws {
        do {
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            try await api.likeStatus(id, liked: liked)
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func setCommentLiked(id: String, liked: Bool) async throws {
        try await setCommentLiked(id: id, owner: "", liked: liked)
    }

    public func setCommentLiked(id: String, owner: String, liked: Bool) async throws {
        do {
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            try await api.likeComment(id, liked: liked)
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func setFollowing(uid: String, following: Bool) async throws -> Bool {
        try await setFollowing(uid: uid, owner: "", following: following)
    }

    public func setFollowing(uid: String, owner: String, following: Bool)
        async throws -> Bool
    {
        do {
            let (api, ownUID) = try await MainActor.run { () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                // owner 指定时以该账号为操作者并验其可用；
                // 为空用当前登录账号。
                let ownUID: String
                if owner.hasPrefix("weibo:") {
                    ownUID = String(owner.dropFirst("weibo:".count))
                } else if let current = graph.session.state.uid {
                    ownUID = current
                } else {
                    throw WeiboCoreError.api("登录微博后可关注")
                }
                return (try graph.api(forOwner: owner), ownUID)
            }
            let target = uid.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { throw WeiboCoreError.api("缺少作者标识") }
            guard target != ownUID else { throw WeiboCoreError.api("不能关注自己") }
            let result = try await api.changeUserRelationship(
                uid: target, following: following,
                isCurrent: {
                    await MainActor.run {
                        let graph = WeiboCoreGraph.shared
                        if owner.isEmpty {
                            return graph.session.state.uid == ownUID
                        }
                        if let account = graph.accounts.find(owner) {
                            return !account.expired
                        }
                        return graph.session.state.uid == ownUID
                    }
                })
            return result.following
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈7）：账号收藏列表。owner 指定账号
    /// 时用该账号会话与 uid，空用当前账号。
    public func favoritesPage(cursor: String?, owner: String)
        async throws -> WeiboPage<WeiboPostSummary>
    {
        do {
            let (api, uid) = try await MainActor.run {
                () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                let uid: String
                if owner.hasPrefix("weibo:") {
                    uid = String(owner.dropFirst("weibo:".count))
                } else if let current = graph.session.state.uid {
                    uid = current
                } else {
                    throw WeiboCoreError.sessionExpired
                }
                return (try graph.api(forOwner: owner), uid)
            }
            let pageNumber = max(1, Int(cursor ?? "1") ?? 1)
            let page = try await api.fetchFavorites(
                uid: uid, page: pageNumber)
            await MainActor.run {
                WeiboCoreGraph.shared.cache(
                    page.items, owner: "weibo:\(uid)")
            }
            return WeiboPage(
                items: page.items.map {
                    WeiboProjection.post($0, owner: "weibo:\(uid)")
                },
                nextCursor: page.nextCursor,
                hasMore: page.nextCursor != nil)
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈7）：收藏/取消收藏真接口。
    public func setCollected(id: String, owner: String,
                             collected: Bool) async throws {
        do {
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            let target = id.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                throw WeiboCoreError.api("缺少微博标识，无法收藏")
            }
            try await api.setCollected(
                id: target, collected: collected)
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈8）：拉黑/取消拉黑。复用 Core 已有
    /// changeUserRelationship blocking 通道（filterUser/
    /// deleteFilters + 回读 profile 确认 blocking 态），
    /// 与关注同一账号守卫口径。
    public func setBlocked(uid: String, owner: String,
                           blocked: Bool) async throws {
        do {
            let (api, ownUID) = try await MainActor.run {
                () throws -> (WeiboAPI, String) in
                let graph = WeiboCoreGraph.shared
                let ownUID: String
                if owner.hasPrefix("weibo:") {
                    ownUID = String(owner.dropFirst("weibo:".count))
                } else if let current = graph.session.state.uid {
                    ownUID = current
                } else {
                    throw WeiboCoreError.api("登录微博后可拉黑")
                }
                return (try graph.api(forOwner: owner), ownUID)
            }
            let target = uid.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                throw WeiboCoreError.api("缺少作者标识")
            }
            guard target != ownUID else {
                throw WeiboCoreError.api("不能拉黑自己")
            }
            _ = try await api.changeUserRelationship(
                uid: target, blocking: blocked,
                isCurrent: {
                    await MainActor.run {
                        let graph = WeiboCoreGraph.shared
                        if owner.isEmpty {
                            return graph.session.state.uid == ownUID
                        }
                        if let account = graph.accounts.find(owner) {
                            return !account.expired
                        }
                        return graph.session.state.uid == ownUID
                    }
                })
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func sendDirectMessage(uid: String, owner: String,
                                  text: String) async throws {
        do {
            let api = try await MainActor.run {
                try WeiboCoreGraph.shared.api(forOwner: owner)
            }
            let target = uid.trimmingCharacters(in: .whitespacesAndNewlines)
            let content = text.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty, !content.isEmpty else {
                throw WeiboCoreError.api("私信接收者或内容为空")
            }
            try await api.sendDirectMessage(uid: target, text: content)
        } catch {
            throw mapWeiboError(error)
        }
    }
}

// MARK: - X 真实服务（同模块，账号第四；不进聚合、未勾选零请求由壳层保证）

public struct LiveXCoreService: XCoreService {
    public init() {}

    /// X 取数统一入口：同步取上下文、网络在 MainActor 外跑；会话
    /// 过期时标记该账号 expired 后原样抛错（原 xRead 语义）。
    private func runX<T: Sendable>(
        owner: String = "",
        _ action: @Sendable (
            SocialAccount, XWebAPI, @escaping @Sendable (Cookies) async -> Void
        ) async throws -> T
    ) async throws -> T {
        let (account, api, onCookies) = try await MainActor.run {
            try WeiboCoreGraph.shared.xContext(owner: owner)
        }
        do {
            return try await action(account, api, onCookies)
        } catch {
            if error as? WeiboCoreError == .sessionExpired {
                await MainActor.run {
                    WeiboCoreGraph.shared.expireXAccount(account)
                }
                let summary = await MainActor.run {
                    WeiboCoreGraph.shared.accountSummaries().1
                }
                await XAccountHost.shared.update(summary)
            }
            throw error
        }
    }

    public func accountSummary() async -> XAccountSummary {
        let summary = await MainActor.run {
            WeiboCoreGraph.shared.accountSummaries().1
        }
        await XAccountHost.shared.update(summary)
        return summary
    }

    public func validateLogin() async throws -> XAccountSummary {
        do {
            let (profile, owner) = try await runX { account, api, onCookies in
                let profile = try await api.profile(
                    account.session,
                    user: XProfileUser(id: account.session.account.uid, handle: nil),
                    onCookies: onCookies)
                return (
                    WeiboProjection.xAuthor(
                        profile, ownUID: account.session.account.uid),
                    account.id
                )
            }
            // batch12 H13：校验过的昵称/头像记入 Graph，
            // 后续 accountSummary 不再盖回 nil/同值 handle。
            await MainActor.run {
                WeiboCoreGraph.shared.rememberValidatedX(
                    uid: profile.id, name: profile.name,
                    avatarURL: profile.avatarURL)
            }
            var summary = XAccountSummary()
            summary.id = profile.id.isEmpty ? nil : profile.id
            summary.name = profile.name
            summary.handle = profile.handle
            summary.avatarURL = profile.avatarURL
            summary.owner = owner
            await XAccountHost.shared.update(summary)
            return summary
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func logout() async throws {
        do {
            let accountID = await MainActor.run {
                WeiboCoreGraph.shared.accounts.accounts.first {
                    $0.platform == .x && !$0.expired
                }?.id
            }
            if let accountID {
                let accounts = await MainActor.run {
                    WeiboCoreGraph.shared.accounts
                }
                try await accounts.remove(accountID)
            }
            _ = await accountSummary()
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch11 登录宿主接线（骨架，未真机验证）：网页登录宿主
    /// 收集 x.com Cookie 后调用，XWebAPI.verify 校验
    /// auth_token/ct0 并以 UserByRestId 比对 uid，通过才
    /// AccountManager.add 落账号；失败原样抛错，不假成功。
    /// x-web.json 缺失时先显式报错（verify 依赖其 operation）。
    public func login(cookies: [String: String]) async throws -> XAccountSummary {
        do {
            let (api, specError) = await MainActor.run {
                (WeiboCoreGraph.shared.xAPI, WeiboCoreGraph.shared.xSpecError)
            }
            if let specError { throw WeiboCoreError.api(specError) }
            let stored = try await api.verify(cookies)
            let summary = try await MainActor.run { () throws -> XAccountSummary in
                let graph = WeiboCoreGraph.shared
                try graph.accounts.add(.x, session: stored)
                return graph.accountSummaries().1
            }
            await XAccountHost.shared.update(summary)
            guard summary.isLoggedIn else { throw WeiboError.notLoggedIn }
            return summary
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func forYouPage(cursor: String?) async throws -> WeiboPage<XPostSummary> {
        try await timelinePage(cursor: cursor, forYou: true)
    }

    public func homePage(cursor: String?) async throws -> WeiboPage<XPostSummary> {
        try await timelinePage(cursor: cursor, forYou: false)
    }

    private func timelinePage(cursor: String?, forYou: Bool) async throws
        -> WeiboPage<XPostSummary>
    {
        do {
            return try await runX { account, api, onCookies in
                let page = try await api.timeline(
                    account.session, cursor: cursor, forYou: forYou,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xPost($0, owner: account.id)
                    },
                    nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func searchPage(query: String, cursor: String?) async throws
        -> WeiboPage<XPostSummary>
    {
        do {
            return try await runX { account, api, onCookies in
                let page = try await api.search(
                    account.session, query: query, cursor: cursor,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xPost($0, owner: account.id)
                    },
                    nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func trendWords() async throws -> [String] {
        do {
            return try await runX { account, api, onCookies in
                try await api.trends(account.session, onCookies: onCookies)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func spacePlaybackURL(spaceID: String, owner: String)
        async throws -> URL
    {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                try await api.audioSpacePlaybackURL(
                    account.session, spaceID: spaceID,
                    onCookies: onCookies)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func detail(id: String, owner: String) async throws -> XConversationSummary {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                let page = try await api.conversation(
                    account.session, id: id, cursor: nil, onCookies: onCookies)
                var summary = XConversationSummary()
                summary.post = page.post.map {
                    WeiboProjection.xPost($0, owner: account.id)
                }
                summary.ancestors = page.ancestors.map {
                    WeiboProjection.xPost($0, owner: account.id)
                }
                summary.replies = page.replies.items.map {
                    WeiboProjection.xPost($0, owner: account.id)
                }
                summary.nextCursor = page.replies.nextCursor
                summary.hasMore = page.replies.nextCursor != nil
                return summary
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func repliesPage(id: String, owner: String, cursor: String?) async throws
        -> WeiboPage<XPostSummary>
    {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                let page = try await api.conversation(
                    account.session, id: id, cursor: cursor,
                    fetchArticleFullText: false,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.replies.items.map {
                        WeiboProjection.xPost($0, owner: account.id)
                    },
                    nextCursor: page.replies.nextCursor,
                    hasMore: page.replies.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func authorProfile(authorID: String, handle: String?, owner: String)
        async throws -> XAuthorSummary
    {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                let cleanHandle = handle?
                    .trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
                let profile = try await api.profile(
                    account.session,
                    user: XProfileUser(
                        id: authorID.isEmpty ? nil : authorID,
                        handle: cleanHandle?.isEmpty == false ? cleanHandle : nil),
                    onCookies: onCookies)
                return WeiboProjection.xAuthor(
                    profile, ownUID: account.session.account.uid)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func authorPostsPage(authorID: String, owner: String, cursor: String?)
        async throws -> WeiboPage<XPostSummary>
    {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                let page = try await api.userPosts(
                    account.session, uid: authorID, cursor: cursor,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xPost($0, owner: account.id)
                    },
                    nextCursor: page.nextCursor, hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func relationshipsPage(authorID: String, followers: Bool,
                                  owner: String, cursor: String?)
        async throws -> WeiboPage<XAuthorSummary>
    {
        do {
            return try await runX(owner: owner) { account, api, onCookies in
                let page = try await api.relationships(
                    account.session, userID: authorID,
                    followers: followers, cursor: cursor,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xAuthor(
                            $0, ownUID: account.session.account.uid)
                    },
                    nextCursor: page.nextCursor,
                    hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    // 写操作仅用户点击触发；无 xPublish/回复/引用发布。
    public func setLiked(id: String, owner: String, liked: Bool) async throws {
        do {
            try await runX(owner: owner) { account, api, onCookies in
                try await api.like(
                    account.session, id: id, liked: liked, onCookies: onCookies)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func setReposted(id: String, owner: String, reposted: Bool) async throws {
        do {
            try await runX(owner: owner) { account, api, onCookies in
                try await api.repost(
                    account.session, id: id, reposted: reposted,
                    onCookies: onCookies)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func setFollowing(authorID: String, owner: String, following: Bool)
        async throws
    {
        do {
            let target = authorID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { throw WeiboCoreError.api("缺少作者标识") }
            _ = try await runX(owner: owner) { account, api, onCookies in
                guard target != account.session.account.uid else {
                    throw WeiboCoreError.api("不能关注自己")
                }
                let revision = account.revision
                let accountID = account.id
                return try await api.changeRelationship(
                    account.session, uid: target, action: .follow(following),
                    onCookies: onCookies,
                    isCurrent: {
                        await MainActor.run {
                            WeiboCoreGraph.shared.accounts
                                .find(accountID)?.revision == revision
                        }
                    })
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈7）：Bookmarks 收藏列表。
    public func bookmarksPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XPostSummary>
    {
        do {
            return try await runX(owner: owner) {
                account, api, onCookies in
                let page = try await api.bookmarks(
                    account.session, cursor: cursor,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xPost($0, owner: account.id)
                    },
                    nextCursor: page.nextCursor,
                    hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈7）：CreateBookmark/DeleteBookmark。
    public func setBookmarked(id: String, owner: String,
                              bookmarked: Bool) async throws {
        do {
            let target = id.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                throw WeiboCoreError.api("缺少帖子标识，无法收藏")
            }
            try await runX(owner: owner) { account, api, onCookies in
                let revision = account.revision
                let accountID = account.id
                try await api.setBookmarked(
                    account.session, id: target,
                    bookmarked: bookmarked, onCookies: onCookies,
                    isCurrent: {
                        await MainActor.run {
                            WeiboCoreGraph.shared.accounts
                                .find(accountID)?.revision == revision
                        }
                    })
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈8）：Block/取消 Block。复用 Core
    /// 已有 changeRelationship .block 通道（blocks/
    /// create|destroy + friendships/show 回读确认）。
    public func setBlocked(authorID: String, owner: String,
                           blocked: Bool) async throws {
        do {
            let target = authorID.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                throw WeiboCoreError.api("缺少作者标识")
            }
            _ = try await runX(owner: owner) {
                account, api, onCookies in
                guard target != account.session.account.uid else {
                    throw WeiboCoreError.api("不能拉黑自己")
                }
                let revision = account.revision
                let accountID = account.id
                return try await api.changeRelationship(
                    account.session, uid: target,
                    action: .block(blocked),
                    onCookies: onCookies,
                    isCurrent: {
                        await MainActor.run {
                            WeiboCoreGraph.shared.accounts
                                .find(accountID)?.revision == revision
                        }
                    })
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    /// batch59（反馈8）：平台拉黑列表（blocks/list）。
    public func blockedUsersPage(cursor: String?, owner: String)
        async throws -> WeiboPage<XAuthorSummary>
    {
        do {
            return try await runX(owner: owner) {
                account, api, onCookies in
                let page = try await api.blockedUsers(
                    account.session, cursor: cursor,
                    onCookies: onCookies)
                return WeiboPage(
                    items: page.items.map {
                        WeiboProjection.xAuthor(
                            $0, ownUID: account.session.account.uid)
                    },
                    nextCursor: page.nextCursor,
                    hasMore: page.nextCursor != nil)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }

    public func sendDirectMessage(authorID: String, owner: String,
                                  text: String) async throws {
        do {
            let target = authorID.trimmingCharacters(
                in: .whitespacesAndNewlines)
            let content = text.trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !target.isEmpty, !content.isEmpty else {
                throw WeiboCoreError.api("私信接收者或内容为空")
            }
            try await runX(owner: owner) { account, api, onCookies in
                try await api.sendDirectMessage(
                    account.session, recipientID: target,
                    text: content, onCookies: onCookies)
            }
        } catch {
            throw mapWeiboError(error)
        }
    }
}
