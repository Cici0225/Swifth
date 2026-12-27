import PhotosUI
import UniformTypeIdentifiers
import UIKit
import SwiftUI
import ZhihuModule
import WeiboModule
import TiebaModule

// 四模块页面（顶栏方案见 ShellTopBar.swift）。发布功能已砍。
//
// batch16-a 反馈1（底栏始终不收缩）诊断与结构修复：
// 旧首页/搜索是 GeometryReader + 横向 paging ScrollView 包两页
// 纵向流。系统为 tabBarMinimizeBehavior 认定的 tab 主滚动视图
// （contentScrollView, .bottom）是先遇到的横向容器，纵向流滚动
// 不驱动底栏；关注/我的虽是单一容器，但内容短/占位、且滚动
// 容器 ignoresSafeArea(.top) 脱离安全区，同样难触发。
// 修复：每 tab 只保留一个纵向主滚动容器在层级里——双模式页
// 同一时刻只渲染选中模式的流（模型缓存、切回不重拉），胶囊
// 点按切换 + 横向滑动手势切换（不再跟手 paging，thumb 以
// 弹簧动画落位）；滚动容器不 ignoresSafeArea，底部自然延伸
// 到浮动底栏下。原生 tabBarMinimizeBehavior(.onScrollDown)
// 不变（ShellRootView），不自绘模拟收缩。

// MARK: - 双模式容器（胶囊切换，无横向 ScrollView）

/// 同一时刻只渲染选中页，保证 tab 内只有一个纵向主滚动容器。
/// 横滑（横向位移占优）切换模式，与纵向滚动 simultaneous，
/// 不抢纵滚与点按。
struct TopBarModeContainer<First: View, Second: View>: View {
    @Binding var selection: Int
    /// batch18（反馈19）：横向 paging 跟手进度 0...1，
    /// 同源驱动顶栏 segmented thumb。
    @Binding var progress: CGFloat
    @ViewBuilder var first: () -> First
    @ViewBuilder var second: () -> Second
    @State private var scrollID: Int? = 0

    var body: some View {
        // 原生横向分页 ScrollView + paging 行为：拖动跟手、
        // 松手吸附；系统滚动手势天然取消卡片点按，
        // 横滑与点击互斥（反馈21，不再误进帖子）。
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                first()
                    .containerRelativeFrame(.horizontal)
                    .id(0)
                second()
                    .containerRelativeFrame(.horizontal)
                    .id(1)
            }
            .scrollTargetLayout()
        }
        // batch22：横向 paging 容器同信息流底色，页间/
        // 过滚不露白。
        .background(UnifiedSurface.feedBackground)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrollID)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let width = max(geometry.containerSize.width, 1)
            return min(1, max(0, geometry.contentOffset.x / width))
        } action: { _, value in
            progress = value
        }
        .onChange(of: scrollID) { _, id in
            if let id, id != selection { selection = id }
        }
        .onChange(of: selection) { _, value in
            if scrollID != value {
                withAnimation(ModuleTopBarMetrics.spring) {
                    scrollID = value
                }
            }
        }
    }
}

// MARK: - 首页

/// batch27（反馈6 切回聚合点好几下）：单一数据源。
/// 此前 selectedTab 与 modelsByTab 两份 @State 分开维护，
/// feedList 缺模型时还在 body 里现建新模型，状态/视图
/// 一旦脱节，同 tab 再点只走刷新分支、视图永不重建，
/// 要点好几下才切。现 Menu/信息流/请求全认本 store：
/// selectedTab 唯一真值，模型按平台分桶缓存，select
/// 原子切换（先备模型+种子再切 tab），同 tab 再点强制
/// 视图重建令牌自愈。还原点 docs/restore-batch27/。
@MainActor
@Observable
final class HomeFeedStore {
    private(set) var selectedTab: PlatformTab = .aggregate
    private(set) var modelsByTab: [PlatformTab: [FeedMode: UnifiedFeedModel]]
    /// 同 tab 再点自愈令牌：进 feed identity 强制重建。
    private(set) var viewEpoch = 0

    init() {
        modelsByTab = [.aggregate: HomePage.makeModels(tab: .aggregate)]
    }

    func model(tab: PlatformTab, mode: FeedMode) -> UnifiedFeedModel? {
        modelsByTab[tab]?[mode]
    }

    func ensureModels(for tab: PlatformTab) {
        guard modelsByTab[tab] == nil else { return }
        modelsByTab[tab] = HomePage.makeModels(tab: tab)
        seedModels(for: tab)
    }

    /// 点选入口：备模型与切 tab 同一主线程回合原子完成，
    /// 数据后台补（快照/种子秒显），不等网络。
    /// 返回 true 表示同 tab 再点（调用方刷新当前模式）。
    @discardableResult
    func select(_ tab: PlatformTab) -> Bool {
        ensureModels(for: tab)
        if tab == selectedTab {
            viewEpoch += 1
            return true
        }
        selectedTab = tab
        return false
    }

    func prebuildAll() {
        for tab in PlatformTab.allCases { ensureModels(for: tab) }
    }

    private func seedModels(for tab: PlatformTab) {
        guard let models = modelsByTab[tab] else { return }
        for (mode, model) in models where model.posts.isEmpty {
            if let platform = tab.platform {
                let seed = modelsByTab[.aggregate]?[mode]?.posts
                    .filter { $0.id.platform == platform } ?? []
                model.seedIfEmpty(seed)
            } else {
                let seed = PlatformTab.allCases
                    .filter { $0 != .aggregate }
                    .flatMap { modelsByTab[$0]?[mode]?.posts ?? [] }
                    .sorted {
                        ($0.createdAt ?? .distantPast)
                            > ($1.createdAt ?? .distantPast)
                    }
                model.seedIfEmpty(seed)
            }
        }
    }
}

struct HomePage: View {
    // 顶栏：大字「首页」+ 胶囊推荐/关注切换 + 右聚合切换。
    // 不要搜索框，无发布 + 号。
    /// batch25（反馈8）：底栏双击首页刷新令牌（壳层传入）。
    var externalRefreshRequest: Int = 0
    @State private var refreshRequest = 0
    /// batch27（反馈6）：单一数据源 store，selectedTab 只读派生。
    @State private var store = HomeFeedStore()
    private var selectedTab: PlatformTab { store.selectedTab }
    @State private var modeSelection = 0
    @State private var modeProgress: CGFloat = 0

    static func makeModels(
        tab: PlatformTab
    ) -> [FeedMode: UnifiedFeedModel] {
        // 注册表确认真 Provider——知乎/微博/X 的 Provider 默认
        // service 已换 Live 实现（见各 Provider 文件），贴吧随
        // 贴吧批次。
        let source = AggregateFeedSource(providers: [
            .weibo: WeiboProvider(),
            .tieba: TiebaProvider(),
            .zhihu: ZhihuProvider(),
            .x: XProvider(),
        ])
        return Dictionary(uniqueKeysWithValues: FeedMode.allCases.map {
            mode in
            (mode, UnifiedFeedModel(
                snapshotKey: "home-\(tab.rawValue)-\(mode.rawValue)",
                loadPageWithPartial: { cursor, onPartial in
                if let platform = tab.platform,
                   let provider = source.providers[platform] {
                    // batch59（反馈6）：单平台关注首屏并发拉
                    // 该平台本地关注作者/主题最新帖，与平台
                    // 关注流合并；分页不重复拉本地。
                    let localProviders = source.providers
                    async let localPosts: [UnifiedPost] =
                        (mode == .following && cursor == nil)
                        ? UnifiedLocalFollowingFeed.posts(
                            providers: localProviders,
                            platforms: [platform])
                        : []
                    do {
                        var page = try await provider.feed(
                            mode: mode, cursor: cursor)
                        // 反馈20 防御层：单平台返回前按平台过滤。
                        page.posts = page.posts.filter {
                            $0.id.platform == platform
                        }
                        let local = await localPosts
                        if !local.isEmpty {
                            page.posts = UnifiedLocalFollowingFeed
                                .merged([page.posts, local])
                        }
                        return page
                    } catch {
                        // batch19（真机反馈10）：连续刷新取消旧
                        // 请求不再报 CancellationError 错误1。
                        if UnifiedErrorMessage.isCancellation(error) {
                            return FeedPage(isCancelled: true)
                        }
                        // batch59（反馈6）：贴吧无平台关注流、
                        // 或平台关注流失败时，本地关注帖照常
                        // 显示并如实标注平台流不可用。
                        let local = await localPosts
                        if !local.isEmpty {
                            return FeedPage(
                                posts: local,
                                degradedNote: platform == .tieba
                                    ? "贴吧无平台关注流，以下为本地关注的最新帖"
                                    : "\(platform.rawValue)关注流加载失败，以下为本地关注的最新帖")
                        }
                        if mode == .following, platform == .tieba {
                            return FeedPage(
                                degradedNote: "贴吧无平台关注流；本地关注作者或吧后，其最新帖会出现在这里")
                        }
                        return FeedPage(
                            degradedNote: "\(platform.rawValue)加载失败：\(UnifiedErrorMessage.text(for: error, platform: platform))")
                    }
                }
                return await source.feed(
                    mode: mode, cursor: cursor, onPartial: onPartial)
            }))
        })
    }

    var body: some View {
        // batch28（反馈5 聚合不切换）：锚定观察——body 本体
        // 直接读 selectedTab/viewEpoch 并显式传参。此前只在
        // ViewBuilder 闭包/safeAreaBar 里读，@Observable 细
        // 粒度追踪登记在闭包求值的子视图上，登记丢失时状态
        // 变了勾变了、feed 不重算，要点好几下。
        let tab = store.selectedTab
        let epoch = store.viewEpoch
        return NavigationStack {
            TopBarModeContainer(selection: $modeSelection,
                                progress: $modeProgress) {
                feed(mode: .recommend, tab: tab, epoch: epoch)
            } second: {
                feed(mode: .following, tab: tab, epoch: epoch)
            }
            // batch19（真机反馈6）：聚合圆钮不再自带 .glass
            // 按钮样式（系统玻璃钮自带内边距，圆比其他页同
            // 位置圆钮大一圈）；与四模块统一走 ModuleTopBar
            // 外加玻璃圆，尺寸恒 circleDiameter。
            .toolbar(.visible, for: .tabBar)
            .moduleTopBar(title: "首页",
                          onTitleDoubleTap: { refreshRequest += 1 }) {
                // batch76 回退 71：中间 38% 胶囊
                // 下划线分段（推荐/关注），页面
                // paging 跟手、progress 同源驱动
                // 下划线 1:1 滑动。
                TopBarSegmentedCapsule(
                    labels: [FeedMode.recommend.label,
                             FeedMode.following.label],
                    progress: modeProgress
                ) { index in
                    withAnimation(ModuleTopBarMetrics.spring) {
                        modeSelection = index
                    }
                }
            } circleButton: {
                // batch18（反馈2）：系统 Menu 在圆钮下方展开，
                // 不再 confirmationDialog 底部大 sheet。
                // batch19（反馈6）：plain 样式 + 统一外加玻璃圆。
                // batch29（反馈1 聚合点按被吞）：日志证失败时
                // selectTab 根本没被调用（无 switch 记录），
                // Menu 内 Button action 在 safeAreaBar+glass
                // 容器里概率被吞。改原生 Picker 绑定（系统
                // Menu 勾选语义），set 必经 selectTab；外观
                // 仍系统 Menu。圆钮外层 overlay 描边亦关
                // 命中（ShellTopBar），防遮挡点按。
                Menu {
                    Picker("聚合切换", selection: Binding(
                        get: { tab },
                        set: { selectTab($0) })) {
                        ForEach(PlatformTab.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    TopBarCircleIcon(systemName: "square.grid.2x2")
                }
                .buttonStyle(.plain)
                .menuOrder(.fixed)
                .accessibilityLabel("聚合切换，当前\(tab.rawValue)")
            }
            .onChange(of: externalRefreshRequest) { _, request in
                if request > 0 { refreshRequest += 1 }
            }
            // batch40（反馈8）：桌面菜单直达平台。
            .onReceive(NotificationCenter.default.publisher(
                for: ShortcutRouter.notification)) { _ in
                if let target = ShortcutRouter.consume() {
                    selectTab(target)
                }
            }
            .onAppear {
                if let target = ShortcutRouter.consume() {
                    selectTab(target)
                }
                store.ensureModels(for: tab)
                // batch26（反馈4/5）：启动后空闲预建其余平台
                // 模型并读各自快照，切换时不再在 Menu 点选
                // 同帧建模型+解码快照。
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    store.prebuildAll()
                }
            }
        }
    }

    // batch59（反馈6）：贴吧无平台关注流，但本地关注
    // 作者/吧的最新帖要进关注页——不再整页空态拦截，
    // 同走信息流模型（makeModels 内合并本地关注，
    // 无本地关注时降级标注说明）。聚合关注流的平台
    // 部分仍跳过贴吧、本地部分含贴吧（UnifiedAdapters）。
    @ViewBuilder
    private func feed(mode: FeedMode, tab: PlatformTab,
                      epoch: Int) -> some View {
        feedList(mode: mode, tab: tab, epoch: epoch)
    }

    /// batch27（反馈6）：点选只经 store.select 原子切换；
    /// 同 tab 再点强制视图重建（viewEpoch）+ 刷新当前
    /// 模式，状态/视图脱节一次点按自愈，不再点好几下。
    private func selectTab(_ tab: PlatformTab) {
        let from = store.selectedTab
        let isReselect = store.select(tab)
        UnifiedDiagLog.log("switch",
            "\(from.rawValue)->\(tab.rawValue) reselect=\(isReselect) mode=\(modeSelection) model={\(store.model(tab: tab, mode: modeSelection == 0 ? .recommend : .following)?.diagSummary ?? "无")}")
        if isReselect {
            let mode = modeSelection == 0
                ? FeedMode.recommend : FeedMode.following
            if let model = store.model(tab: tab, mode: mode) {
                Task { await model.refresh() }
            }
            return
        }
        // batch28（反馈5）：切 tab 校准当前模式模型
        // （空/降级/partial/过旧静默刷新），内容秒显。
        let mode = modeSelection == 0
            ? FeedMode.recommend : FeedMode.following
        store.model(tab: tab, mode: mode)?.calibrateIfNeeded()
    }

    private func feedList(mode: FeedMode, tab: PlatformTab,
                          epoch: Int) -> some View {
        // batch27：模型只从 store 分桶取，body 里绝不现建
        // （现建模型每帧新身份是状态脱节源头之一）；
        // identity 绑平台+模式+自愈令牌，切平台必重建
        // 子视图（子视图缓存不重建是点好几下的另一因）。
        UnifiedFeedView(
            model: store.model(tab: tab, mode: mode)
                ?? UnifiedFeedModel {
                    FeedPage(degradedNote: "加载失败")
                },
            refreshRequest: (modeSelection == 0) == (mode == .recommend)
                ? refreshRequest : 0,
            isActive: (modeSelection == 0) == (mode == .recommend),
        )
        .id("\(tab.rawValue)-\(mode.rawValue)-\(epoch)")
    }
}

// MARK: - 关注

struct FollowingPage: View {
    // 顶栏等尺寸搜索栏只搜已关注吧和话题（就地过滤，
    // 不跳搜索 tab），右侧编辑圆钮（batch47：私信不要了，
    // 改编辑模式抖动删块/换头图/备注改名）。
    /// batch25（反馈8）：底栏双击关注刷新令牌（壳层传入）。
    var externalRefreshRequest: Int = 0
    @State private var refreshRequest = 0
    // batch25（反馈1）：模型稳定持有，此前 body 每帧新建
    // UnifiedFeedModel，feed 身份 churn 滚动重叠嫌疑。
    // batch31（阶段1）：关注页全双列（微博话题/贴吧/
    // 知乎问题/X 标签），条目回填供胶囊本地搜索过滤。
    @State private var followEntries: [FollowSearchEntry] = []
    @State private var isEditingFollows = false
    @State private var localQuery = ""
    // batch76 只留项③：三处搜索栏同一组件
    // 同一调起，FocusState 由页面持有。
    @FocusState private var localSearchFocused: Bool

    private var filteredFollowEntries: [FollowSearchEntry] {
        let query = localQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return followEntries }
        // batch47（反馈1）：本地搜索同时匹配备注名与原名。
        return followEntries.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || FollowCustomizationStore.displayTitle($0)
                    .localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            FollowingContentView(
                    refreshRequest: refreshRequest,
                entries: $followEntries,
                isEditing: $isEditingFollows)
            .modifier(UnifiedDetailDestinations(enabled: true))
            .toolbar(.visible, for: .tabBar)
            .onChange(of: externalRefreshRequest) { _, request in
                if request > 0 { refreshRequest += 1 }
            }
            .overlay {
                // 搜索栏聚焦/有词时，过滤结果就地
                // 盖在内容上（71 基线就地过滤）。
                if localSearchFocused
                    || !localQuery.isEmpty {
                    List(filteredFollowEntries) { entry in
                        UnifiedListRow(
                            author: entry.avatarURL.map {
                                UnifiedAuthor(id: entry.id,
                                              name: entry.title,
                                              avatarURL: $0)
                            },
                            title: FollowCustomizationStore
                                .displayTitle(entry),
                            subtitle: entry.platform.rawValue)
                    }
                    .overlay {
                        if filteredFollowEntries.isEmpty {
                            UnifiedEmptyState(
                                title: "搜索贴吧和话题",
                                systemImage: "magnifyingglass",
                                message: "只搜已关注的吧和话题")
                        }
                    }
                }
            }
            .moduleTopBar(title: "话题",
                          onTitleDoubleTap: { refreshRequest += 1 }) {
                TopBarSearchFieldCapsule(
                    placeholder: "搜索话题",
                    text: $localQuery,
                    focused: $localSearchFocused)
                .accessibilityLabel("搜索已关注的吧和话题")
            } circleButton: {
                Button {
                    withAnimation { isEditingFollows.toggle() }
                } label: {
                    // batch54（反馈6）：铅笔太单薄，
                    // 换 slider.horizontal.3。
                    TopBarCircleIcon(
                        systemName: isEditingFollows
                            ? "checkmark" : "slider.horizontal.3")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isEditingFollows ? "完成编辑" : "编辑关注")
            }
        }
    }
}

// MARK: - 我的

struct MyPage: View {
    // 反馈3 排版：账号登录在最上，其下依次我的关注/我的收藏/
    // 浏览记录/离线缓存；设置不在列表里占段——顶栏搜索长胶囊
    // 右侧圆胶囊（齿轮）点开设置项列表，长胶囊文字即时过滤
    // 设置项。账号区接真状态与登录宿主（LoginHosts.swift）：
    // 点未登录平台进登录页，点已登录平台可登出/重新登录；
    // 状态来自各 Provider.account()。batch16-d：贴吧登录
    // 宿主已接入（TiebaLoginHostView），账号区不再拦截贴吧。
    @State private var settingsQuery = ""
    @FocusState private var settingsSearchFocused: Bool
    @State private var showingSettings = false
    // batch31（补充2）：账号缓存首帧直显（昵称+头像），
    // 后台静默校验回写；有缓存不显「检查中」。
    @State private var accountAuthors: [UnifiedPlatform: UnifiedAuthor] =
        UnifiedAccountCache.load()
    @State private var accountsLoaded =
        !UnifiedAccountCache.load().isEmpty
    @State private var loginPlatform: UnifiedPlatform?
    /// batch25（反馈4）：进入应用立刻刷新，默认关。
    @AppStorage(UnifiedFeedSettings.refreshOnLaunchKey)
    private var refreshOnLaunch = false
    /// batch33：全屏右滑返回（默认开）开关；
    /// 显示敏感内容已挪隐私页（batch39）。
    @AppStorage(UnifiedFeedSettings.fullScreenPopKey)
    private var fullScreenPop = true
    private static let settingItems: [(title: String, icon: String)] = [
        ("账号与数据", "person.crop.circle"),
        ("外观", "paintbrush"),
        ("通知", "bell"),
        ("翻译", "character.bubble"),
        ("隐私", "lock"),
        ("关于", "info.circle"),
    ]

    private var filteredSettings: [(title: String, icon: String)] {
        let query = settingsQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Self.settingItems }
        return Self.settingItems.filter {
            $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("账号") {
                    ForEach([UnifiedPlatform.weibo, .tieba, .zhihu, .x],
                            id: \.self) { platform in
                        accountRow(platform)
                    }
                    // batch42（反馈10）：账号下加一行
                    // 添加账号，连账号模块（同平台再加
                    // 一个账号也走这里）。batch43（反馈6）：
                    // 原生 Menu 锚定本行，菜单在添加账号
                    // 位置弹出（此前 confirmationDialog
                    // 从底部弹），选平台进对应登录宿主。
                    Menu {
                        ForEach(
                            [UnifiedPlatform.weibo, .tieba,
                             .zhihu, .x], id: \.self) { platform in
                            Button(platform.rawValue) {
                                loginPlatform = platform
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(Color.unifiedAccent)
                            Text("添加账号")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // 账号下依次四入口（反馈3）。batch42：
                // 我的关注/我的收藏/浏览记录全平台真接入
                // （LibraryPages），不再只接知乎/占位。
                Section {
                    // batch69：剔除我的页 RSS 订阅栏，
                    // RSS 已独立模块，订阅管理在 RSS
                    // 页右上更多菜单。
                    NavigationLink {
                        UnifiedMyFollowsPage()
                    } label: {
                        Label("我的关注", systemImage: "person.2")
                    }
                    NavigationLink {
                        UnifiedFavoritesPage()
                    } label: {
                        Label("我的收藏", systemImage: "star")
                    }
                    // batch48（反馈3）：我的屏蔽从设置挪到
                    // 我的收藏下面，同模块；屏蔽词随页走。
                    NavigationLink {
                        UnifiedMyBlocksPage()
                    } label: {
                        Label("我的屏蔽", systemImage: "person.slash")
                    }
                    NavigationLink {
                        UnifiedHistoryPage()
                    } label: {
                        Label("浏览记录",
                              systemImage: "clock.arrow.circlepath")
                    }
                    // batch24（定案9/10）：笔记 + 离线缓存真页。
                    NavigationLink {
                        UnifiedNotesPage()
                    } label: {
                        Label("笔记", systemImage: "note.text")
                    }
                    NavigationLink {
                        UnifiedOfflinePage()
                    } label: {
                        Label("离线缓存", systemImage: "arrow.down.doc")
                    }
                }
            }
            // 不 ignoresSafeArea（反馈1/4）：List 是 tab 唯一主
            // 滚动容器，顶/底占位由 moduleTopBar contentMargins
            // 给，账号区初始不被顶栏遮、末行不被底栏压。
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .toolbar(.visible, for: .tabBar)
            .background(TabBarVisibilityRestorer())
            .moduleTopBar(title: "我的") {
                TopBarSearchFieldCapsule(
                    placeholder: "搜索设置",
                    text: $settingsQuery,
                    focused: $settingsSearchFocused)
            } circleButton: {
                Button { showingSettings = true } label: {
                    TopBarCircleIcon(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置")
            }
            .sheet(isPresented: $showingSettings) {
                NavigationStack {
                    List {
                        Section("通用") {
                            Toggle("进入应用立刻刷新",
                                   isOn: $refreshOnLaunch)
                            Toggle("全屏返回手势",
                                   isOn: $fullScreenPop)
                            // batch46（反馈3）：自动翻译
                            // 开关挪到设置→翻译模块，
                            // 通用区不再重复。
                        }
                        if filteredSettings.isEmpty {
                            Text("没有匹配的设置项")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(filteredSettings, id: \.title) { item in
                            if item.title == "账号与数据" {
                                // batch34（反馈4）：同步四项
                                // 挪账号与数据页。
                                NavigationLink {
                                    AccountDataSettingsPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else if item.title == "外观" {
                                // batch34（反馈4）：自定义
                                // 开屏图挪外观页。
                                NavigationLink {
                                    AppearanceSettingsPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else if item.title == "通知" {
                                // batch42（阶段5）：定时推送
                                // 开关+时间（本地通知）。
                                NavigationLink {
                                    NotificationSettingsPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else if item.title == "翻译" {
                                NavigationLink {
                                    TranslationSettingsPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else if item.title == "隐私" {
                                // batch39（补充）：显示敏感
                                // 内容开关挪隐私页。
                                NavigationLink {
                                    PrivacySettingsPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else if item.title == "关于" {
                                // batch16-d：关于页接许可证目录
                                // （AboutPage，上游/整体/微博文档）。
                                NavigationLink {
                                    AboutPage()
                                } label: {
                                    Label(item.title,
                                          systemImage: item.icon)
                                }
                            } else {
                                HStack {
                                    Label(item.title, systemImage: item.icon)
                                    Spacer()
                                    Text("未接入").font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .navigationTitle("设置")
                    .navigationBarTitleDisplayMode(.inline)
                }
                // batch40（反馈7）：sheet 内层再绑外观，
                // 黑/白切换当前界面跟随（此前只根视图
                // 绑，sheet 呈现后不随设置更新）。
                .unifiedAppearance()
            }
            .sheet(item: $loginPlatform) { platform in
                AccountLoginHostView(platform: platform) {
                    Task { await refreshAccounts() }
                }
            }
            .task { await refreshAccounts() }
        }
    }

    /// batch27（反馈7）：已登录账号点按进主页，左滑出现
    /// 重新登录/删除（删登录态）；未登录点按进登录页。
    /// 此前点按在原地弹重登/登出确认框。
    @ViewBuilder
    private func accountRow(_ platform: UnifiedPlatform) -> some View {
        let author = accountAuthors[platform]
        Group {
            if let author {
                NavigationLink {
                    AccountHomePage(platform: platform, author: author)
                } label: {
                    accountRowLabel(platform, author: author)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // batch28（反馈6）：按钮太大了，改纯文字
                    // 小按钮，同浏览记录左滑删除那么大。
                    Button("删除", role: .destructive) {
                        Task { await logout(platform) }
                    }
                    Button("重登") {
                        loginPlatform = platform
                    }
                    .tint(.orange)
                }
            } else {
                Button {
                    loginPlatform = platform
                } label: {
                    accountRowLabel(platform, author: nil)
                }
                .buttonStyle(.plain)
                .disabled(!accountsLoaded)
            }
        }
    }

    /// batch52（反馈2）：账号行 @全称。X @handle、
    /// 知乎 @url_token、微博 uid（昵称即 @名，不重复）、
    /// 贴吧名即账号名不另显。handle 与昵称同值不重复。
    private func accountHandleText(
        _ platform: UnifiedPlatform, author: UnifiedAuthor
    ) -> String? {
        switch platform {
        case .x, .zhihu:
            guard let handle = author.handle, !handle.isEmpty,
                  handle != author.name else { return nil }
            return "@\(handle)"
        case .weibo:
            return author.id.isEmpty ? nil : "uid \(author.id)"
        case .tieba, .rss:
            return nil
        }
    }

    private func accountRowLabel(_ platform: UnifiedPlatform,
                                 author: UnifiedAuthor?) -> some View {
        HStack {
            Text(platform.rawValue)
                .foregroundStyle(.primary)
            Spacer()
            // batch52（反馈2）：昵称+@全称两行右对齐，
            // 截断优先保 handle 完整（handle 定宽高
            // 优先级，昵称先截断）。handle 随
            // UnifiedAuthor 进账号缓存，首帧直显。
            VStack(alignment: .trailing, spacing: 1) {
                Text(accountsLoaded
                     ? (author.map {
                         $0.name.isEmpty ? "已登录" : $0.name
                       } ?? "未登录")
                     : "检查中…")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let author,
                   let handle = accountHandleText(platform,
                                                  author: author) {
                    Text(handle)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true,
                                   vertical: false)
                        .layoutPriority(1)
                }
            }
            // batch24（真机反馈3）：昵称后补头像。
            // batch31：本地头像本体优先，冷启首帧直显。
            if let author {
                if let cached = UnifiedAccountCache
                    .avatarImage(platform) {
                    Image(uiImage: cached)
                        .resizable().scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                } else {
                    UnifiedAvatarView(author: author, size: 28)
                }
            }
            if author == nil {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    private func refreshAccounts() async {
        // 顺序微博/贴吧/知乎/X，四平台都查真状态（batch16-d）。
        async let weibo = WeiboProvider().account()
        async let tieba = TiebaProvider().account()
        async let zhihu = ZhihuProvider().account()
        async let x = XProvider().account()
        let accounts = await [weibo, tieba, zhihu, x]
        var authors: [UnifiedPlatform: UnifiedAuthor] = [:]
        for account in accounts {
            if let author = account.author {
                authors[account.platform] = author
            }
        }
        accountAuthors = authors
        accountsLoaded = true
        UnifiedAccountCache.save(authors)
    }

    private func logout(_ platform: UnifiedPlatform) async {
        // 登出走各 Live 服务（清凭据与缓存），失败也刷新状态如实呈现。
        switch platform {
        case .weibo: try? await LiveWeiboCoreService().logout()
        case .zhihu: try? await ZhihuLiveCoreService().logout()
        case .x: try? await LiveXCoreService().logout()
        case .tieba: try? await TiebaLiveCoreService().logout()
        case .rss: break
        }
        await refreshAccounts()
    }
}


/// batch39（补充）：隐私页——显示敏感内容开关
/// 从设置通用区挪入（同存储键，默认关；开后敏感
/// 图片/视频直接显示不遮罩）。
struct PrivacySettingsPage: View {
    @AppStorage(UnifiedFeedSettings.showSensitiveContentKey)
    private var showSensitiveContent = false
    /// batch40（反馈2）：导出/导入数据压缩包。
    @State private var exportURL: URL?
    @State private var showingImporter = false
    @State private var archiveMessage: String?

    var body: some View {
        List {
            Section {
                Toggle("显示敏感内容", isOn: $showSensitiveContent)
            } footer: {
                Text("关时敏感图片/视频模糊遮罩，点按显示；开后直接显示。")
            }
            Section {
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("分享导出压缩包",
                              systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    do {
                        exportURL = try UnifiedDataArchive
                            .makeExportFile()
                        archiveMessage = "压缩包已生成，点上方分享保存"
                    } catch {
                        archiveMessage = "导出失败：\(error.localizedDescription)"
                    }
                } label: {
                    Label("导出所有数据到压缩包",
                          systemImage: "archivebox")
                }
                Button {
                    showingImporter = true
                } label: {
                    Label("从压缩包导入信息",
                          systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("数据")
            } footer: {
                Text("导出含设置、本地关注/收藏/屏蔽/历史、笔记与离线缓存等全部本地数据。压缩包含账号相关信息，请妥善保管。导入覆盖同名数据，完成后重启应用生效。")
            }
        }
        .navigationTitle("隐私")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.zip, .data]) { result in
            switch result {
            case .success(let url):
                do {
                    let count = try UnifiedDataArchive
                        .importArchive(from: url)
                    archiveMessage = "已导入 \(count) 项，重启应用后生效"
                } catch {
                    archiveMessage = "导入失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                archiveMessage = "导入失败：\(error.localizedDescription)"
            }
        }
        .alert("数据", isPresented: Binding(
            get: { archiveMessage != nil },
            set: { if !$0 { archiveMessage = nil } })) {
            Button("好", role: .cancel) { archiveMessage = nil }
        } message: {
            Text(archiveMessage ?? "")
        }
    }
}

/// batch34（反馈4）+ batch59（反馈9/10）：账号与数据页
/// ——同步四项默认关（点赞/关注/收藏/屏蔽默认留
/// 本地），主动开才同步账号；本应用不支持发评论，
/// 无评论同步；浏览记录只存本机，无浏览同步。
struct AccountDataSettingsPage: View {
    @AppStorage(UnifiedSyncSettings.likeKey)
    private var syncLike = false
    @AppStorage(UnifiedSyncSettings.followKey)
    private var syncFollow = false
    @AppStorage(UnifiedSyncSettings.collectKey)
    private var syncCollect = false
    @AppStorage(UnifiedSyncSettings.blockKey)
    private var syncBlock = false

    var body: some View {
        List {
            Section {
                Toggle("点赞同步到账号", isOn: $syncLike)
                Toggle("关注同步到账号", isOn: $syncFollow)
                Toggle("收藏同步到账号", isOn: $syncCollect)
                Toggle("屏蔽同步到账号", isOn: $syncBlock)
            } header: {
                Text("同步（默认留本地）")
            } footer: {
                Text("默认关=只存本机不发平台写请求，点赞/关注/收藏/屏蔽都在本机生效。主动打开后，能同步的项目才会同步到账号。本应用不支持发评论；浏览记录只存本机。")
            }
            Section {
                syncRow("点赞", "微博/贴吧/知乎/X 均可同步")
                syncRow("关注作者", "微博/贴吧/知乎/X 均可同步")
                syncRow("关注话题/吧/问题",
                        "贴吧吧、知乎问题可同步；微博话题/X 标签无接口，始终本地")
                syncRow("收藏",
                        "微博/贴吧/知乎/X 均可同步：开启后收藏进对应平台收藏夹，可在我的收藏查看与删除；本地收藏不自动上传。接口失败会如实提示")
                syncRow("屏蔽人",
                        "微博/X 拉黑可同步；贴吧拉黑接口未确认、失败如实提示；知乎屏蔽存本机名单。本地过滤始终生效")
                syncRow("屏蔽信息/话题", "四平台均本地过滤")
                syncRow("评论", "本应用不支持发评论，只读评论")
                syncRow("浏览记录", "只存本机，不与账号同步")
            } header: {
                Text("目前可同步的项目")
            }
        }
        .navigationTitle("账号与数据")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func syncRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// batch34（反馈4）+ batch39（阶段4）：外观页——
/// 模式白/黑/跟随系统、主题色蓝/黄/深蓝/反色/
/// 自定义 RGB（原生 ColorPicker），改完壳层根
/// preferredColorScheme + tint 即时全局生效；
/// 自定义开屏图同页（batch27 逻辑不变）。
struct AppearanceSettingsPage: View {
    @AppStorage(UnifiedAppearanceStore.modeKey)
    private var modeRaw = UnifiedAppearanceMode.system.rawValue
    @AppStorage(UnifiedAppearanceStore.themeKey)
    private var themeRaw = UnifiedThemeColor.blue.rawValue
    @State private var customColor =
        UnifiedAppearanceStore.customColor
    @State private var splashPickerItem: PhotosPickerItem?
    @State private var hasCustomSplash =
        UserDefaults.standard.bool(forKey: SplashImageStore.customFlagKey)
    @State private var splashMessage: String?

    var body: some View {
        List {
            Section("外观模式") {
                Picker("外观模式", selection: $modeRaw) {
                    ForEach(UnifiedAppearanceMode.allCases,
                            id: \.rawValue) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                // batch40（反馈7）：去胶囊套胶囊——分段
                // 控件行去掉 List 分组白底与内边距，
                // 只剩分段胶囊本身。
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(UnifiedThemeColor.allCases,
                        id: \.rawValue) { theme in
                    themeRow(theme)
                }
                if themeRaw == UnifiedThemeColor.custom.rawValue {
                    ColorPicker("取色", selection: $customColor,
                                supportsOpacity: false)
                        .onChange(of: customColor) { _, color in
                            UnifiedAppearanceStore
                                .saveCustomColor(color)
                        }
                }
            } header: {
                Text("主题色")
            } footer: {
                Text("反色：白主题强调黑、黑主题强调白。自定义 RGB 用系统取色器选色，立即生效。")
            }
            Section("开屏图") {
                PhotosPicker(selection: $splashPickerItem,
                             matching: .images) {
                    Label(hasCustomSplash
                          ? "更换开屏图" : "自定义开屏图",
                          systemImage: "photo.on.rectangle")
                }
                if hasCustomSplash {
                    Button("恢复默认开屏图", role: .destructive) {
                        SplashImageStore.clearCustomImage()
                        hasCustomSplash = false
                        splashMessage = "已恢复默认白底雨燕开屏"
                    }
                }
                if let splashMessage {
                    Text(splashMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: splashPickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(
                    type: Data.self),
                   SplashImageStore.saveCustomImage(data: data) {
                    hasCustomSplash = true
                    splashMessage = "开屏图已保存，下次启动生效"
                } else {
                    splashMessage = "开屏图保存失败，请换一张试试"
                }
                splashPickerItem = nil
            }
        }
    }

    private func themeRow(_ theme: UnifiedThemeColor) -> some View {
        Button {
            themeRaw = theme.rawValue
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(UnifiedAppearanceStore
                        .previewColor(theme))
                    .frame(width: 26, height: 26)
                    .overlay {
                        Circle().strokeBorder(
                            Color.primary.opacity(0.18),
                            lineWidth: 1)
                    }
                Text(theme.label).foregroundStyle(.primary)
                Spacer()
                if themeRaw == theme.rawValue {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.unifiedAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// batch27（反馈7）+ batch36（阶段2）：账号主页即统一
/// 作者页（关注/粉丝/发布/私信/屏蔽），数据 provider 注入。
struct AccountHomePage: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    var body: some View {
        UnifiedAuthorPage(platform: platform, author: author)
            .toolbar(.visible, for: .tabBar)
    }
}

// MARK: - 搜索

/// batch39（反馈3）：平台过滤多选菜单，展开方式与
/// 首页聚合切换一致；batch44 改原生 popover，
/// 勾选不关、可连续多选。默认勾微博/贴吧/
/// 知乎、不勾 X（X 未勾选零请求）；至少保留一个
/// 平台，取消最后一个不生效。
private struct PlatformFilterMenu: View {
    @Binding var selection: Set<UnifiedPlatform>
    let label: String
    // batch44（反馈1）：原生 Menu 内 Toggle 点一下
    // 就关菜单，多选要连续勾选/取消很麻烦。改原生
    // popover（紧凑尺寸强制 popover 形态不转 sheet），
    // 勾选不关闭，点空白/完成才收。
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            // batch57：两个过滤按钮不应用主题色，中性。
            TopBarCircleIcon(
                systemName: "line.3.horizontal.decrease",
                color: .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(label)，已选\(selection.count)个平台")
        .popover(isPresented: $showing,
                 attachmentAnchor: .point(.bottom),
                 arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.headline)
                    .padding(.bottom, 4)
                ForEach(UnifiedPlatform.socialCases,
                        id: \.self) { item in
                    Toggle(item.rawValue, isOn: Binding(
                        get: { selection.contains(item) },
                        set: { on in
                            if on {
                                selection.insert(item)
                            } else if selection.count > 1 {
                                selection.remove(item)
                            }
                        }))
                        .toggleStyle(.switch)
                        .tint(.primary)
                        .padding(.vertical, 4)
                }
                Button("完成") { showing = false }
                    .buttonStyle(.glass)
                    .foregroundStyle(.primary)
                    .tint(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            .padding(16)
            .frame(width: 240)
            .presentationCompactAdaptation(.popover)
        }
    }
}


/// batch76 以 71 为基线：左上汉字「搜索」
/// （只留项①，71 的原生返回按键改汉字，
/// 无返回分支/通知），中间等尺寸搜索栏
/// （与话题/我的同一组件同一调起），
/// 右过滤圆钮。71 搜索展开保留：点搜索栏
/// 聚焦，全屏压暗模糊盖满含顶栏区域
/// （batch77，控件清晰）、搜索栏弹簧
/// 变宽、输入法展开；点压暗区/提交退出
/// 反向收起，返回保留词不调键盘。常驻
/// 历史胶囊描边与热搜双栏前 10 保留。
struct SearchPage: View {
    /// 唯一平台过滤：搜索结果共用（右上过滤钮）。
    @State private var platformFilter: Set<UnifiedPlatform> =
        [.weibo, .tieba, .zhihu]
    @State private var searchQuery = ""
    @State private var submittedQuery = ""
    @State private var submittedFilter: Set<UnifiedPlatform> = [.weibo, .tieba, .zhihu]
    @State private var showingResults = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            SearchContentView()
            .modifier(UnifiedDetailDestinations(enabled: true))
            .toolbar(.visible, for: .tabBar)
            .overlay {
                // batch71 搜索展开 + batch77 补满
                // 顶部：全屏压暗模糊
                // （ultraThinMaterial + 黑 0.35）
                // 盖满含顶栏/状态栏区域（忽略
                // 上下安全区，向上延伸到顶栏
                // 背后），不再在顶栏下留清晰
                // 黑带分界；压暗层挂在内容区、
                // moduleTopBar 的 safeAreaBar
                // 在其上层，左汉字/中间搜索框/
                // 右过滤钮保持清晰不被模糊。
                // 点压暗区退出反向收起并收键盘。
                if searchFocused {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(Color.black.opacity(0.35))
                        .ignoresSafeArea(edges: [.top, .bottom])
                        .contentShape(Rectangle())
                        .onTapGesture {
                            searchFocused = false
                        }
                        .transition(.opacity)
                }
            }
            .animation(ModuleTopBarMetrics.spring,
                       value: searchFocused)
            .moduleTopBar(title: "搜索",
                          capsuleExpanded: searchFocused) {
                TopBarSearchFieldCapsule(
                    placeholder: "搜索用户和信息",
                    text: $searchQuery,
                    focused: $searchFocused,
                    onSubmit: submitSearch)
                .accessibilityLabel("搜索栏")
            } circleButton: {
                PlatformFilterMenu(
                    selection: $platformFilter,
                    label: "平台过滤")
            }
            .navigationDestination(isPresented: $showingResults) {
                UnifiedGlobalSearchPage(
                    query: submittedQuery,
                    platformFilter: submittedFilter)
            }
            .onChange(of: showingResults) { _, showing in
                if !showing, !submittedQuery.isEmpty {
                    // 返回保留词，不自动调键盘（点框才弹）。
                    searchQuery = submittedQuery
                }
            }
        }
    }

    private func submitSearch() {
        let query = searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        submittedQuery = query
        submittedFilter = platformFilter
        showingResults = true
    }
}
