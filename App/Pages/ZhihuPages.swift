import AVKit
import SwiftUI
import ZhihuModule

// 知乎统一页（批次3收编）：推荐/关注/发现/热榜/搜索走统一层，
// 不再宿主 MainTabView/FeedViews/ContentViews/CommentsView 原生页。
// 原生液态玻璃 glassEffect；无发布入口。

struct ZhihuSurfacePage: View {
    let surface: ZhihuFeedSurface
    var provider = ZhihuProvider()
    private var title: String {
        switch surface {
        case .home: return "知乎推荐"
        case .following: return "知乎关注"
        case .discover: return "发现精选"
        case .hot: return "知乎热榜"
        }
    }
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, surface] in
            (try? await provider.surfaceFeed(surface, cursor: nil))
                ?? FeedPage(degradedNote: surface == .following
                    ? "关注流需登录知乎" : "知乎加载失败")
        })
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ZhihuSearchResultsPage: View {
    let query: String
    var provider = ZhihuProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, query] in
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "知乎搜索失败")
        })
        .navigationTitle("知乎搜索")
        .navigationBarTitleDisplayMode(.inline)
    }
}


// MARK: - batch14 独有功能页（复用统一层：信息流走
// UnifiedFeedView、非信息流行走 UnifiedListRow、详情走
// UnifiedDetailView；本文件只做知乎字段映射与状态机）

/// 视频播放块：点按才解析 play_info（用户点击触发），
/// 解析失败如实报错并给知乎网页兜底，不假装播放。
struct ZhihuVideoBlockView: View {
    let videoRef: String?
    var coverURL: URL? = nil
    var provider = ZhihuProvider()
    @State private var player: AVPlayer?
    @State private var isResolving = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let player {
                VideoPlayer(player: player)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Button {
                    Task { await play() }
                } label: {
                    ZStack {
                        if let coverURL {
                            AsyncImage(url: coverURL) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Color.secondary.opacity(0.12)
                                }
                            }
                        } else {
                            Color.secondary.opacity(0.12)
                        }
                        if isResolving {
                            ProgressView()
                        } else {
                            Image(systemName: "play.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.white)
                                .shadow(radius: 4)
                        }
                    }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(isResolving || videoRef == nil)
                .accessibilityLabel("播放知乎视频")
            }
            if let errorMessage {
                HStack(spacing: 12) {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    if let webURL {
                        Link("在知乎打开", destination: webURL)
                            .font(.footnote)
                    }
                }
            }
        }
    }

    private var webURL: URL? {
        guard let videoRef else { return nil }
        let parts = videoRef.split(separator: "|").map(String.init)
        guard parts.count == 4, parts[0] == "zhihu" else { return nil }
        if parts[3] == "zvideo" {
            return URL(string: "https://www.zhihu.com/zvideo/\(parts[1])")
        }
        return URL(string: "https://www.zhihu.com/video/\(parts[1])")
    }

    private func play() async {
        guard let videoRef, !isResolving else { return }
        isResolving = true
        defer { isResolving = false }
        do {
            let url = try await provider.resolveVideoURL(ref: videoRef)
            let player = AVPlayer(url: url)
            self.player = player
            errorMessage = nil
            player.play()
        } catch {
            errorMessage = "视频播放失败：\(error.localizedDescription)"
        }
    }
}

/// 连续阅读已读集合（会话内，按问题隔离；旧
/// AnswerNavigator.shownIDs 的统一层等价物）。
@MainActor
final class ZhihuContinuousStore {
    static let shared = ZhihuContinuousStore()
    private var seenByQuestion: [String: Set<String>] = [:]
    func markSeen(questionID: String, postRawID: String) {
        seenByQuestion[questionID, default: []].insert(postRawID)
    }
    func seen(questionID: String) -> Set<String> {
        seenByQuestion[questionID] ?? []
    }
}

/// 知乎详情独有区：视频（独立 zvideo）、关注问题、
/// 连续阅读下一个回答、屏蔽作者。挂在 UnifiedDetailView
/// 正文后（见 UnifiedDetailScaffold），非知乎帖不渲染。
struct ZhihuDetailExtrasView: View {
    let post: UnifiedPost
    var provider = ZhihuProvider()
    @State private var isFollowingQuestion: Bool?
    @State private var followError: String?
    @State private var isTogglingFollow = false
    @State private var nextPost: UnifiedPost?
    @State private var isLoadingNext = false
    @State private var nextError: String?
    @State private var reachedEnd = false
    @State private var blockMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let videoRef = post.videoRef {
                ZhihuVideoBlockView(
                    videoRef: videoRef,
                    coverURL: post.media.first?.url)
            }
            if let questionID = post.questionID, !questionID.isEmpty {
                HStack(spacing: 12) {
                    Button {
                        Task { await toggleFollow(questionID: questionID) }
                    } label: {
                        Label(
                            isFollowingQuestion == true ? "已关注问题" : "关注问题",
                            systemImage: isFollowingQuestion == true
                                ? "checkmark.circle.fill" : "plus.circle")
                    }
                    .buttonStyle(.glass)
                    .disabled(isTogglingFollow)
                    if post.id.rawID.hasPrefix("answer:") {
                        Button {
                            Task { await loadNext(questionID: questionID) }
                        } label: {
                            Label("下一个回答", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.glass)
                        .disabled(isLoadingNext)
                    }
                    if isLoadingNext || isTogglingFollow {
                        ProgressView()
                    }
                }
                .task {
                    ZhihuContinuousStore.shared.markSeen(
                        questionID: questionID, postRawID: post.id.rawID)
                    if isFollowingQuestion == nil {
                        isFollowingQuestion = post.viewerState.isFollowingQuestion
                    }
                    if isFollowingQuestion == nil {
                        // 状态未知先查真值；查不到保持 nil，
                        // 点按时再查，绝不盲目 toggle。
                        isFollowingQuestion = try? await provider
                            .questionFollowState(questionID: questionID)
                    }
                }
            }
            if !post.author.id.isEmpty, post.author.id != "0" {
                Button(role: .destructive) {
                    Task { await blockAuthor() }
                } label: {
                    Label("在 Swifth 中屏蔽该作者", systemImage: "person.slash")
                        .font(.footnote)
                }
            }
            if let followError {
                Text(followError).font(.footnote).foregroundStyle(.red)
            }
            if let nextError {
                Text(nextError).font(.footnote).foregroundStyle(.red)
            }
            if reachedEnd {
                Text("已经是最后一个回答了")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let blockMessage {
                Text(blockMessage).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationDestination(item: $nextPost) { next in
            UnifiedDetailView(post: next)
        }
    }

    private func toggleFollow(questionID: String) async {
        guard !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            let current: Bool
            if let known = isFollowingQuestion {
                current = known
            } else {
                current = try await provider.questionFollowState(
                    questionID: questionID)
            }
            try await provider.setFollowingQuestion(
                questionID: questionID, following: !current)
            isFollowingQuestion = !current
            followError = nil
        } catch {
            // 未登录等如实报错，状态不翻转（不假成功）。
            followError = error.localizedDescription
        }
    }

    private func loadNext(questionID: String) async {
        guard !isLoadingNext else { return }
        isLoadingNext = true
        defer { isLoadingNext = false }
        do {
            let seen = ZhihuContinuousStore.shared.seen(questionID: questionID)
                .union([post.id.rawID])
            if let next = try await provider.nextAnswer(
                questionID: questionID, excluding: seen) {
                reachedEnd = false
                nextError = nil
                nextPost = next.freshPushCopy()
            } else {
                reachedEnd = true
            }
        } catch {
            nextError = "加载下一个回答失败：\(error.localizedDescription)"
        }
    }

    private func blockAuthor() async {
        do {
            try await provider.blockAuthor(post.author)
            blockMessage = "已屏蔽 \(post.author.name)，可在「我的 → 知乎屏蔽设置」取消"
        } catch {
            blockMessage = error.localizedDescription
        }
    }
}

/// 浏览历史：本机（本地记录，可删/清空）+ 知乎在线
/// （账号记录，须登录，可删；旧 HistoryView 双页签迁入）。
struct ZhihuHistoryPage: View {
    private enum Source: String, CaseIterable {
        case local = "本机"
        case online = "知乎"
    }
    var provider = ZhihuProvider()
    @State private var source: Source = .local
    @State private var localEntries: [ZhihuLocalHistoryEntry] = []
    @State private var onlineEntries: [ZhihuOnlineHistoryEntry] = []
    @State private var onlineCursor: String?
    @State private var onlineHasMore = false
    @State private var onlineLoaded = false
    @State private var errorMessage: String?
    @State private var confirmClear = false

    var body: some View {
        List {
            Picker("来源", selection: $source) {
                ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
            switch source {
            case .local: localRows
            case .online: onlineRows
            }
        }
        .navigationTitle("知乎浏览历史")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: UnifiedPost.self) { post in
            UnifiedDetailView(post: post)
        }
        .toolbar {
            if source == .local, !localEntries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { confirmClear = true }
                }
            }
        }
        .confirmationDialog("清空本机浏览历史？", isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                Task {
                    await provider.clearLocalHistory()
                    localEntries = []
                }
            }
        }
        .task { localEntries = await provider.localHistory() }
        .onChange(of: source) { _, newValue in
            if newValue == .online, !onlineLoaded {
                Task { await loadOnline(reset: true) }
            }
        }
        .refreshable {
            if source == .online {
                await loadOnline(reset: true)
            } else {
                localEntries = await provider.localHistory()
            }
        }
    }

    @ViewBuilder
    private var localRows: some View {
        if localEntries.isEmpty {
            UnifiedEmptyState(
                title: "暂无本机历史", systemImage: "clock.arrow.circlepath",
                message: "在 Swifth 里读过的知乎回答、文章、想法、问题和视频会出现在这里")
        }
        ForEach(localEntries) { entry in
            NavigationLink(value: ZhihuProvider.unifiedPost(localEntry: entry)
                .freshPushCopy()) {
                UnifiedListRow(
                    author: UnifiedAuthor(
                        name: entry.authorName ?? "",
                        avatarURL: entry.avatarURL),
                    title: entry.title.isEmpty ? entry.kindLabel : entry.title,
                    subtitle: entry.excerpt,
                    badge: entry.kindLabel,
                    subtitleLineLimit: 2)
            }
            .swipeActions {
                Button("删除", role: .destructive) {
                    Task {
                        await provider.removeLocalHistory(id: entry.id)
                        localEntries.removeAll { $0.id == entry.id }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var onlineRows: some View {
        Text("知乎账号在官方 App 和网页上的浏览记录；Swifth 不上报阅读记录，这里看不到在本应用里读过的内容。")
            .font(.footnote).foregroundStyle(.secondary)
        if onlineLoaded, onlineEntries.isEmpty, errorMessage == nil {
            UnifiedEmptyState(title: "没有浏览记录", systemImage: "clock")
        }
        ForEach(onlineEntries) { entry in
            Group {
                if let post = ZhihuProvider.unifiedPost(onlineEntry: entry) {
                    NavigationLink(value: post.freshPushCopy()) {
                        onlineRow(entry)
                    }
                } else if let url = entry.webURL {
                    Link(destination: url) { onlineRow(entry) }
                } else {
                    onlineRow(entry)
                }
            }
            .swipeActions {
                Button("删除", role: .destructive) {
                    Task { await deleteOnline(entry) }
                }
            }
        }
        if onlineHasMore {
            Button("加载更多") { Task { await loadOnline(reset: false) } }
        }
    }

    private func onlineRow(_ entry: ZhihuOnlineHistoryEntry) -> some View {
        UnifiedListRow(
            author: entry.authorName.map { UnifiedAuthor(name: $0) },
            title: entry.title.isEmpty ? entry.detailText : entry.title,
            subtitle: entry.summary,
            badge: entry.detailText,
            subtitleLineLimit: 2)
    }

    private func loadOnline(reset: Bool) async {
        do {
            let page = try await provider.onlineHistory(
                cursor: reset ? nil : onlineCursor)
            onlineEntries = reset ? page.items : onlineEntries + page.items
            onlineCursor = page.nextCursor
            onlineHasMore = page.hasMore
            onlineLoaded = true
            errorMessage = nil
        } catch {
            // 未登录/风控如实显示，不显示成空历史。
            errorMessage = error.localizedDescription
            onlineLoaded = true
        }
    }

    private func deleteOnline(_ entry: ZhihuOnlineHistoryEntry) async {
        do {
            try await provider.deleteOnlineHistory(entry)
            onlineEntries.removeAll { $0.id == entry.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 收藏夹浏览：profileKey nil 为我的（须登录），
/// 非 nil 为 TA 的公开收藏夹（旧 CollectionsView 迁入）。
struct ZhihuCollectionsPage: View {
    var profileKey: String? = nil
    var title: String = "我的知乎收藏"
    var provider = ZhihuProvider()
    @State private var collections: [ZhihuCollectionInfo] = []
    @State private var cursor: String?
    @State private var hasMore = false
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
            if loaded, collections.isEmpty, errorMessage == nil {
                UnifiedEmptyState(title: "没有收藏夹", systemImage: "star")
            }
            ForEach(collections) { collection in
                NavigationLink {
                    ZhihuCollectionItemsPage(
                        collectionID: collection.id, title: collection.title)
                } label: {
                    UnifiedListRow(
                        title: collection.title,
                        subtitle: collection.description.isEmpty
                            ? "\(collection.itemCount) 条内容 · \(collection.followerCount) 关注"
                            : collection.description,
                        badge: collection.isPublic ? nil : "私密",
                        subtitleLineLimit: 2)
                }
            }
            if hasMore {
                Button("加载更多") { Task { await load(reset: false) } }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if !loaded { await load(reset: true) } }
        .refreshable { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        do {
            let page = try await provider.collections(
                profileKey: profileKey, cursor: reset ? nil : cursor)
            collections = reset ? page.items : collections + page.items
            cursor = page.nextCursor
            hasMore = page.hasMore
            loaded = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            loaded = true
        }
    }
}

/// 收藏夹内内容：信息流唯一走 UnifiedFeedView
/// （旧 CollectionItemsView 的 FeedListView 收编）。
struct ZhihuCollectionItemsPage: View {
    let collectionID: String
    let title: String
    var provider = ZhihuProvider()

    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, collectionID] in
            (try? await provider.collectionItemsFeed(
                collectionID: collectionID, cursor: nil))
                ?? FeedPage(degradedNote: "收藏夹加载失败（私密收藏夹需登录知乎）")
        })
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 屏蔽名单编辑（旧 BlocklistView 迁入）：屏蔽词增删、
/// 屏蔽用户解除；过滤在 Core 早已生效，本页补编辑入口。
struct ZhihuBlocklistPage: View {
    var provider = ZhihuProvider()
    @State private var blocklist = ZhihuBlocklist()
    @State private var newKeyword = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("添加屏蔽词", text: $newKeyword)
                        .onSubmit { Task { await add() } }
                    Button("添加") { Task { await add() } }
                        .disabled(newKeyword
                            .trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(blocklist.keywords, id: \.self) { keyword in
                    Text(keyword)
                }
                .onDelete { offsets in
                    Task {
                        for index in offsets {
                            await provider.removeBlockedKeyword(
                                blocklist.keywords[index])
                        }
                        blocklist = await provider.blocklist()
                    }
                }
            } header: {
                Text("屏蔽词")
            } footer: {
                Text("标题或摘要包含屏蔽词的知乎内容将不会出现在信息流中。")
            }
            Section {
                if blocklist.users.isEmpty {
                    Text("在知乎详情页可屏蔽作者").foregroundStyle(.secondary)
                }
                ForEach(blocklist.users) { user in
                    Text(user.name)
                }
                .onDelete { offsets in
                    Task {
                        for index in offsets {
                            await provider.unblockAuthor(
                                id: blocklist.users[index].id)
                        }
                        blocklist = await provider.blocklist()
                    }
                }
            } header: {
                Text("屏蔽用户")
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
        }
        .navigationTitle("知乎屏蔽设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .task { blocklist = await provider.blocklist() }
    }

    private func add() async {
        do {
            try await provider.addBlockedKeyword(newKeyword)
            newKeyword = ""
            errorMessage = nil
            blocklist = await provider.blocklist()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
