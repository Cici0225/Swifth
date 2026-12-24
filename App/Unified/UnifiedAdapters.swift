import Foundation

// 平台内容接口（批次1协议先行）：对照 Swift/App/UnifiedAdapters.swift，
// 旧适配器直接依赖四平台模块类型；新仓改为协议注入，批次2贴吧、
// 批次3知乎、批次4微博/X 各自实现 PlatformContentProvider 并注册。
// 无发布接口（发布功能已砍掉）。

struct FeedPage: Sendable {
    var posts: [UnifiedPost] = []
    var nextCursor: String? = nil
    var degradedNote: String? = nil
}

protocol PlatformContentProvider: Sendable {
    var platform: UnifiedPlatform { get }
    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage
    func detail(postID: UnifiedPostID) async throws -> UnifiedPost
    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment]
    func search(query: String) async throws -> FeedPage
    func account() async -> UnifiedAccount
    // 写操作仅用户点击触发；无接口平台抛 UnifiedError.unsupported，如实占位。
    func setLiked(postID: UnifiedPostID, liked: Bool) async throws
    func setCollected(postID: UnifiedPostID, collected: Bool) async throws
    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws

    // batch12 H8：带来源帖 routeOwner/authorID 的重载。
    // 统一详情页持有 UnifiedPost，必须把 post.routeOwner 与
    // post.author.id 透传进来；旧协议只有 postID，Provider
    // 只能硬编码空串，多账号写操作落错账号。默认实现转发
    // 无 owner 版（知乎/贴吧单账号平台沿用），微博/X 覆盖
    // 真路由。无 owner 的旧入口保留兼容，但微博/X 在
    // 多账号且无 owner 时如实抛错、不猜账号。
    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws
    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws
}

extension PlatformContentProvider {
    func detail(postID: UnifiedPostID, routeOwner: String, authorID: String)
        async throws -> UnifiedPost
    {
        try await detail(postID: postID)
    }
    func comments(postID: UnifiedPostID, routeOwner: String, authorID: String,
                  cursor: String?) async throws -> [UnifiedComment]
    {
        try await comments(postID: postID, cursor: cursor)
    }
    func setLiked(postID: UnifiedPostID, routeOwner: String, liked: Bool) async throws {
        try await setLiked(postID: postID, liked: liked)
    }
    func setFollowingAuthor(_ author: UnifiedAuthor, routeOwner: String,
                            following: Bool) async throws
    {
        try await setFollowingAuthor(author, following: following)
    }
}

enum UnifiedError: Error, Sendable {
    case unsupported(String)
    case notLoggedIn(UnifiedPlatform)
    case network(String)
}

/// 聚合数据源：混排微博/贴吧/知乎，X 不进聚合（独立入口/可选搜索位）。
/// 未注册平台跳过并标注降级，不编造内容。
struct AggregateFeedSource: Sendable {
    var providers: [UnifiedPlatform: any PlatformContentProvider] = [:]

    func feed(mode: FeedMode) async -> FeedPage {
        var all: [UnifiedPost] = []
        var notes: [String] = []
        for platform in [UnifiedPlatform.weibo, .tieba, .zhihu] {
            guard let provider = providers[platform] else {
                notes.append("\(platform.rawValue)未接入")
                continue
            }
            do {
                all += try await provider.feed(mode: mode, cursor: nil).posts
            } catch {
                notes.append("\(platform.rawValue)加载失败")
            }
        }
        all.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        return FeedPage(posts: all, degradedNote: notes.isEmpty ? nil : notes.joined(separator: "、"))
    }
}

/// 批次1占位 provider：四平台入口可达、如实占位，批次2-4 逐个替换。
struct PlaceholderProvider: PlatformContentProvider {
    let platform: UnifiedPlatform
    func feed(mode: FeedMode, cursor: String?) async throws -> FeedPage {
        FeedPage(degradedNote: "\(platform.rawValue)批次接入中")
    }
    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        throw UnifiedError.unsupported("详情批次接入中")
    }
    func comments(postID: UnifiedPostID, cursor: String?) async throws -> [UnifiedComment] { [] }
    func search(query: String) async throws -> FeedPage { FeedPage() }
    func account() async -> UnifiedAccount { UnifiedAccount(platform: platform) }
    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        throw UnifiedError.unsupported("点赞批次接入中")
    }
    func setCollected(postID: UnifiedPostID, collected: Bool) async throws {
        throw UnifiedError.unsupported("收藏批次接入中")
    }
    func setFollowingAuthor(_ author: UnifiedAuthor, following: Bool) async throws {
        throw UnifiedError.unsupported("关注批次接入中")
    }
}
