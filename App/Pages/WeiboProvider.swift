import Foundation
import WeiboModule

// 微博统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/WeiboUnifiedPages.swift + UnifiedAdapters WeiboUnifiedAdapter：
// 推荐/关注双流、热搜+搜索、四类通知、详情转发链、评论楼中楼、
// 点赞。batch59（反馈7）：收藏接真接口（列表防御式
// 解析、写走 weibo.com ajax），同步关时只存本地夹。
// 无发微博/发评论。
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

    // batch59（反馈7）：收藏接真接口，需登录。
    var collectRequiresLogin: Bool { true }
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

    // batch36（阶段2）：作者主页资料/发布/联系人真接口。
    func authorProfileInfo(author: UnifiedAuthor, routeOwner: String)
        async -> UnifiedAuthorProfile
    {
        guard let p = try? await service.authorProfile(
            uid: author.id.isEmpty ? nil : author.id,
            screenName: author.id.isEmpty ? author.name : nil)
        else {
            return UnifiedAuthorProfile(
                author: author, note: "微博作者资料加载失败")
        }
        return UnifiedAuthorProfile(
            author: UnifiedAuthor(
                id: p.id, name: p.name, avatarURL: p.avatarURL,
                isVerified: p.verified),
            bio: p.description,
            followingCount: p.followingCount,
            followersCount: p.followersCount,
            postsCount: p.postsCount,
            isFollowing: p.following)
    }

    func authorFeedPage(author: UnifiedAuthor, routeOwner: String,
                        cursor: String?) async throws -> FeedPage {
        try await authorFeed(uid: author.id, cursor: cursor)
    }

    func contacts(author: UnifiedAuthor, routeOwner: String,
                  kind: UnifiedContactKind, cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        let page = try await service.relationshipsPage(
            uid: author.id, fans: kind == .followers, cursor: cursor)
        return (page.items.map {
            UnifiedAuthor(id: $0.id, name: $0.name,
                          avatarURL: $0.avatarURL,
                          isVerified: $0.verified,
                          badgeText: $0.description)
        }, page.nextCursor)
    }

    func sendDirectMessage(author: UnifiedAuthor, routeOwner: String,
                           text: String) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("缺少微博作者标识，无法发私信")
        }
        try await service.sendDirectMessage(
            uid: author.id, owner: routeOwner, text: text)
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

    /// batch59（反馈6）：本地关注话题最新帖——同话题页
    /// 口径搜 #话题#。
    func topicFeedPage(name: String) async throws -> FeedPage {
        try await search(query: "#\(name)#")
    }

    func account() async -> UnifiedAccount {
        var s = await service.accountSummary()
        guard s.isLoggedIn else { return UnifiedAccount(platform: .weibo) }
        // batch31（补充2）：微博头像不显示根因——头像只在
        // validate 时记进程缓存且从未写入，accountSummary
        // 恒无头像。缺头像时拉一次公开资料补齐（同 X 口径），
        // 失败保留昵称不误报未登录。
        if s.avatarURL == nil, let uid = s.id, !uid.isEmpty,
           let profile = try? await service.authorProfile(
               uid: uid, screenName: nil) {
            s.avatarURL = profile.avatarURL
            if (s.name ?? "").isEmpty { s.name = profile.name }
        }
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
        try await setCollected(
            postID: postID, routeOwner: "", collected: collected)
    }

    /// batch59（反馈7）：收藏真接口（同步开时走这里；
    /// 同步关时 UnifiedActionModel 只存本地不调本方法）。
    func setCollected(postID: UnifiedPostID, routeOwner: String,
                      collected: Bool) async throws {
        try await service.setCollected(
            id: postID.rawID, owner: routeOwner,
            collected: collected)
    }

    /// batch59（反馈7）：账号收藏列表，条目回显已收藏。
    func platformFavoritesPage(cursor: String?) async throws -> FeedPage {
        var page = Self.feedPage(
            try await service.favoritesPage(cursor: cursor, owner: ""))
        for index in page.posts.indices {
            page.posts[index].viewerState.isCollected = true
        }
        return page
    }

    /// batch59（反馈8）：拉黑/取消拉黑真接口。
    func setAuthorBlocked(_ author: UnifiedAuthor, routeOwner: String,
                          blocked: Bool) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("微博拉黑需要 uid")
        }
        try await service.setBlocked(
            uid: author.id, owner: routeOwner, blocked: blocked)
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
        // 全部 #话题#（batch35：此前只取首个，多话题卡
        // 只显第一个），阅读/讨论详情页异步后补。
        post.metaText = [item.region, item.sourceText]
            .compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: " · ")
        if post.metaText?.isEmpty == true { post.metaText = nil }
        if let shape = item.pollDiagShape {
            UnifiedDiagLog.log("poll",
                "疑似投票未解析 id=\(item.id) shape=\(shape)")
        }
        if let poll = item.poll {
            post.poll = UnifiedPoll(
                title: poll.title,
                options: poll.options.map {
                    UnifiedPoll.Option(text: $0.text, votes: $0.votes)
                },
                totalVotes: poll.totalVotes)
        }
        post.topics = post.body.topicTexts.map {
            UnifiedTopicRef(
                name: $0.trimmingCharacters(
                    in: CharacterSet(charactersIn: "#")))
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
