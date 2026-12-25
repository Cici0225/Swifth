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
    @ViewBuilder var first: () -> First
    @ViewBuilder var second: () -> Second

    var body: some View {
        Group {
            if selection == 0 {
                first()
            } else {
                second()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(
            DragGesture(minimumDistance: 28)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) * 1.5 else { return }
                    withAnimation(ModuleTopBarMetrics.spring) {
                        if dx < -40 {
                            selection = 1
                        } else if dx > 40 {
                            selection = 0
                        }
                    }
                }
        )
    }
}

// MARK: - 首页

struct HomePage: View {
    // 顶栏：大字「首页」+ 胶囊推荐/关注切换 + 右聚合切换。
    // 不要搜索框，无发布 + 号。
    @State private var topBar = ModuleTopBarState()
    @State private var selectedTab: PlatformTab = .aggregate
    @State private var modeSelection = 0
    @State private var showingAggregateSwitch = false
    /// 推荐/关注模型缓存：切模式只换渲染的流，已加载内容保留。
    @State private var feedModels: [FeedMode: UnifiedFeedModel]

    init() {
        _feedModels = State(initialValue: Self.makeModels(tab: .aggregate))
    }

    private static func makeModels(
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
            (mode, UnifiedFeedModel {
                if let platform = tab.platform,
                   let provider = source.providers[platform] {
                    return (try? await provider.feed(mode: mode,
                                                     cursor: nil))
                        ?? FeedPage(degradedNote: "\(platform.rawValue)加载失败")
                }
                return await source.feed(mode: mode)
            })
        })
    }

    var body: some View {
        NavigationStack {
            TopBarModeContainer(selection: $modeSelection) {
                feed(mode: .recommend)
            } second: {
                feed(mode: .following)
            }
            .moduleTopBar(title: "首页", state: topBar) {
                TopBarSegmentedCapsule(
                    labels: [FeedMode.recommend.label,
                             FeedMode.following.label],
                    progress: CGFloat(modeSelection)
                ) { index in
                    withAnimation(ModuleTopBarMetrics.spring) {
                        modeSelection = index
                    }
                }
            } circleButton: {
                // 不用 Menu：Menu label + glassEffect 在真机截图中
                // 右侧圆形胶囊缺失；改普通 Button（与其余三模块
                // 同构）+ confirmationDialog 选聚合来源。
                Button { showingAggregateSwitch = true } label: {
                    TopBarCircleIcon(systemName: "square.grid.2x2")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("聚合切换，当前\(selectedTab.rawValue)")
            }
            .confirmationDialog("聚合切换",
                                isPresented: $showingAggregateSwitch,
                                titleVisibility: .visible) {
                ForEach(PlatformTab.allCases, id: \.self) { tab in
                    Button(selectedTab == tab
                           ? "\(tab.rawValue) ✓" : tab.rawValue) {
                        selectedTab = tab
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .onChange(of: modeSelection) { _, _ in
                topBar.reset()
            }
            .onChange(of: selectedTab) { _, tab in
                feedModels = Self.makeModels(tab: tab)
                topBar.reset()
            }
        }
    }

    // batch16-d（E-04）：贴吧无关注流接口。顶栏胶囊四模块
    // 一致不动（硬规则），贴吧单选关注页不发请求、不显降级
    // 报错，直接空态；聚合关注流在 AggregateFeedSource 跳过
    // 贴吧（UnifiedAdapters）。
    @ViewBuilder
    private func feed(mode: FeedMode) -> some View {
        if mode == .following, selectedTab == .tieba {
            UnifiedEmptyState(title: "贴吧暂无关注流",
                              systemImage: "person.2.slash",
                              message: "贴吧暂未提供关注流，推荐流照常可用。")
        } else {
            feedList(mode: mode)
        }
    }

    private func feedList(mode: FeedMode) -> some View {
        UnifiedFeedView(
            model: feedModels[mode]
                ?? UnifiedFeedModel {
                    FeedPage(degradedNote: "加载失败")
                },
            onScrollOffset: { topBar.handleScroll(offset: $0) }
        )
        .id("\(selectedTab.rawValue)-\(mode.rawValue)")
    }
}

// MARK: - 关注

struct FollowingPage: View {
    // 胶囊搜索框「搜索贴吧和话题」只搜已关注吧和话题（弹框过滤，
    // 不跳搜索 tab），右侧私信圆钮。
    @State private var topBar = ModuleTopBarState()
    @State private var showingLocalSearch = false
    @State private var showingPrivateMessages = false
    @State private var localQuery = ""

    var body: some View {
        NavigationStack {
            UnifiedFeedView(
                model: UnifiedFeedModel {
                    FeedPage(degradedNote: "关注流批次接入中")
                },
                onScrollOffset: { topBar.handleScroll(offset: $0) }
            )
            .moduleTopBar(title: "关注", state: topBar) {
                TopBarSearchEntryCapsule(placeholder: "搜索贴吧和话题") {
                    showingLocalSearch = true
                }
                .accessibilityLabel("搜索已关注的吧和话题")
            } circleButton: {
                Button { showingPrivateMessages = true } label: {
                    TopBarCircleIcon(systemName: "envelope")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("私信")
            }
            .sheet(isPresented: $showingLocalSearch) {
                NavigationStack {
                    UnifiedEmptyState(title: "搜索贴吧和话题",
                                      systemImage: "magnifyingglass",
                                      message: "已关注吧与话题过滤批次接入中")
                        .toolbar {
                            ToolbarItem(placement: .principal) {
                                ShellTopBarSearchField(
                                    placeholder: "搜索贴吧和话题",
                                    text: $localQuery)
                            }
                        }
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
            .sheet(isPresented: $showingPrivateMessages) {
                UnifiedEmptyState(title: "私信", systemImage: "envelope",
                                  message: "私信批次接入中")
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
    @State private var topBar = ModuleTopBarState()
    @State private var settingsQuery = ""
    @State private var showingSettings = false
    @State private var accountNames: [UnifiedPlatform: String] = [:]
    @State private var accountsLoaded = false
    @State private var loginPlatform: UnifiedPlatform?
    @State private var managePlatform: UnifiedPlatform?

    private static let settingItems: [(title: String, icon: String)] = [
        ("账号与数据", "person.crop.circle"),
        ("外观", "paintbrush"),
        ("通知", "bell"),
        ("隐私", "lock"),
        ("屏蔽设置", "hand.raised"),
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
                        Button {
                            if accountNames[platform] == nil {
                                loginPlatform = platform
                            } else {
                                managePlatform = platform
                            }
                        } label: {
                            HStack {
                                Text(platform.rawValue)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(accountsLoaded
                                     ? (accountNames[platform] ?? "未登录")
                                     : "检查中…")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!accountsLoaded)
                    }
                }
                // 账号下依次四入口（反馈3）。收藏/浏览记录现接
                // 知乎页（ZhihuPages，未登录页内如实报错），
                // 统一层四平台合并随对应批次；我的关注/离线
                // 缓存未接入，如实占位不冒充可达。
                Section {
                    NavigationLink {
                        UnifiedEmptyState(
                            title: "我的关注",
                            systemImage: "person.2",
                            message: "四平台关注列表批次接入中")
                    } label: {
                        Label("我的关注", systemImage: "person.2")
                    }
                    NavigationLink {
                        ZhihuCollectionsPage()
                    } label: {
                        Label("知乎收藏", systemImage: "star")
                    }
                    NavigationLink {
                        ZhihuHistoryPage()
                    } label: {
                        Label("知乎浏览记录",
                              systemImage: "clock.arrow.circlepath")
                    }
                    NavigationLink {
                        UnifiedEmptyState(
                            title: "离线缓存",
                            systemImage: "arrow.down.doc",
                            message: "离线缓存批次接入中")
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
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                topBar.handleScroll(offset: offset)
            }
            .moduleTopBar(title: "我的", state: topBar) {
                TopBarSearchFieldCapsule(placeholder: "搜索设置项",
                                         text: $settingsQuery)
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
                        if filteredSettings.isEmpty {
                            Text("没有匹配的设置项")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(filteredSettings, id: \.title) { item in
                            if item.title == "屏蔽设置" {
                                NavigationLink {
                                    ZhihuBlocklistPage()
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
            }
            .sheet(item: $loginPlatform) { platform in
                AccountLoginHostView(platform: platform) {
                    Task { await refreshAccounts() }
                }
            }
            .confirmationDialog(
                managePlatform.map { "\($0.rawValue)账号" } ?? "账号",
                isPresented: Binding(
                    get: { managePlatform != nil },
                    set: { if !$0 { managePlatform = nil } }),
                titleVisibility: .visible
            ) {
                if let platform = managePlatform {
                    Button("重新登录") {
                        managePlatform = nil
                        loginPlatform = platform
                    }
                    Button("登出", role: .destructive) {
                        managePlatform = nil
                        Task { await logout(platform) }
                    }
                }
                Button("取消", role: .cancel) { managePlatform = nil }
            }
            .task { await refreshAccounts() }
        }
    }

    private func refreshAccounts() async {
        // 顺序微博/贴吧/知乎/X，四平台都查真状态（batch16-d）。
        async let weibo = WeiboProvider().account()
        async let tieba = TiebaProvider().account()
        async let zhihu = ZhihuProvider().account()
        async let x = XProvider().account()
        let accounts = await [weibo, tieba, zhihu, x]
        var names: [UnifiedPlatform: String] = [:]
        for account in accounts {
            if let author = account.author {
                names[account.platform] = author.name.isEmpty ? "已登录" : author.name
            }
        }
        accountNames = names
        accountsLoaded = true
    }

    private func logout(_ platform: UnifiedPlatform) async {
        // 登出走各 Live 服务（清凭据与缓存），失败也刷新状态如实呈现。
        switch platform {
        case .weibo: try? await LiveWeiboCoreService().logout()
        case .zhihu: try? await ZhihuLiveCoreService().logout()
        case .x: try? await LiveXCoreService().logout()
        case .tieba: try? await TiebaLiveCoreService().logout()
        }
        await refreshAccounts()
    }
}

// MARK: - 搜索

struct SearchPage: View {
    // 胶囊热榜/话题切换，顶部工具栏没有搜索栏；
    // 底栏 search role 点击效果保持现状（ShellRootView 不动）。
    // 右侧圆形为四平台勾选入口（占位），保四模块等宽一致。
    @State private var topBar = ModuleTopBarState()
    @State private var modeSelection = 0
    @State private var showingPlatformFilter = false

    var body: some View {
        NavigationStack {
            TopBarModeContainer(selection: $modeSelection) {
                UnifiedFeedView(
                    model: UnifiedFeedModel {
                        FeedPage(degradedNote: "热榜批次接入中")
                    },
                    onScrollOffset: { topBar.handleScroll(offset: $0) }
                )
            } second: {
                UnifiedFeedView(
                    model: UnifiedFeedModel {
                        FeedPage(degradedNote: "话题批次接入中")
                    },
                    onScrollOffset: { topBar.handleScroll(offset: $0) }
                )
            }
            .moduleTopBar(title: "搜索", state: topBar) {
                TopBarSegmentedCapsule(labels: ["热榜", "话题"],
                                       progress: CGFloat(modeSelection)) {
                    index in
                    withAnimation(ModuleTopBarMetrics.spring) {
                        modeSelection = index
                    }
                }
            } circleButton: {
                Button { showingPlatformFilter = true } label: {
                    TopBarCircleIcon(systemName: "line.3.horizontal.decrease")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("平台筛选")
            }
            .sheet(isPresented: $showingPlatformFilter) {
                UnifiedEmptyState(title: "平台筛选",
                                  systemImage: "line.3.horizontal.decrease",
                                  message: "四平台勾选批次接入中")
            }
            .onChange(of: modeSelection) { _, _ in
                topBar.reset()
            }
        }
    }
}
