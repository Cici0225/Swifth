import Foundation
import Observation

// batch16-b（反馈5/6）：卡片与详情共用的点赞/收藏动作状态机。
// 此前 UnifiedActionBar 回调全是空闭包（卡片 onLike/onCollect
// 默认 {}、详情连回调都不传），按钮点了没反应。本模型持有
// 可变 post 副本：点击先乐观更新图标与计数，请求失败回滚
// 并出提示；未登录先提示去「我的」登录、不发请求；
// 同一动作进行中防重入。写操作只由用户点击触发。
// routeOwner/authorID 透传 post 真值（batch12 H8 闭环）。

@MainActor
@Observable
final class UnifiedActionModel {
    private(set) var post: UnifiedPost
    private(set) var isTogglingLike = false
    private(set) var isTogglingCollect = false
    /// 失败/未登录提示文案，UI 以 alert 呈现，关闭时置 nil。
    var alertMessage: String?

    let provider: any PlatformContentProvider

    init(post: UnifiedPost,
         provider: (any PlatformContentProvider)? = nil) {
        self.post = post
        self.provider = provider
            ?? UnifiedProviderRegistry.provider(for: post.id.platform)
    }

    /// 详情页拉到真详情后替换正文/计数/状态；进行中的乐观
    /// 更新不被覆盖（等其落定后下一次刷新再对齐）。
    func replacePost(_ fresh: UnifiedPost) {
        guard fresh.id == post.id else { return }
        var merged = fresh
        if isTogglingLike {
            merged.viewerState.isLiked = post.viewerState.isLiked
            merged.viewerState.vote = post.viewerState.vote
            merged.counts.likes = post.counts.likes
            merged.counts.upvotes = post.counts.upvotes
        }
        if isTogglingCollect {
            merged.viewerState.isCollected = post.viewerState.isCollected
            merged.counts.favorites = post.counts.favorites
        }
        // 热评只增不减：详情回填后不被无热评的刷新清掉。
        if merged.hotComment == nil { merged.hotComment = post.hotComment }
        // 合并 batch16-c：详情映射缺话题/杂项时保留 feed 真值，
        // 话题卡与顶栏下行不因详情刷新消失。
        if merged.topics.isEmpty { merged.topics = post.topics }
        if merged.metaText == nil { merged.metaText = post.metaText }
        post = merged
    }

    func setHotCommentIfMissing(_ hot: UnifiedHotComment?) {
        guard post.hotComment == nil, let hot else { return }
        post.hotComment = hot
    }

    var isLiked: Bool {
        post.id.platform == .zhihu
            ? post.viewerState.vote > 0
            : post.viewerState.isLiked
    }

    func toggleLike() async {
        guard !isTogglingLike else { return }
        let target = !isLiked
        guard await ensureLoggedIn() else { return }
        isTogglingLike = true
        defer { isTogglingLike = false }
        let snapshot = post
        applyLike(target)
        do {
            try await provider.setLiked(
                postID: post.id, routeOwner: post.routeOwner, liked: target)
        } catch {
            post = snapshot
            alertMessage = UnifiedErrorMessage.text(
                for: error, platform: post.id.platform)
        }
    }

    func toggleCollect() async {
        guard !isTogglingCollect else { return }
        let target = !post.viewerState.isCollected
        if provider.collectRequiresLogin {
            guard await ensureLoggedIn() else { return }
        }
        isTogglingCollect = true
        defer { isTogglingCollect = false }
        let snapshot = post
        post.viewerState.isCollected = target
        if let favorites = post.counts.favorites {
            post.counts.favorites = max(0, favorites + (target ? 1 : -1))
        }
        do {
            try await provider.setCollected(
                postID: post.id, routeOwner: post.routeOwner,
                collected: target)
        } catch {
            post = snapshot
            alertMessage = UnifiedErrorMessage.text(
                for: error, platform: post.id.platform)
        }
    }

    private func applyLike(_ target: Bool) {
        if post.id.platform == .zhihu {
            post.viewerState.vote = target ? 1 : 0
            if let upvotes = post.counts.upvotes {
                post.counts.upvotes = max(0, upvotes + (target ? 1 : -1))
            }
        } else {
            post.viewerState.isLiked = target
            if let likes = post.counts.likes {
                post.counts.likes = max(0, likes + (target ? 1 : -1))
            }
        }
    }

    /// 未登录提示并拦截。account() 为各 Provider 真登录态
    /// （Core 会话），查不到登录态按未登录处理、不盲发请求。
    private func ensureLoggedIn() async -> Bool {
        let account = await provider.account()
        guard account.isLoggedIn else {
            alertMessage =
                "未登录\(post.id.platform.rawValue)，请先在「我的」登录后重试"
            return false
        }
        return true
    }
}
