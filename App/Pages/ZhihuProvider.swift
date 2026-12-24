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
        return post
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        let page = try await service.comments(id: postID.rawID, cursor: cursor, hot: true)
        return page.items.map(Self.unifiedComment)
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
        let folders = try await service.favoriteFolders(id: postID.rawID)
        guard let folder = folders.first(where: { $0.isFavorited == !collected })
                ?? folders.first else {
            throw UnifiedError.unsupported("暂无收藏夹，请先在知乎创建")
        }
        try await service.setFavorite(id: postID.rawID, folderID: folder.id, add: collected)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard let key = author.handle, !key.isEmpty else {
            throw UnifiedError.unsupported("知乎关注需要 url_token")
        }
        try await service.setFollowingAuthor(profileKey: key, following: following)
    }

    // MARK: 映射唯一落点
    static func feedPage(_ page: ZhihuPage<ZhihuItemSummary>) -> FeedPage {
        FeedPage(posts: page.items.map(unifiedPost), nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ item: ZhihuItemSummary) -> UnifiedPost {
        UnifiedPost(
            id: UnifiedPostID(platform: .zhihu, rawID: item.id),
            routeOwner: "zhihu",
            author: unifiedAuthor(item.author),
            createdAt: item.createdAt,
            title: item.title.isEmpty ? nil : item.title,
            body: RichText(parsing: item.excerpt),
            media: item.imageURLs.map { UnifiedMedia(url: $0) },
            counts: UnifiedCounts(comments: item.commentCount,
                                  upvotes: item.voteupCount,
                                  answers: item.answerCount > 0 ? item.answerCount : nil,
                                  followers: item.followerCount > 0 ? item.followerCount : nil),
            kindLabel: item.kindLabel.isEmpty ? nil : item.kindLabel,
            actionText: item.actionText ?? item.metricText)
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
        }
    }

    static func unifiedComment(_ c: ZhihuCommentSummary) -> UnifiedComment {
        UnifiedComment(
            id: c.id,
            author: unifiedAuthor(c.author),
            body: RichText(parsing: c.text),
            createdAt: c.createdAt,
            counts: UnifiedCounts(likes: c.likeCount),
            viewerState: UnifiedViewerState(isLiked: c.liked),
            replies: c.children.map(unifiedComment))
    }
}
