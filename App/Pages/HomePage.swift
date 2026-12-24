import SwiftUI

// 四模块页面（2026-12-24 顶栏新方案）：首页/关注/我的/搜索顶栏一致，
// 见 ShellTopBar.swift 与 docs/TOPBAR.md。信息流/详情统一层不动，
// 发布功能已砍。provider 注册恢复批次4 真实实现（批次1b 曾覆盖回占位）。

// MARK: - 横向 paging 容器（胶囊跟手切换）

/// 两页横向 paging，progress 0...1 跟手驱动顶栏胶囊 thumb，
/// 点按胶囊经 scrollTarget 滚页。纵向信息流在页内独立滚动。
struct TopBarPagedContainer<First: View, Second: View>: View {
    @Binding var progress: CGFloat
    @Binding var scrollTarget: Int?
    @ViewBuilder var first: () -> First
    @ViewBuilder var second: () -> Second
    @State private var positionID: Int? = 0

    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    first().frame(width: geo.size.width).id(0)
                    second().frame(width: geo.size.width).id(1)
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $positionID)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x + geometry.contentInsets.leading
            } action: { _, offsetX in
                guard geo.size.width > 0 else { return }
                progress = min(max(offsetX / geo.size.width, 0), 1)
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(ModuleTopBarMetrics.spring) {
                    positionID = target
                }
                scrollTarget = nil
            }
        }
        .ignoresSafeArea(edges: .top)
    }
}

// MARK: - 首页

struct HomePage: View {
    // 顶栏：大字「首页」+ 胶囊推荐/关注跟手切换 + 右聚合切换。
    // 不要搜索框，无发布 + 号。
    @State private var topBar = ModuleTopBarState()
    @State private var selectedTab: PlatformTab = .aggregate
    @State private var pageProgress: CGFloat = 0
    @State private var scrollTarget: Int? = nil
    @State private var showingAggregateSwitch = false

    private var source: AggregateFeedSource {
        AggregateFeedSource(providers: [
            .weibo: WeiboProvider(),
            .tieba: TiebaProvider(),
            .zhihu: ZhihuProvider(),
            .x: XProvider(),
        ])
    }

    var body: some View {
        NavigationStack {
            TopBarPagedContainer(progress: $pageProgress,
                                 scrollTarget: $scrollTarget) {
                feed(mode: .recommend)
            } second: {
                feed(mode: .following)
            }
            .moduleTopBar(title: "首页", state: topBar) {
                TopBarSegmentedCapsule(
                    labels: [FeedMode.recommend.label,
                             FeedMode.following.label],
                    progress: pageProgress
                ) { scrollTarget = $0 }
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
        }
    }

    private func feed(mode: FeedMode) -> some View {
        UnifiedFeedView(
            model: UnifiedFeedModel { [source, selectedTab, mode] in
                if let platform = selectedTab.platform,
                   let provider = source.providers[platform] {
                    return (try? await provider.feed(mode: mode, cursor: nil))
                        ?? FeedPage(degradedNote: "\(platform.rawValue)加载失败")
                }
                return await source.feed(mode: mode)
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
    // 胶囊搜索框「搜索设置项」只搜设置项（即时过滤设置列表，
    // 账号区不受影响），右侧设置圆钮。
    @State private var topBar = ModuleTopBarState()
    @State private var settingsQuery = ""
    @State private var showingSettings = false

    private static let settingItems: [(title: String, icon: String)] = [
        ("账号与数据", "person.crop.circle"),
        ("外观", "paintbrush"),
        ("通知", "bell"),
        ("隐私", "lock"),
        ("离线缓存", "arrow.down.doc"),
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
                        HStack {
                            Text(platform.rawValue)
                            Spacer()
                            Text("未登录").foregroundStyle(.secondary)
                        }
                    }
                }
                Section("设置") {
                    if filteredSettings.isEmpty {
                        Text("没有匹配的设置项")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filteredSettings, id: \.title) { item in
                        Label(item.title, systemImage: item.icon)
                    }
                }
            }
            // 状态栏沉浸（批次9）：与统一流一致。
            .ignoresSafeArea(edges: .top)
            .scrollEdgeEffectStyle(.soft, for: .top)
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
                UnifiedEmptyState(title: "设置", systemImage: "gearshape",
                                  message: "设置批次接入中")
            }
        }
    }
}

// MARK: - 搜索

struct SearchPage: View {
    // 胶囊热榜/话题横向滑动跟手切换，顶部工具栏没有搜索栏；
    // 底栏 search role 点击效果保持现状（ShellRootView 不动）。
    // 右侧圆形为四平台勾选入口（占位），保四模块等宽一致。
    @State private var topBar = ModuleTopBarState()
    @State private var pageProgress: CGFloat = 0
    @State private var scrollTarget: Int? = nil
    @State private var showingPlatformFilter = false

    var body: some View {
        NavigationStack {
            TopBarPagedContainer(progress: $pageProgress,
                                 scrollTarget: $scrollTarget) {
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
                                       progress: pageProgress) {
                    scrollTarget = $0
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
        }
    }
}
