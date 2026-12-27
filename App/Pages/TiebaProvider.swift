import Foundation
import TiebaModule

// 贴吧统一层适配器（批次2）：实现批次1 PlatformContentProvider，
// 把 TiebaModule 核心链路模型映射为 UnifiedPost/UnifiedComment。
// 对照 Swift/App/TiebaUnifiedPages.swift + TiebaEntry.aggregatePage /
// followingForumsPage / searchPage / accountSummary 签名；
// 详情/评论旧仓无公开数据签名（只能宿主原生页），新仓由
// TiebaCoreService.threadDetail/threadPosts 提供，收编进统一详情。
// 无发布接口。搜索结果经 UnifiedFilterRules 过滤（旧 searchPage
// 注释称已过滤、实现未过滤，此处补齐）。
// batch12 签名落地（E-03/E-04，见 NOTES.md）：following 模式抛
// unsupported 隐藏；点赞/收藏需 firstPostID，经列表/详情映射时
// 缓存的 summary.firstPostID 带入，缺失如实抛错不编造。

struct TiebaProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .tieba
    // batch14 路A：构造注入真实现，UnavailableTiebaCoreService 下线
    // 删除；测试可注入假实现（须自行提供，仓内不再保留占位实现）。
    let service: any TiebaCoreService

    init(service: any TiebaCoreService = TiebaLiveCoreService()) {
        self.service = service
    }
    /// threadID -> firstPostID（E-03）：统一层 setLiked/setCollected
    /// 只有 postID，主楼 id 在 feed/detail 映射时登记于此。
    var firstPostIDs = TiebaFirstPostIDCache()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page: TiebaPage<TiebaThreadSummary>
        switch mode {
        case .recommend:
            page = try await service.aggregateThreads(cursor: cursor)
        case .following:
            // E-04 砍 following：Core 无对应接口，如实抛 unsupported，
            // App 层应隐藏贴吧 following 入口（见 NOTES.md 登记）。
            throw UnifiedError.unsupported("贴吧关注流未接入")
        }
        return feedPage(page)
    }

    func forumFeed(forumID: Int64, forumName: String, cursor: String?) async throws -> FeedPage {
        feedPage(try await service.forumThreads(
            forumID: forumID, forumName: forumName, cursor: cursor))
    }

    func followedForums() async throws -> [TiebaForumSummary] {
        try await service.followedForums()
    }

    func signForum(name: String) async throws -> String {
        try await service.signForum(name: name)
    }

    func forumFollowed(forumID: Int64,
                       forumName: String) async throws -> Bool {
        try await service.forumFollowed(
            forumID: forumID, forumName: forumName)
    }

    func setForumFollowed(forumID: Int64, forumName: String,
                          followed: Bool) async throws -> Bool {
        try await service.setForumFollowed(
            forumID: forumID, forumName: forumName, followed: followed)
    }

    func hotTopics() async throws -> [TiebaHotTopic] {
        try await service.hotTopics()
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        guard let threadID = Int64(postID.rawID) else {
            throw UnifiedError.unsupported("帖子 ID 无效")
        }
        let detail = try await service.threadDetail(threadID: threadID)
        firstPostIDs.record(detail.summary)
        if let first = detail.firstPost {
            firstPostIDs.record(threadID: threadID, firstPostID: first.id)
        }
        var post = Self.unifiedPost(detail.summary)
        if let first = detail.firstPost {
            post.bodyBlocks = first.blocks.map(Self.unifiedBlock)
            if post.body.isEmpty { post.body = RichText(plain: first.plainText) }
        }
        return post
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        try await commentsPage(
            postID: postID, routeOwner: "", authorID: "",
            cursor: cursor).comments
    }

    /// batch16-b（反馈5）：楼层分页真游标；帖子 ID 无效
    /// 如实抛错（旧版静默回 [] 冒充无评论）。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    {
        guard let threadID = Int64(postID.rawID) else {
            throw UnifiedError.unsupported("帖子 ID 无效")
        }
        let page = try await service.threadPosts(
            threadID: threadID, cursor: cursor)
        return CommentsPage(
            comments: page.items.map(Self.unifiedComment),
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    var supportsChildComments: Bool { true }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage {
        guard let threadID = Int64(post.id.rawID), let postID = Int64(comment.id) else {
            throw UnifiedError.unsupported("楼层 ID 无效")
        }
        let forumID = (post.topics.first?.rawID ?? post.source?.rawID).flatMap(Int64.init)
        let page = try await service.subposts(
            threadID: threadID, forumID: forumID, postID: postID, cursor: cursor)
        return CommentsPage(comments: page.items.map(Self.unifiedComment),
                            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    func search(query: String) async throws -> FeedPage {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return FeedPage() }
        let page = try await service.searchThreads(keyword: keyword, cursor: nil)
        var result = feedPage(page)
        result.posts = UnifiedFilterStore.load().apply(to: result.posts)
        return result
    }

    /// batch59 补充14：吧内限定搜索（话题主页下拉
    /// 搜索补拉），fname 真限定到该吧，结果同 search
    /// 过屏蔽规则；不拿全站搜索冒充吧内结果。
    func searchInForum(keyword: String,
                       forumName: String) async throws -> FeedPage {
        let trimmed = keyword.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return FeedPage() }
        let page = try await service.searchThreads(
            keyword: trimmed, forumName: forumName, cursor: nil)
        var result = feedPage(page)
        result.posts = UnifiedFilterStore.load().apply(to: result.posts)
        return result
    }

    /// batch59（反馈6）：本地关注吧最新帖。本地只存吧名
    /// 无 forumID，先按吧名搜索再只留该吧帖子（搜索结果
    /// 混入其他吧不冒充吧内流）；无匹配回空，不编造。
    func topicFeedPage(name: String) async throws -> FeedPage {
        var page = try await search(query: name)
        page.posts = page.posts.filter {
            $0.source?.name == name
                || $0.topics.contains { $0.name == name }
        }
        page.posts.sort {
            ($0.createdAt ?? .distantPast)
                > ($1.createdAt ?? .distantPast)
        }
        return page
    }

    func account() async -> UnifiedAccount {
        let summary = await service.accountSummary()
        guard summary.isLoggedIn else { return UnifiedAccount(platform: .tieba) }
        return UnifiedAccount(platform: .tieba, author: UnifiedAuthor(
            id: summary.id.map(String.init) ?? "",
            name: summary.name ?? "",
            avatarURL: summary.avatarURL,
            portrait: summary.portrait))
    }

    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        let (threadID, firstPostID) = try await resolveFirstPostID(postID)
        try await service.setThreadLiked(
            threadID: threadID, firstPostID: firstPostID, liked: liked)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        let (threadID, firstPostID) = try await resolveFirstPostID(postID)
        try await service.setThreadCollected(
            threadID: threadID, firstPostID: firstPostID, collected: collected)
    }

    /// batch16-b（反馈5）：卡片点赞/收藏时本实例缓存可能
    /// 无 firstPostID（feed 与卡片动作是不同 Provider 实例），
    /// 缺失时先拉一次详情在本实例登记再写，不直接报错
    /// 让用户「先打开详情」；仍取不到才如实抛错。
    private func resolveFirstPostID(_ postID: UnifiedPostID)
        async throws -> (threadID: Int64, firstPostID: Int64)
    {
        guard let threadID = Int64(postID.rawID) else {
            throw UnifiedError.unsupported("帖子 ID 无效")
        }
        if let cached = firstPostIDs.firstPostID(for: threadID) {
            return (threadID, cached)
        }
        _ = try await detail(postID: postID)
        guard let firstPostID = firstPostIDs.firstPostID(for: threadID) else {
            throw UnifiedError.unsupported("缺少主楼 ID，无法操作")
        }
        return (threadID, firstPostID)
    }

    /// batch59（反馈7）：账号收藏列表。条目只有摘要
    /// （标题/吧/作者名），正文点开详情拉全文。
    func platformFavoritesPage(cursor: String?) async throws -> FeedPage {
        feedPage(try await service.accountFavorites(cursor: cursor))
    }

    /// batch59（反馈8）：拉黑/取消拉黑（防御式端点，
    /// 失败抛错由调用方如实提示，本地屏蔽仍生效）。
    func setAuthorBlocked(_ author: UnifiedAuthor, routeOwner: String,
                          blocked: Bool) async throws {
        try await service.setAuthorBlocked(
            portrait: author.portrait,
            userID: Int64(author.id) ?? 0,
            name: author.name, blocked: blocked)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard let portrait = author.portrait, !portrait.isEmpty else {
            throw UnifiedError.unsupported("贴吧关注需要 portrait")
        }
        try await service.setFollowingAuthor(portrait: portrait, following: following)
    }

    // batch37：作者资料/发布/联系人真接口；私信贴吧走
    // IM 长连接协议，无简单网页端点，如实不支持。
    func authorProfileInfo(author: UnifiedAuthor, routeOwner: String)
        async -> UnifiedAuthorProfile
    {
        guard let userID = Int64(author.id),
              let p = try? await service.authorProfile(
                userID: userID, name: author.name,
                portrait: author.portrait)
        else {
            return UnifiedAuthorProfile(
                author: author, note: "贴吧作者资料加载失败")
        }
        return UnifiedAuthorProfile(
            author: Self.unifiedAuthor(p.author),
            bio: p.intro.isEmpty ? nil : p.intro,
            followingCount: p.followingCount,
            followersCount: p.followerCount,
            postsCount: p.threadCount,
            isFollowing: p.isFollowed)
    }

    func authorFeedPage(author: UnifiedAuthor, routeOwner: String,
                        cursor: String?) async throws -> FeedPage {
        guard let userID = Int64(author.id) else {
            throw UnifiedError.unsupported("缺少贴吧作者标识")
        }
        return feedPage(try await service.authorThreads(
            userID: userID, cursor: cursor))
    }

    func contacts(author: UnifiedAuthor, routeOwner: String,
                  kind: UnifiedContactKind, cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        guard let userID = Int64(author.id) else {
            throw UnifiedError.unsupported("缺少贴吧作者标识")
        }
        let page = try await service.contacts(
            userID: userID, followers: kind == .followers,
            cursor: cursor)
        return (page.items.map(Self.unifiedAuthor), page.nextCursor)
    }

    func sendDirectMessage(author: UnifiedAuthor, routeOwner: String,
                           text: String) async throws {
        throw UnifiedError.unsupported(
            "贴吧私信走 IM 长连接协议，暂无可用网页端点，不能发送；草稿可存本机")
    }

    // MARK: - 映射（唯一落点，禁止页面自拼）

    func feedPage(_ page: TiebaPage<TiebaThreadSummary>) -> FeedPage {
        page.items.forEach(firstPostIDs.record)
        return FeedPage(posts: page.items.map(Self.unifiedPost),
                        nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ thread: TiebaThreadSummary) -> UnifiedPost {
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .tieba, rawID: String(thread.id)),
            routeOwner: "tieba",
            author: unifiedAuthor(thread.author),
            createdAt: thread.createdAt,
            title: thread.title,
            body: RichText(parsing: thread.excerpt),
            // batch35：媒体带真宽高+缩略图，单图网格/详情
            // 顶部图按原比例锁框，不再 4:3 放大裁切。
            media: thread.images.isEmpty
                ? thread.imageURLs.map { UnifiedMedia(url: $0) }
                : thread.images.map {
                    UnifiedMedia(url: $0.url,
                                 thumbnailURL: $0.thumbnailURL,
                                 width: $0.width, height: $0.height)
                },
            counts: UnifiedCounts(comments: thread.replyCount,
                                  likes: thread.likeCount,
                                  views: thread.viewCount),
            viewerState: UnifiedViewerState(isLiked: thread.isLiked,
                                            isCollected: thread.isCollected),
            source: thread.forumName.map {
                UnifiedSourceRef(name: $0, rawID: thread.forumID.map(String.init))
            },
            kindLabel: thread.isPinned ? "置顶" : (thread.isFeatured ? "精华" : nil))
        // batch16-c：贴吧话题卡=所属吧（点按进吧）；关注/帖子
        // 统计帖内摘要无此字段（仅 followedForums 有且只限
        // 已关注吧），members/posts 留 nil 隐藏不填 0。
        if let forumName = thread.forumName, !forumName.isEmpty {
            post.topics = [UnifiedTopicRef(
                name: forumName,
                rawID: thread.forumID.map(String.init),
                avatarURL: thread.forumAvatarURL,
                members: thread.forumMemberCount,
                posts: thread.forumThreadCount)]
        }
        return post
    }

    static func unifiedAuthor(_ author: TiebaAuthorSummary) -> UnifiedAuthor {
        UnifiedAuthor(id: String(author.id), name: author.name,
                      avatarURL: author.avatarURL,
                      isVerified: author.isVerified,
                      portrait: author.portrait)
    }

    static func unifiedBlock(_ block: TiebaContentBlock) -> UnifiedBodyBlock {
        switch block {
        case .text(let text), .emoticon(let text):
            return UnifiedBodyBlock(kind: .text, text: text)
        case .link(let text, _):
            return UnifiedBodyBlock(kind: .text, text: text)
        case .image(let url, let thumbnail, let width, let height):
            return UnifiedBodyBlock(kind: .image, media: UnifiedMedia(
                url: url, thumbnailURL: thumbnail, width: width, height: height))
        case .video(let url, let cover, let duration):
            // batch16-b（反馈8）：此前标 .image 块，详情把
            // mp4 当图片加载无限转圈；改 .video 块走统一
            // 播放器。url 为网页回退（非 mp4/m3u8）时
            // videoRef=nil，播放器如实报地址不可用。
            var media = UnifiedMedia(
                kind: .video, url: cover ?? url, thumbnailURL: cover,
                durationSeconds: duration)
            media.videoRef = UnifiedVideoRef.direct(url)
            return UnifiedBodyBlock(
                kind: .video, media: media, videoRef: media.videoRef)
        }
    }

    static func unifiedComment(_ post: TiebaPost) -> UnifiedComment {
        UnifiedComment(
            id: String(post.id),
            author: unifiedAuthor(post.author),
            body: RichText(parsing: post.plainText),
            createdAt: post.createdAt,
            counts: UnifiedCounts(
                comments: max(post.subpostCount, post.subposts.count) > 0 ? max(post.subpostCount, post.subposts.count) : nil,
                likes: post.likeCount),
            viewerState: UnifiedViewerState(isLiked: post.isLiked),
            replies: post.subposts.map(unifiedComment),
            floorLabel: post.floor.map { "\($0)楼" })
    }
}

/// threadID -> firstPostID 线程安全缓存（batch12，E-03）。
/// Provider 是 struct 且会被复制，缓存本体用引用类型共享；
/// 只存正数主楼 id，缺失返回 nil 由调用方如实抛错。
final class TiebaFirstPostIDCache: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int64: Int64] = [:]

    func record(_ summary: TiebaThreadSummary) {
        guard let firstPostID = summary.firstPostID else { return }
        record(threadID: summary.id, firstPostID: firstPostID)
    }

    func record(threadID: Int64, firstPostID: Int64) {
        guard firstPostID > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        values[threadID] = firstPostID
    }

    func firstPostID(for threadID: Int64) -> Int64? {
        lock.lock()
        defer { lock.unlock() }
        return values[threadID]
    }
}
