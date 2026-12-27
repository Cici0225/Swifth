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

    // batch14 独有功能（协议注释见 ZhihuCoreService）。
    public func localHistory() async -> [ZhihuLocalHistoryEntry] {
        await ZhihuCoreEngine.shared.localHistory()
    }
    public func removeLocalHistory(id: String) async {
        await ZhihuCoreEngine.shared.removeLocalHistory(id: id)
    }
    public func clearLocalHistory() async {
        await ZhihuCoreEngine.shared.clearLocalHistory()
    }
    public func onlineHistory(cursor: String?) async throws -> ZhihuPage<ZhihuOnlineHistoryEntry> {
        try await ZhihuCoreEngine.shared.onlineHistory(cursor: cursor)
    }
    public func deleteOnlineHistory(contentToken: String, contentType: String) async throws {
        try await ZhihuCoreEngine.shared.deleteOnlineHistory(
            contentToken: contentToken, contentType: contentType)
    }
    public func collections(profileKey: String?, cursor: String?) async throws -> ZhihuPage<ZhihuCollectionInfo> {
        try await ZhihuCoreEngine.shared.collections(profileKey: profileKey, cursor: cursor)
    }
    public func collectionItems(collectionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        try await ZhihuCoreEngine.shared.collectionItems(collectionID: collectionID, cursor: cursor)
    }
    public func videoPlaybackURL(videoID: String, contentID: String, contentType: String) async throws -> URL {
        try await ZhihuCoreEngine.shared.videoPlaybackURL(
            videoID: videoID, contentID: contentID, contentType: contentType)
    }
    public func setFollowingQuestion(questionID: String, following: Bool) async throws {
        try await ZhihuCoreEngine.shared.setFollowingQuestion(
            questionID: questionID, following: following)
    }
    public func questionAnswers(questionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        try await ZhihuCoreEngine.shared.questionAnswers(questionID: questionID, cursor: cursor)
    }
    public func blocklist() async -> ZhihuBlocklist {
        await ZhihuCoreEngine.shared.blocklist()
    }
    public func addBlockedKeyword(_ keyword: String) async throws {
        try await ZhihuCoreEngine.shared.addBlockedKeyword(keyword)
    }
    public func removeBlockedKeyword(_ keyword: String) async {
        await ZhihuCoreEngine.shared.removeBlockedKeyword(keyword)
    }
    public func blockAuthor(id: String, name: String) async throws {
        try await ZhihuCoreEngine.shared.blockAuthor(id: id, name: name)
    }
    public func unblockAuthor(id: String) async {
        await ZhihuCoreEngine.shared.unblockAuthor(id: id)
    }
    public func hotSearchWords() async throws -> [String] {
        try await ZhihuCoreEngine.shared.hotSearchWords()
    }
    public func followedQuestions() async throws -> [ZhihuFollowedQuestion] {
        try await ZhihuCoreEngine.shared.followedQuestions()
    }
    public func authorProfile(profileKey: String)
        async throws -> ZhihuAuthorProfile {
        try await ZhihuCoreEngine.shared.authorProfile(profileKey: profileKey)
    }
    public func authorPosts(profileKey: String, cursor: String?)
        async throws -> ZhihuPage<ZhihuItemSummary> {
        try await ZhihuCoreEngine.shared.authorPosts(
            profileKey: profileKey, cursor: cursor)
    }
    public func contacts(profileKey: String, followers: Bool,
                         cursor: String?)
        async throws -> ZhihuPage<ZhihuAuthorSummary> {
        try await ZhihuCoreEngine.shared.contacts(
            profileKey: profileKey, followers: followers, cursor: cursor)
    }
    public func sendDirectMessage(receiverID: String, text: String)
        async throws {
        try await ZhihuCoreEngine.shared.sendDirectMessage(
            receiverID: receiverID, text: text)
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
                    voteupCount: detail.voteupCount, commentCount: detail.commentCount,
                    answerCount: detail.questionAnswerCount ?? 0,
                    followerCount: detail.questionFollowerCount ?? 0)
                result.bodyText = Self.bodyText(fromHTML: detail.html)
                result.blocks = Self.bodyBlocks(fromHTML: detail.html, cover: detail.titleImage,
                    contentID: detail.id, contentType: kind.rawValue)
                result.summary.questionID = detail.questionID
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
                result.blocks = Self.bodyBlocks(fromHTML: pin.html, cover: nil,
                    contentID: pin.id, contentType: "pin")
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                return result
            case .question:
                let question = try await ZhihuAPI.question(rawID)
                var related: [ZhihuItemSummary] = []
                var relatedNext: String? = nil
                if let json = try? await ZhihuClient.shared.json(
                    .get, ZhihuAPI.questionFeedsURL(rawID, order: "default"),
                    include: ZhihuAPI.feedInclude) {
                    let answers = ZhihuContentFilter.apply(
                        ZhihuFeedParser.items(from: json["data"].array),
                        options: .init(quality: false, keywords: false))
                    for item in answers where item.filterReason == nil {
                        itemsByID[item.id] = item
                        related.append(Self.summary(from: item))
                    }
                    // batch14 连续阅读续拉游标（旧 QuestionView 同口径
                    // 不过滤屏蔽词、只过滤屏蔽用户/盐选）。
                    let isEnd = json["paging"]["is_end"].boolValue
                    relatedNext = isEnd ? nil : json["paging"]["next"].nonEmptyString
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
                result.blocks = Self.bodyBlocks(fromHTML: question.detailHTML, cover: nil,
                    contentID: rawID, contentType: "question")
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                result.related = related
                result.relatedNextCursor = relatedNext
                result.questionID = rawID
                result.summary.questionID = rawID
                // batch14 问题关注态真值（旧 QuestionView header 同源
                // relationship.is_following），未登录时为 false 仅作
                // 展示，关注动作仍在 setFollowingQuestion 验登录抛错。
                result.isFollowingQuestion = question.isFollowing
                ZhihuReadingHistory.shared.record(
                    kind: .question, contentID: rawID, title: question.title,
                    excerpt: Self.bodyText(fromHTML: question.detailHTML),
                    authorName: question.author?.name,
                    avatarURL: question.author?.avatarURL)
                return result
            case .zvideo:
                // batch14 zvideo 不再是死条目：旧仓无 zvideo 详情
                // 接口（route 降级网页），本批以 feed 缓存摘要 +
                // play_info 播放块承接；无缓存（历史/直达）时标题
                // 如实占位，播放解析失败由 UI 报错并给网页兜底，
                // 不编造详情字段。content_type 取 "zvideo" 未经
                // 真机验证（NOTES 登记），失败即抛错不假成功。
                let cached = itemsByID[id]
                var result = ZhihuDetailSummary()
                if let cached {
                    result.summary = Self.summary(from: cached)
                } else {
                    result.summary = Self.summary(
                        id: id, kindLabel: kind.label, title: "知乎视频",
                        excerpt: "", author: nil, createdTime: 0,
                        imageURLs: [], voteupCount: 0, commentCount: 0)
                }
                result.summary.videoID = rawID
                result.bodyText = result.summary.excerpt
                result.blocks = [ZhihuBodyBlock(
                    videoID: rawID, contentID: rawID, contentType: "zvideo",
                    coverURL: result.summary.imageURLs.first)]
                result.isLoggedIn = ZhihuAccountStore.shared.isLoggedIn
                ZhihuReadingHistory.shared.record(
                    kind: .zvideo, contentID: rawID,
                    title: result.summary.title.isEmpty ? "知乎视频" : result.summary.title,
                    excerpt: result.summary.excerpt,
                    authorName: result.summary.author.name.isEmpty ? nil : result.summary.author.name,
                    avatarURL: result.summary.author.avatarURL)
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


    // MARK: batch14 独有功能

    func localHistory() -> [ZhihuLocalHistoryEntry] {
        ZhihuReadingHistory.shared.entries.map {
            ZhihuLocalHistoryEntry(
                id: $0.id, kindLabel: $0.contentKind.label,
                title: $0.title, excerpt: $0.excerpt,
                authorName: $0.authorName, avatarURL: $0.avatarURL,
                readAt: $0.readAt)
        }
    }

    func removeLocalHistory(id: String) {
        ZhihuReadingHistory.shared.remove(id: id)
    }

    func clearLocalHistory() {
        ZhihuReadingHistory.shared.clear()
    }

    /// 分页游标只接受知乎域 URL（paging.next 为服务端下发，
    /// 站外游标拒绝跟随，防凭据外带；Client 亦有同口径兜底）。
    private func validatedCursor(_ cursor: String?) throws -> String? {
        guard let cursor, !cursor.isEmpty else { return nil }
        guard let url = URL(string: cursor),
              ZhihuClient.isZhihuHost(url.host) else {
            throw ZhihuError.unsupported("分页地址无效")
        }
        return cursor
    }

    private func paged<T: Sendable>(
        initialURL: String, cursor: String?, include: String? = nil,
        parse: ([ZhihuJSONValue]) -> [T]
    ) async throws -> ZhihuPage<T> {
        let url = try validatedCursor(cursor) ?? initialURL
        do {
            let json = try await ZhihuClient.shared.json(.get, url, include: include)
            let items = parse(json["data"].array)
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

    func onlineHistory(cursor: String?) async throws -> ZhihuPage<ZhihuOnlineHistoryEntry> {
        await primeIfNeeded()
        // 账号功能：未登录如实抛错（旧 HistoryView 只显示提示
        // 文案、接口层无校验；统一层需要可区分的错误态）。
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        return try await paged(
            initialURL: ZhihuAPI.onlineHistoryURL, cursor: cursor
        ) { data in
            data.compactMap(ZhihuOnlineHistoryRecord.init(json:)).map {
                ZhihuOnlineHistoryEntry(
                    contentToken: $0.contentToken, contentType: $0.contentType,
                    title: $0.title, summary: $0.summary,
                    authorName: $0.authorName, detailText: $0.detail,
                    webURL: $0.url,
                    readAt: $0.readTime > 0
                        ? Date(timeIntervalSince1970: TimeInterval($0.readTime)) : nil)
            }
        }
    }

    func deleteOnlineHistory(contentToken: String, contentType: String) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        guard !contentToken.isEmpty, !contentType.isEmpty else {
            throw ZhihuError.unsupported("历史记录标识缺失，无法删除")
        }
        do {
            try await ZhihuAPI.deleteOnlineHistory(
                contentToken: contentToken, contentType: contentType)
        } catch {
            throw Self.mapError(error)
        }
    }

    func hotSearchWords() async throws -> [String] {
        await primeIfNeeded()
        do { return try await ZhihuAPI.hotSearch() }
        catch { throw Self.mapError(error) }
    }

    func followedQuestions() async throws -> [ZhihuFollowedQuestion] {
        await primeIfNeeded()
        // batch33（反馈8）：已登录但缓存 profile 缺
        // url_token 时先刷新 profile 再判定，不直接
        // 误报未登录（关注页误显「登录后显示」根因）。
        if ZhihuAccountStore.shared.isLoggedIn,
           ZhihuAccountStore.shared.profile?.urlToken?.isEmpty != false {
            try? await ZhihuAccountStore.shared.refreshProfile()
        }
        guard ZhihuAccountStore.shared.isLoggedIn,
              let token = ZhihuAccountStore.shared.profile?.urlToken,
              !token.isEmpty else {
            throw ZhihuError.notLoggedIn
        }
        do { return try await ZhihuAPI.followedQuestions(token: token) }
        catch { throw Self.mapError(error) }
    }

    func collections(profileKey: String?, cursor: String?) async throws -> ZhihuPage<ZhihuCollectionInfo> {
        await primeIfNeeded()
        let key: String
        if let profileKey, !profileKey.isEmpty {
            key = profileKey
        } else {
            // 我的收藏夹是账号功能：未登录/无 url_token 如实抛错，
            // 不拿空列表冒充「没有收藏夹」。
            guard ZhihuAccountStore.shared.isLoggedIn,
                  let token = ZhihuAccountStore.shared.profile?.urlToken,
                  !token.isEmpty else {
                throw ZhihuError.notLoggedIn
            }
            key = token
        }
        return try await paged(
            initialURL: ZhihuAPI.collectionsURL(profileKey: key), cursor: cursor
        ) { data in
            data.compactMap(ZhihuCollectionInfoRecord.init(json:)).map {
                ZhihuCollectionInfo(
                    id: $0.id, title: $0.title, description: $0.description,
                    itemCount: $0.itemCount, followerCount: $0.followerCount,
                    isPublic: $0.isPublic)
            }
        }
    }

    func collectionItems(collectionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        await primeIfNeeded()
        let id = collectionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw ZhihuError.unsupported("收藏夹标识缺失")
        }
        // 私密夹未登录时服务端报错透传（401→notLoggedIn），
        // 不预先拦截公开夹的游客浏览（旧 CollectionItemsView 同）。
        let page = try await paged(
            initialURL: ZhihuAPI.collectionItemsURL(collectionID: id),
            cursor: cursor
        ) { data in ZhihuFeedParser.items(from: data) }
        var items: [ZhihuItemSummary] = []
        for item in page.items {
            itemsByID[item.id] = item
            items.append(Self.summary(from: item))
        }
        return ZhihuPage(items: items, nextCursor: page.nextCursor,
                         hasMore: page.hasMore)
    }

    func videoPlaybackURL(videoID: String, contentID: String, contentType: String) async throws -> URL {
        await primeIfNeeded()
        let vid = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !vid.isEmpty else {
            throw ZhihuError.unsupported("视频标识缺失，无法播放")
        }
        do {
            return try await ZhihuAPI.videoPlaybackURL(
                videoID: vid,
                contentID: contentID.isEmpty ? "0" : contentID,
                contentType: contentType.isEmpty ? "answer" : contentType)
        } catch {
            throw Self.mapError(error)
        }
    }

    func setFollowingQuestion(questionID: String, following: Bool) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        let id = questionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw ZhihuError.unsupported("问题标识缺失")
        }
        do {
            try await ZhihuAPI.followQuestion(id, follow: following)
        } catch {
            throw Self.mapError(error)
        }
    }

    func questionAnswers(questionID: String, cursor: String?) async throws -> ZhihuPage<ZhihuItemSummary> {
        await primeIfNeeded()
        let id = questionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw ZhihuError.unsupported("问题标识缺失")
        }
        // 连续阅读口径同旧 AnswerNavigator/QuestionView：默认排序，
        // 过滤屏蔽用户与盐选，不做质量/屏蔽词过滤。
        let page = try await paged(
            initialURL: ZhihuAPI.questionFeedsURL(id, order: "default"),
            cursor: cursor, include: ZhihuAPI.feedInclude
        ) { data in
            ZhihuContentFilter.apply(
                ZhihuFeedParser.items(from: data),
                options: .init(quality: false, keywords: false))
                .filter { $0.filterReason == nil && $0.target.kind == .answer }
        }
        var items: [ZhihuItemSummary] = []
        for item in page.items {
            itemsByID[item.id] = item
            items.append(Self.summary(from: item))
        }
        return ZhihuPage(items: items, nextCursor: page.nextCursor,
                         hasMore: page.hasMore)
    }

    func blocklist() -> ZhihuBlocklist {
        let settings = ZhihuAppSettings.shared
        var list = ZhihuBlocklist()
        list.keywords = settings.blockedKeywords
        list.users = settings.blockedUsers.map {
            ZhihuBlockedUserSummary(id: $0.id, name: $0.name)
        }
        return list
    }

    func addBlockedKeyword(_ keyword: String) throws {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        // 空词会让过滤恒真（VERIFY O4），入口直接拒绝不落盘。
        guard !trimmed.isEmpty else {
            throw ZhihuError.unsupported("屏蔽词不能为空")
        }
        ZhihuAppSettings.shared.addKeyword(trimmed)
    }

    func removeBlockedKeyword(_ keyword: String) {
        ZhihuAppSettings.shared.removeKeyword(keyword)
    }

    func blockAuthor(id: String, name: String) throws {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "0" else {
            throw ZhihuError.unsupported("该作者没有可屏蔽的标识（匿名或缺少标识）")
        }
        ZhihuAppSettings.shared.blockUser(
            id: trimmed, name: name.isEmpty ? trimmed : name)
    }

    func unblockAuthor(id: String) {
        ZhihuAppSettings.shared.unblockUser(id: id)
    }

    // batch37：作者主页三件套 + 私信。
    func authorProfile(profileKey: String)
        async throws -> ZhihuAuthorProfile {
        await primeIfNeeded()
        let key = profileKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw ZhihuError.unsupported("缺少知乎作者标识（url_token）")
        }
        do {
            let p = try await ZhihuAPI.people(key)
            var result = ZhihuAuthorProfile()
            result.author.id = p.id
            result.author.name = p.name
            result.author.headline = p.headline.isEmpty ? nil : p.headline
            result.author.avatarURL = p.avatarURL
            result.author.profileKey = p.urlToken.isEmpty ? key : p.urlToken
            result.bio = p.description.isEmpty ? p.headline : p.description
            result.followingCount = p.followingCount
            result.followerCount = p.followerCount
            result.postsCount = p.answerCount + p.articleCount
            result.isFollowing = p.isFollowing
            return result
        } catch { throw Self.mapError(error) }
    }

    func authorPosts(profileKey: String, cursor: String?)
        async throws -> ZhihuPage<ZhihuItemSummary> {
        await primeIfNeeded()
        let key = profileKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw ZhihuError.unsupported("缺少知乎作者标识（url_token）")
        }
        let page = try await paged(
            initialURL: ZhihuAPI.memberContentURL(key, kind: .answer),
            cursor: cursor, include: ZhihuAPI.feedInclude
        ) { data in ZhihuFeedParser.items(from: data) }
        var items: [ZhihuItemSummary] = []
        for item in page.items {
            itemsByID[item.id] = item
            items.append(Self.summary(from: item))
        }
        return ZhihuPage(items: items, nextCursor: page.nextCursor,
                         hasMore: page.hasMore)
    }

    func contacts(profileKey: String, followers: Bool, cursor: String?)
        async throws -> ZhihuPage<ZhihuAuthorSummary> {
        await primeIfNeeded()
        let key = profileKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw ZhihuError.unsupported("缺少知乎作者标识（url_token）")
        }
        return try await paged(
            initialURL: ZhihuAPI.contactsURL(key, followers: followers),
            cursor: cursor,
            include: "data[*].follower_count,headline,avatar_url,url_token,is_following"
        ) { data in
            data.compactMap(ZhihuAuthorRecord.init(json:)).map { record in
                var author = ZhihuAuthorSummary()
                author.id = record.id
                author.name = record.name
                author.headline = record.headline.isEmpty
                    ? nil : record.headline
                author.avatarURL = record.avatarURL
                author.profileKey = record.profileKey
                author.badgeText = record.badgeText
                return author
            }
        }
    }

    func sendDirectMessage(receiverID: String, text: String) async throws {
        await primeIfNeeded()
        guard ZhihuAccountStore.shared.isLoggedIn else {
            throw ZhihuError.notLoggedIn
        }
        let receiver = receiverID.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !receiver.isEmpty, !content.isEmpty else {
            throw ZhihuError.unsupported("私信接收者或内容为空")
        }
        do {
            try await ZhihuAPI.sendDirectMessage(
                receiverID: receiver, text: content)
        } catch { throw Self.mapError(error) }
    }

    // MARK: 映射

    static func summary(from item: ZhihuFeedItem) -> ZhihuItemSummary {
        var result = summary(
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
        // batch14：连续阅读/关注问题与视频播放的标识随摘要带出。
        result.questionID = item.target.questionID
        if item.target.kind == .zvideo { result.videoID = item.target.id }
        return result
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
        item.childCount = comment.childCommentCount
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

    /// batch14：正文块新增视频。旧正文模板把视频做成
    /// video-box 锚点（zhihu.com/video/<id>，旧 ContentViews
    /// 正则改写为 zhihupp://video/…），想法正文已是内部链接；
    /// 两种形态与直接 <video src> 都在此拆成视频块，播放走
    /// videoPlaybackURL 解析，不再把视频封面当图片展示。
    static func bodyBlocks(
        fromHTML html: String, cover: URL?,
        contentID: String = "0", contentType: String = "answer"
    ) -> [ZhihuBodyBlock] {
        var blocks: [ZhihuBodyBlock] = []
        var seenImages: Set<String> = []
        var seenVideos: Set<String> = []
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
        func appendVideo(_ block: ZhihuBodyBlock) {
            let key = block.directVideoURL?.absoluteString
                ?? "\(block.videoID ?? "")|\(block.contentID ?? "")|\(block.contentType ?? "")"
            guard seenVideos.insert(key).inserted else { return }
            if let cover = block.imageURL { seenImages.insert(cover.absoluteString) }
            blocks.append(block)
        }
        if let cover, !html.contains(cover.absoluteString) {
            appendImage(url: cover, width: nil, height: nil)
        }
        let pattern = "(?s)<a\\b[^>]*href=\"[^\"]*(?:zhihupp://video/|zhihu\\.com/video/)[^\"]*\"[^>]*>.*?</a>|<video\\b[^>]*>|<img\\b[^>]*>"
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: .caseInsensitive)
        else {
            appendText(html)
            return blocks
        }
        var cursor = html.startIndex
        var mediaCount = 0
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html) else { continue }
            appendText(String(html[cursor..<range.lowerBound]))
            cursor = range.upperBound
            let tag = String(html[range])
            let lower = tag.lowercased()
            if lower.hasPrefix("<a") {
                guard let href = attribute("href", in: tag) else { continue }
                let decoded = ZhihuHTML.decodeEntities(href)
                let coverURL = attribute("src", in: tag)
                    .flatMap { URL(string: ZhihuHTML.decodeEntities($0)) }
                if decoded.hasPrefix("zhihupp://video/"),
                   let url = URL(string: decoded),
                   let route = ZhihuLinkResolver.route(for: url),
                   case .video(let target) = route, !target.videoID.isEmpty {
                    appendVideo(ZhihuBodyBlock(
                        videoID: target.videoID, contentID: target.contentID,
                        contentType: target.contentType, coverURL: coverURL))
                } else if let videoID = Self.videoID(inZhihuVideoURL: decoded) {
                    appendVideo(ZhihuBodyBlock(
                        videoID: videoID, contentID: contentID,
                        contentType: contentType, coverURL: coverURL))
                }
            } else if lower.hasPrefix("<video") {
                if let raw = attribute("src", in: tag),
                   let url = URL(string: ZhihuHTML.decodeEntities(raw)),
                   url.scheme == "http" || url.scheme == "https" {
                    let poster = attribute("poster", in: tag)
                        .flatMap { URL(string: ZhihuHTML.decodeEntities($0)) }
                    appendVideo(ZhihuBodyBlock(directVideoURL: url, coverURL: poster))
                }
            } else {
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
            }
            mediaCount += 1
            if mediaCount >= 99 { break }
        }
        appendText(String(html[cursor...]))
        return blocks
    }

    private static func videoID(inZhihuVideoURL url: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "zhihu\\.com/video/(\\d+)", options: .caseInsensitive),
            let match = regex.firstMatch(
                in: url, range: NSRange(url.startIndex..., in: url)),
            let range = Range(match.range(at: 1), in: url)
        else { return nil }
        return String(url[range])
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
