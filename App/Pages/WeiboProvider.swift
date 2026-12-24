import Foundation
import WeiboModule

// 微博统一层适配器（批次4）：实现 PlatformContentProvider。
// 对照 App/WeiboUnifiedPages.swift + UnifiedAdapters WeiboUnifiedAdapter：
// 推荐/关注双流、热搜+搜索、四类通知、详情转发链、评论楼中楼、
// 点赞。微博无收藏真接口：收藏走本地并标注（setCollected 如实抛错
// 待本地收藏夹接入统一层，不编造接口）。无发微博/发评论。
// 账号顺序微博第一。

struct WeiboProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .weibo
    var service: any WeiboCoreService = UnavailableWeiboCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page = mode == .following
            ? try await service.homePage(cursor: cursor)
            : try await service.recommendPage(cursor: cursor)
        return Self.feedPage(page)
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        Self.unifiedPost(try await service.detail(id: postID.rawID, owner: ""))
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        let page = try await service.commentsPage(
            statusID: postID.rawID, authorID: "", cursor: cursor, hot: true)
        return page.items.map(Self.unifiedComment)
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
        try await service.setLiked(id: postID.rawID, liked: liked)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        // 微博无收藏真接口：旧仓本地收藏夹持久化并标注「本地收藏」，
        // 统一层本地收藏接入前如实占位。
        throw UnifiedError.unsupported("微博收藏为本地收藏，接入中")
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard !author.id.isEmpty else {
            throw UnifiedError.unsupported("微博关注需要 uid")
        }
        _ = try await service.setFollowing(uid: author.id, following: following)
    }

    // MARK: 映射唯一落点
    static func feedPage(_ page: WeiboPage<WeiboPostSummary>) -> FeedPage {
        FeedPage(posts: page.items.filter { !$0.isAd }.map(unifiedPost),
                 nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ item: WeiboPostSummary) -> UnifiedPost {
        UnifiedPost(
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
                isLiked: item.liked, isFollowingAuthor: item.authorFollowing),
            kindLabel: item.isPinned ? "置顶" : nil,
            actionText: item.region ?? item.sourceText)
    }

    static func unifiedMedia(_ m: WeiboMediaSummary) -> UnifiedMedia {
        UnifiedMedia(
            kind: m.kind == .video ? .video : (m.kind == .livePhoto ? .livePhoto : .image),
            url: m.url, thumbnailURL: m.thumbnailURL,
            width: m.width, height: m.height,
            isSensitive: m.isSensitive, durationSeconds: m.durationSeconds)
    }

    static func unifiedComment(_ c: WeiboCommentSummary) -> UnifiedComment {
        UnifiedComment(
            id: c.id,
            author: UnifiedAuthor(id: c.authorID, name: c.authorName,
                                  avatarURL: c.authorAvatarURL),
            body: RichText(parsing: c.text),
            createdAt: c.createdAt,
            counts: UnifiedCounts(likes: c.likesCount),
            viewerState: UnifiedViewerState(isLiked: c.liked),
            replies: c.children.map { unifiedComment($0.comment) })
    }
}
