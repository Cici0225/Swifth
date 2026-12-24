import SwiftUI

// 首页：顶栏三段式 + 统一列表。聚合/平台切换经 PlatformTab，
// 数据源批次1为占位 provider，批次2-4 逐个替换注册。

struct HomePage: View {
    @State private var query = ""
    @State private var selectedTab: PlatformTab = .aggregate
    @State private var mode: FeedMode = .recommend

    private var source: AggregateFeedSource {
        AggregateFeedSource(providers: [
            .weibo: PlaceholderProvider(platform: .weibo),
            .tieba: PlaceholderProvider(platform: .tieba),
            .zhihu: PlaceholderProvider(platform: .zhihu),
            .x: PlaceholderProvider(platform: .x),
        ])
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: $mode) {
                    ForEach(FeedMode.allCases, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                UnifiedFeedView(model: UnifiedFeedModel { [source, selectedTab, mode] in
                    if let platform = selectedTab.platform,
                       let provider = source.providers[platform] {
                        return (try? await provider.feed(mode: mode, cursor: nil))
                            ?? FeedPage(degradedNote: "\(platform.rawValue)加载失败")
                    }
                    return await source.feed(mode: mode)
                })
                .id("\(selectedTab.rawValue)-\(mode.rawValue)")
            }
            .modifier(ShellTopBar(query: $query, selectedTab: $selectedTab))
        }
    }
}

struct FollowingPage: View {
    // 对照旧 UnifiedFollowingView：左「关注」/ 中页内搜索假入口
    // 「搜索吧和话题」点开弹框过滤关注吧与本地话题、不跳搜索 tab /
    // 右私信圆钮 envelope。批次1 弹框内容占位，批次2 接关注吧/话题。
    @State private var showingLocalSearch = false
    @State private var showingPrivateMessages = false
    @State private var localQuery = ""

    var body: some View {
        NavigationStack {
            UnifiedFeedView(model: UnifiedFeedModel {
                FeedPage(degradedNote: "关注流批次接入中")
            })
            .navigationTitle("关注")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ShellTopBarSearchEntry(placeholder: "搜索吧和话题") {
                        showingLocalSearch = true
                    }
                    .accessibilityLabel("搜索关注的吧和话题")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingPrivateMessages = true } label: {
                        ShellTopBarCircleIcon(systemName: "envelope")
                    }
                    .accessibilityLabel("私信")
                }
            }
            .sheet(isPresented: $showingLocalSearch) {
                NavigationStack {
                    UnifiedEmptyState(title: "搜索吧和话题",
                                      systemImage: "magnifyingglass",
                                      message: "关注吧与本地话题过滤批次接入中")
                        .toolbar {
                            ToolbarItem(placement: .principal) {
                                ShellTopBarSearchField(placeholder: "搜索吧和话题",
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

struct MyPage: View {
    // 对照旧 MyPageView：左「我的」/ 中真搜索框 placeholder「搜索」
    // 输入即时过滤账号行与入口行（matches: 空=全部，localizedCase-
    // InsensitiveContains）/ 右齿轮圆钮进设置。Swifth 保留原生大标题，
    // 居中搜索框在 toolbar .principal 与大标题共存。
    @State private var myQuery = ""
    @State private var showingSettings = false

    private var query: String {
        myQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func matches(_ texts: String...) -> Bool {
        query.isEmpty || texts.contains {
            $0.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("账号") {
                    ForEach([UnifiedPlatform.weibo, .tieba, .zhihu, .x]
                        .filter { matches($0.rawValue) }, id: \.self) { platform in
                        HStack {
                            Text(platform.rawValue)
                            Spacer()
                            Text("未登录").foregroundStyle(.secondary)
                        }
                    }
                    if matches("添加账号") {
                        Label("添加账号", systemImage: "plus.circle")
                    }
                }
                Section {
                    if matches("关注用户") {
                        Label("关注用户", systemImage: "person.2")
                    }
                    if matches("浏览历史") {
                        Label("浏览历史", systemImage: "clock.arrow.circlepath")
                    }
                    if matches("我的收藏", "收藏") {
                        Label("我的收藏", systemImage: "star")
                    }
                    if matches("离线缓存", "本地保存") {
                        Label("离线缓存", systemImage: "arrow.down.doc")
                    }
                }
                Section {
                    Text("账号管理在设置「账号与数据」")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ShellTopBarSearchField(placeholder: "搜索", text: $myQuery)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: {
                        ShellTopBarCircleIcon(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $showingSettings) {
                UnifiedEmptyState(title: "设置", systemImage: "gearshape",
                                  message: "设置批次接入中")
            }
        }
    }
}

struct SearchPage: View {
    @State private var query = ""
    var body: some View {
        NavigationStack {
            UnifiedEmptyState(title: "搜索", systemImage: "magnifyingglass",
                              message: "四平台勾选搜索批次接入中")
                .searchable(text: $query, prompt: "搜索")
                .navigationTitle("搜索")
        }
    }
}
