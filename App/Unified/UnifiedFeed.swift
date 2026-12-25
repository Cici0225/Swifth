import SwiftUI

// 列表类唯一实现：聚合/关注/平台流同一容器。
// batch18：
// - 反馈20 模型去 @State 锁死（let 传参），首屏 .task(id:) 跟随模型；
// - 反馈16 信息流游标分页 + 倒数第5卡哨兵提前预加载，失败才显重试；
// - 反馈6 到顶自动刷新状态机 + 30 秒冷却防抖；
// - 热评预取降压（批8/并发2）+ 验证码/限流熔断冷却 5 分钟。

@MainActor
@Observable
final class UnifiedFeedModel {
    var posts: [UnifiedPost] = []
    var degradedNote: String? = nil
    var isLoading = true
    var errorMessage: String? = nil
    private(set) var nextCursor: String? = nil
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String? = nil
    private(set) var lastRefreshAt: Date? = nil
    private let loadPage: @Sendable (String?) async -> FeedPage
    private var hotTask: Task<Void, Never>?
    private var generation = 0
    private var isRefreshing = false
    private var hotCooldownUntil: Date? = nil

    /// 旧调用兼容：无游标闭包（单页数据源）。
    init(loadPage: @escaping @Sendable () async -> FeedPage) {
        self.loadPage = { _ in await loadPage() }
    }

    /// batch18（反馈16）：带游标数据源，单平台/聚合真传游标。
    init(loadPageWithCursor: @escaping @Sendable (String?) async -> FeedPage) {
        self.loadPage = loadPageWithCursor
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        isLoading = posts.isEmpty
        defer { isLoading = false; isRefreshing = false }
        generation += 1
        let gen = generation
        let page = await loadPage(nil)
        guard gen == generation else { return }
        lastRefreshAt = Date()
        nextCursor = page.nextCursor
        loadMoreError = nil
        posts = Self.deduped(page.posts)
        degradedNote = page.degradedNote
        startHotPrefetch(generation: gen)
    }

    /// batch18（反馈16）：哨兵提前触发；游标不前进则停，防死循环。
    func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore, !isRefreshing
        else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let gen = generation
        let page = await loadPage(cursor)
        guard gen == generation else { return }
        if page.nextCursor == cursor {
            nextCursor = nil
        } else {
            nextCursor = page.nextCursor
        }
        if page.posts.isEmpty, page.degradedNote != nil {
            loadMoreError = page.degradedNote
            return
        }
        loadMoreError = nil
        let known = Set(posts.map(\.feedIdentity))
        posts += Self.deduped(page.posts).filter {
            !known.contains($0.feedIdentity)
        }
        startHotPrefetch(generation: gen)
    }

    private static func deduped(_ input: [UnifiedPost]) -> [UnifiedPost] {
        var seen = Set<String>()
        return input.compactMap { post in
            guard seen.insert(post.feedIdentity).inserted else { return nil }
            var post = post
            if post.hotComment == nil {
                post.hotComment = UnifiedHotCommentCache.lookup(post).hot
            }
            return post
        }
    }

    func applyCachedHotComments() {
        for i in posts.indices where posts[i].hotComment == nil {
            posts[i].hotComment = UnifiedHotCommentCache.lookup(posts[i]).hot
        }
    }

    private enum HotResult: Sendable {
        case found(UnifiedHotComment), none, failed, throttled
    }

    private func startHotPrefetch(generation gen: Int) {
        hotTask?.cancel()
        hotTask = Task { await loadHotComments(generation: gen) }
    }

    /// batch18 降压：单批上限 8、并发 2；遇验证码/限流停本批
    /// 并熔断冷却 5 分钟（此前 24/3 锤微博评论接口）。
    private func loadHotComments(generation gen: Int) async {
        if let until = hotCooldownUntil, until > Date() { return }
        let targets = Array(posts.filter {
            $0.hotComment == nil && ($0.counts.comments ?? 1) > 0
                && !UnifiedHotCommentCache.lookup($0).hit
        }.prefix(8))
        guard !targets.isEmpty else { return }
        await withTaskGroup(of: (UnifiedPost, HotResult).self) { group in
            var iterator = targets.makeIterator()
            var throttled = false
            func enqueueNext() {
                guard !throttled, let post = iterator.next() else { return }
                group.addTask { (post, await Self.fetchHotComment(post)) }
            }
            for _ in 0..<min(2, targets.count) { enqueueNext() }
            for await (post, result) in group {
                if case .throttled = result {
                    throttled = true
                    hotCooldownUntil = Date().addingTimeInterval(300)
                }
                enqueueNext()
                switch result {
                case .found(let hot): UnifiedHotCommentCache.store(hot, for: post)
                case .none: UnifiedHotCommentCache.store(nil, for: post)
                case .failed, .throttled:
                    UnifiedHotCommentCache.store(nil, for: post, ttl: 60)
                }
                guard gen == generation, !Task.isCancelled else { continue }
                if case .found(let hot) = result {
                    for i in posts.indices
                    where posts[i].feedIdentity == post.feedIdentity {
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
                authorID: post.author.id, cursor: nil, sort: .hot)
            if let hot = UnifiedHotComment.pick(from: page.comments, platform: post.id.platform) {
                return .found(hot)
            }
            return .none
        } catch {
            let text = error.localizedDescription
            if text.contains("验证") || text.contains("频繁")
                || text.contains("限流") || text.contains("429")
                || text.contains("418") || text.contains("432") {
                return .throttled
            }
            return .failed
        }
    }
}

struct UnifiedFeedView: View {
    // batch18（反馈20）：let 传参，不再 @State 锁旧模型。
    let model: UnifiedFeedModel
    var onScrollOffset: ((CGFloat) -> Void)? = nil
    // 反馈6 到顶刷新状态机
    @State private var refreshArmed = false
    @State private var currentOffset: CGFloat = 0
    @State private var topRefreshTask: Task<Void, Never>?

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
                ForEach(Array(model.posts.enumerated()),
                        id: \.element.feedIdentity) { index, post in
                    NavigationLink(
                        value: UnifiedPostRoute(post: post.freshPushCopy())) {
                        UnifiedCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        // 反馈16：倒数第5卡提前预加载。
                        if index >= model.posts.count - 5 {
                            Task { await model.loadMore() }
                        }
                    }
                }
                loadMoreFooter
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 10)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            currentOffset = offset
            onScrollOffset?(offset)
            handleTopRefresh(offset: offset)
        }
        .onAppear { model.applyCachedHotComments() }
        .refreshable { await model.refresh() }
        .task(id: ObjectIdentifier(model)) {
            if model.posts.isEmpty { await model.refresh() }
        }
        .navigationDestination(for: UnifiedPostRoute.self) { route in
            UnifiedDetailView(post: route.post, initialAnchor: route.anchor)
        }
        .navigationDestination(for: UnifiedPost.self) { post in
            UnifiedDetailView(post: post)
        }
    }

    @ViewBuilder
    private var loadMoreFooter: some View {
        if let error = model.loadMoreError {
            HStack(spacing: 12) {
                Text("加载更多失败：\(error)")
                    .font(.footnote).foregroundStyle(.red)
                Button("重试") { Task { await model.loadMore() } }
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else if model.isLoadingMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
    }

    /// 反馈6：下滚 >200 武装，回顶 ≤8 且武装过才刷；
    /// 30 秒冷却（手动下拉同样计入 lastRefreshAt），
    /// 触发延迟 400ms，期间离开顶部取消。
    private func handleTopRefresh(offset: CGFloat) {
        if offset > 200 {
            refreshArmed = true
            topRefreshTask?.cancel()
            return
        }
        guard offset <= 8, refreshArmed else { return }
        refreshArmed = false
        if let last = model.lastRefreshAt,
           Date().timeIntervalSince(last) < 30 { return }
        topRefreshTask?.cancel()
        topRefreshTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, currentOffset <= 8 else { return }
            await model.refresh()
        }
    }
}
