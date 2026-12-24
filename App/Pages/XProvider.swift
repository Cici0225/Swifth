import Foundation
import WeiboModule

// X 统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/XUnifiedPages.swift + XUnifiedAdapter：为你/关注双态
// 时间线、详情祖先链+引用帖+回复串、点赞/转发保留。
// X 不进聚合混排（AggregateFeedSource 只混微博/贴吧/知乎），
// 独立入口与可选搜索位，未勾选零请求由搜索装配保证。
// 无 xPublish/回复/引用发布；通知/私信/收藏无接口如实占位。
// 敏感媒体 isSensitive 透传统一层逐条点显。账号顺序 X 第四。

struct XProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .x
    var service: any XCoreService = UnavailableXCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page = mode == .following
            ? try await service.homePage(cursor: cursor)
            : try await service.forYouPage(cursor: cursor)
        return Self.feedPage(page)
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        let convo = try await service.detail(id: postID.rawID, owner: "")
        guard let post = convo.post else {
            throw UnifiedError.unsupported("X 详情缺少焦点帖")
        }
        return Self.unifiedPost(post)
    }

    /// 详情祖先链+回复串（统一详情页用，评论协议以回复帖映射）。
    func conversation(postID: UnifiedPostID) async throws
        -> (ancestors: [UnifiedPost], replies: [UnifiedPost], nextCursor: String?) {
        let convo = try await service.detail(id: postID.rawID, owner: "")
        return (convo.ancestors.map(Self.unifiedPost),
                convo.replies.map(Self.unifiedPost),
                convo.nextCursor)
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        let page = try await service.repliesPage(
            id: postID.rawID, owner: "", cursor: cursor)
        return page.items.map { item in
            UnifiedComment(
                id: item.id,
                author: Self.unifiedAuthor(item),
                body: RichText(parsing: item.text),
                createdAt: item.createdAt,
                counts: UnifiedCounts(likes: item.likesCount),
                viewerState: UnifiedViewerState(isLiked: item.liked))
        }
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
        try await service.setLiked(id: postID.rawID, owner: "", liked: liked)
    }

    func setReposted(postID: UnifiedPostID, reposted: Bool) async throws {
        try await service.setReposted(id: postID.rawID, owner: "", reposted: reposted)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        throw UnifiedError.unsupported("X 无收藏接口，本地收藏接入中")
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("X 关注需要作者 id")
        }
        try await service.setFollowing(
            authorID: author.id, owner: "", following: following)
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
        UnifiedPost(
            id: UnifiedPostID(platform: .x, rawID: item.id),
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
                isLiked: item.liked, isReposted: item.reposted),
            kindLabel: item.isPinned ? "置顶" : nil,
            actionText: item.repostedByName.map { "\($0) 转发了" })
    }
}
