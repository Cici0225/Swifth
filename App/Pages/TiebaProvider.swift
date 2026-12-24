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

struct TiebaProvider: PlatformContentProvider {
    let platform: UnifiedPlatform = .tieba
    var service: any TiebaCoreService = UnavailableTiebaCoreService()

    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        let page: TiebaPage<TiebaThreadSummary>
        switch mode {
        case .recommend:
            page = try await service.aggregateThreads(cursor: cursor)
        case .following:
            page = try await service.followingForumsThreads(cursor: cursor)
        }
        return Self.feedPage(page)
    }

    func forumFeed(forumID: Int64, forumName: String, cursor: String?) async throws -> FeedPage {
        Self.feedPage(try await service.forumThreads(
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
        var post = Self.unifiedPost(detail.summary)
        if let first = detail.firstPost {
            post.bodyBlocks = first.blocks.map(Self.unifiedBlock)
            if post.body.isEmpty { post.body = RichText(plain: first.plainText) }
        }
        return post
    }

    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] {
        guard let threadID = Int64(postID.rawID) else { return [] }
        let page = try await service.threadPosts(threadID: threadID, cursor: cursor)
        return page.items.map(Self.unifiedComment)
    }

    func search(query: String) async throws -> FeedPage {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return FeedPage() }
        let page = try await service.searchThreads(keyword: keyword, cursor: nil)
        var result = Self.feedPage(page)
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
        guard let threadID = Int64(postID.rawID) else {
            throw UnifiedError.unsupported("帖子 ID 无效")
        }
        try await service.setThreadLiked(threadID: threadID, liked: liked)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        guard let threadID = Int64(postID.rawID) else {
            throw UnifiedError.unsupported("帖子 ID 无效")
        }
        try await service.setThreadCollected(threadID: threadID, collected: collected)
    }

    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        guard let portrait = author.portrait, !portrait.isEmpty else {
            throw UnifiedError.unsupported("贴吧关注需要 portrait")
        }
        try await service.setFollowingAuthor(portrait: portrait, following: following)
    }

    // MARK: - 映射（唯一落点，禁止页面自拼）

    static func feedPage(_ page: TiebaPage<TiebaThreadSummary>) -> FeedPage {
        FeedPage(posts: page.items.map(unifiedPost), nextCursor: page.nextCursor)
    }

    static func unifiedPost(_ thread: TiebaThreadSummary) -> UnifiedPost {
        UnifiedPost(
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
            return UnifiedBodyBlock(kind: .image, media: UnifiedMedia(
                kind: .video, url: url, thumbnailURL: cover,
                durationSeconds: duration))
        }
    }

    static func unifiedComment(_ post: TiebaPost) -> UnifiedComment {
        UnifiedComment(
            id: String(post.id),
            author: unifiedAuthor(post.author),
            body: RichText(parsing: post.plainText),
            createdAt: post.createdAt,
            counts: UnifiedCounts(likes: post.likeCount),
            viewerState: UnifiedViewerState(isLiked: post.isLiked),
            replies: post.subposts.map(unifiedComment),
            floorLabel: post.floor.map { "\($0)楼" })
    }
}
