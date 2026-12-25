import Foundation
import WeiboModule

// 微博统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/WeiboUnifiedPages.swift + UnifiedAdapters WeiboUnifiedAdapter：
// 推荐/关注双流、热搜+搜索、四类通知、详情转发链、评论楼中楼、
// 点赞。微博无收藏真接口：收藏走本地（batch16-b 接入
// UnifiedLocalFavorites 持久化，不编造接口）。无发微博/发评论。
// 账号顺序微博第一。

struct WeiboProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .weibo
    // batch11：默认换真实现（batch10 LiveWeiboCoreService）。
    var service: any WeiboCoreService = LiveWeiboCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page = mode == .following
            ? try await service.homePage(cursor: cursor)
            : try await service.recommendPage(cursor: cursor)
        return Self.feedPage(page)
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        try await detail(postID: postID, routeOwner: "")
    }

    /// batch12 H8：协议已带 routeOwner/authorID 重载，
    /// 统一详情页传 post.routeOwner + post.author.id。
    /// 无 owner 旧入口回退当前账号（微博主会话语义明确），
    /// 评论 authorID 缺失时 Live 层从同 owner 缓存补、
    /// 补不到如实抛错，不再 uid="" 碰运气。
    func detail(postID: UnifiedPostID, routeOwner: String) async throws -> UnifiedPost {
        try await detail(postID: postID, routeOwner: routeOwner, authorID: "")
    }

    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    {
        Self.unifiedPost(try await service.detail(id: postID.rawID, owner: routeOwner))
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        try await comments(postID: postID, routeOwner: "", authorID: "", cursor: cursor)
    }

    func comments(postID: UnifiedPostID, authorID: String, cursor: String?)
        async throws -> [UnifiedComment]
    {
        try await comments(
            postID: postID, routeOwner: "", authorID: authorID, cursor: cursor)
    }

    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    {
        try await commentsPage(
            postID: postID, routeOwner: routeOwner,
            authorID: authorID, cursor: cursor).comments
    }

    /// batch16-b（反馈5）：评论分页真游标（旧 comments 丢弃
    /// nextCursor，详情无法加载更多）。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    {
        let page = try await service.commentsPage(
            statusID: postID.rawID, authorID: authorID, owner: routeOwner,
            cursor: cursor, hot: true)
        return CommentsPage(
            comments: page.items.map(Self.unifiedComment),
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    /// batch18（反馈14）：热门走 hot 接口；默认/最新接口不能
    /// 区分，如实合并为非 hot（时间序）。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?,
                      sort: UnifiedCommentSort) async throws -> CommentsPage
    {
        let page = try await service.commentsPage(
            statusID: postID.rawID, authorID: authorID, owner: routeOwner,
            cursor: cursor, hot: sort == .hot)
        return CommentsPage(
            comments: page.items.map(Self.unifiedComment),
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    var collectRequiresLogin: Bool { false }
    var supportsCommentLike: Bool { true }
    var supportsChildComments: Bool { true }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage {
        let page = try await service.commentRepliesPage(
            commentID: comment.id, authorID: post.author.id,
            owner: post.routeOwner, cursor: cursor)
        return CommentsPage(comments: page.items.map(Self.unifiedComment),
                            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    /// batch16-c 详情话题卡统计（阅读/讨论），失败返回 nil 隐藏。
    func topicStats(name: String) async -> UnifiedTopicRef? {
        guard let s = try? await service.topicSummary(name: name) else { return nil }
        return UnifiedTopicRef(name: s.name, subtitle: s.summary,
                               avatarURL: s.imageURL,
                               reads: s.reads, discussions: s.mentions)
    }

    // MARK: batch12 H17 入口（旧协议方法无 UI 入口，现 Provider 层接通，
    // 页面见 WeiboPages 热搜/作者帖；楼中楼/评论赞供统一详情页调用）

    func hotSearch() async throws -> [WeiboHotItem] {
        try await service.hotSearchItems()
    }

    func authorProfile(uid: String) async throws -> WeiboAuthorSummary {
        try await service.authorProfile(uid: uid, screenName: nil)
    }

    func authorFeed(uid: String, cursor: String?) async throws -> FeedPage {
        Self.feedPage(try await service.authorPostsPage(uid: uid, cursor: cursor))
    }

    func commentReplies(commentID: String, authorID: String, routeOwner: String = "",
                        cursor: String?) async throws -> [UnifiedComment]
    {
        let page = try await service.commentRepliesPage(
            commentID: commentID, authorID: authorID, owner: routeOwner,
            cursor: cursor)
        return page.items.map(Self.unifiedComment)
    }

    func setCommentLiked(commentID: String, routeOwner: String = "",
                         liked: Bool) async throws
    {
        try await service.setCommentLiked(id: commentID, owner: routeOwner, liked: liked)
    }

    func validateLogin() async throws -> UnifiedAccount {
        _ = try await service.validateLogin()
        return await account()
    }

    func logout() async throws {
        try await service.logout()
    }

    /// 刷新未读并返回总数（边界模型已承载 unreadTotal）。
    func refreshUnread() async -> Int {
        await service.refreshUnread()
        return await service.accountSummary().unreadTotal
    }

    func search(query: String) async throws -> FeedPage {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return FeedPage() }
        var result = Self.feedPage(try await service.searchPage(query: q, cursor: nil))
        result.posts = UnifiedFilterStore.load().apply(to: result.posts)
        return result
    }

    func account() async -> UnifiedAccount {
        let s = await service.accountSummary()
        guard s.isLoggedIn else { return UnifiedAccount(platform: .weibo) }
        return UnifiedAccount(platform: .weibo, author: UnifiedAuthor(
            id: s.id ?? "", name: s.name ?? "", avatarURL: s.avatarURL))
    }

    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        try await setLiked(postID: postID, routeOwner: "", liked: liked)
    }

    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws {
        try await service.setLiked(id: postID.rawID, owner: routeOwner, liked: liked)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        // batch16-b（反馈5）：微博无收藏真接口，走本地收藏
        // 持久化（旧仓同口径），不再抛占位错让按钮必失败。
        UnifiedLocalFavorites.setCollected(postID, collected: collected)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        try await setFollowingAuthor(author, routeOwner: "", following: following)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws
    {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("微博关注需要 uid")
        }
        _ = try await service.setFollowing(
            uid: author.id, owner: routeOwner, following: following)
    }

    // MARK: 映射唯一落点
    static func feedPage(_ page: WeiboPage<WeiboPostSummary>) -> FeedPage {
        FeedPage(posts: page.items.filter { !$0.isAd }.map(unifiedPost),
                 nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ item: WeiboPostSummary) -> UnifiedPost {
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .weibo, rawID: item.id),
            routeOwner: item.owner,
            author: UnifiedAuthor(
                id: item.authorID, name: item.authorName,
                avatarURL: item.authorAvatarURL,
                isVerified: item.authorVerified),
            createdAt: item.createdAt,
            body: RichText(parsing: item.text),
            media: item.media.map(unifiedMedia),
            quoted: item.quoted.map { UnifiedPostBox(unifiedPost($0.post)) },
            counts: UnifiedCounts(comments: item.commentsCount,
                                  reposts: item.repostsCount,
                                  likes: item.likesCount),
            viewerState: UnifiedViewerState(
                isLiked: item.liked,
                isFollowingAuthor: item.authorFollowing,
                isCollected: UnifiedLocalFavorites.isCollected(
                    UnifiedPostID(platform: .weibo, rawID: item.id))),
            kindLabel: item.isPinned ? "置顶" : nil,
            // H12 降级缓存标注优先于地区/来源展示。
            actionText: item.cacheNote ?? item.region ?? item.sourceText)
        // batch16-c：顶栏杂项=地区+来源（设备/IP 微博只给
        // region/sourceText，无独立 IP 字段）；话题取正文
        // 首个 #话题#，阅读/讨论详情页异步后补（topicStats）。
        post.metaText = [item.region, item.sourceText]
            .compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: " · ")
        if post.metaText?.isEmpty == true { post.metaText = nil }
        if let topic = post.body.segments.compactMap({ segment -> String? in
            if case .topic(let text) = segment { return text }
            return nil
        }).first {
            post.topics = [UnifiedTopicRef(
                name: topic.trimmingCharacters(in: CharacterSet(charactersIn: "#")))]
        }
        return post
    }

    static func unifiedMedia(_ m: WeiboMediaSummary) -> UnifiedMedia {
        var media = UnifiedMedia(
            kind: m.kind == .video ? .video : (m.kind == .livePhoto ? .livePhoto : .image),
            url: m.url, thumbnailURL: m.thumbnailURL,
            width: m.width, height: m.height,
            isSensitive: m.isSensitive, durationSeconds: m.durationSeconds)
        // batch16-b（反馈8）：视频给 direct 播放键；无 stream
        // 时 url 回退封面图，direct() 返回 nil 如实不可播。
        if m.kind == .video {
            media.videoRef = UnifiedVideoRef.direct(m.url)
        }
        return media
    }

    static func unifiedComment(_ c: WeiboCommentSummary) -> UnifiedComment {
        UnifiedComment(
            id: c.id,
            author: UnifiedAuthor(id: c.authorID, name: c.authorName,
                                  avatarURL: c.authorAvatarURL),
            body: RichText(parsing: c.text),
            createdAt: c.createdAt,
            counts: UnifiedCounts(comments: c.childCount > 0 ? c.childCount : nil,
                                  likes: c.likesCount),
            viewerState: UnifiedViewerState(isLiked: c.liked),
            replies: c.children.map { unifiedComment($0.comment) })
    }
}
