import Foundation
import WeiboModule

// X 统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/XUnifiedPages.swift + XUnifiedAdapter：为你/关注双态
// 时间线、详情祖先链+引用帖+回复串、点赞/转发保留。
// X 不进聚合混排（AggregateFeedSource 只混微博/贴吧/知乎），
// 独立入口与可选搜索位，未勾选零请求由搜索装配保证。
// 无 xPublish/回复/引用发布；通知/私信无接口如实占位，
// batch59（反馈7）：收藏接 Bookmarks GraphQL 真接口，
// 同步关时只存本地夹。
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

    /// batch42（反馈9）：xspace ref 解析回放流，
    /// 其余走协议默认 direct 直链。
    func resolveVideoURL(ref: String) async throws -> URL {
        let parts = ref.split(separator: "|").map(String.init)
        if parts.first == "xspace", parts.count == 3 {
            return try await service.spacePlaybackURL(
                spaceID: parts[2], owner: parts[1])
        }
        if parts.first == "direct", parts.count == 2,
           let url = URL(string: parts[1]) {
            return url
        }
        throw UnifiedError.unsupported("视频地址不可用")
    }

    // batch59（反馈7）：收藏接 Bookmarks 真接口，需登录。
    var collectRequiresLogin: Bool { true }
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

    /// batch59（反馈6）：本地关注标签最新帖——标签搜索
    /// （存储名不带 #，补上走标签语义）。
    func topicFeedPage(name: String) async throws -> FeedPage {
        try await search(
            query: name.hasPrefix("#") ? name : "#\(name)")
    }

    func account() async -> UnifiedAccount {
        var s = await service.accountSummary()
        guard s.isLoggedIn else { return UnifiedAccount(platform: .x) }
        // batch24（真机反馈3）：昵称/头像只在 validate 时记入
        // 进程内缓存，重启后 accountSummary 只有 uid+handle，
        // 我的页只显「已登录」。缺昵称时主动校验一次拉真
        // profile（结果记回 Graph 缓存，后续不再重复请求）；
        // 校验失败保留 handle 兜底，不冒充昵称也不误报未登录。
        if (s.name ?? "").isEmpty || s.avatarURL == nil {
            if let validated = try? await service.validateLogin() {
                s = validated
            }
        }
        return UnifiedAccount(platform: .x, author: UnifiedAuthor(
            id: s.id ?? "", name: s.name ?? s.handle ?? "",
            handle: s.handle, avatarURL: s.avatarURL))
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

    // batch36（阶段2）：作者主页资料/发布/联系人真接口。
    func authorProfileInfo(author: UnifiedAuthor, routeOwner: String)
        async -> UnifiedAuthorProfile
    {
        guard let p = try? await service.authorProfile(
            authorID: author.id, handle: author.handle,
            owner: routeOwner)
        else {
            return UnifiedAuthorProfile(
                author: author, note: "X 作者资料加载失败")
        }
        return UnifiedAuthorProfile(
            author: UnifiedAuthor(
                id: p.id, name: p.name, handle: p.handle,
                avatarURL: p.avatarURL, isVerified: p.verified),
            bio: p.description,
            followingCount: p.followingCount,
            followersCount: p.followersCount,
            postsCount: p.postsCount,
            isFollowing: p.following)
    }

    func authorFeedPage(author: UnifiedAuthor, routeOwner: String,
                        cursor: String?) async throws -> FeedPage {
        try await authorFeed(authorID: author.id,
                             routeOwner: routeOwner, cursor: cursor)
    }

    func contacts(author: UnifiedAuthor, routeOwner: String,
                  kind: UnifiedContactKind, cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        let page = try await service.relationshipsPage(
            authorID: author.id, followers: kind == .followers,
            owner: routeOwner, cursor: cursor)
        return (page.items.map {
            UnifiedAuthor(id: $0.id, name: $0.name, handle: $0.handle,
                          avatarURL: $0.avatarURL,
                          isVerified: $0.verified,
                          badgeText: $0.description)
        }, page.nextCursor)
    }

    func sendDirectMessage(author: UnifiedAuthor, routeOwner: String,
                           text: String) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("缺少 X 作者标识，无法发私信")
        }
        try await service.sendDirectMessage(
            authorID: author.id, owner: routeOwner, text: text)
    }

    func validateLogin() async throws -> UnifiedAccount {
        _ = try await service.validateLogin()
        return await account()
    }

    func logout() async throws {
        try await service.logout()
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        try await setCollected(
            postID: postID, routeOwner: "", collected: collected)
    }

    /// batch59（反馈7）：Bookmarks 真接口（同步开时走
    /// 这里；同步关时只存本地）。打原帖 id，条目身份
    /// （entryID|originalID）不进收藏请求。
    func setCollected(postID: UnifiedPostID, routeOwner: String,
                      collected: Bool) async throws {
        try await service.setBookmarked(
            id: Self.originalID(from: postID), owner: routeOwner,
            bookmarked: collected)
    }

    /// batch59（反馈7）：Bookmarks 收藏列表。
    func platformFavoritesPage(cursor: String?) async throws -> FeedPage {
        var page = Self.feedPage(
            try await service.bookmarksPage(cursor: cursor, owner: ""))
        for index in page.posts.indices {
            page.posts[index].viewerState.isCollected = true
        }
        return page
    }

    /// batch59（反馈8）：Block/取消 Block 真接口。
    func setAuthorBlocked(_ author: UnifiedAuthor, routeOwner: String,
                          blocked: Bool) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("X 拉黑需要作者 id")
        }
        try await service.setBlocked(
            authorID: author.id, owner: routeOwner,
            blocked: blocked)
    }

    /// batch59（反馈8）：平台拉黑列表（blocks/list）。
    func blockedAuthorsPage(cursor: String?)
        async throws -> (authors: [UnifiedAuthor], nextCursor: String?)
    {
        let page = try await service.blockedUsersPage(
            cursor: cursor, owner: "")
        return (page.items.map {
            UnifiedAuthor(id: $0.id, name: $0.name,
                          handle: $0.handle,
                          avatarURL: $0.avatarURL,
                          isVerified: $0.verified,
                          badgeText: $0.description)
        }, page.nextCursor)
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
        let posts = page.items.map(unifiedPost)
        // batch35（反馈2）：每页必记一条 [xtag] 汇总，
        // 此前只在有标签/正文有 # 却 0 标签时记，真机
        // 日志整段无 xtag 无从判断是没解析还是帖子本无
        // 标签。计数口径：页帖数/带标签帖数/entities
        // 标签总数/正文含 # 帖数。
        UnifiedDiagLog.log("xtag",
            "page posts=\(posts.count) "
            + "withTags=\(posts.filter { !$0.topics.isEmpty }.count) "
            + "entities=\(page.items.reduce(0) { $0 + $1.hashtags.count }) "
            + "textHash=\(page.items.filter { $0.text.contains("#") }.count)")
        return FeedPage(posts: posts, nextCursor: page.nextCursor)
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
        // X 无标签统计，统计全 nil 隐藏。
        // batch33（反馈6）：标签以 entities.hashtags 为准
        // （正文正则漏日文假名等），正文解析只作兜底合并。
        var seenTags = Set<String>()
        var tags = item.hashtags.filter {
            seenTags.insert($0.lowercased()).inserted
        }
        for segment in post.body.segments {
            if case .topic(let text) = segment,
               seenTags.insert(text.lowercased()).inserted {
                tags.append(text)
            }
        }
        // batch34（反馈2）：真机样本诊断——正文有 # 却
        // 解析出 0 标签时记形状计数，设置开诊断日志后
        // 复制发出即可定位 entities 形状；有标签也记
        // 一条样本计数（日志去重防刷屏）。
        if tags.isEmpty, item.text.contains("#") {
            UnifiedDiagLog.log("xtag",
                "empty id=\(item.originalID.suffix(6)) "
                + "entities=\(item.hashtags.count) "
                + "bodyTopics=0 textHasHash=true")
        } else if !tags.isEmpty {
            UnifiedDiagLog.log("xtag",
                "ok entities=\(item.hashtags.count) "
                + "merged=\(tags.count) first=\(tags[0])")
        }
        // batch35（反馈6）：标签全量进 topics（此前只取
        // 前 3、其余拼副标题，多话题横滑看不全）；卡片
        // 胶囊横滑与详情话题卡分页都显全部。
        if !tags.isEmpty {
            post.topics = tags.map { UnifiedTopicRef(name: $0) }
        }
        // batch42（反馈9）：Space 卡进统一层，播放 ref
        // 带 owner（多账号按帖所属账号解析回放）。
        if let spaceID = item.spaceID, !spaceID.isEmpty {
            post.space = UnifiedSpaceRef(
                spaceID: spaceID, title: item.spaceTitle,
                state: item.spaceState,
                videoRef: "xspace|\(item.owner)|\(spaceID)")
        }
        // batch47（反馈2）：X 文章进统一层。全文块进
        // bodyBlocks（详情图文混排/翻译/离线同普通帖），
        // 正文里的文章链接 token 去掉不与文章卡重复；
        // 无全文只带标题摘要封面链接，详情如实显卡+原文。
        if let article = item.article {
            let blocks: [UnifiedBodyBlock] =
                article.blocks.compactMap { block in
                    if let url = block.imageURL {
                        return UnifiedBodyBlock(
                            kind: .image,
                            media: UnifiedMedia(
                                kind: .image, url: url,
                                width: block.imageWidth,
                                height: block.imageHeight))
                    }
                    if let text = block.text, !text.isEmpty {
                        return UnifiedBodyBlock(
                            kind: .text, text: text)
                    }
                    return nil
                }
            post.article = UnifiedArticleRef(
                articleID: article.articleID,
                title: article.title,
                summary: article.summary,
                coverURL: article.coverURL,
                coverWidth: article.coverWidth,
                coverHeight: article.coverHeight,
                url: article.url,
                blocks: blocks,
                fullTextComplete: article.fullTextComplete)
            if !blocks.isEmpty {
                post.bodyBlocks = blocks
            }
            var cleaned = item.text
            if let url = article.url?.absoluteString {
                cleaned = cleaned.replacingOccurrences(
                    of: url, with: "")
            }
            cleaned = cleaned.replacingOccurrences(
                of: #"https?://\S*/(?:i/)?article/\S+"#,
                with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            post.body = RichText(parsing: cleaned)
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
