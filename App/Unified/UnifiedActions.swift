import Foundation
import Observation
import SwiftUI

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
    private var pendingCollect = false
    /// batch61（反馈1）：失败/未登录提示改底部一行
    /// toast 自动消失，不再弹大框 alert。赋值即转发
    /// 全局 toast 中心（壳层 overlay 呈现）。
    var alertMessage: String? {
        didSet {
            if let alertMessage {
                UnifiedToastCenter.shared.show(alertMessage)
            }
        }
    }
    /// batch59（反馈7）：收藏同步关（或 RSS）且有自建
    /// 本地夹时，点收藏先选夹再存；UI 以
    /// unifiedCollectFolderPicker 呈现，取消即不收藏。
    var showingCollectFolderPicker = false

    let provider: any PlatformContentProvider

    init(post: UnifiedPost,
         provider: (any PlatformContentProvider)? = nil) {
        // batch35 核实：本地喜欢此前只写不读，刷新后
        // 点赞态消失。同步关时以本地集为准回显；
        // 本地收藏同理（微博/X 本就本地、映射已读回，
        // 此处统一兜底贴吧/知乎关同步场景）。
        var post = post
        if !UnifiedSyncSettings.likeToAccount,
           UnifiedLocalLikes.isLiked(post.id) {
            if post.id.platform == .zhihu {
                post.viewerState.vote = max(post.viewerState.vote, 1)
            } else {
                post.viewerState.isLiked = true
            }
        }
        // batch59（反馈7）：收藏态回显分口径——同步关/
        // RSS 以本地键集或本地夹记录为准；同步开只认
        // 平台收藏态缓存键集，本地夹旧记录不冒充平台
        // 收藏（打开同步后本地收藏不自动同步上传）。
        if post.id.platform == .rss
            || !UnifiedSyncSettings.collectToAccount {
            if UnifiedLocalFavorites.isCollected(post.id)
                || UnifiedLocalStore.shared.isFavorited(post) {
                post.viewerState.isCollected = true
            }
        } else if UnifiedLocalFavorites.isCollected(post.id) {
            post.viewerState.isCollected = true
        }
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
        if followTouched {
            merged.viewerState.isFollowingAuthor =
                post.viewerState.isFollowingAuthor
        }
        // 热评只增不减：详情回填后不被无热评的刷新清掉。
        if merged.hotComment == nil { merged.hotComment = post.hotComment }
        // 合并 batch16-c：详情映射缺话题/杂项时保留 feed 真值，
        // 话题卡与顶栏下行不因详情刷新消失。
        if merged.topics.isEmpty { merged.topics = post.topics }
        else {
            // batch35：话题取并集，详情映射少话题时 feed
            // 已有话题不丢（多话题只剩第一个的另一入口）。
            let known = Set(merged.topics.map(\.name))
            merged.topics += post.topics.filter {
                !known.contains($0.name)
            }
            // batch17：详情话题卡无统计时保留 feed 已有统计，不冲掉。
            for i in merged.topics.indices {
                guard let old = post.topics.first(where: { $0.name == merged.topics[i].name }) else { continue }
                if merged.topics[i].reads == nil { merged.topics[i].reads = old.reads }
                if merged.topics[i].discussions == nil { merged.topics[i].discussions = old.discussions }
                if merged.topics[i].answers == nil { merged.topics[i].answers = old.answers }
                if merged.topics[i].followers == nil { merged.topics[i].followers = old.followers }
                if merged.topics[i].members == nil { merged.topics[i].members = old.members }
                if merged.topics[i].posts == nil { merged.topics[i].posts = old.posts }
                if merged.topics[i].avatarURL == nil { merged.topics[i].avatarURL = old.avatarURL }
            }
        }
        if merged.metaText == nil { merged.metaText = post.metaText }
        // batch47（反馈2）：文章/Space 卡详情映射缺失
        // 时保留 feed 真值，不因详情刷新消失。
        if merged.article == nil { merged.article = post.article }
        if merged.space == nil { merged.space = post.space }
        if (merged.bodyBlocks?.isEmpty != false),
           let blocks = post.bodyBlocks, !blocks.isEmpty {
            merged.bodyBlocks = blocks
        }
        if merged.questionID?.isEmpty != false { merged.questionID = post.questionID }
        post = merged
    }

    /// batch25（反馈7）：关注态乐观同步进 post 副本，
    /// 详情 replacePost 时以本地手动值为准不被旧真值覆盖。
    private var followTouched = false
    func setFollowingAuthor(_ following: Bool) {
        followTouched = true
        post.viewerState.isFollowingAuthor = following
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

    /// batch64：点赞请求排队目标。进行中再点不吞：
    /// 立刻乐观翻转，记下最终目标，当前请求落定后
    /// 串行补发到目标态（连点只补最后一态）。
    private var pendingLikeTarget: Bool?

    func toggleLike() async {
        let target = !isLiked
        if !UnifiedSyncSettings.likeToAccount
            || post.id.platform == .rss {
            applyLike(target)
            UnifiedLocalLikes.setLiked(post.id, liked: target)
            return
        }
        applyLike(target)
        if isTogglingLike {
            pendingLikeTarget = target
            return
        }
        isTogglingLike = true
        defer { isTogglingLike = false }
        var currentTarget = target
        while true {
            pendingLikeTarget = nil
            let ok: Bool
            if await ensureLoggedIn() {
                do {
                    try await provider.setLiked(
                        postID: post.id,
                        routeOwner: post.routeOwner,
                        liked: currentTarget)
                    ok = true
                } catch { ok = false }
            } else { ok = false }
            if let pending = pendingLikeTarget,
               pending != currentTarget {
                currentTarget = pending
                continue
            }
            if !ok {
                // 无排队目标才回滚到请求前对侧态。
                applyLike(!currentTarget)
                let failure = currentTarget
                    ? "点赞失败，请重试"
                    : "取消点赞失败，请重试"
                alertMessage = failure
                UnifiedToastCenter.shared.show(
                    failure, duration: 3.2)
            }
            break
        }
    }

    /// batch59（反馈7）收藏入口（卡片/详情共用）：
    /// - 收藏同步开 + 社交平台：只能进对应平台文件夹，
    ///   走平台真接口，不存本地夹（打开同步后本地收藏
    ///   不自动批量上传；此前本地收藏仍留在本地夹）。
    /// - 同步关 / RSS：只能进本地收藏夹；有自建夹时
    ///   先选夹（showingCollectFolderPicker），只有
    ///   默认夹时直接存默认夹不打扰。
    /// - 取消收藏：同步开先取消平台收藏，本地记录与
    ///   本地收藏态一并清掉（用户明确取消）。
    func requestToggleCollect() async {
        let target = !post.viewerState.isCollected
        if target,
           !UnifiedSyncSettings.collectToAccount
            || post.id.platform == .rss {
            if UnifiedLocalStore.shared.favoriteFolders.count > 1 {
                showingCollectFolderPicker = true
                return
            }
        }
        await toggleCollect()
    }

    /// 选夹完成：存入指定本地夹（同步关/RSS 路径）。
    func collect(toLocalFolder folderID: String) async {
        showingCollectFolderPicker = false
        await toggleCollect(localFolderID: folderID)
    }

    func toggleCollect() async {
        await toggleCollect(localFolderID: nil)
    }

    private func toggleCollect(localFolderID: String?) async {
        if isTogglingCollect { pendingCollect = true; return }
        isTogglingCollect = true
        defer {
            isTogglingCollect = false
            if pendingCollect {
                pendingCollect = false
                Task { await toggleCollect() }
            }
        }
        let target = !post.viewerState.isCollected
        // 同步关 / RSS：只进本地收藏夹（可选夹），
        // 不发平台写请求、不要求登录。
        if !UnifiedSyncSettings.collectToAccount
            || post.id.platform == .rss {
            if post.id.platform == .rss {
                Task { @MainActor in
                    RSSStore.shared.setStarred(
                        articleID: post.id.rawID,
                        starred: target)
                }
            }
            post.viewerState.isCollected = target
            if let favorites = post.counts.favorites {
                post.counts.favorites = max(
                    0, favorites + (target ? 1 : -1))
            }
            UnifiedLocalFavorites.setCollected(post.id, collected: target)
            // 整帖存入所选/默认本地夹，收藏页展示全文。
            UnifiedLocalStore.shared.setFavorite(
                post, favorited: target, folderID: localFolderID)
            return
        }
        // 同步开 + 社交平台：只进对应平台文件夹。
        // batch60（反馈3）：先乐观更新再查登录/请求，
        // 未登录/失败回滚+提示。
        let snapshotCollected = post.viewerState.isCollected
        let snapshotFavorites = post.counts.favorites
        post.viewerState.isCollected = target
        if let favorites = post.counts.favorites {
            post.counts.favorites = max(0, favorites + (target ? 1 : -1))
        }
        if provider.collectRequiresLogin {
            guard await ensureLoggedIn() else {
                post.viewerState.isCollected = snapshotCollected
                post.counts.favorites = snapshotFavorites
                return
            }
        }
        do {
            try await provider.setCollected(
                postID: post.id, routeOwner: post.routeOwner,
                collected: target)
            // 本地只记收藏态键集作回显缓存（平台映射多
            // 不带收藏态），整帖不进本地夹——平台夹与
            // 本地夹严格分开；取消时本地旧记录一并删。
            UnifiedLocalFavorites.setCollected(
                post.id, collected: target)
            if !target {
                UnifiedLocalStore.shared.setFavorite(
                    post, favorited: false)
            }
        } catch {
            post.viewerState.isCollected = snapshotCollected
            post.counts.favorites = snapshotFavorites
            // batch62（反馈3）：同点赞，失败直达 toast。
            let failure = target
                ? "收藏失败，请重试" : "取消收藏失败，请重试"
            alertMessage = failure
            UnifiedToastCenter.shared.show(failure, duration: 3.2)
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

/// batch59（反馈7）：本地收藏选夹弹窗（系统
/// confirmationDialog）。只列本地夹（默认+自建），
/// 平台夹不可进、不可选；取消即不收藏。
extension View {
    func unifiedCollectFolderPicker(
        actions: UnifiedActionModel
    ) -> some View {
        confirmationDialog(
            "收藏到本地收藏夹",
            isPresented: Binding(
                get: { actions.showingCollectFolderPicker },
                set: { if !$0 {
                    actions.showingCollectFolderPicker = false
                } }),
            titleVisibility: .visible
        ) {
            ForEach(UnifiedLocalStore.shared.favoriteFolders) {
                folder in
                Button(folder.name) {
                    Task { await actions.collect(
                        toLocalFolder: folder.id) }
                }
            }
            Button("取消", role: .cancel) {
                actions.showingCollectFolderPicker = false
            }
        } message: {
            Text("收藏同步未开启，收藏只存本机本地收藏夹。")
        }
    }
}

// MARK: - batch61 底部一行 toast

/// 全局底部小字提示：单行胶囊、2.2 秒自动消失，
/// 新提示顶替旧提示。失败/回滚/未登录等轻提示
/// 统一走这里，不弹 alert 大框。
@MainActor
@Observable
final class UnifiedToastCenter {
    static let shared = UnifiedToastCenter()
    private(set) var message: String?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, duration: Double = 2.2) {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        dismissTask?.cancel()
        withAnimation(.snappy(duration: 0.25)) {
            message = trimmed
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.snappy(duration: 0.25)) {
                self.message = nil
            }
        }
    }
}

/// 壳层 overlay：底部居中一行小字，浮在底栏上方，
/// 不拦截点按。
struct UnifiedToastOverlay: View {
    private var center = UnifiedToastCenter.shared

    var body: some View {
        VStack {
            Spacer()
            if let message = center.message {
                // batch62（反馈3）：取消点赞失败提示
                // 没见到——此前 regularMaterial 小字
                // 在底栏上方 96pt，深浅底上都易糊进
                // 背景/被悬浮栏视觉吞没。改高对比
                // 实色胶囊（primary 底 + systemBackground
                // 字，深浅模式自动反转）、字号升
                // subheadline semibold、抬到 124pt
                // （浮动底栏与详情悬浮栏上方足够高）、
                // 失败类停留 3.2 秒（show duration）。
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(.systemBackground))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.primary, in: Capsule())
                    .shadow(color: .black.opacity(0.28),
                            radius: 10, y: 4)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 124)
                    .transition(.move(edge: .bottom)
                        .combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zIndex(999)
        .allowsHitTesting(false)
    }
}

extension View {
    /// batch61：消息型提示转底部 toast（替代
    /// .alert("提示") 大框）。绑定变量赋值即弹
    /// toast 并清零，调用点赋值代码不变。
    func unifiedToastMessage(
        _ message: Binding<String?>
    ) -> some View {
        onChange(of: message.wrappedValue) { _, new in
            if let new {
                UnifiedToastCenter.shared.show(new)
                message.wrappedValue = nil
            }
        }
    }
}
