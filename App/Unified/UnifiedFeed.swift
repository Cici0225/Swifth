import SwiftUI

// 列表类唯一实现：聚合/关注/平台流同一容器。
// 对照 Swift/App/UnifiedFeed.swift；数据源接口注入，
// 分页/刷新/降级标注统一；batch16-c 详情改标准 push 转场（去 zoom）。

@MainActor
@Observable
final class UnifiedFeedModel {
    var posts: [UnifiedPost] = []
    var degradedNote: String? = nil
    // batch17：初值 true，首屏不闪「暂无内容」。
    var isLoading = true
    var errorMessage: String? = nil
    private let loadPage: @Sendable () async -> FeedPage
    private var hotTask: Task<Void, Never>?
    private var generation = 0
    private var isRefreshing = false

    init(loadPage: @escaping @Sendable () async -> FeedPage) {
        self.loadPage = loadPage
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        isLoading = true
        defer { isLoading = false; isRefreshing = false }
        let page = await loadPage()
        generation += 1
        // batch17：按 id+owner 去重保首条（聚合重复帖防 ForEach 撞身份）；
        // 缓存命中的热评同步贴上，刷新不闪烁消失。
        var seen = Set<String>()
        posts = page.posts.compactMap { post in
            let key = "\(post.id.key)|\(post.routeOwner)"
            guard seen.insert(key).inserted else { return nil }
            var post = post
            if post.hotComment == nil {
                post.hotComment = UnifiedHotCommentCache.lookup(post).hot
            }
            return post
        }
        degradedNote = page.degradedNote
        hotTask?.cancel()
        let gen = generation
        hotTask = Task { await loadHotComments(generation: gen) }
    }

    /// 详情返回时把详情回填进缓存的热评贴回列表。
    func applyCachedHotComments() {
        for i in posts.indices where posts[i].hotComment == nil {
            posts[i].hotComment = UnifiedHotCommentCache.lookup(posts[i]).hot
        }
    }

    private enum HotResult: Sendable { case found(UnifiedHotComment), none, failed }

    /// batch17 热评预取：帖先上屏后到；并发上限 3、单批上限 24
    /// 防非官方接口风控；零评论/已有/缓存命中不发请求；失败静默
    /// 60 秒负缓存。贴吧/X 为首屏赞最高近似（见 pick）。
    private func loadHotComments(generation gen: Int) async {
        let targets = Array(posts.filter {
            $0.hotComment == nil && ($0.counts.comments ?? 1) > 0
                && !UnifiedHotCommentCache.lookup($0).hit
        }.prefix(24))
        guard !targets.isEmpty else { return }
        await withTaskGroup(of: (UnifiedPost, HotResult).self) { group in
            var iterator = targets.makeIterator()
            func enqueueNext() {
                guard let post = iterator.next() else { return }
                group.addTask { (post, await Self.fetchHotComment(post)) }
            }
            for _ in 0..<min(3, targets.count) { enqueueNext() }
            for await (post, result) in group {
                enqueueNext()
                switch result {
                case .found(let hot): UnifiedHotCommentCache.store(hot, for: post)
                case .none: UnifiedHotCommentCache.store(nil, for: post)
                case .failed: UnifiedHotCommentCache.store(nil, for: post, ttl: 60)
                }
                guard gen == generation, !Task.isCancelled else { continue }
                if case .found(let hot) = result {
                    for i in posts.indices
                    where posts[i].id == post.id
                        && posts[i].routeOwner == post.routeOwner {
                        posts[i].hotComment = hot
                    }
                }
            }
        }
    }

    private nonisolated static func fetchHotComment(_ post: UnifiedPost) async -> HotResult {
        let provider = UnifiedProviderRegistry.provider(for: post.id.platform)
        do {
            let page = try await provider.commentsPage(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id, cursor: nil)
            if let hot = UnifiedHotComment.pick(from: page.comments, platform: post.id.platform) {
                return .found(hot)
            }
            return .none
        } catch { return .failed }
    }
}

struct UnifiedFeedView: View {
    @State var model: UnifiedFeedModel
    /// 纵向滚动归一 offset 回调（0=顶部），供顶栏 compact 方向累计；
    /// 统一层 UI 不变，仅透出滚动量。
    var onScrollOffset: ((CGFloat) -> Void)? = nil

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let note = model.degradedNote {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if model.posts.isEmpty && !model.isLoading {
                    UnifiedEmptyState(title: "暂无内容", message: model.degradedNote)
                        .padding(.top, 60)
                }
                ForEach(model.posts) { post in
                    NavigationLink(value: post.freshPushCopy()) {
                        UnifiedCard(post: post)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 10)
        }
        // batch16-a：不 ignoresSafeArea(.top)。旧写法让主滚动
        // 视图脱离安全区、且首页/搜索外层还有横向 paging
        // ScrollView，系统认定的 tab contentScrollView 不是
        // 纵向流，tabBarMinimizeBehavior 始终不触发（反馈1）。
        // 现在纵向流是 tab 内唯一主滚动容器，底部延伸到浮动
        // 底栏下；顶/底占位由 moduleTopBar contentMargins 给
        // （顶=展开顶栏+间隙、底=底栏+间隙，反馈4 不重叠）。
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            onScrollOffset?(offset)
        }
        .onAppear { model.applyCachedHotComments() }
        .refreshable { await model.refresh() }
        .task { if model.posts.isEmpty { await model.refresh() } }
        .navigationDestination(for: UnifiedPost.self) { post in
            UnifiedDetailView(post: post)
        }
    }
}
