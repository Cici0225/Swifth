import SwiftUI

// 统一作者页（batch36 阶段2）：关注/粉丝/发布统计、
// 关注（默认本地，同步开才发平台）、屏蔽作者、
// batch47：私信功能不要了，入口已去掉（底层留置）。
// 发布内容统一信息流；联系人列表（关注/粉丝）同落点。
// 数据经 provider 注入：微博/X 真资料+真联系人，
// 贴吧/知乎接口未暴露如实标注不编造。底栏必须存在。

struct UnifiedAuthorPage: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    var routeOwner: String = ""
    @State private var model: UnifiedFeedModel
    @State private var profile: UnifiedAuthorProfile?
    @State private var following: Bool
    @State private var followBusy = false
    @State private var blockedState: Bool
    @State private var message: String?
    /// batch59 补充14：下拉抽屉限定搜索（只搜该
    /// 作者帖子）；searchText 空=resultModel nil，
    /// 信息流切回原模型恢复原列表。
    @State private var searchText = ""
    @State private var scopedSearch =
        UnifiedScopedSearchController()

    init(platform: UnifiedPlatform, author: UnifiedAuthor,
         routeOwner: String = "") {
        self.platform = platform
        self.author = author
        self.routeOwner = routeOwner
        _following = State(initialValue:
            UnifiedSyncSettings.followToAccount
                ? false
                : UnifiedLocalFollows.isFollowing(
                    platform, authorID: author.id))
        _blockedState = State(initialValue:
            UnifiedFilterStore.isAuthorBlocked(
                platform, authorID: author.id))
        let provider = UnifiedProviderRegistry.provider(for: platform)
        _model = State(initialValue: UnifiedFeedModel(
            loadPageWithCursor: { cursor in
                (try? await provider.authorFeedPage(
                    author: author, routeOwner: routeOwner,
                    cursor: cursor))
                    ?? FeedPage(degradedNote:
                        "\(platform.rawValue)作者发布加载失败")
            }))
    }

    private var displayAuthor: UnifiedAuthor {
        profile?.author ?? author
    }

    @Environment(\.dismiss) private var dismiss
    /// batch38（反馈4）：信息区跟手收缩进度（隔离观察，
    /// 滚动逐帧只失效信息区，不连带信息流重绘）。
    @State private var pageAssets = UnifiedArtworkAssets.fallback
    @Environment(\.colorScheme) private var systemScheme
    /// batch61（反馈6）：取色跟随系统深浅解析。
    private var resolvedAssets: UnifiedArtworkAssets {
        pageAssets.resolved(for: systemScheme)
    }

    var body: some View {
        // batch57：底色三层整页 + 顶栏进 feed 随滚
        // （不固定、不收缩动画），colorScheme 随底色，
        // 卡片 grouped 色随 scheme 不白块断层。
        ZStack {
            resolvedAssets.palette.background
                .ignoresSafeArea()
            UnifiedArtworkBackdrop(assets: resolvedAssets)
            // batch59 补充14：搜索中切结果模型，同一
            // UnifiedFeedView/同一纵滚容器/同一页头，
            // 顶栏随滚不收缩、底栏登记口径不变；清空
            // 切回原模型（帖子与分页状态未被污染）。
            UnifiedFeedView(
                model: scopedSearch.resultModel ?? model,
                registerDestinations: false,
                header: AnyView(boldHeader),
                backgroundOverride: .clear)
        }
        .environment(\.colorScheme, resolvedAssets.palette.colorScheme)
        // batch58：返回/分享+更多系统工具栏玻璃尺寸。
        .unifiedBoldToolbar(name: displayAuthor.name,
                            shareURL: authorShareURL,
                            palette: resolvedAssets.palette)
        // batch59 补充14：原生 searchable 抽屉式，
        // 平时隐藏、微微下拉露出（MeloX「在歌单中
        // 搜索」式）；只搜该作者帖子非全站。下拉
        // 露出与 feed 下拉刷新同容器：轻拉露抽屉、
        // 深拉仍刷新（系统阈值区分，真机验）。
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(
                displayMode: .automatic),
            prompt: Text("在\(displayAuthor.name)的主页中搜索"))
        .onChange(of: searchText) { _, _ in
            updateScopedSearch(submit: false)
        }
        .onSubmit(of: .search) {
            updateScopedSearch(submit: true)
        }
        // 个人空间底栏必须存在。
        .toolbar(.visible, for: .tabBar)
        // 自绘返回钮后恢复原生边缘侧滑返回，底栏不藏。
        .background(InteractivePopEnabler(hidesTabBar: false))
        .background(TabBarVisibilityRestorer())
        .task {
            let provider = UnifiedProviderRegistry.provider(for: platform)
            let info = await provider.authorProfileInfo(
                author: author, routeOwner: routeOwner)
            profile = info
            if UnifiedSyncSettings.followToAccount,
               let remote = info.isFollowing {
                following = remote
            }
        }
        .unifiedToastMessage($message)
    }

    private var boldHeader: some View {
        UnifiedBoldHeader(
            imageURL: displayAuthor.avatarURL,
            placeholder: String(displayAuthor.name.prefix(1)),
            name: displayAuthor.name,
            subtitle: displayAuthor.handle.map {
                $0.hasPrefix("@") ? $0 : "@\($0)" },
            stats: "关注 \(countText(profile?.followingCount)) · 粉丝 \(countText(profile?.followersCount)) · 发布 \(countText(profile?.postsCount))",
            bio: profile?.bio,
            following: following,
            blocked: blockedState,
            shareURL: authorShareURL,
            notePost: UnifiedPost(
                id: UnifiedPostID(platform: platform,
                    rawID: "author-note:\(author.id)"),
                author: displayAuthor,
                title: "\(platform.rawValue)作者 \(displayAuthor.name)",
                body: RichText(segments: [.plain(displayAuthor.name)])),
            onBack: { dismiss() },
            onToggleFollow: { Task { await toggleFollow() } },
            onToggleBlock: { toggleBlock() },
            onAssets: { pageAssets = $0 }) {
            // batch59（反馈4）：关注/粉丝列表入口在
            // 数据行后、操作排前（below 新位置）。
            HStack(spacing: 24) {
                NavigationLink {
                    UnifiedContactsPage(platform: platform,
                        author: author, routeOwner: routeOwner,
                        kind: .following)
                } label: { Text("关注列表").font(.footnote) }
                NavigationLink {
                    UnifiedContactsPage(platform: platform,
                        author: author, routeOwner: routeOwner,
                        kind: .followers)
                } label: { Text("粉丝列表").font(.footnote) }
                if let note = profile?.note {
                    Text(note).font(.footnote)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.top, 10)
        }
    }

    /// 头像下方信息（名字只留这一份）：简介/统计/按钮。
    private var headerInfo: some View {
        VStack(spacing: 10) {
            Text(displayAuthor.name).font(.title3.weight(.bold))
            if let handle = displayAuthor.handle, !handle.isEmpty {
                Text(handle).font(.footnote).foregroundStyle(.secondary)
            }
            if let bio = profile?.bio, !bio.isEmpty {
                Text(bio).font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            HStack(spacing: 28) {
                contactStat(title: "关注",
                            count: profile?.followingCount,
                            kind: .following)
                contactStat(title: "粉丝",
                            count: profile?.followersCount,
                            kind: .followers)
                VStack(spacing: 2) {
                    Text(countText(profile?.postsCount))
                        .font(.headline)
                    Text("发布").font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let note = profile?.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if !author.id.isEmpty, author.id != "0" {
                    // batch59 补充11：同大胆版统一组件。
                    UnifiedFollowButton(
                        following: following, busy: followBusy) {
                        Task { await toggleFollow() }
                    }
                    UnifiedBlockButton(
                        blocked: blockedState, kind: .author) {
                        toggleBlock()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func contactStat(title: String, count: Int?,
                             kind: UnifiedContactKind) -> some View {
        NavigationLink {
            UnifiedContactsPage(platform: platform, author: author,
                                routeOwner: routeOwner, kind: kind)
        } label: {
            VStack(spacing: 2) {
                Text(countText(count)).font(.headline)
                    .foregroundStyle(.primary)
                Text(title).font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func countText(_ count: Int?) -> String {
        guard let count else { return "—" }
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000)
        }
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        return "\(count)"
    }

    private var authorShareURL: URL? {
        switch platform {
        case .x:
            return displayAuthor.handle.map {
                URL(string: "https://x.com/\($0.trimmingCharacters(in: CharacterSet(charactersIn: "@")))") } ?? nil
        case .zhihu:
            return displayAuthor.handle.map {
                URL(string: "https://www.zhihu.com/people/\($0)") } ?? nil
        case .weibo:
            return author.id.isEmpty ? nil
                : URL(string: "https://weibo.com/u/\(author.id)")
        case .tieba:
            return URL(string: "https://tieba.baidu.com/home/main?un=\(displayAuthor.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? displayAuthor.name)")
        case .rss:
            return nil
        }
    }

    /// batch59 补充14：输入先过滤已加载帖子，
    /// 防抖后带作者限定补拉（见 UnifiedScopedSearch）；
    /// 作者标识用资料回填后的 displayAuthor。
    private func updateScopedSearch(submit: Bool) {
        let target = displayAuthor
        let platform = platform
        let remote: @Sendable (String) async -> FeedPage? = {
            keyword in
            await UnifiedScopedSearchRemote.authorPage(
                platform: platform, author: target,
                keyword: keyword)
        }
        if submit {
            scopedSearch.submit(query: searchText,
                                localPosts: model.posts,
                                remote: remote)
        } else {
            scopedSearch.update(query: searchText,
                                localPosts: model.posts,
                                remote: remote)
        }
    }

    private func toggleFollow() async {
        guard !followBusy else { return }
        followBusy = true
        defer { followBusy = false }
        let target = !following
        // batch36：关注默认留本地，不登录不发请求；
        // 同步开才走平台真接口，失败回滚如实提示。
        if !UnifiedSyncSettings.followToAccount {
            UnifiedLocalFollows.setFollowing(
                platform, author: displayAuthor, following: target)
            following = target
            return
        }
        let provider = UnifiedProviderRegistry.provider(for: platform)
        let account = await provider.account()
        guard account.isLoggedIn else {
            message = "未登录\(platform.rawValue)，请先在「我的」登录后重试"
            return
        }
        following = target
        do {
            try await provider.setFollowingAuthor(
                displayAuthor, routeOwner: routeOwner,
                following: target)
        } catch {
            following = !target
            message = "关注操作失败：\(UnifiedErrorMessage.text(for: error, platform: platform))"
        }
    }

    /// batch48（反馈4/5/7）：个人主页屏蔽=屏蔽人，
    /// 存昵称头像快照进「我的屏蔽」；保存即通知
    /// 信息流立刻移除该作者帖子。同步开时知乎真
    /// 同步，其余平台本地如实。
    private func toggleBlock() {
        let target = !blockedState
        UnifiedFilterStore.setAuthorBlocked(
            platform, author: displayAuthor, blocked: target)
        blockedState = target
        guard UnifiedSyncSettings.blockToAccount,
              platform == .zhihu else { return }
        Task {
            do {
                if target {
                    try await ZhihuProvider()
                        .blockAuthor(displayAuthor)
                } else {
                    await ZhihuProvider()
                        .unblockAuthor(id: author.id)
                }
            } catch {
                message = "知乎平台屏蔽同步失败：\(error.localizedDescription)"
            }
        }
    }
}

/// 联系人列表（关注/粉丝）：统一行组件，点行进作者主页；
/// 底栏必须存在。本地关注（同步关时关注的作者）合并
/// 显示在关注列表顶部并标注本地。
struct UnifiedContactsPage: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    var routeOwner: String = ""
    let kind: UnifiedContactKind

    @State private var authors: [UnifiedAuthor] = []
    @State private var nextCursor: String?
    @State private var loading = true
    @State private var loadingMore = false
    @State private var errorNote: String?

    private var localFollows: [UnifiedAuthor] {
        guard kind == .following else { return [] }
        return UnifiedLocalFollows.all()
            .filter { $0.platform == platform }
            .map(\.author)
    }

    var body: some View {
        List {
            if !localFollows.isEmpty {
                Section("本地关注") {
                    ForEach(localFollows, id: \.id) { item in
                        contactRow(item, badge: "本地")
                    }
                }
            }
            Section("\(platform.rawValue)\(kind.rawValue)") {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("加载中…").foregroundStyle(.secondary)
                    }
                } else if let errorNote {
                    Text(errorNote).font(.footnote)
                        .foregroundStyle(.secondary)
                } else if authors.isEmpty {
                    Text("暂无\(kind.rawValue)")
                        .foregroundStyle(.secondary)
                }
                ForEach(authors, id: \.id) { item in
                    contactRow(item, badge: nil)
                }
                if nextCursor != nil {
                    Button(loadingMore ? "加载中…" : "加载更多") {
                        Task { await loadMore() }
                    }
                    .disabled(loadingMore)
                }
            }
        }
        .navigationTitle("\(author.name)的\(kind.rawValue)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .task { await load() }
    }

    private func contactRow(_ item: UnifiedAuthor,
                            badge: String?) -> some View {
        // batch59 补充11：联系人行同款关注+屏蔽
        // （regular 档）；关注列表同步开时真值已知，
        // 粉丝列表未知由组件查资料回填。行主体仍
        // NavigationLink 进主页，按钮独立点按。
        HStack(spacing: 8) {
            NavigationLink {
                UnifiedAuthorPage(platform: platform, author: item,
                                  routeOwner: routeOwner)
            } label: {
                UnifiedListRow(author: item, title: item.name,
                               subtitle: item.handle ?? item.badgeText,
                               badge: badge)
            }
            .layoutPriority(0)
            UnifiedAuthorFollowBlockButtons(
                platform: platform, author: item,
                routeOwner: routeOwner,
                initialFollowing: kind == .following ? true : nil)
                .layoutPriority(1)
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let provider = UnifiedProviderRegistry.provider(for: platform)
            let page = try await provider.contacts(
                author: author, routeOwner: routeOwner,
                kind: kind, cursor: nil)
            authors = page.authors
            nextCursor = page.nextCursor
            errorNote = nil
        } catch {
            authors = []
            nextCursor = nil
            errorNote = UnifiedErrorMessage.text(
                for: error, platform: platform)
        }
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let provider = UnifiedProviderRegistry.provider(for: platform)
            let page = try await provider.contacts(
                author: author, routeOwner: routeOwner,
                kind: kind, cursor: cursor)
            let known = Set(authors.map(\.id))
            authors += page.authors.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            errorNote = UnifiedErrorMessage.text(
                for: error, platform: platform)
        }
    }
}

/// 私信入口（主页）：batch37 微博/知乎/X 接网页端点
/// 真发送，贴吧无可用端点如实说明；草稿存本机。
struct UnifiedDirectMessagePage: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    var routeOwner: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var savedNote: String?
    @State private var sending = false

    private var draftKey: String {
        "unified.dmDraft.\(platform.rawValue).\(author.id)"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                UnifiedListRow(author: author, title: author.name,
                               subtitle: "\(platform.rawValue)私信")
                Text(platform == .tieba
                     ? "贴吧私信走 IM 长连接协议，暂无可用网页端点，不能发送；下面可先写草稿，只存本机。"
                     : "发送将经\(platform.rawValue)账号真发私信；也可先存草稿，只存本机。")
                    .font(.footnote).foregroundStyle(.secondary)
                TextEditor(text: $draft)
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(.secondary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 12))
                if let savedNote {
                    Text(savedNote).font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .navigationTitle("私信")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sending ? "发送中…" : "发送") {
                        Task { await send() }
                    }
                    .disabled(sending || platform == .tieba
                              || draft.trimmingCharacters(
                                in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("存草稿") {
                        UserDefaults.standard.set(draft, forKey: draftKey)
                        savedNote = "草稿已存本机，未发送"
                    }
                    .disabled(draft.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                draft = UserDefaults.standard.string(
                    forKey: draftKey) ?? ""
            }
        }
    }

    private func send() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        let provider = UnifiedProviderRegistry.provider(for: platform)
        let account = await provider.account()
        guard account.isLoggedIn else {
            savedNote = "未登录\(platform.rawValue)，请先在「我的」登录后重试"
            return
        }
        do {
            try await provider.sendDirectMessage(
                author: author, routeOwner: routeOwner, text: draft)
            savedNote = "已发送"
            draft = ""
            UserDefaults.standard.removeObject(forKey: draftKey)
        } catch {
            savedNote = "发送失败：\(UnifiedErrorMessage.text(for: error, platform: platform))"
        }
    }
}
