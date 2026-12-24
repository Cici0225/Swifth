import Foundation

// 知乎 Core 真实现（batch10）：实现 batch3 ZhihuCoreService 协议，
// 替代 UnavailableZhihuCoreService 占位。逻辑对照旧仓
// App/ZhihuContentInterface.swift（feed 四面/搜索/详情/评论/赞同/
// 收藏/关注）逐段迁入，DTO 换 batch3 边界模型；
// postComment/createFavoriteFolder 发布类不迁。
// 状态（各面 loader、搜索 loader、条目缓存）收进 @MainActor 引擎，
// 与旧仓 ZhihuEntry 静态状态同语义但隔离明确；对外 struct Sendable。

public struct ZhihuLiveCoreService: ZhihuCoreService {
    public init() {}

    public func accountSummary() async -> ZhihuAccountSummary {
        await ZhihuCoreEngine.shared.summary()
    }

    public func validateLogin() async throws -> ZhihuAccountSummary {
        try await ZhihuCoreEngine.shared.validateLogin()
    }

    public func logout() async throws {
        await ZhihuCoreEngine.shared.logout()
    }

    /// 网页登录拿到 Cookie 后调用：写入并经 /api/v4/me 校验，
    /// 失败恢复原 Cookie（源 AccountStore.login）。凭据只进 Keychain。
    public func login(cookies: [String: String]) async throws -> ZhihuAccountSummary {
        try await ZhihuCoreEngine.shared.login(cookies: cookies)
    }

    /// 最近一次 40352 风控验证地址（壳层据此出验证入口），无则 nil。
    public func verificationURL() async -> URL? {
        await ZhihuCoreEngine.shared.verificationURL
    }

    public func feed(surface: ZhihuFeedSurface, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        try await ZhihuCoreEngine.shared.feed(surface: surface, cursor: cursor)
    }

    public func search(query: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        try await ZhihuCoreEngine.shared.search(query: query, cursor: cursor)
    }

    public func detail(id: String) async throws -> ZhihuDetailSummary {
        try await ZhihuCoreEngine.shared.detail(id: id)
    }

    public func comments(id: String, cursor: String?, hot: Bool) async throws -> ZhihuPage<ZhihuCommentSummary> {
        try await ZhihuCoreEngine.shared.comments(id: id, cursor: cursor, hot: hot)
    }

    public func childComments(commentID: String) async throws -> [ZhihuCommentSummary] {
        try await ZhihuCoreEngine.shared.childComments(commentID: commentID)
    }

    public func setVote(id: String, state: Int) async throws -> Int? {
        try await ZhihuCoreEngine.shared.setVote(id: id, state: state)
    }

    public func setCommentLiked(commentID: String, liked: Bool) async throws {
        try await ZhihuCoreEngine.shared.setCommentLiked(commentID: commentID, liked: liked)
    }

    public func favoriteFolders(id: String) async throws -> [ZhihuFavoriteFolder] {
        try await ZhihuCoreEngine.shared.favoriteFolders(id: id)
    }

    public func setFavorite(id: String, folderID: String, add: Bool) async throws {
        try await ZhihuCoreEngine.shared.setFavorite(id: id, folderID: folderID, add: add)
    }

    public func setFollowingAuthor(profileKey: String, following: Bool) async throws {
        try await ZhihuCoreEngine.shared.setFollowingAuthor(profileKey: profileKey, following: following)
    }
}

@MainActor
final class ZhihuCoreEngine {
    static let shared = ZhihuCoreEngine()

    private var primed = false
    /// batch12：prime 在途合并。旧写法先置 primed 再 await，
    /// 并发首调直接跳过游客 Cookie/刷新拿到未 prime 状态。
    private var primeTask: Task<Void, Never>?
    private var primeGeneration = 0
    private var surfaceLoaders: [String: ZhihuPagedLoader<ZhihuFeedItem>] = [:]
    private var searchLoader: ZhihuPagedLoader<ZhihuSearchResultRecord>?
    private var searchQuery = ""
    private var itemsByID: [String: ZhihuFeedItem] = [:]
    private(set) var verificationURL: URL?

    private init() {}

    // MARK: 账号

    func summary() -> ZhihuAccountSummary {
        var summary = ZhihuAccountSummary()
        if ZhihuAccountStore.shared.isLoggedIn, let profile = ZhihuAccountStore.shared.profile {
            summary.id = profile.id
            summary.name = profile.name
            summary.headline = profile.headline.isEmpty ? nil : profile.headline
            summary.avatarURL = profile.avatarURL.flatMap(URL.init(string:))
            summary.profileKey = profile.urlToken
        }
        return summary
    }

    func validateLogin() async throws -> ZhihuAccountSummary {
        // batch11：直连需鉴权的 /api/v4/me 校验，不走
        // primeIfNeeded 的吞错路径；401 如实抛 notLoggedIn，
        // 不再拿缓存 profile 假成功。
        do {
            try await ZhihuAccountStore.shared.refreshProfile()
        } catch {
            let mapped = Self.mapError(error)
            await ZhihuAccountHost.shared.update(summary())
            throw mapped
        }
        let summary = summary()
        guard summary.isLoggedIn else { throw ZhihuError.notLoggedIn }
        await ZhihuAccountHost.shared.update(summary)
        return summary
    }

    func login(cookies: [String: String]) async throws -> ZhihuAccountSummary {
        do {
            try await ZhihuAccountStore.shared.login(cookies: cookies)
        } catch {
            throw Self.mapError(error)
        }
        // batch11：登录成功清全部 loader/缓存，游客态或上一账号
        // 的列表不得串到新账号；primed 重置，下次取数重新 prime
        //（补 d_c0 / 刷新 profile）。
        resetCaches()
        let summary = summary()
        await ZhihuAccountHost.shared.update(summary)
        return summary
    }

    func logout() async {
        ZhihuAccountStore.shared.logout()
        // batch11：primed 一并重置，登出后下次取数重新申请游客
        // Cookie 并刷新账号快照，不再停留在已登录 prime 态。
        resetCaches()
        await ZhihuAccountHost.shared.clear()
    }

    private func resetCaches() {
        primed = false
        primeGeneration += 1
        primeTask = nil
        surfaceLoaders = [:]
        searchLoader = nil
        searchQuery = ""
        itemsByID = [:]
        verificationURL = nil
    }

    private func primeIfNeeded() async {
        if primed { return }
        if let primeTask {
            await primeTask.value
            return
        }
        let generation = primeGeneration
        let task = Task { @MainActor in
            await ZhihuClient.shared.ensureGuestCookies()
            // prime 允许失败继续（离线用缓存 profile），但 401 时
            // refreshProfile 已清 profile，summary 不会假登录；
            // 真校验走 validateLogin 的抛错路径。
            try? await ZhihuAccountStore.shared.refreshProfile()
            await ZhihuAccountHost.shared.update(self.summary())
        }
        primeTask = task
        await task.value
        // 期间 login/logout 已 reset 时不把 primed 置回。
        if generation == primeGeneration {
            primed = true
            primeTask = nil
        }
    }

    // MARK: Feed 四面

    func feed(surface: ZhihuFeedSurface, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        await primeIfNeeded()
        // 关注流必须登录（z_c0）：未登录如实抛错，不用游客流冒充。
        if surface == .following, !ZhihuAccountStore.shared.isLoggedIn {
            throw ZhihuError.notLoggedIn
        }
        let loader = surfaceLoaders[surface.rawValue] ?? makeSurfaceLoader(surface)
        surfaceLoaders[surface.rawValue] = loader
        return try await page(from: loader, cursor: cursor)
    }

    private func makeSurfaceLoader(_ surface: ZhihuFeedSurface) -> ZhihuPagedLoader<ZhihuFeedItem> {
        switch surface {
        case .home:
            let source = ZhihuRecommendationSource.web
            return ZhihuPagedLoader<ZhihuFeedItem>(
                include: ZhihuAPI.feedInclude,
                appHeaders: { source.appHeaders },
                initialURL: { ZhihuRecommendationSource.url },
                parse: { json in
                    ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: true))
                },
                willLoad: { await ZhihuLastReadReporter.shared.touch($0) })
        case .following:
            // GET /api/v3/moments，paging.next 分页；不做质量过滤，
            // 屏蔽词/屏蔽用户/盐选过滤保留；签名走网页身份。
            return ZhihuPagedLoader<ZhihuFeedItem>(
                initialURL: { "https://www.zhihu.com/api/v3/moments?limit=10&desktop=true" },
                parse: { json in
                    ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: false))
                })
        case .discover:
            let source = ZhihuRecommendationSource.android
            return ZhihuPagedLoader<ZhihuFeedItem>(
                include: ZhihuAPI.feedInclude,
                appHeaders: { source.appHeaders },
                initialURL: { ZhihuRecommendationSource.url },
                parse: { json in
                    ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: false))
                },
                willLoad: { await ZhihuLastReadReporter.shared.touch($0) })
        case .hot:
            return ZhihuPagedLoader<ZhihuFeedItem>(
                initialURL: { ZhihuAPI.hotListURL },
                parse: { json in
                    ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: false, paid: false))
                })
        }
    }

    private func page(
        from loader: ZhihuPagedLoader<ZhihuFeedItem>, cursor: String?
    ) async throws -> ZhihuPage<ZhihuItemSummary> {
        let loadedBefore = loader.items.count
        let isRefresh = cursor == nil || !loader.hasLoaded
        if isRefresh { await loader.refresh() } else { await loader.loadMore() }
        if loader.wasCancelled { throw CancellationError() }
        if let error = loader.error {
            verificationURL = error.verificationURL
            // 40352 风控走 verificationURL 分流；401 补游客 Cookie 无用。
            if error.verificationURL == nil, error.statusCode != 401 {
                try await Task.sleep(for: .seconds(1.5))
                // force 重新申请游客 Cookie（已有 d_c0 时旧
                // ensure 直接返回，重试补 Cookie 为空操作）。
                await ZhihuClient.shared.ensureGuestCookies(force: true)
                if isRefresh { await loader.refresh() } else { await loader.loadMore() }
            }
            if loader.wasCancelled { throw CancellationError() }
            if let retryError = loader.error {
                verificationURL = retryError.verificationURL
                throw Self.mapError(retryError)
            }
        }
        verificationURL = nil
        let newItems = isRefresh ? loader.items : Array(loader.items.dropFirst(loadedBefore))
        // 保持接口顺序（推荐序/时间线/榜单序），不做本地重排。
        let visible = newItems.filter { $0.filterReason == nil }
        for item in visible { itemsByID[item.id] = item }
        let hasMore = !loader.isEnd
        return ZhihuPage(
            items: visible.map(Self.summary(from:)),
            nextCursor: hasMore ? String(loader.items.count) : nil,
            hasMore: hasMore)
    }

    // MARK: 搜索

    func search(query: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        await primeIfNeeded()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ZhihuPage(items: []) }
        if searchLoader == nil || searchQuery != trimmed || cursor == nil {
            searchQuery = trimmed
            searchLoader = ZhihuPagedLoader<ZhihuSearchResultRecord>(
                include: "data[*].highlight,object,type",
                initialURL: { ZhihuAPI.searchURL(trimmed) },
                parse: { json in ZhihuSearchResultRecord.parse(json["data"].array) })
        }
        guard let loader = searchLoader else { return ZhihuPage(items: []) }
        let loadedBefore = loader.items.count
        let isRefresh = cursor == nil || !loader.hasLoaded
        if isRefresh { await loader.refresh() } else { await loader.loadMore() }
        if loader.wasCancelled { throw CancellationError() }
        if let error = loader.error {
            verificationURL = error.verificationURL
            throw Self.mapError(error)
        }
        verificationURL = nil
        let newResults = isRefresh ? loader.items : Array(loader.items.dropFirst(loadedBefore))
        var items: [ZhihuItemSummary] = []
        for result in newResults {
            // batch3 接口面只有内容结果；people 结果不进统一搜索页
            // （旧仓 ZhihuSearchPage.people 无对应边界字段），如实丢弃不冒充内容。
            if case .content(let item) = result {
                itemsByID[item.id] = item
                items.append(Self.summary(from: item))
            }
        }
        let hasMore = !loader.isEnd
        return ZhihuPage(
            items: items,
            nextCursor: hasMore ? String(loader.items.count) : nil,
            hasMore: hasMore)
    }

    // MARK: 详情

    func detail(id: String) async throws -> ZhihuDetailSummary {
        await primeIfNeeded()
        let (kind, rawID) = Self.parseID(id)
        if let item = itemsByID[id] {
            ZhihuLastReadReporter.shared.read(item)
        }
        do {
            switch kind {
            case .answer, .article:
                let detail = try await ZhihuAPI.contentDetail(kind: kind, id: rawID)
                ZhihuReadingHistory.shared.record(detail)
                var result = ZhihuDetailSummary()
                result.summary = Self.summary(
                    id: id, kindLabel: kind.label, title: detail.title,
                    excerpt: "", author: detail.author,
                    createdTime: detail.createdTime,
                    imageURLs: Self.imageURLs(fromHTML: detail.html, cover: detail.titleImage),
                    voteupCount: detail.voteupCount, commentCount: detail.commentCount)
                result.bodyText = Self.bodyText(fromHTML: detail.html)
                result.blocks = Self.bodyBlocks(fromHTML: detail.html, cover: detail.titleImage)
                result.voteState = detail.voteState == .up ? 1 : (detail.voteState == .down ? -1 : 0)
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                result.isFavorited = detail.isFavorited == true
                result.favoriteCount = detail.favoriteCount
                result.questionID = detail.questionID
                return result
            case .pin:
                let pin = try await ZhihuAPI.pin(rawID)
                ZhihuReadingHistory.shared.record(pin)
                var result = ZhihuDetailSummary()
                result.summary = Self.summary(
                    id: id, kindLabel: kind.label, title: "",
                    excerpt: "", author: pin.author,
                    createdTime: pin.createdTime,
                    imageURLs: Self.imageURLs(fromHTML: pin.html, cover: nil),
                    voteupCount: pin.likeCount, commentCount: pin.commentCount)
                result.bodyText = Self.bodyText(fromHTML: pin.html)
                result.blocks = Self.bodyBlocks(fromHTML: pin.html, cover: nil)
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                return result
            case .question:
                let question = try await ZhihuAPI.question(rawID)
                var related: [ZhihuItemSummary] = []
                if let json = try? await ZhihuClient.shared.json(
                    .get, ZhihuAPI.questionFeedsURL(rawID, order: "default"),
                    include: ZhihuAPI.feedInclude) {
                    let answers = ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: false))
                    for item in answers where item.filterReason == nil {
                        itemsByID[item.id] = item
                        related.append(Self.summary(from: item))
                    }
                }
                var result = ZhihuDetailSummary()
                result.summary = Self.summary(
                    id: id, kindLabel: kind.label, title: question.title,
                    excerpt: "", author: question.author,
                    createdTime: 0,
                    imageURLs: Self.imageURLs(fromHTML: question.detailHTML, cover: nil),
                    voteupCount: 0, commentCount: question.commentCount,
                    answerCount: question.answerCount, followerCount: question.followerCount,
                    topics: question.topics)
                result.bodyText = Self.bodyText(fromHTML: question.detailHTML)
                result.blocks = Self.bodyBlocks(fromHTML: question.detailHTML, cover: nil)
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                result.related = related
                return result
            default:
                throw ZhihuError.unsupported("暂不支持打开该知乎内容")
            }
        } catch {
            throw Self.mapError(error)
        }
    }

    // MARK: 评论

    func comments(id: String, cursor: String?, hot: Bool) async throws -> ZhihuPage<ZhihuCommentSummary> {
        await primeIfNeeded()
        let (kind, rawID) = Self.parseID(id)
        let url = cursor ?? ZhihuAPI.rootCommentsURL(kind: kind, id: rawID, order: hot ? "score" : "ts")
        do {
            let json = try await ZhihuClient.shared.json(.get, url)
            let items = json["data"].array.compactMap(ZhihuCommentRecord.init(json:)).map(Self.summary(from:))
            let next = json["paging"]["next"].nonEmptyString
            let isEnd = json["paging"]["is_end"].bool ?? (next == nil)
            return ZhihuPage(
                items: items,
                nextCursor: isEnd ? nil : next,
                hasMore: !isEnd && next != nil)
        } catch {
            throw Self.mapError(error)
        }
    }

    func childComments(commentID: String) async throws -> [ZhihuCommentSummary] {
        // batch12 prime 四函数：旧写法不 prime，冷启动直达
        // 楼中楼时无 d_c0 签名被拒。
        await primeIfNeeded()
        do {
            let json = try await ZhihuClient.shared.json(.get, ZhihuAPI.childCommentsURL(commentID))
            return json["data"].array.compactMap(ZhihuCommentRecord.init(json:)).map(Self.summary(from:))
        } catch {
            throw Self.mapError(error)
        }
    }

    // MARK: 互动（用户点击触发，单发不重试）

    func setVote(id: String, state: Int) async throws -> Int? {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        let (kind, rawID) = Self.parseID(id)
        // batch11：不支持的 kind 如实抛 unsupported（API 层亦抛错兜底）；
        // 文章反对无已核实映射（旧 voting:0 实为取消），不假成功。
        guard kind == .answer || kind == .article else {
            throw ZhihuError.unsupported("该内容形态暂不支持赞同")
        }
        if kind == .article, state < 0 {
            throw ZhihuError.unsupported("文章暂不支持反对")
        }
        let voteState: ZhihuVoteState = state > 0 ? .up : (state < 0 ? .down : .neutral)
        do {
            return try await ZhihuAPI.vote(kind: kind, id: rawID, state: voteState)
        } catch {
            throw Self.mapError(error)
        }
    }

    func setCommentLiked(commentID: String, liked: Bool) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        do {
            try await ZhihuAPI.likeComment(commentID, like: liked)
        } catch {
            throw Self.mapError(error)
        }
    }

    func favoriteFolders(id: String) async throws -> [ZhihuFavoriteFolder] {
        await primeIfNeeded()
        let (kind, rawID) = Self.parseID(id)
        guard kind == .answer || kind == .article else {
            throw ZhihuError.unsupported("该内容形态暂不支持收藏")
        }
        do {
            return try await ZhihuAPI.favoriteFolders(kind: kind, id: rawID).map {
                ZhihuFavoriteFolder(
                    id: $0.id, title: $0.title, isPublic: $0.isPublic,
                    itemCount: $0.itemCount, isFavorited: $0.isFavorited)
            }
        } catch {
            throw Self.mapError(error)
        }
    }

    func setFavorite(id: String, folderID: String, add: Bool) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        let (kind, rawID) = Self.parseID(id)
        // 与 favoriteFolders 同口径验 kind，旧写法不验，
        // pin/question 收藏会打错接口还可能假成功。
        guard kind == .answer || kind == .article else {
            throw ZhihuError.unsupported("该内容形态暂不支持收藏")
        }
        do {
            try await ZhihuAPI.setFavorite(kind: kind, id: rawID, folderID: folderID, add: add)
        } catch {
            throw Self.mapError(error)
        }
    }

    func setFollowingAuthor(profileKey: String, following: Bool) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else { throw ZhihuError.notLoggedIn }
        let key = profileKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key != "0" else {
            throw ZhihuError.unsupported("该作者没有可关注的主页（匿名或缺少标识）")
        }
        guard ZhihuAccountStore.shared.profile?.urlToken != key else {
            throw ZhihuError.unsupported("不能关注自己")
        }
        do {
            try await ZhihuAPI.followMember(key, follow: following)
        } catch {
            throw Self.mapError(error)
        }
    }

    // MARK: 映射

    static func summary(from item: ZhihuFeedItem) -> ZhihuItemSummary {
        summary(
            id: item.id, kindLabel: item.target.kind.label,
            title: item.target.title, excerpt: item.target.excerpt,
            author: item.target.author,
            createdTime: item.target.effectiveTime,
            imageURLs: item.target.thumbnail.map { [$0] } ?? [],
            voteupCount: item.target.voteupCount,
            commentCount: item.target.commentCount,
            answerCount: item.target.answerCount,
            followerCount: item.target.followerCount,
            actionText: item.actionText, metricText: item.metricText)
    }

    static func summary(
        id: String, kindLabel: String, title: String, excerpt: String,
        author: ZhihuAuthorRecord?, createdTime: Int, imageURLs: [URL],
        voteupCount: Int, commentCount: Int,
        answerCount: Int = 0, followerCount: Int = 0,
        actionText: String? = nil, metricText: String? = nil,
        topics: [String] = []
    ) -> ZhihuItemSummary {
        var item = ZhihuItemSummary()
        item.id = id
        item.kindLabel = kindLabel
        item.title = title
        item.excerpt = excerpt
        if let author {
            item.author.id = author.id
            item.author.name = author.name
            item.author.headline = author.headline.isEmpty ? nil : author.headline
            item.author.avatarURL = author.avatarURL
            item.author.profileKey = author.profileKey
            item.author.badgeText = author.badgeText
        }
        item.createdAt = createdTime > 0
            ? Date(timeIntervalSince1970: TimeInterval(createdTime)) : nil
        item.imageURLs = imageURLs
        item.voteupCount = voteupCount
        item.commentCount = commentCount
        item.answerCount = answerCount
        item.followerCount = followerCount
        item.actionText = actionText
        item.metricText = metricText
        item.topics = topics
        return item
    }

    static func summary(from comment: ZhihuCommentRecord) -> ZhihuCommentSummary {
        var item = ZhihuCommentSummary()
        item.id = comment.id
        if let author = comment.author {
            item.author.id = author.id
            item.author.name = author.name
            item.author.headline = author.headline.isEmpty ? nil : author.headline
            item.author.avatarURL = author.avatarURL
            item.author.profileKey = author.profileKey
            item.author.badgeText = author.badgeText
        }
        item.text = comment.text
        item.imageURL = comment.imageURL
        item.likeCount = comment.likeCount
        item.liked = comment.liked
        item.createdAt = comment.createdTime > 0
            ? Date(timeIntervalSince1970: TimeInterval(comment.createdTime)) : nil
        item.replyToName = comment.replyToName
        item.authorTag = comment.authorTag
        item.children = comment.childComments.map(summary(from:))
        return item
    }

    static func parseID(_ id: String) -> (ZhihuContentKind, String) {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = ZhihuContentKind(rawValue: parts[0]) else {
            return (.unknown, id)
        }
        return (kind, parts[1])
    }

    static func mapError(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let zhihu = error as? ZhihuError { return zhihu }
        if let http = error as? ZhihuHTTPError {
            if let url = http.verificationURL {
                return ZhihuError.verificationRequired(url)
            }
            if http.statusCode == 401 { return ZhihuError.notLoggedIn }
            return ZhihuError.network(http.message)
        }
        return ZhihuError.network(error.localizedDescription)
    }

    // MARK: HTML 正文拆块（源 ZhihuContentInterface 工具段原样迁入）

    static func bodyText(fromHTML html: String) -> String {
        var text = html
        text = text.replacingOccurrences(
            of: "(?s)<(script|style)[^>]*>.*?</\\1>", with: "",
            options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(
            of: "<br\\s*/?>", with: "\n",
            options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(
            of: "</(p|div|h[1-6]|blockquote|li|figure)>", with: "\n\n",
            options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(
            of: "<li[^>]*>", with: "· ",
            options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = ZhihuHTML.decodeEntities(text)
        let lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        var result: [String] = []
        for line in lines {
            if line.isEmpty {
                if result.last?.isEmpty == false { result.append("") }
            } else {
                result.append(line)
            }
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func imageURLs(fromHTML html: String, cover: URL?) -> [URL] {
        var urls: [URL] = []
        if let cover { urls.append(cover) }
        let pattern = "<img[^>]+(?:data-original|src)=\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: .caseInsensitive) else { return urls }
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let raw = ZhihuHTML.decodeEntities(String(html[range]))
            if let url = URL(string: raw), !urls.contains(url) {
                urls.append(url)
            }
            if urls.count >= 99 { break }
        }
        return urls
    }

    static func bodyBlocks(fromHTML html: String, cover: URL?) -> [ZhihuBodyBlock] {
        var blocks: [ZhihuBodyBlock] = []
        var seenImages: Set<String> = []
        func appendText(_ segment: String) {
            for paragraph in bodyText(fromHTML: segment).components(separatedBy: "\n") {
                let trimmed = paragraph.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    blocks.append(ZhihuBodyBlock(text: trimmed))
                }
            }
        }
        func appendImage(url: URL, width: Int?, height: Int?) {
            guard seenImages.insert(url.absoluteString).inserted else { return }
            blocks.append(ZhihuBodyBlock(imageURL: url, width: width, height: height))
        }
        if let cover, !html.contains(cover.absoluteString) {
            appendImage(url: cover, width: nil, height: nil)
        }
        let pattern = "<img\\b[^>]*>"
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: .caseInsensitive)
        else {
            appendText(html)
            return blocks
        }
        var cursor = html.startIndex
        var imageCount = 0
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html) else { continue }
            appendText(String(html[cursor..<range.lowerBound]))
            cursor = range.upperBound
            let tag = String(html[range])
            guard let raw = attribute("data-original", in: tag)
                ?? attribute("data-actualsrc", in: tag)
                ?? attribute("src", in: tag),
                let url = URL(string: ZhihuHTML.decodeEntities(raw)),
                url.scheme == "http" || url.scheme == "https"
            else { continue }
            appendImage(
                url: url,
                width: attribute("data-rawwidth", in: tag).flatMap(Int.init)
                    ?? attribute("width", in: tag).flatMap(Int.init),
                height: attribute("data-rawheight", in: tag).flatMap(Int.init)
                    ?? attribute("height", in: tag).flatMap(Int.init))
            imageCount += 1
            if imageCount >= 99 { break }
        }
        appendText(String(html[cursor...]))
        return blocks
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\(name)\\s*=\\s*\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(
                in: tag, range: NSRange(tag.startIndex..., in: tag)),
            let range = Range(match.range(at: 1), in: tag)
        else { return nil }
        let value = String(tag[range])
        return value.isEmpty ? nil : value
    }
}
