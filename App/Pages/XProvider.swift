import Foundation
import WeiboModule

// X 统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/XUnifiedPages.swift + XUnifiedAdapter：为你/关注双态
// 时间线、详情祖先链+引用帖+回复串、点赞/转发保留。
// X 不进聚合混排（AggregateFeedSource 只混微博/贴吧/知乎），
// 独立入口与可选搜索位，未勾选零请求由搜索装配保证。
// 无 xPublish/回复/引用发布；通知/私信无接口如实占位，
// 收藏无真接口走本地（batch16-b UnifiedLocalFavorites）。
// 敏感媒体 isSensitive 透传统一层逐条点显。账号顺序 X 第四。

struct XProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .x
    // batch11：默认换真实现（batch10 LiveXCoreService）。
    var service: any XCoreService = LiveXCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page = mode == .following
            ? try await service.homePage(cursor: cursor)
            : try await service.forYouPage(cursor: cursor)
        return Self.feedPage(page)
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        try await detail(postID: postID, routeOwner: "")
    }

    /// batch12 H8/H14：协议已带 routeOwner 重载；rawID 编码
    /// "entryID|originalID"（条目身份不碰撞，详情/写操作
    /// 解析原帖 id 打原帖）。无 owner 且多 X 账号时 Live
    /// 层如实抛错，不再取第一个账号猜。
    static func originalID(from postID: UnifiedPostID) -> String {
        postID.rawID.split(separator: "|").last.map(String.init) ?? postID.rawID
    }

    func detail(postID: UnifiedPostID, routeOwner: String) async throws -> UnifiedPost {
        try await detail(postID: postID, routeOwner: routeOwner, authorID: "")
    }

    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    {
        let convo = try await service.detail(
            id: Self.originalID(from: postID), owner: routeOwner)
        guard let post = convo.post else {
            throw UnifiedError.unsupported("X 详情缺少焦点帖")
        }
        return Self.unifiedPost(post)
    }

    /// 详情祖先链+回复串（统一详情页用，评论协议以回复帖映射）。
    func conversation(postID: UnifiedPostID, routeOwner: String = "") async throws
        -> (ancestors: [UnifiedPost], replies: [UnifiedPost], nextCursor: String?) {
        let convo = try await service.detail(
            id: Self.originalID(from: postID), owner: routeOwner)
        return (convo.ancestors.map(Self.unifiedPost),
                convo.replies.map(Self.unifiedPost),
                convo.nextCursor)
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        try await comments(postID: postID, routeOwner: "", authorID: "", cursor: cursor)
    }

    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    {
        try await commentsPage(
            postID: postID, routeOwner: routeOwner,
            authorID: authorID, cursor: cursor).comments
    }

    /// batch16-b（反馈5）：回复串分页真游标。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    {
        let page = try await service.repliesPage(
            id: Self.originalID(from: postID), owner: routeOwner, cursor: cursor)
        return CommentsPage(
            comments: page.items.map { item in
                UnifiedComment(
                    id: item.id,
                    author: Self.unifiedAuthor(item),
                    body: RichText(parsing: item.text),
                    createdAt: item.createdAt,
                    counts: UnifiedCounts(
                        comments: item.repliesCount > 0 ? item.repliesCount : nil,
                        likes: item.likesCount),
                    viewerState: UnifiedViewerState(isLiked: item.liked))
            },
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    var collectRequiresLogin: Bool { false }
    var supportsCommentLike: Bool { true }
    var supportsChildComments: Bool { true }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage {
        let page = try await service.repliesPage(
            id: comment.id, owner: post.routeOwner, cursor: cursor)
        return CommentsPage(
            comments: page.items.map { item in
                UnifiedComment(
                    id: item.id, author: Self.unifiedAuthor(item),
                    body: RichText(parsing: item.text),
                    createdAt: item.createdAt,
                    counts: UnifiedCounts(
                        comments: item.repliesCount > 0 ? item.repliesCount : nil,
                        likes: item.likesCount),
                    viewerState: UnifiedViewerState(isLiked: item.liked))
            },
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    /// X 评论即回复帖，评论赞 = 对回复帖点赞（真接口）。
    func setCommentLiked(commentID: String, routeOwner: String,
                         liked: Bool) async throws
    {
        try await service.setLiked(
            id: commentID, owner: routeOwner, liked: liked)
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
        guard s.isLoggedIn else { return UnifiedAccount(platform: .x) }
        return UnifiedAccount(platform: .x, author: UnifiedAuthor(
            id: s.id ?? "", name: s.name ?? "", handle: s.handle,
            avatarURL: s.avatarURL))
    }

    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        try await setLiked(postID: postID, routeOwner: "", liked: liked)
    }

    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws {
        try await service.setLiked(
            id: Self.originalID(from: postID), owner: routeOwner, liked: liked)
    }

    func setReposted(postID: UnifiedPostID, reposted: Bool) async throws {
        try await setReposted(postID: postID, routeOwner: "", reposted: reposted)
    }

    func setReposted(postID: UnifiedPostID, routeOwner: String, reposted: Bool) async throws {
        try await service.setReposted(
            id: Self.originalID(from: postID), owner: routeOwner, reposted: reposted)
    }

    // MARK: batch12 H17 入口（趋势/作者/校验/登出旧无 UI 入口，
    // 页面见 WeiboPages X 趋势/作者帖，祖先链走 conversation）

    func trendWords() async throws -> [String] {
        try await service.trendWords()
    }

    func authorProfile(authorID: String, handle: String?, routeOwner: String = "")
        async throws -> XAuthorSummary
    {
        try await service.authorProfile(
            authorID: authorID, handle: handle, owner: routeOwner)
    }

    func authorFeed(authorID: String, routeOwner: String = "",
                    cursor: String?) async throws -> FeedPage
    {
        Self.feedPage(try await service.authorPostsPage(
            authorID: authorID, owner: routeOwner, cursor: cursor))
    }

    func validateLogin() async throws -> UnifiedAccount {
        _ = try await service.validateLogin()
        return await account()
    }

    func logout() async throws {
        try await service.logout()
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        // batch16-b（反馈5）：X 无收藏真接口，走本地收藏。
        // 键用原帖 id（entryID|originalID 条目身份不进收藏键，
        // 同一原帖不同转发条目收藏态一致）。
        UnifiedLocalFavorites.setCollected(
            UnifiedPostID(platform: .x,
                          rawID: Self.originalID(from: postID)),
            collected: collected)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        try await setFollowingAuthor(author, routeOwner: "", following: following)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws
    {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("X 关注需要作者 id")
        }
        // routeOwner 透传；为空且多账号时 Live 层抛错不猜。
        try await service.setFollowing(
            authorID: author.id, owner: routeOwner, following: following)
    }

    // MARK: 映射唯一落点
    static func feedPage(_ page: WeiboPage<XPostSummary>) -> FeedPage {
        FeedPage(posts: page.items.map(unifiedPost), nextCursor: page.nextCursor)
    }

    static func unifiedAuthor(_ item: XPostSummary) -> UnifiedAuthor {
        UnifiedAuthor(id: item.authorID, name: item.authorName,
                      handle: item.handle, avatarURL: item.authorAvatarURL)
    }

    static func unifiedPost(_ item: XPostSummary) -> UnifiedPost {
        var post = UnifiedPost(
            id: UnifiedPostID(
                platform: .x,
                rawID: item.entryID.isEmpty || item.entryID == item.originalID
                    ? item.originalID
                    : "\(item.entryID)|\(item.originalID)"),
            routeOwner: item.owner,
            author: unifiedAuthor(item),
            createdAt: item.createdAt,
            body: RichText(parsing: item.text),
            media: item.media.map { m in
                var media = WeiboProvider.unifiedMedia(m)
                if item.isSensitive { media.isSensitive = true }
                return media
            },
            quoted: item.quoted.map { UnifiedPostBox(unifiedPost($0.post)) },
            counts: UnifiedCounts(comments: item.repliesCount,
                                  reposts: item.repostsCount,
                                  likes: item.likesCount),
            viewerState: UnifiedViewerState(
                isLiked: item.liked, isReposted: item.reposted,
                isCollected: UnifiedLocalFavorites.isCollected(
                    UnifiedPostID(platform: .x, rawID: item.originalID))),
            kindLabel: item.isPinned ? "置顶" : nil,
            actionText: item.repostedByName.map { "\($0) 转发了" })
        // batch16-c：标签取帖内前 3 位横滑卡，其余标签拼
        // 副标题只显不可点；X 无标签统计，统计全 nil 隐藏。
        var seenTags = Set<String>()
        let tags = post.body.segments.compactMap { segment -> String? in
            if case .topic(let text) = segment,
               seenTags.insert(text).inserted { return text }
            return nil
        }
        if !tags.isEmpty {
            let rest = tags.dropFirst(3)
            post.topics = tags.prefix(3).map {
                UnifiedTopicRef(
                    name: $0,
                    subtitle: rest.isEmpty ? nil : rest.joined(separator: " "))
            }
        }
        if let repostedByName = item.repostedByName {
            post.repostContext = UnifiedRepostContext(
                author: UnifiedAuthor(
                    id: item.repostedByID ?? "", name: repostedByName),
                text: RichText(plain: ""),
                createdAt: item.createdAt)
        }
        return post
    }
}
