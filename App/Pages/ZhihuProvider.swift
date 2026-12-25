import Foundation
import ZhihuModule

// 知乎统一层适配器（批次3）：实现 PlatformContentProvider。
// 对照 App/ZhihuUnifiedPages.swift + ZhihuContentInterface：
// feed 四面（home/following/discover/hot）、详情相关回答、评论楼中楼、
// 赞同 vote、收藏夹。搜索补 UnifiedFilter 过滤。无发布接口。

struct ZhihuProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .zhihu
    // batch11：默认换真实现（batch10 ZhihuLiveCoreService）；
    // Unavailable 仅保留给测试注入。
    var service: any ZhihuCoreService = ZhihuLiveCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let surface: ZhihuFeedSurface = mode == .following ? .following : .home
        return Self.feedPage(try await service.feed(surface: surface, cursor: cursor))
    }

    func surfaceFeed(_ surface: ZhihuFeedSurface, cursor: String?) async throws -> FeedPage {
        Self.feedPage(try await service.feed(surface: surface, cursor: cursor))
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        let detail = try await service.detail(id: postID.rawID)
        var post = Self.unifiedPost(detail.summary)
        post.bodyBlocks = detail.blocks.map(Self.unifiedBlock)
        if post.body.isEmpty { post.body = RichText(plain: detail.bodyText) }
        post.viewerState.vote = detail.voteState
        post.viewerState.isCollected = detail.isFavorited
        post.counts.favorites = detail.favoriteCount
        // batch14：问题关注/连续阅读/视频播放标识进统一详情。
        post.questionID = detail.questionID ?? detail.summary.questionID
        // batch17：summary 未带问题时补建问题卡；已有卡补统计。
        if post.topics.isEmpty, let qid = post.questionID, !qid.isEmpty,
           let title = post.title, !title.isEmpty {
            post.topics = [UnifiedTopicRef(
                name: title, rawID: qid,
                answers: detail.summary.answerCount > 0 ? detail.summary.answerCount : nil,
                followers: detail.summary.followerCount > 0 ? detail.summary.followerCount : nil)]
        } else if var topic = post.topics.first {
            if topic.answers == nil, detail.summary.answerCount > 0 { topic.answers = detail.summary.answerCount }
            if topic.followers == nil, detail.summary.followerCount > 0 { topic.followers = detail.summary.followerCount }
            post.topics = [topic]
        }
        if detail.favoriteCount == 0 { post.counts.favorites = nil }
        post.viewerState.isFollowingQuestion = detail.isFollowingQuestion
        if let videoID = detail.summary.videoID {
            post.videoRef = Self.videoRef(
                videoID: videoID, contentID: videoID, contentType: "zvideo")
        }
        return post
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        try await commentsPage(
            postID: postID, routeOwner: "", authorID: "",
            cursor: cursor).comments
    }

    /// batch16-b（反馈5）：评论分页真游标（热评排序）。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?)
        async throws -> CommentsPage
    {
        let page = try await service.comments(
            id: postID.rawID, cursor: cursor, hot: true)
        return CommentsPage(
            comments: page.items.map(Self.unifiedComment),
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    /// batch18（反馈14）：热门走 hot 接口；默认/最新合并为非 hot。
    func commentsPage(postID: UnifiedPostID, routeOwner: String,
                      authorID: String, cursor: String?,
                      sort: UnifiedCommentSort) async throws -> CommentsPage
    {
        let page = try await service.comments(
            id: postID.rawID, cursor: cursor, hot: sort == .hot)
        return CommentsPage(
            comments: page.items.map(Self.unifiedComment),
            nextCursor: page.hasMore ? page.nextCursor : nil)
    }

    var supportsCommentLike: Bool { true }
    var supportsChildComments: Bool { true }
    func childComments(post: UnifiedPost, comment: UnifiedComment,
                       cursor: String?) async throws -> CommentsPage {
        // Core child_comment 无游标，只回首页如实 nextCursor=nil。
        let items = try await service.childComments(commentID: comment.id)
        return CommentsPage(comments: items.map(Self.unifiedComment))
    }

    /// batch16-b（反馈5）：评论赞真接口（Core setCommentLiked
    /// 此前无统一层入口）。
    func setCommentLiked(commentID: String, routeOwner: String,
                         liked: Bool) async throws
    {
        try await service.setCommentLiked(
            commentID: commentID, liked: liked)
    }

    func search(query: String) async throws -> FeedPage {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return FeedPage() }
        var result = Self.feedPage(try await service.search(query: q, cursor: nil))
        result.posts = UnifiedFilterStore.load().apply(to: result.posts)
        return result
    }

    func account() async -> UnifiedAccount {
        let s = await service.accountSummary()
        guard s.isLoggedIn else { return UnifiedAccount(platform: .zhihu) }
        return UnifiedAccount(platform: .zhihu, author: UnifiedAuthor(
            id: s.id ?? "", name: s.name ?? "", handle: s.profileKey,
            avatarURL: s.avatarURL, badgeText: s.headline))
    }

    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        _ = try await service.setVote(id: postID.rawID, state: liked ? 1 : 0)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        // 收藏需选收藏夹：取第一个已有夹切换；无夹如实抛错，不新建（发布类砍）。
        // batch14 顺修 VERIFY E24：已满足目标状态直接返回，
        // 不再往第二个夹重复添加/对未收藏夹发 remove。
        let folders = try await service.favoriteFolders(id: postID.rawID)
        guard !folders.isEmpty else {
            throw UnifiedError.unsupported("暂无收藏夹，请先在知乎创建")
        }
        if collected, folders.contains(where: { $0.isFavorited }) { return }
        if !collected, !folders.contains(where: { $0.isFavorited }) { return }
        guard let folder = folders.first(where: { $0.isFavorited == !collected }) else {
            throw UnifiedError.unsupported("暂无可切换的收藏夹")
        }
        try await service.setFavorite(id: postID.rawID, folderID: folder.id, add: collected)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard let key = author.handle, !key.isEmpty else {
            throw UnifiedError.unsupported("知乎关注需要 url_token")
        }
        try await service.setFollowingAuthor(profileKey: key, following: following)
    }

    // MARK: batch14 独有功能（页面层只调这里，不直摸 Core 类型）

    func localHistory() async -> [ZhihuLocalHistoryEntry] {
        await service.localHistory()
    }
    func removeLocalHistory(id: String) async {
        await service.removeLocalHistory(id: id)
    }
    func clearLocalHistory() async { await service.clearLocalHistory() }
    func onlineHistory(cursor: String?) async throws -> ZhihuPage<ZhihuOnlineHistoryEntry> {
        try await service.onlineHistory(cursor: cursor)
    }
    func deleteOnlineHistory(_ entry: ZhihuOnlineHistoryEntry) async throws {
        try await service.deleteOnlineHistory(
            contentToken: entry.contentToken, contentType: entry.contentType)
    }
    func collections(profileKey: String?, cursor: String?) async throws -> ZhihuPage<ZhihuCollectionInfo> {
        try await service.collections(profileKey: profileKey, cursor: cursor)
    }
    func collectionItemsFeed(collectionID: String, cursor: String?) async throws -> FeedPage {
        Self.feedPage(try await service.collectionItems(
            collectionID: collectionID, cursor: cursor))
    }
    func setFollowingQuestion(questionID: String, following: Bool) async throws {
        try await service.setFollowingQuestion(
            questionID: questionID, following: following)
    }
    /// 问题关注态真值：走问题详情（relationship.is_following），
    /// 失败抛错，UI 不得把未知显示成未关注后盲目 toggle。
    func questionFollowState(questionID: String) async throws -> Bool {
        let detail = try await service.detail(id: "question:\(questionID)")
        guard let following = detail.isFollowingQuestion else {
            throw UnifiedError.unsupported("无法确认问题关注状态")
        }
        return following
    }
    /// 连续阅读下一条：问题回答列表里第一条未读过的回答，
    /// 并加载其详情（旧 AnswerNavigator 顺序/过滤口径在 Core）。
    /// 全部读过返回 nil，UI 如实提示到底，不循环假装新内容。
    func nextAnswer(questionID: String, excluding seenIDs: Set<String>) async throws -> UnifiedPost? {
        var cursor: String? = nil
        for _ in 0..<10 {
            let page = try await service.questionAnswers(
                questionID: questionID, cursor: cursor)
            if let next = page.items.first(where: { !seenIDs.contains($0.id) }) {
                return try await detail(
                    postID: UnifiedPostID(platform: .zhihu, rawID: next.id))
            }
            guard page.hasMore, let nextCursor = page.nextCursor else { return nil }
            cursor = nextCursor
        }
        return nil
    }
    func blocklist() async -> ZhihuBlocklist { await service.blocklist() }
    func addBlockedKeyword(_ keyword: String) async throws {
        try await service.addBlockedKeyword(keyword)
    }
    func removeBlockedKeyword(_ keyword: String) async {
        await service.removeBlockedKeyword(keyword)
    }
    func blockAuthor(_ author: UnifiedAuthor) async throws {
        try await service.blockAuthor(id: author.id, name: author.name)
    }
    func unblockAuthor(id: String) async { await service.unblockAuthor(id: id) }

    /// videoRef 解析播放地址；direct 直接用，zhihu 走 Core
    /// play_info，解析不到抛错（UI 显示失败+网页兜底）。
    func resolveVideoURL(ref: String) async throws -> URL {
        let parts = ref.split(separator: "|", maxSplits: 3).map(String.init)
        if parts.first == "direct", parts.count == 2,
           let url = URL(string: parts[1]) {
            return url
        }
        guard parts.count == 4, parts[0] == "zhihu" else {
            throw UnifiedError.unsupported("视频标识无效")
        }
        return try await service.videoPlaybackURL(
            videoID: parts[1], contentID: parts[2], contentType: parts[3])
    }

    static func videoRef(videoID: String, contentID: String, contentType: String) -> String {
        "zhihu|\(videoID)|\(contentID)|\(contentType)"
    }

    /// 在线历史条目 → 统一帖（能解析出内容标识才进详情，
    /// 解析不出返回 nil，UI 走网页链接不编造帖子）。
    static func unifiedPost(onlineEntry entry: ZhihuOnlineHistoryEntry) -> UnifiedPost? {
        guard let url = entry.webURL,
              let rawID = Self.rawID(fromZhihuURL: url) else { return nil }
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .zhihu, rawID: rawID),
            routeOwner: "zhihu",
            author: UnifiedAuthor(name: entry.authorName ?? ""),
            createdAt: entry.readAt,
            title: entry.title.isEmpty ? nil : entry.title,
            body: RichText(parsing: entry.summary),
            kindLabel: entry.detailText)
        if rawID.hasPrefix("zvideo:") {
            let videoID = String(rawID.dropFirst("zvideo:".count))
            post.videoRef = videoRef(
                videoID: videoID, contentID: videoID, contentType: "zvideo")
        }
        return post
    }

    static func unifiedPost(localEntry entry: ZhihuLocalHistoryEntry) -> UnifiedPost {
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .zhihu, rawID: entry.id),
            routeOwner: "zhihu",
            author: UnifiedAuthor(name: entry.authorName ?? "",
                                  avatarURL: entry.avatarURL),
            createdAt: entry.readAt,
            title: entry.title.isEmpty ? nil : entry.title,
            body: RichText(parsing: entry.excerpt),
            kindLabel: entry.kindLabel)
        if entry.id.hasPrefix("zvideo:") {
            let videoID = String(entry.id.dropFirst("zvideo:".count))
            post.videoRef = videoRef(
                videoID: videoID, contentID: videoID, contentType: "zvideo")
        }
        return post
    }

    private static func rawID(fromZhihuURL url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        guard let first = parts.first, parts.count >= 2, !parts[1].isEmpty else {
            return nil
        }
        switch first {
        case "question":
            if parts.count >= 4, parts[2] == "answer" {
                return "answer:\(parts[3])"
            }
            return "question:\(parts[1])"
        case "answer": return "answer:\(parts[1])"
        case "article", "p": return "article:\(parts[1])"
        case "pin": return "pin:\(parts[1])"
        case "zvideo": return "zvideo:\(parts[1])"
        default: return nil
        }
    }

    // MARK: 映射唯一落点
    static func feedPage(_ page: ZhihuPage<ZhihuItemSummary>) -> FeedPage {
        FeedPage(posts: page.items.map(unifiedPost), nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ item: ZhihuItemSummary) -> UnifiedPost {
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .zhihu, rawID: item.id),
            routeOwner: "zhihu",
            author: unifiedAuthor(item.author),
            createdAt: item.createdAt,
            title: item.title.isEmpty ? nil : item.title,
            body: RichText(parsing: item.excerpt),
            media: item.imageURLs.map { url in
                // batch16-b（反馈8）：知乎视频 media.url 是封面，
                // 播放键走 videoRef（play_info 解析），卡片
                // 点按可播，不再只看封面。
                var media = UnifiedMedia(
                    kind: item.videoID != nil ? .video : .image, url: url)
                if let videoID = item.videoID {
                    media.videoRef = Self.videoRef(
                        videoID: videoID, contentID: videoID,
                        contentType: "zvideo")
                }
                return media
            },
            counts: UnifiedCounts(comments: item.commentCount,
                                  upvotes: item.voteupCount,
                                  answers: item.answerCount > 0 ? item.answerCount : nil,
                                  followers: item.followerCount > 0 ? item.followerCount : nil),
            kindLabel: item.kindLabel.isEmpty ? nil : item.kindLabel,
            actionText: item.actionText ?? item.metricText)
        post.questionID = item.questionID
        // batch16-c：知乎话题卡=所属问题（标题+回答/关注，
        // 统计 0 视为未知隐藏）；无问题（文章/想法）不显示。
        if let questionID = item.questionID, !questionID.isEmpty,
           !item.title.isEmpty {
            post.topics = [UnifiedTopicRef(
                name: item.title, rawID: questionID,
                answers: item.answerCount > 0 ? item.answerCount : nil,
                followers: item.followerCount > 0 ? item.followerCount : nil)]
        }
        if let videoID = item.videoID {
            post.videoRef = videoRef(
                videoID: videoID, contentID: videoID, contentType: "zvideo")
        }
        return post
    }

    static func unifiedAuthor(_ a: ZhihuAuthorSummary) -> UnifiedAuthor {
        UnifiedAuthor(id: a.id, name: a.name, handle: a.profileKey,
                      avatarURL: a.avatarURL, badgeText: a.badgeText ?? a.headline)
    }

    static func unifiedBlock(_ block: ZhihuBodyBlock) -> UnifiedBodyBlock {
        switch block.kind {
        case .text:
            return UnifiedBodyBlock(kind: .text, text: block.text)
        case .image:
            return UnifiedBodyBlock(kind: .image, media: block.imageURL.map {
                UnifiedMedia(url: $0, width: block.imageWidth, height: block.imageHeight)
            })
        case .video:
            let ref: String?
            if let direct = block.directVideoURL {
                ref = "direct|\(direct.absoluteString)"
            } else if let videoID = block.videoID {
                ref = videoRef(
                    videoID: videoID,
                    contentID: block.contentID ?? "0",
                    contentType: block.contentType ?? "answer")
            } else {
                ref = nil
            }
            return UnifiedBodyBlock(
                kind: .video,
                media: block.imageURL.map { url in
                    var media = UnifiedMedia(kind: .video, url: url)
                    media.videoRef = ref
                    return media
                },
                videoRef: ref)
        }
    }

    static func unifiedComment(_ c: ZhihuCommentSummary) -> UnifiedComment {
        UnifiedComment(
            id: c.id,
            author: unifiedAuthor(c.author),
            body: RichText(parsing: c.text),
            createdAt: c.createdAt,
            counts: UnifiedCounts(
                comments: c.childCount > 0 ? c.childCount : (c.children.isEmpty ? nil : c.children.count),
                likes: c.likeCount),
            viewerState: UnifiedViewerState(isLiked: c.liked),
            replies: c.children.map(unifiedComment),
            replyToName: c.replyToName)
    }
}
