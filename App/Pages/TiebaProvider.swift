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

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard let portrait = author.portrait, !portrait.isEmpty else {
            throw UnifiedError.unsupported("贴吧关注需要 portrait")
        }
        try await service.setFollowingAuthor(portrait: portrait, following: following)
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
            media: thread.imageURLs.map { UnifiedMedia(url: $0) },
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
