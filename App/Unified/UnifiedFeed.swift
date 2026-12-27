import SwiftUI
import Synchronization
import UIKit

// 列表类唯一实现：聚合/关注/平台流同一容器。
// batch18：
// - 反馈20 模型去 @State 锁死（let 传参），首屏 .task(id:) 跟随模型；
// - 反馈16 信息流游标分页 + 哨兵提前预加载，失败才显重试；
// - 反馈6 到顶自动刷新状态机 + 30 秒冷却防抖。
// batch25（真机反馈1/3/4）：
// - 热评与卡片原子提交：刷新/分页先合并热评（250ms 短超时，
//   超时本轮不补框）再一次上屏，禁止卡片上屏后逐批撑高
//   （热评延迟出现 + 滚动重叠残影复发根因）；超时后热评只进
//   缓存与快照，下次刷新/冷启同帧出现。
// - 本地快照秒出首屏（帖+热评+游标同存），进入应用立刻
//   刷新开关默认关：关=只读快照、手动/到顶才刷；开=启动
//   静默刷新。倒数第6卡预取下一页；加载动画延迟 400ms 才显。
// - 聚合增量 partial 只在空列表首绘时上屏，已有内容时等
//   整批原子替换，滚动中不再逐批重排。

/// 进入应用立刻刷新开关（设置页绑定，默认关）。
enum UnifiedFeedSettings {
    static let refreshOnLaunchKey = "feed.refreshOnLaunch"
    /// batch33：显示敏感内容开关（设置页绑定，默认关=
    /// 敏感媒体模糊点按显示；开=直接显示不遮罩）。
    static let showSensitiveContentKey = "feed.showSensitiveContent"
    /// batch33：帖子页全屏右滑返回开关（设置页绑定，
    /// 默认开；关=只保留原生左边缘返回）。
    static let fullScreenPopKey = "detail.fullScreenPop"
}

/// 信息流本地快照：首屏帖（热评同存）+ 游标，JSON 落
/// Application Support。冷启同步读入秒出首屏，不等网络。
enum UnifiedFeedSnapshotStore {
    struct Snapshot: Codable {
        var posts: [UnifiedPost]
        var nextCursor: String?
        var savedAt: Date
    }

    private static func fileURL(key: String) -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let safe = key.unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) ? Character($0) : "-"
        }
        return base.appendingPathComponent(
            "feed-snapshot-\(String(safe)).json")
    }

    static func load(key: String) -> Snapshot? {
        guard let url = fileURL(key: key),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func save(key: String, posts: [UnifiedPost],
                     nextCursor: String?) {
        guard let url = fileURL(key: key) else { return }
        let snapshot = Snapshot(posts: Array(posts.prefix(30)),
                                nextCursor: nextCursor,
                                savedAt: Date())
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot)
            else { return }
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 热评超时后补进快照（不动已上屏卡片高度），
    /// 下次冷启/刷新与卡片同帧出现。
    static func mergeHotComments(key: String,
                                 found: [String: UnifiedHotComment]) {
        guard !found.isEmpty, var snapshot = load(key: key)
        else { return }
        var changed = false
        for i in snapshot.posts.indices
        where snapshot.posts[i].hotComment == nil {
            if let hot = found[snapshot.posts[i].feedIdentity] {
                snapshot.posts[i].hotComment = hot
                changed = true
            }
        }
        if changed {
            save(key: key, posts: snapshot.posts,
                 nextCursor: snapshot.nextCursor)
        }
    }
}

@MainActor
@Observable
final class UnifiedFeedModel {
    var posts: [UnifiedPost] = []
    var degradedNote: String? = nil
    var isLoading = true
    var errorMessage: String? = nil
    private(set) var nextCursor: String? = nil
    /// batch27（反馈11）：页脚触底续拉判定。
    var hasMore: Bool { nextCursor != nil }
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String? = nil
    private(set) var lastRefreshAt: Date? = nil
    /// batch25：手动刷新（下拉/双击）进行中，视图显刷新动画；
    /// 静默刷新不置位，不打扰阅读。
    private(set) var isManualRefreshing = false
    /// batch25：分页加载动画延迟 400ms 才显（刷太快/弱网才见）。
    private(set) var showLoadMoreSpinner = false
    private let snapshotKey: String?
    private var didInitialLoad = false
    /// batch26（反馈4）：由聚合/单平台已加载内容种子填充时
    /// 置位，首显后静默刷新校准（开关关也刷，不空白等）。
    private var needsInitialRefresh = false
    /// batch28（反馈5）：聚合 partial 只上屏单平台时置位，
    /// 整页落地才清；切回该 tab 时据此静默校准，不再
    /// 长期显示纯单平台内容冒充聚合（点好几下观感根因）。
    private var isPartialOnly = false
    private let loadPage: @Sendable (String?) async -> FeedPage
    private var generation = 0
    private var isRefreshing = false
    // batch24（真机反馈1）：熔断按平台隔离。此前全局一个
    // 冷却时间，微博一限流整批停、聚合里贴吧/知乎也陪停，
    // 且单批上限 8 后不再续拉——聚合前 8 条混排占满名额，
    // 微博/X 排后面永远轮不到，表现为聚合/微博/X 无热评。
    private var hotCooldownUntil: [UnifiedPlatform: Date] = [:]
    private let loadPartialPage: (@Sendable (
        String?, @escaping @Sendable ([UnifiedPost]) -> Void
    ) async -> FeedPage)?
    /// batch48（反馈5）：屏蔽变更监听令牌。
    private var filterObserver: NSObjectProtocol?
    /// batch49（反馈2）：屏蔽消失动画状态——
    /// feed 是否在屏、是否有待移除、是否正在
    /// 动画移除（视图据此放行卡片动画事务）。
    private(set) var isFeedVisible = false
    private var pendingFilterRemoval = false
    private(set) var isAnimatingFilterRemoval = false
    private var filterRemovalTask: Task<Void, Never>?

    /// 旧调用兼容：无游标闭包（单页数据源）。
    init(snapshotKey: String? = nil,
         loadPage: @escaping @Sendable () async -> FeedPage) {
        self.snapshotKey = snapshotKey
        self.loadPage = { _ in await loadPage() }
        self.loadPartialPage = nil
        loadSnapshot()
    }

    /// batch18（反馈16）：带游标数据源，单平台/聚合真传游标。
    init(snapshotKey: String? = nil,
         loadPageWithCursor: @escaping @Sendable (String?) async -> FeedPage) {
        self.snapshotKey = snapshotKey
        self.loadPage = loadPageWithCursor
        self.loadPartialPage = nil
        loadSnapshot()
    }

    /// batch24（真机反馈2 切回聚合卡顿）：增量数据源。
    /// 点选只切界面状态，加载全在后台任务；batch25 起
    /// partial 只在空列表首绘上屏，已有内容整批原子替换。
    init(snapshotKey: String? = nil,
         loadPageWithPartial: @escaping @Sendable (
        String?, @escaping @Sendable ([UnifiedPost]) -> Void
    ) async -> FeedPage) {
        self.snapshotKey = snapshotKey
        self.loadPartialPage = loadPageWithPartial
        self.loadPage = { cursor in
            await loadPageWithPartial(cursor) { _ in }
        }
        loadSnapshot()
    }

    /// 快照秒出首屏：帖+热评同帧，游标续上可直接分页。
    /// batch48（反馈5）+batch49（反馈2）：屏蔽
    /// 成功不弹窗，匹配帖以原生动画从信息流
    /// 消失（淡出+收缩，下方卡上移补位）。feed
    /// 在屏时（信息流内直接屏蔽话题）立即动画；
    /// 不在屏时（详情/主页里屏蔽）先记待移除，
    /// pop 回信息流页面稳定后再动画，用户亲眼
    /// 看到该条消失。动画后回写快照。
    private func observeFilterChanges() {
        guard filterObserver == nil else { return }
        filterObserver = NotificationCenter.default.addObserver(
            forName: .unifiedFilterChanged, object: nil,
            queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let filtered = UnifiedFilterStore.load()
                    .apply(to: self.posts)
                guard filtered.count != self.posts.count
                else { return }
                self.pendingFilterRemoval = true
                if self.isFeedVisible {
                    self.runFilterRemoval(delayMs: 0)
                }
            }
        }
    }

    /// feed 出现/消失（视图 onAppear/onDisappear）：
    /// 出现且有待移除时等 pop 动画稳定（350ms）
    /// 再播消失动画。
    func setFeedVisible(_ visible: Bool) {
        isFeedVisible = visible
        if visible, pendingFilterRemoval {
            runFilterRemoval(delayMs: 350)
        }
    }

    private func runFilterRemoval(delayMs: Int) {
        filterRemovalTask?.cancel()
        filterRemovalTask = Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(
                    for: .milliseconds(delayMs))
            }
            guard let self, !Task.isCancelled,
                  self.isFeedVisible,
                  self.pendingFilterRemoval else { return }
            let filtered = UnifiedFilterStore.load()
                .apply(to: self.posts)
            self.pendingFilterRemoval = false
            guard filtered.count != self.posts.count
            else { return }
            self.isAnimatingFilterRemoval = true
            withAnimation(.smooth(duration: 0.45)) {
                self.posts = filtered
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self.isAnimatingFilterRemoval = false
            self.saveSnapshot()
        }
    }

    private func loadSnapshot() {
        observeFilterChanges()
        guard let snapshotKey,
              let snapshot = UnifiedFeedSnapshotStore.load(key: snapshotKey),
              !snapshot.posts.isEmpty else { return }
        posts = UnifiedFilterStore.load()
            .apply(to: Self.deduped(snapshot.posts))
        nextCursor = snapshot.nextCursor
        isLoading = false
    }

    private func saveSnapshot() {
        guard let snapshotKey, !posts.isEmpty else { return }
        UnifiedFeedSnapshotStore.save(
            key: snapshotKey, posts: posts, nextCursor: nextCursor)
    }

    /// 首屏加载入口：无快照必刷；有快照时仅当「进入应用
    /// 立刻刷新」开关开才静默刷新（默认关，只读快照）。
    func loadInitialIfNeeded() async {
        guard !didInitialLoad else { return }
        didInitialLoad = true
        if posts.isEmpty || needsInitialRefresh {
            needsInitialRefresh = false
            await refresh()
        } else if UserDefaults.standard.bool(
            forKey: UnifiedFeedSettings.refreshOnLaunchKey) {
            await refresh()
        }
    }

    /// batch26（反馈4/5）：切换平台先秒显。目标模型无内容
    /// 时用已加载的聚合/单平台帖子种子填充（同模式过滤），
    /// 首显后静默刷新校准；已有快照/内容不覆盖。
    func seedIfEmpty(_ seed: [UnifiedPost]) {
        guard posts.isEmpty, !seed.isEmpty else { return }
        posts = Self.deduped(seed)
        isLoading = false
        needsInitialRefresh = true
    }

    /// batch28（反馈5）：模型平台分布摘要（诊断日志用）。
    var diagSummary: String {
        let counts = Dictionary(grouping: posts, by: \.id.platform)
            .map { "\($0.key.rawValue)=\($0.value.count)" }
            .sorted().joined(separator: ",")
        return "posts=\(posts.count)[\(counts)] partial=\(isPartialOnly) degraded=\(degradedNote != nil) lastRefresh=\(lastRefreshAt.map { String(Int(-$0.timeIntervalSinceNow)) + "s前" } ?? "无")"
    }

    /// batch28（反馈5 切 tab 校准）：切到该 tab 时模型
    /// 为空/降级/partial 未落整页/过旧（>5 分钟或从未
    /// 刷新）则静默刷新校准；内容先秒显不空白等。
    func calibrateIfNeeded() {
        let stale = lastRefreshAt.map {
            Date().timeIntervalSince($0) > 300
        } ?? true
        guard posts.isEmpty || degradedNote != nil
            || isPartialOnly || needsInitialRefresh || stale
        else { return }
        didInitialLoad = true
        needsInitialRefresh = false
        UnifiedDiagLog.log("load",
            "calibrate key=\(snapshotKey ?? "-") \(diagSummary)")
        Task { await refresh() }
    }

    /// batch26（反馈3）：热评后台补齐后只进缓存/快照，
    /// 切回该 tab 时在首帧贴回已缓存热评（出现即带框，
    /// 不是上屏后撑高跳动）。
    func applyCachedHotComments() {
        var changed = false
        for i in posts.indices where posts[i].hotComment == nil {
            if let hot = UnifiedHotCommentCache.lookup(posts[i]).hot {
                posts[i].hotComment = hot
                changed = true
            }
        }
        if changed { saveSnapshot() }
    }

    // batch19（真机反馈10）：刷新串行化。真刷新跑在模型
    // 自有非结构化任务里，调用方（refreshable/.task）被
    // 系统取消不连带取消网络请求；连续刷新等同一任务
    // 完成，不再新刷取消旧刷报 CancellationError。
    private var refreshTask: Task<Void, Never>?

    func refresh(manual: Bool = false) async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        let task = Task { await performRefresh(manual: manual) }
        refreshTask = task
        await task.value
        if refreshTask == task { refreshTask = nil }
    }

    private func performRefresh(manual: Bool) async {
        guard !isRefreshing else { return }
        UnifiedDiagLog.log("load",
            "refresh start manual=\(manual) key=\(snapshotKey ?? "-") \(diagSummary)")
        isRefreshing = true
        if manual { isManualRefreshing = true }
        isLoading = posts.isEmpty
        defer {
            isLoading = false
            isRefreshing = false
            isManualRefreshing = false
        }
        generation += 1
        let gen = generation
        let page: FeedPage
        if let loadPartialPage {
            // batch25：partial 只在空列表首绘时增量上屏；
            // 已有内容（快照/切回）等整批原子替换，滚动中
            // 不逐批重排（残影复发防线）。
            let allowPartial = posts.isEmpty
            let (stream, continuation) =
                AsyncStream<[UnifiedPost]>.makeStream()
            let consumer = Task { @MainActor [weak self] in
                for await partial in stream {
                    guard let self, gen == self.generation,
                          allowPartial, !partial.isEmpty else { continue }
                    self.posts = Self.deduped(
                        partial + self.posts).sorted {
                            ($0.createdAt ?? .distantPast)
                                > ($1.createdAt ?? .distantPast)
                        }
                    self.isLoading = false
                    self.isPartialOnly = true
                }
            }
            page = await loadPartialPage(nil) { partial in
                continuation.yield(partial)
            }
            continuation.finish()
            await consumer.value
        } else {
            page = await loadPage(nil)
        }
        guard gen == generation else { return }
        // 取消页：保留已有内容与降级标注，静默结束。
        guard !page.isCancelled else { return }
        lastRefreshAt = Date()
        nextCursor = page.nextCursor
        loadMoreError = nil
        degradedNote = page.degradedNote
        // 失败页（空帖+降级标注）不清空已有内容。
        guard !(page.posts.isEmpty && page.degradedNote != nil
                && !posts.isEmpty) else { return }
        // batch25（反馈3）：热评先合并再一次上屏（原子提交）。
        let hydrated = await hydrateHotComments(
            Self.deduped(page.posts), generation: gen,
            // batch26：已有内容在屏（快照/切回）时多等热评
            // 再整批原子替换，不空白也不跳高；空屏首载
            // 短等，热评部分结果到时即上屏（见 hydrate）。
            deadlineMs: posts.isEmpty ? 800 : 1500)
        guard gen == generation else { return }
        posts = hydrated
        isPartialOnly = false
        saveSnapshot()
        UnifiedDiagLog.log("load",
            "refresh done key=\(snapshotKey ?? "-") \(diagSummary)")
        prefetchImages(for: hydrated)
    }

    /// batch25：倒数第6卡哨兵提前预取；新页热评合并后
    /// 才 append，append 后卡高不再变。游标不前进则停。
    func loadMore(emptyStreak: Int = 0) async {
        // batch27（反馈11 触底不加载）：刷新进行中触底哨兵
        // 触发被 guard 吞掉且不再重触发。改等刷新任务完成
        // 后自动续拉，不丢这次触底意图。
        if isRefreshing, let refreshTask {
            await refreshTask.value
        }
        guard let cursor = nextCursor, !isLoadingMore, !isRefreshing
        else { return }
        isLoadingMore = true
        showLoadMoreSpinner = false
        // 加载动画延迟 400ms：正常网速预取先到，用户不见转圈；
        // 刷太快/弱网超过阈值才显。
        let spinnerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, self.isLoadingMore
            else { return }
            self.showLoadMoreSpinner = true
        }
        defer {
            spinnerTask.cancel()
            isLoadingMore = false
            showLoadMoreSpinner = false
        }
        let gen = generation
        let page = await loadPage(cursor)
        guard gen == generation, !page.isCancelled else { return }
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
        let fresh = Self.deduped(page.posts).filter {
            !known.contains($0.feedIdentity)
        }
        let hydrated = await hydrateHotComments(
            fresh, generation: gen, deadlineMs: 1200)
        guard gen == generation else { return }
        posts += hydrated
        saveSnapshot()
        prefetchImages(for: hydrated)
        // batch27：整页全是已见帖（去重后为空）但游标已
        // 前进时哨兵不会重触发、触底卡死；自动续拉下一页
        // （游标不前进已在上方停分页，不会死循环）。
        // batch29：全重复续拉上限 3 页，防合成游标
        // （微博推荐重掷）下无限续拉。
        if hydrated.isEmpty, nextCursor != nil, emptyStreak < 3 {
            isLoadingMore = false
            showLoadMoreSpinner = false
            spinnerTask.cancel()
            await loadMore(emptyStreak: emptyStreak + 1)
        }
    }

    /// 下一屏图片预热（thumb 档低优先级，不抢可见图）。
    private func prefetchImages(for posts: [UnifiedPost]) {
        let urls = posts.prefix(18).flatMap { post in
            post.media.prefix(4).map(\.displayURL)
                + [post.author.avatarURL].compactMap { $0 }
        }
        UnifiedImagePipeline.shared.prefetch(urls: urls, tier: .thumb)
    }

    /// batch25（反馈3 热评同步）：上屏前合并热评。
    /// 缓存命中同帧贴回；未命中并发拉取但设 250ms 短超时——
    /// 超时本轮不补框（卡高定死），后台结果只进缓存与
    /// 快照，下次刷新/冷启与卡片同帧出现。候选限首屏
    /// 前 8 条、并发 2、平台轮转、熔断按平台隔离（batch24）。
    private func hydrateHotComments(
        _ input: [UnifiedPost], generation gen: Int,
        deadlineMs: Int
    ) async -> [UnifiedPost] {
        var posts = input
        let now = Date()
        var candidates: [UnifiedPost] = []
        for post in posts where candidates.count < 12 {
            guard post.hotComment == nil,
                  (post.counts.comments ?? 1) > 0,
                  !UnifiedHotCommentCache.lookup(post).hit,
                  (hotCooldownUntil[post.id.platform] ?? .distantPast) <= now
            else { continue }
            candidates.append(post)
        }
        guard !candidates.isEmpty else { return posts }
        // 平台轮转保证聚合每平台轮得到。
        var queues: [UnifiedPlatform: [UnifiedPost]] = [:]
        for post in candidates {
            queues[post.id.platform, default: []].append(post)
        }
        var targets: [UnifiedPost] = []
        while targets.count < candidates.count {
            var progressed = false
            for platform in [UnifiedPlatform.weibo, .tieba, .zhihu, .x] {
                guard var queue = queues[platform], !queue.isEmpty
                else { continue }
                targets.append(queue.removeFirst())
                queues[platform] = queue
                progressed = true
            }
            if !progressed { break }
        }
        // batch26（反馈3 热评未见）：旧实现 250ms 竞速且
        // 必须 8 条全完成才算数，一条慢全批作废，首刷
        // 几乎必无热评。评论数门槛本就是 >0（3 条也拉），
        // 问题在竞速全有全无。改：结果逐条进进度盒，
        // 到截止时已完成的部分先随卡片原子上屏，未完成
        // 的继续后台进缓存/快照，切回首帧贴回不跳高。
        let progress = HotFetchProgress()
        let fetchTask = Task.detached(priority: .userInitiated) {
            await Self.fetchHotBatch(targets) { post, result in
                progress.record(post: post, result: result)
            }
        }
        let deadline = Date().addingTimeInterval(
            Double(deadlineMs) / 1000)
        while Date() < deadline,
              progress.snapshot().completed < targets.count {
            try? await Task.sleep(for: .milliseconds(40))
        }
        let outcome = progress.snapshot()
        if outcome.completed < targets.count {
            let key = snapshotKey
            Task.detached(priority: .utility) { [fetchTask] in
                let late = await fetchTask.value
                if let key {
                    UnifiedFeedSnapshotStore.mergeHotComments(
                        key: key, found: late.found)
                }
            }
        }
        for platform in outcome.throttled {
            hotCooldownUntil[platform] =
                Date().addingTimeInterval(300)
        }
        guard gen == generation else { return posts }
        for i in posts.indices where posts[i].hotComment == nil {
            if let hot = outcome.found[posts[i].feedIdentity] {
                posts[i].hotComment = hot
            }
        }
        return posts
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

    enum HotResult: Sendable {
        case found(UnifiedHotComment), none, failed, throttled
    }

    /// 并发 2 拉一批热评，结果写共享缓存；限流平台回传
    /// 由模型记熔断（detached 任务不碰主线程状态）。
    private nonisolated static func fetchHotBatch(
        _ targets: [UnifiedPost],
        onResult: (@Sendable (UnifiedPost, HotResult) -> Void)? = nil
    ) async -> (found: [String: UnifiedHotComment],
                 throttled: Set<UnifiedPlatform>) {
        await withTaskGroup(of: (UnifiedPost, HotResult).self) { group in
            var iterator = targets.makeIterator()
            func enqueueNext() {
                guard let post = iterator.next() else { return }
                group.addTask { (post, await Self.fetchHotComment(post)) }
            }
            for _ in 0..<min(3, targets.count) { enqueueNext() }
            var found: [String: UnifiedHotComment] = [:]
            var throttled: Set<UnifiedPlatform> = []
            for await (post, result) in group {
                enqueueNext()
                onResult?(post, result)
                switch result {
                case .found(let hot):
                    UnifiedHotCommentCache.store(hot, for: post)
                    found[post.feedIdentity] = hot
                case .none:
                    UnifiedHotCommentCache.store(nil, for: post)
                case .failed:
                    // 失败只短缓存 60 秒，下轮刷新可重试，
                    // 不把一次失败钉死成永远无热评。
                    UnifiedHotCommentCache.store(nil, for: post, ttl: 60)
                case .throttled:
                    throttled.insert(post.id.platform)
                    UnifiedHotCommentCache.store(nil, for: post, ttl: 60)
                }
            }
            return (found, throttled)
        }
    }

    private nonisolated static func fetchHotComment(_ post: UnifiedPost) async -> HotResult {
        let provider = UnifiedProviderRegistry.provider(for: post.id.platform)
        // batch24：热排接口失败/空结果时回退默认序再选一条
        // （微博 hot 接口与详情默认序不是同一条路，详情有
        // 评论而卡片无热评即此）；限流/验证码不回退、不加压。
        for sort in [UnifiedCommentSort.hot, .default] {
            do {
                let page = try await provider.commentsPage(
                    postID: post.id, routeOwner: post.routeOwner,
                    authorID: post.author.id, cursor: nil, sort: sort)
                if let hot = UnifiedHotComment.pick(
                    from: page.comments, platform: post.id.platform) {
                    return .found(hot)
                }
                if sort == .default { return .none }
            } catch {
                let text = error.localizedDescription
                if text.contains("验证") || text.contains("频繁")
                    || text.contains("限流") || text.contains("429")
                    || text.contains("418") || text.contains("432") {
                    return .throttled
                }
                if sort == .default { return .failed }
            }
        }
        return .none
    }

}

/// batch26：热评逐条完成进度盒（线程安全），hydrate
/// 到截止时取已完成部分上屏，不再全有全无。
final class HotFetchProgress: @unchecked Sendable {
    private struct State {
        var found: [String: UnifiedHotComment] = [:]
        var throttled: Set<UnifiedPlatform> = []
        var completed = 0
    }
    private let state = Mutex(State())

    func record(post: UnifiedPost, result: UnifiedFeedModel.HotResult) {
        state.withLock { s in
            s.completed += 1
            switch result {
            case .found(let hot): s.found[post.feedIdentity] = hot
            case .throttled: s.throttled.insert(post.id.platform)
            case .none, .failed: break
            }
        }
    }

    func snapshot() -> (found: [String: UnifiedHotComment],
                        throttled: Set<UnifiedPlatform>,
                        completed: Int) {
        state.withLock { ($0.found, $0.throttled, $0.completed) }
    }
}

/// batch25（反馈4 详情秒开）：详情预取缓存。卡片曝光停留/
/// 按压时后台预拉详情+首屏评论（并发上限 2、120 秒有效），
/// 点进详情先用缓存同帧上屏、再静默校准，不等网络转圈。
enum UnifiedDetailPrefetchCache {
    struct Entry: Sendable {
        var post: UnifiedPost
        var comments: [UnifiedComment]
        var nextCursor: String?
        var savedAt: Date
    }

    private static let entries = Mutex<[String: Entry]>([:])
    private static let inFlight = Mutex<Set<String>>([])

    private static func key(_ post: UnifiedPost) -> String {
        post.feedIdentity
    }

    static func lookup(_ post: UnifiedPost) -> Entry? {
        entries.withLock { dict in
            guard let entry = dict[key(post)],
                  Date().timeIntervalSince(entry.savedAt) < 120
            else { return nil }
            return entry
        }
    }

    static func prefetch(_ post: UnifiedPost) {
        let key = key(post)
        let shouldStart = inFlight.withLock { set -> Bool in
            guard set.count < 2, !set.contains(key),
                  lookup(post) == nil else { return false }
            set.insert(key)
            return true
        }
        guard shouldStart else { return }
        Task.detached(priority: .utility) {
            defer { _ = inFlight.withLock { $0.remove(key) } }
            let provider = UnifiedProviderRegistry
                .provider(for: post.id.platform)
            async let detail = try? await provider.detail(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id)
            async let comments = try? await provider.commentsPage(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id, cursor: nil, sort: .default)
            let (freshPost, page) = await (detail, comments)
            guard freshPost != nil || page != nil else { return }
            entries.withLock { dict in
                if dict.count > 30 {
                    let cutoff = Date().addingTimeInterval(-120)
                    dict = dict.filter { $0.value.savedAt > cutoff }
                }
                dict[key] = Entry(
                    post: freshPost ?? post,
                    comments: page?.comments ?? [],
                    nextCursor: page?.nextCursor,
                    savedAt: Date())
            }
            // 详情大图一并预热 full 档，点开即原图。
            let urls = (freshPost ?? post).media
                .filter { $0.kind != .video }.prefix(4).map(\.url)
            UnifiedImagePipeline.shared.prefetch(
                urls: Array(urls), tier: .full)
        }
    }
}

struct UnifiedFeedView: View {
    // batch18（反馈20）：let 传参，不再 @State 锁旧模型。
    let model: UnifiedFeedModel
    /// batch25（反馈8）：双击刷新请求令牌，变化即滚回顶部
    /// + 手动刷新（带动画）。0 为无请求。
    var refreshRequest: Int = 0
    /// batch26（反馈4/5）：双模式横向容器两页都在层级里，
    /// 非当前模式不首载，避免切平台两页同时拉取抢主线程/
    /// 网络，点选像没反应。切到该模式才加载。
    var isActive: Bool = true
    /// batch26（反馈7）：嵌套 feed（进吧/话题/作者页）
    /// 不重复注册 navigationDestination，重复注册与根
    /// feed 冲突会让导航重复进入/返回错位；根 feed 注册
    /// 一份全栈共用。
    var registerDestinations: Bool = true
    /// batch57：页头（主页/话题大胆顶栏）放进滚动
    /// 容器随页面正常滑动滚走，不固定不收缩。
    var header: AnyView? = nil
    /// batch57：三层底页 feed 背景透传（.clear 让
    /// backdrop 透出）；nil 走默认 grouped 底。
    var backgroundOverride: Color? = nil
    /// batch59（反馈5）：嵌入外层纵向 ScrollView
    /// （话题页顶栏+胶囊在横滑容器外随纵滚、只有
    /// 帖子区横向分页）时只出内容列，不自带纵向
    /// ScrollView/下拉刷新/底栏探针——纵滚、下拉
    /// 刷新、底栏登记由外层容器承担，横滑与纵滚
    /// 正交不打架。卡片/路由/加载更多仍本层一份。
    var embeddedInOuterScroll: Bool = false
    /// batch63：五模块顶栏 .hard 强模糊带须挂实际
    /// 纵向滚动容器（内层显式 .soft 会覆盖外层
    /// .hard）。首页 feed 传 true；其余复用处
    /// （话题/作者/详情等）保持 .soft 不变。
    @State private var showInitialSpinner = false
    // batch28（反馈3）：删到顶自动刷新状态机——回顶触顶/
    // 点状态栏概率误刷新。只有主动下拉（refreshable）与
    // 双击（refreshRequest）才刷新。
    // batch20（反馈18 残影根因）：滚动偏移绝不能进 @State。
    // 此前 onScrollGeometryChange 每帧写 currentOffset，
    // 整列卡片每帧重绘 diff，快速滚动即重叠残影。
    // 偏移只存引用盒（不触发失效），仅到顶刷新判定读它。
    @State private var offsetBox = ScrollOffsetBox()
    /// 状态栏回顶/快速触顶后的抑制截止：期间 refreshable
    /// 被回弹误触发也不真刷。
    @State private var suppressPullUntil: Date = .distantPast
    /// batch41（反馈1）：路由状态驱动导航——整卡点按/
    /// 评论键/头像/@只改这里的状态，目的地在本层
    /// 注册一份。旧整卡 NavigationLink label 里嵌
    /// 头像链接与 @ 链接被整卡点按吞，不跳主页。
    @State private var postRoute: UnifiedPostRoute?
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?
    // batch19（真机反馈3）：底栏主滚动容器登记器。
    @State private var scrollRegistrar = ContentScrollViewRegistrar()

    @ViewBuilder
    var body: some View {
        if embeddedInOuterScroll {
            // batch59（反馈5）：内容列直出，外层纵滚
            // 容器承担滚动/刷新/底栏登记（见参数注释）。
            commonModifiers(feedContent)
                .background(backgroundOverride
                            ?? UnifiedSurface.feedBackground)
        } else {
            ScrollViewReader { proxy in
                commonModifiers(
                    ScrollView { feedContent }
                        .scrollEdgeEffectStyle(.soft, for: .top)
                        .scrollEdgeEffectStyle(.soft, for: .bottom)
                        .onScrollGeometryChange(
                            for: CGFloat.self
                        ) { geometry in
                            geometry.contentOffset.y
                                + geometry.contentInsets.top
                        } action: { _, offset in
                            let previousOffset = offsetBox.value
                            offsetBox.value = offset
                            // 正在滚的 feed 即当前 tab 主滚动
                            // 容器，底栏收缩/展开跟它走（反馈3）。
                            scrollRegistrar.activate()
                            // batch28（反馈3）：快速回顶落到顶部
                            // （状态栏点按/惯性触顶，单帧位移大）
                            // 后短暂抑制下拉刷新，防回弹概率误
                            // 触发。主动下拉是逐帧负偏移，不落
                            // 此判定。
                            if offset <= 8,
                               previousOffset - offset > 80 {
                                suppressPullUntil = Date()
                                    .addingTimeInterval(1.2)
                                UnifiedDiagLog.log("refresh",
                                    "suppress pull after fast-to-top prev=\(Int(previousOffset))")
                            }
                        }
                        // 手动下拉刷新带系统动画 + 模型手动标记。
                        .refreshable {
                            guard Date() >= suppressPullUntil
                            else {
                                UnifiedDiagLog.log("refresh",
                                    "pull suppressed")
                                return
                            }
                            UnifiedDiagLog.log("refresh",
                                "pull-to-refresh")
                            await model.refresh(manual: true)
                        }
                        .onChange(of: refreshRequest) {
                            _, request in
                            guard request > 0 else { return }
                            // 双击刷新：先滚回顶部，再手动
                            // 刷新显动画。
                            withAnimation(.smooth(duration: 0.35)) {
                                proxy.scrollTo("unified-feed-top",
                                               anchor: .top)
                            }
                            Task {
                                await model.refresh(manual: true)
                            }
                        })
                    .background(backgroundOverride
                                ?? UnifiedSurface.feedBackground)
            }
        }
    }

    /// 两模式共用修饰：出现/消失标记、首载、手动刷新
    /// 浮标、路由目的地、底栏恢复。滚动相关修饰只在
    /// 自带 ScrollView 模式挂（见 body）。
    private func commonModifiers<V: View>(
        _ view: V
    ) -> some View {
        view
            .onAppear {
                // batch49（反馈2）：feed 在屏标记，待移除
                // 的屏蔽帖在 pop 稳定后播消失动画。
                model.setFeedVisible(true)
                // batch25（反馈1）：feed 出现即登记主滚动
                // 容器，不等滚动回调，底栏收缩/展开从首帧
                // 跟对容器。嵌入模式探针不在层级、
                // registrar 无容器，activate 空转，外层
                // 容器自登记（batch59）。
                scrollRegistrar.activate()
                // batch26（反馈3）：切回首帧贴回已缓存热评。
                model.applyCachedHotComments()
                UnifiedDiagLog.log("feed",
                    "appear \(model.diagSummary)")
            }
            .onDisappear {
                model.setFeedVisible(false)
            }
            .task(id: "\(ObjectIdentifier(model))|\(isActive)") {
                guard isActive else { return }
                await model.loadInitialIfNeeded()
            }
            .task(id: model.isLoading && model.posts.isEmpty) {
                showInitialSpinner = false
                guard model.isLoading, model.posts.isEmpty
                else { return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                showInitialSpinner = true
            }
            // batch25（反馈8）：手动刷新动画（双击/到顶
            // 触发时顶部转圈胶囊，下拉刷新系统动画之外补齐）。
            .overlay(alignment: .top) {
                if model.isManualRefreshing {
                    ProgressView()
                        .padding(10)
                        .glassEffect(.regular, in: Circle())
                        .padding(.top, 8)
                        .transition(.move(edge: .top)
                            .combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.25),
                       value: model.isManualRefreshing)
            .modifier(UnifiedDetailDestinations(
                enabled: registerDestinations))
            // batch41（反馈1）：路由状态目的地（详情/作者/
            // @解析）每 feed 一份，嵌套 feed 本地注册。
            .navigationDestination(item: $postRoute) { route in
                UnifiedDetailView(post: route.post,
                                  initialAnchor: route.anchor)
            }
            .unifiedAuthorMentionDestinations(
                authorRoute: $authorRoute,
                mentionRoute: $mentionRoute)
            // batch33（反馈10）：信息流页底栏必须存在，
            // 出现即恢复（详情隐藏泄漏不带回）。
            .background(TabBarVisibilityRestorer())
            .environment(\.unifiedFeedUsesValueLinks,
                         registerDestinations)
    }

    /// 内容列（页头+降级标注+卡片+页脚）：自带滚动与
    /// 嵌入外层滚动两模式同一份，不另起列表实现。
    private var feedContent: some View {
            // batch22：卡片上下间距 14→10（参照图估算）。
            LazyVStack(spacing: 10) {
                Color.clear.frame(height: 0).id("unified-feed-top")
                if !embeddedInOuterScroll {
                    // 零高探针：位于纵向 feed 内容内，向上
                    // 找到本 feed 的 UIScrollView 并登记。
                    // 嵌入模式最近祖先是横向分页容器，
                    // 登记它会让底栏跟横滑走，故不挂，
                    // 外层纵滚容器自挂探针（batch59）。
                    ContentScrollViewProbe(
                        registrar: scrollRegistrar)
                        .frame(height: 0)
                }
                if let header {
                    // 页头满宽：抵消列横边距 7。
                    header.padding(.horizontal, -7)
                }
                if let note = model.degradedNote {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if model.posts.isEmpty && !model.isLoading {
                    UnifiedEmptyState(title: "暂无内容", message: model.degradedNote)
                        .padding(.top, 60)
                }
                // batch25：首屏加载动画延迟 400ms 才显，
                // 快照/快网直接出内容不见转圈。
                if model.posts.isEmpty && model.isLoading
                    && showInitialSpinner {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
                ForEach(Array(model.posts.enumerated()),
                        id: \.element.feedIdentity) { index, post in
                    // batch41（反馈1）：整卡不再是
                    // NavigationLink（label 里嵌头像/@/
                    // 评论键链接被整卡点按吞）。整卡点按
                    // 只改路由状态，内层独立 Button/@
                    // 链接/图片点按优先于整卡手势；
                    // 目的地在本 feed 层注册，嵌套 feed
                    // 同样本地注册不靠根页（batch33
                    // 重复进入问题不回潮）。
                    UnifiedCard(
                        post: post,
                        onOpenAuthor: { authorRoute = $0 },
                        onMention: { mentionRoute = $0 },
                        onOpenComments: {
                            postRoute = UnifiedPostRoute(
                                post: post.stablePushCopy(),
                                anchor: .comments)
                        })
                    .equatable()
                    .contentShape(RoundedRectangle(cornerRadius: 20))
                    .onTapGesture {
                        postRoute = UnifiedPostRoute(
                            post: post.stablePushCopy())
                    }
                    .accessibilityAction(named: "打开帖子") {
                        postRoute = UnifiedPostRoute(
                            post: post.stablePushCopy())
                    }
                    // batch49（反馈2）：屏蔽消失动画——
                    // 淡出+收缩+上移组合 transition，
                    // 下方卡随 withAnimation 上移补位。
                    .transition(.opacity
                        .combined(with: .scale(scale: 0.96))
                        .combined(with: .move(edge: .top)))
                    // batch20（反馈18）：卡高变化（热评落表等）
                    // 不带隐式动画，杜绝滚动中卡片滑动重叠；
                    // batch49 屏蔽移除动画期间放行事务。
                    .transaction {
                        if !model.isAnimatingFilterRemoval {
                            $0.animation = nil
                        }
                    }
                    .onAppear {
                        // batch25：倒数第6卡提前预取下一页，
                        // 正常刷一直刷不到底。
                        if index >= model.posts.count - 6 {
                            Task { await model.loadMore() }
                        }
                        // 下一屏图片预热 + 详情曝光预取
                        // （停留 800ms 才拉，快速滑过不发请求）。
                        prefetchAhead(from: index)
                        scheduleDetailPrefetch(post)
                    }
                    // batch26（重大：信息流无法滑动）：去掉每卡
                    // DragGesture(minimumDistance: 0) simultaneous
                    // 手势——它与 ScrollView 纵滚手势冲突，整列
                    // 卡片把滚动吞掉。详情预取只走曝光停留
                    // 800ms（scheduleDetailPrefetch），不靠按压。
                }
                loadMoreFooter
            }
            // batch22：卡片左右边距 14→7（参照图估算）；
            // 降级标注/空态/页脚同列对齐卡片边缘。
            .padding(.horizontal, 7)
            .padding(.top, 2)
            .padding(.bottom, 10)
            // batch34（反馈3）：内容列锁满宽，嵌套 feed
            // 安全区/导航栏变化不改列宽，进帖回退不
            // 比例错乱。
            .frame(maxWidth: .infinity, alignment: .leading)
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
            // batch27（反馈11）：页脚已可见即触底，加载
            // 动画立即显示（预取在页脚露出前完成则不见）；
            // 固定高占位不回弹。
            ProgressView()
                .frame(maxWidth: .infinity)
                .frame(height: 36)
        } else if model.hasMore {
            // 触底哨兵：页脚露出即续拉（倒数第6卡预取的
            // 兜底，预取被吞/整页去重时靠这里续上）。
            Color.clear.frame(height: 36)
                .onAppear { Task { await model.loadMore() } }
        }
    }

    private func prefetchAhead(from index: Int) {
        let ahead = model.posts.dropFirst(index + 1).prefix(6)
        let urls = ahead.flatMap { post in
            post.media.prefix(4).map(\.displayURL)
        }
        UnifiedImagePipeline.shared.prefetch(
            urls: Array(urls), tier: .thumb)
    }

    private func scheduleDetailPrefetch(_ post: UnifiedPost) {
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            UnifiedDetailPrefetchCache.prefetch(post)
            // batch33（反馈7）：话题统计曝光预取缓存，
            // 进详情同帧显示。
            UnifiedTopicStatsCache.prefetch(post)
        }
    }

}

/// 滚动偏移引用盒：写入不触发 SwiftUI 失效（反馈18）。
@MainActor
final class ScrollOffsetBox {
    var value: CGFloat = 0
}

// MARK: - batch19（真机反馈3）底栏主滚动容器登记

/// 首页/搜索横向 paging ScrollView 包两页纵向 feed，系统
/// 启发式把横向容器认作 tab 主滚动视图，纵滚不驱动
/// tabBarMinimizeBehavior：底栏不收缩、偶尔突然收缩、
/// 展开要触顶。原生解法：UIViewController
/// setContentScrollView(_:for:)（iOS 15+ 系统 API）把正在
/// 滚的纵向 feed 明确登记为 .bottom 主滚动容器，
/// 收缩/展开仍全由系统 minimize 驱动，不自绘模拟。
/// batch63：同登记 .top——batch62 原生顶栏只登记
/// .bottom，系统把横向 paging 容器认作顶栏滚动源，
/// 纵滚不驱动大标题收缩与顶边 scrollEdgeEffect
/// 模糊（透字根因）。登记 .top 后导航栏大标题
/// 收缩 + .hard 强模糊带跟纵向 feed 走。
@MainActor
final class ContentScrollViewRegistrar {
    weak var scrollView: UIScrollView?
    weak var viewController: UIViewController?

    private weak var activatedScrollView: UIScrollView?

    func activate() {
        guard let scrollView, let viewController else { return }
        // batch20：滚动每帧回调，只在容器变化时登记，
        // 不逐帧走 VC 父链。
        if activatedScrollView === scrollView,
           viewController.contentScrollView(for: .bottom) === scrollView,
           viewController.contentScrollView(for: .top) === scrollView {
            return
        }
        activatedScrollView = scrollView
        // 沿父链逐级登记：tab 根 VC / NavigationStack 宿主
        // 谁被系统咨询都指向当前纵向 feed。
        // .bottom 驱动底栏收缩，.top 驱动导航栏大标题
        // 收缩与顶边滚动边缘模糊（batch63）。
        var current: UIViewController? = viewController
        while let vc = current {
            if vc.contentScrollView(for: .bottom) !== scrollView {
                vc.setContentScrollView(scrollView, for: .bottom)
            }
            if vc.contentScrollView(for: .top) !== scrollView {
                vc.setContentScrollView(scrollView, for: .top)
            }
            current = vc.parent
        }
    }
}

/// 零高探针视图：挂在 feed 内容里，superview 链即本
/// feed 的 UIScrollView；responder 链取宿主 VC。
struct ContentScrollViewProbe: UIViewRepresentable {
    let registrar: ContentScrollViewRegistrar

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.registrar = registrar
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.registrar = registrar
        view.capture()
    }

    final class ProbeView: UIView {
        weak var registrar: ContentScrollViewRegistrar?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            capture()
        }

        func capture() {
            guard window != nil, let registrar else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) {
                ancestor = view.superview
            }
            if let scrollView = ancestor as? UIScrollView {
                registrar.scrollView = scrollView
            }
            var responder: UIResponder? = self
            while let current = responder,
                  !(current is UIViewController) {
                responder = current.next
            }
            if let vc = responder as? UIViewController {
                registrar.viewController = vc
            }
            registrar.activate()
        }
    }
}


/// batch26（反馈7）：详情导航目的地只在根 feed 注册一份。
struct UnifiedDetailDestinations: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content
                .navigationDestination(
                    for: UnifiedPostRoute.self) { route in
                    UnifiedDetailView(
                        post: route.post, initialAnchor: route.anchor)
                }
                .navigationDestination(for: UnifiedPost.self) { post in
                    UnifiedDetailView(post: post)
                }
        } else {
            content
        }
    }
}
