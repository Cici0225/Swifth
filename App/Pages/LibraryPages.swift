import SwiftUI
import ZhihuModule
import UserNotifications

// batch42：我的页三入口真接入 + 阶段5通知。
// 浏览记录全平台（本地整帖快照）、我的关注
// （本地关注 + 四平台账号关注列表）、我的收藏
// （默认收藏/新建收藏夹/全文/左滑删除换夹）、
// 通知定时推送（本地通知开关+时间）。

// MARK: - 浏览记录（全平台）

struct UnifiedHistoryPage: View {
    /// batch59（反馈10）：浏览记录只存本机——本机
    /// 全平台记录（viewedAt）+ 知乎本机记录
    /// （readAt）按阅读时间合并排序，同帖去重（保留
    /// 全平台整帖快照，时间取最新）。不再拉取合并
    /// 知乎账号浏览记录。
    private struct TimelineItem: Identifiable {
        var post: UnifiedPost
        var viewedAt: Date
        var unifiedRecord: UnifiedHistoryRecord?
        var zhihuLocalID: String?
        var id: String { post.id.key }
    }

    @State private var store = UnifiedLocalStore.shared
    @State private var selectedPost: UnifiedPost?
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?
    @State private var confirmClear = false
    @State private var zhihuLocal: [ZhihuLocalHistoryEntry] = []
    @State private var loaded = false
    private let zhihu = ZhihuProvider()

    private var timeline: [TimelineItem] {
        var byKey: [String: TimelineItem] = [:]
        func merge(_ item: TimelineItem) {
            if var existing = byKey[item.id] {
                existing.viewedAt = max(
                    existing.viewedAt, item.viewedAt)
                if existing.unifiedRecord == nil {
                    existing.post = item.post
                    existing.unifiedRecord = item.unifiedRecord
                }
                if existing.zhihuLocalID == nil {
                    existing.zhihuLocalID = item.zhihuLocalID
                }
                byKey[item.id] = existing
            } else {
                byKey[item.id] = item
            }
        }
        for record in store.history {
            merge(TimelineItem(
                post: record.post, viewedAt: record.viewedAt,
                unifiedRecord: record))
        }
        for entry in zhihuLocal {
            merge(TimelineItem(
                post: ZhihuProvider.unifiedPost(localEntry: entry),
                viewedAt: entry.readAt,
                zhihuLocalID: entry.id))
        }
        return byKey.values.sorted { $0.viewedAt > $1.viewedAt }
    }

    var body: some View {
        Group {
            if loaded, timeline.isEmpty {
                UnifiedEmptyState(
                    title: "暂无浏览记录",
                    systemImage: "clock.arrow.circlepath",
                    message: "微博、贴吧、知乎、X、RSS 读过的内容都会按阅读时间记在这里。")
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
                    .background(UnifiedSurface.feedBackground)
            } else {
                List {
                    ForEach(timeline) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(item.post.id.platform.rawValue)
                                Text(item.viewedAt == .distantPast
                                     ? "阅读时间未知"
                                     : item.viewedAt.formatted(
                                        .relative(
                                            presentation: .named))
                                       + "阅读")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            UnifiedCard(
                                post: item.post,
                                onOpenAuthor: {
                                    authorRoute = $0
                                },
                                onMention: {
                                    mentionRoute = $0
                                },
                                onOpenComments: {
                                    selectedPost = item.post
                                })
                            .equatable()
                        }
                        .contentShape(
                            RoundedRectangle(cornerRadius: 20))
                        .onTapGesture {
                            selectedPost = item.post
                        }
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 7, bottom: 5,
                            trailing: 7))
                        .listRowBackground(
                            UnifiedSurface.feedBackground)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                delete(item)
                            }
                        }
                    }
                    Section {
                    } footer: {
                        Text("浏览记录只存本机，已按阅读时间合并全平台与知乎本机记录；同帖只显一条。")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(UnifiedSurface.feedBackground)
                .refreshable { await load() }
            }
        }
        .navigationTitle("浏览记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .toolbar {
            if !timeline.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { confirmClear = true }
                }
            }
        }
        .confirmationDialog(
            "清空本机浏览记录？",
            isPresented: $confirmClear,
            titleVisibility: .visible) {
            Button("清空本机记录", role: .destructive) {
                store.clearHistory()
                Task {
                    await zhihu.clearLocalHistory()
                    zhihuLocal = []
                }
            }
        }
        .navigationDestination(item: $selectedPost) { post in
            if post.id.platform == .rss {
                RSSArticlePage(articleID: post.id.rawID)
            } else {
                UnifiedDetailView(post: post)
            }
        }
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
        .task { await load() }
    }

    private func load() async {
        zhihuLocal = await zhihu.localHistory()
        loaded = true
    }

    private func delete(_ item: TimelineItem) {
        if let record = item.unifiedRecord {
            store.deleteHistory(record)
        }
        if let localID = item.zhihuLocalID {
            zhihuLocal.removeAll { $0.id == localID }
            Task { await zhihu.removeLocalHistory(id: localID) }
        }
    }
}

// MARK: - 我的关注（本地 + 四平台账号）

struct UnifiedMyFollowsPage: View {
    private struct PlatformState {
        var authors: [UnifiedAuthor] = []
        var nextCursor: String?
        var loading = true
        var loadingMore = false
        var note: String?
        var accountAuthor: UnifiedAuthor?
    }

    @State private var states: [UnifiedPlatform: PlatformState] =
        Dictionary(uniqueKeysWithValues:
            UnifiedPlatform.socialCases.map { ($0, PlatformState()) })

    private var localFollows: [UnifiedLocalFollows.Record] {
        UnifiedLocalFollows.all()
    }

    var body: some View {
        List {
            if !localFollows.isEmpty {
                Section("本地关注") {
                    ForEach(localFollows, id: \.author.id) { record in
                        // batch59 补充11：关注列表行同款
                        // 关注+屏蔽（regular 档）。
                        HStack(spacing: 8) {
                            NavigationLink {
                                UnifiedAuthorPage(
                                    platform: record.platform,
                                    author: record.author)
                            } label: {
                                UnifiedListRow(
                                    author: record.author,
                                    title: record.author.name,
                                    subtitle: "\(record.platform.rawValue) · 本地"
                                        + (record.author.handle.map {
                                            " · \($0)" } ?? ""))
                            }
                            .layoutPriority(0)
                            UnifiedAuthorFollowBlockButtons(
                                platform: record.platform,
                                author: record.author,
                                initialFollowing: true)
                                .layoutPriority(1)
                        }
                    }
                }
            }
            ForEach(UnifiedPlatform.socialCases, id: \.self) { platform in
                platformSection(platform)
            }
        }
        .navigationTitle("我的关注")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .task { await loadAll() }
        .refreshable { await loadAll() }
    }

    @ViewBuilder
    private func platformSection(
        _ platform: UnifiedPlatform
    ) -> some View {
        let state = states[platform] ?? PlatformState()
        Section("\(platform.rawValue)关注") {
            if state.loading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("加载中…").foregroundStyle(.secondary)
                }
            } else if let note = state.note {
                Text(note).font(.footnote)
                    .foregroundStyle(.secondary)
            } else if state.authors.isEmpty {
                Text("暂无关注").foregroundStyle(.secondary)
            }
            ForEach(state.authors, id: \.id) { author in
                // batch59 补充11：账号关注行同款关注+
                // 屏蔽；同步开时已关注为真值，同步关
                // 以本地关注为准（同主页口径）。
                HStack(spacing: 8) {
                    NavigationLink {
                        UnifiedAuthorPage(platform: platform,
                                          author: author)
                    } label: {
                        UnifiedListRow(
                            author: author, title: author.name,
                            subtitle: author.handle ?? author.badgeText)
                    }
                    .layoutPriority(0)
                    UnifiedAuthorFollowBlockButtons(
                        platform: platform, author: author,
                        initialFollowing: true)
                        .layoutPriority(1)
                }
            }
            if state.nextCursor != nil {
                Button(state.loadingMore ? "加载中…" : "加载更多") {
                    Task { await loadMore(platform) }
                }
                .disabled(state.loadingMore)
            }
        }
    }

    private func loadAll() async {
        await withTaskGroup(of: Void.self) { group in
            for platform in UnifiedPlatform.socialCases {
                group.addTask { await load(platform) }
            }
        }
    }

    private func load(_ platform: UnifiedPlatform) async {
        states[platform]?.loading = true
        let provider = UnifiedProviderRegistry.provider(for: platform)
        let account = await provider.account()
        guard account.isLoggedIn, let author = account.author else {
            states[platform]?.loading = false
            states[platform]?.authors = []
            states[platform]?.nextCursor = nil
            states[platform]?.note =
                "未登录\(platform.rawValue)，登录后显示账号关注"
            return
        }
        states[platform]?.accountAuthor = author
        do {
            let page = try await provider.contacts(
                author: author, routeOwner: "",
                kind: .following, cursor: nil)
            states[platform]?.authors = page.authors
            states[platform]?.nextCursor = page.nextCursor
            states[platform]?.note = nil
        } catch {
            states[platform]?.authors = []
            states[platform]?.nextCursor = nil
            states[platform]?.note = UnifiedErrorMessage.text(
                for: error, platform: platform)
        }
        states[platform]?.loading = false
    }

    private func loadMore(_ platform: UnifiedPlatform) async {
        guard let cursor = states[platform]?.nextCursor,
              let author = states[platform]?.accountAuthor,
              states[platform]?.loadingMore != true else { return }
        states[platform]?.loadingMore = true
        defer { states[platform]?.loadingMore = false }
        do {
            let provider = UnifiedProviderRegistry
                .provider(for: platform)
            let page = try await provider.contacts(
                author: author, routeOwner: "",
                kind: .following, cursor: cursor)
            let known = Set(
                (states[platform]?.authors ?? []).map(\.id))
            states[platform]?.authors += page.authors.filter {
                !known.contains($0.id)
            }
            states[platform]?.nextCursor = page.nextCursor
        } catch {
            states[platform]?.note = UnifiedErrorMessage.text(
                for: error, platform: platform)
        }
    }
}

// MARK: - 我的收藏（收藏夹）

struct UnifiedFavoritesPage: View {
    /// batch59（反馈7）：收藏夹规则——每平台一个平台
    /// 文件夹（微博/贴吧/知乎/X 顺序），最下面本地
    /// 收藏夹（默认+自建）。收藏同步开：可查看平台
    /// 收藏，收藏动作只能进对应平台夹；同步关：平台
    /// 夹不可进/不显示内容，收藏只能进本地夹（可选
    /// 夹）。打开同步后本地收藏不自动同步上传。
    @State private var store = UnifiedLocalStore.shared
    @State private var showingNewFolder = false
    @State private var newFolderName = ""
    @AppStorage(UnifiedSyncSettings.collectKey)
    private var syncCollect = false

    var body: some View {
        List {
            Section {
                ForEach(UnifiedPlatform.socialCases, id: \.self) {
                    platform in
                    if syncCollect {
                        NavigationLink {
                            UnifiedPlatformFavoritesPage(
                                platform: platform)
                        } label: {
                            UnifiedListRow(
                                title: "\(platform.rawValue)收藏",
                                subtitle: "账号收藏夹内容",
                                badge: "平台")
                        }
                    } else {
                        UnifiedListRow(
                            title: "\(platform.rawValue)收藏",
                            subtitle: "收藏同步未开启，开启后可查看平台收藏",
                            badge: "平台")
                        .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("平台收藏夹")
            } footer: {
                Text(syncCollect
                     ? "收藏同步已开启：收藏进入对应平台收藏夹，平台夹内删除会取消账号收藏；本地收藏不会自动同步上传。"
                     : "收藏同步未开启：平台收藏夹不可查看，收藏只进入下方本地收藏夹。")
            }
            Section {
                ForEach(store.favoriteFolders) { folder in
                    NavigationLink {
                        UnifiedFavoriteFolderPage(folder: folder)
                    } label: {
                        UnifiedListRow(
                            title: folder.name,
                            subtitle: "\(store.favorites(in: folder.id).count) 条内容",
                            badge: folder.id
                                == UnifiedFavoriteFolder.defaultID
                                ? "默认" : nil)
                    }
                }
            } header: {
                Text("本地收藏夹")
            } footer: {
                Text("本地收藏存整帖全文，含 RSS 星标文章；同步关闭时收藏可选进入任意本地收藏夹。")
            }
        }
        .navigationTitle("我的收藏")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newFolderName = ""
                    showingNewFolder = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .accessibilityLabel("新建收藏夹")
            }
        }
        .alert("新建收藏夹", isPresented: $showingNewFolder) {
            TextField("收藏夹名称", text: $newFolderName)
            Button("取消", role: .cancel) {}
            Button("新建") {
                store.createFavoriteFolder(name: newFolderName)
            }
        }
        .task { syncRSSStarred() }
        .refreshable { syncRSSStarred() }
    }

    /// RSS 星标文章同步进默认收藏（RSS 无平台归本地，
    /// 详情收藏已同步，此处兜底旧星标）。
    private func syncRSSStarred() {
        for article in RSSStore.shared.articles
        where article.isStarred {
            let post = article.unifiedPost
            if !store.isFavorited(post) {
                store.setFavorite(post, favorited: true)
            }
        }
    }
}

/// batch59（反馈7）：平台收藏夹内容页（同步开才可进）。
/// 列表走各平台收藏真接口，失败如实标注不编造；
/// 左滑删除取消账号收藏（双向同步），成功才移除，
/// 失败保留并提示。分页去重、无新增即停防重复页。
struct UnifiedPlatformFavoritesPage: View {
    let platform: UnifiedPlatform
    @State private var posts: [UnifiedPost] = []
    @State private var cursor: String?
    @State private var loading = true
    @State private var loadingMore = false
    @State private var errorNote: String?
    @State private var degradedNote: String?
    @State private var selectedPost: UnifiedPost?
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?
    @State private var message: String?

    var body: some View {
        Group {
            if loading, posts.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载\(platform.rawValue)收藏…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UnifiedSurface.feedBackground)
            } else if posts.isEmpty {
                UnifiedEmptyState(
                    title: errorNote == nil
                        ? "暂无\(platform.rawValue)收藏"
                        : "\(platform.rawValue)收藏加载失败",
                    systemImage: "star.slash",
                    message: errorNote
                        ?? "在信息流或详情点收藏，同步开启时内容会进入这里。")
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
                    .background(UnifiedSurface.feedBackground)
            } else {
                List {
                    if let degradedNote {
                        Text(degradedNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(
                                UnifiedSurface.feedBackground)
                            .listRowSeparator(.hidden)
                    }
                    if let errorNote {
                        Text(errorNote)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .listRowBackground(
                                UnifiedSurface.feedBackground)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(posts, id: \.id.key) { post in
                        UnifiedCard(
                            post: post,
                            onOpenAuthor: { authorRoute = $0 },
                            onMention: { mentionRoute = $0 },
                            onOpenComments: {
                                selectedPost = post
                            },
                            bodyLineLimit: nil)
                        .equatable()
                        .contentShape(
                            RoundedRectangle(cornerRadius: 20))
                        .onTapGesture { selectedPost = post }
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 7, bottom: 5,
                            trailing: 7))
                        .listRowBackground(
                            UnifiedSurface.feedBackground)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing) {
                            Button("取消收藏", role: .destructive) {
                                Task { await remove(post) }
                            }
                        }
                    }
                    if cursor != nil {
                        Button(loadingMore ? "加载中…" : "加载更多") {
                            Task { await load(reset: false) }
                        }
                        .disabled(loadingMore)
                        .listRowBackground(
                            UnifiedSurface.feedBackground)
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(UnifiedSurface.feedBackground)
                .refreshable { await load(reset: true) }
            }
        }
        .navigationTitle("\(platform.rawValue)收藏")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .navigationDestination(item: $selectedPost) { post in
            UnifiedDetailView(post: post)
        }
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
        .unifiedToastMessage($message)
        .task { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        if reset { loading = true } else { loadingMore = true }
        defer {
            loading = false
            loadingMore = false
        }
        let provider = UnifiedProviderRegistry.provider(for: platform)
        guard (await provider.account()).isLoggedIn else {
            errorNote = "未登录\(platform.rawValue)，登录后可查看平台收藏"
            if reset { posts = [] }
            cursor = nil
            return
        }
        do {
            let page = try await provider.platformFavoritesPage(
                cursor: reset ? nil : cursor)
            degradedNote = page.degradedNote
            if reset {
                posts = page.posts
                cursor = page.nextCursor
            } else {
                let known = Set(posts.map {
                    UnifiedLocalFollowingFeed.dedupKey($0)
                })
                let fresh = page.posts.filter {
                    !known.contains(
                        UnifiedLocalFollowingFeed.dedupKey($0))
                }
                posts += fresh
                // 本页无新增即停，防服务端重复页死循环。
                cursor = fresh.isEmpty ? nil : page.nextCursor
            }
            errorNote = nil
        } catch {
            if UnifiedErrorMessage.isCancellation(error) { return }
            errorNote = "\(platform.rawValue)收藏加载失败："
                + UnifiedErrorMessage.text(
                    for: error, platform: platform)
            if reset { posts = [] }
            cursor = nil
        }
    }

    /// 平台夹内删除=取消账号收藏；成功才移除并清本地
    /// 收藏态/本地旧记录，失败保留如实提示。
    private func remove(_ post: UnifiedPost) async {
        let provider = UnifiedProviderRegistry.provider(for: platform)
        do {
            try await provider.setCollected(
                postID: post.id, routeOwner: post.routeOwner,
                collected: false)
            posts.removeAll { $0.id.key == post.id.key }
            UnifiedLocalFavorites.setCollected(
                post.id, collected: false)
            UnifiedLocalStore.shared.setFavorite(
                post, favorited: false)
        } catch {
            message = "取消\(platform.rawValue)收藏失败："
                + UnifiedErrorMessage.text(
                    for: error, platform: platform)
        }
    }
}

struct UnifiedFavoriteFolderPage: View {
    let folder: UnifiedFavoriteFolder
    @State private var store = UnifiedLocalStore.shared
    @State private var selectedRecord: UnifiedFavoriteRecord?
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?
    @State private var movingRecord: UnifiedFavoriteRecord?
    @State private var message: String?

    private var records: [UnifiedFavoriteRecord] {
        store.favorites(in: folder.id)
    }

    var body: some View {
        Group {
            if records.isEmpty {
                UnifiedEmptyState(
                    title: "暂无收藏", systemImage: "star",
                    message: "在信息流或详情点收藏，整帖全文会存到这里。")
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
                    .background(UnifiedSurface.feedBackground)
            } else {
                List {
                    ForEach(records) { record in
                        // 收藏信息展示全文：正文不截断。
                        UnifiedCard(
                            post: record.post,
                            onOpenAuthor: { authorRoute = $0 },
                            onMention: { mentionRoute = $0 },
                            onOpenComments: {
                                selectedRecord = record
                            },
                            bodyLineLimit: nil)
                        .equatable()
                        .contentShape(
                            RoundedRectangle(cornerRadius: 20))
                        .onTapGesture { selectedRecord = record }
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 7, bottom: 5,
                            trailing: 7))
                        .listRowBackground(
                            UnifiedSurface.feedBackground)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                Task { await delete(record) }
                            }
                            Button("换收藏夹") {
                                movingRecord = record
                            }
                            .tint(.orange)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(UnifiedSurface.feedBackground)
            }
        }
        .navigationTitle(folder.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .navigationDestination(item: $selectedRecord) { record in
            if record.post.id.platform == .rss {
                RSSArticlePage(articleID: record.post.id.rawID)
            } else {
                UnifiedDetailView(post: record.post)
            }
        }
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
        .confirmationDialog(
            "更换收藏夹",
            isPresented: Binding(
                get: { movingRecord != nil },
                set: { if !$0 { movingRecord = nil } })) {
            ForEach(store.favoriteFolders) { target in
                Button(target.name) {
                    if let movingRecord {
                        store.moveFavorite(movingRecord,
                                           to: target.id)
                    }
                    movingRecord = nil
                }
            }
            Button("取消", role: .cancel) { movingRecord = nil }
        }
        .unifiedToastMessage($message)
    }

    /// 左滑删除：删本地记录与收藏态；同步开时同时
    /// 取消账号收藏，失败如实提示（本地已删）。
    /// batch59（反馈7）：本地夹内删除只删本地记录。
    /// 取消账号收藏在对应平台收藏夹内操作（双向
    /// 同步）；同步开时本地收藏态键集代表平台收藏
    /// 回显，不在此清（避免平台仍收藏却显示未收藏）。
    private func delete(_ record: UnifiedFavoriteRecord) async {
        if record.post.id.platform == .rss {
            RSSStore.shared.setStarred(
                articleID: record.post.id.rawID, starred: false)
        }
        store.setFavorite(record.post, favorited: false)
        if !UnifiedSyncSettings.collectToAccount
            || record.post.id.platform == .rss {
            UnifiedLocalFavorites.setCollected(
                record.post.id, collected: false)
        }
    }
}

// batch60：通知推送重建迁至 NotificationPush.swift。
