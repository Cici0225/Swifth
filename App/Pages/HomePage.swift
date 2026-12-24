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
    var body: some View {
        NavigationStack {
            UnifiedFeedView(model: UnifiedFeedModel {
                FeedPage(degradedNote: "关注流批次接入中")
            })
            .navigationTitle("关注")
        }
    }
}

struct MyPage: View {
    var body: some View {
        NavigationStack {
            List {
                Section("账号") {
                    ForEach([UnifiedPlatform.weibo, .tieba, .zhihu, .x], id: \.self) { platform in
                        HStack {
                            Text(platform.rawValue)
                            Spacer()
                            Text("未登录").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Text("账号管理在设置「账号与数据」")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的")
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
