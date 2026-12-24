import SwiftUI

/// 壳层根视图：系统原生 TabView 底栏（液态玻璃基线）。
/// 首页/关注/我的胶囊 + Tab(role: .search) 搜索圆钮，
/// tabBarMinimizeBehavior(.onScrollDown) 收缩全由系统提供，
/// 禁止自绘模拟底栏/玻璃（见 AGENTS.md）。
struct ShellRootView: View {
    var body: some View {
        TabView {
            Tab("首页", systemImage: "house") {
                PlaceholderPage(title: "首页")
            }
            Tab("关注", systemImage: "person.2") {
                PlaceholderPage(title: "关注")
            }
            Tab("我的", systemImage: "person.crop.circle") {
                PlaceholderPage(title: "我的")
            }
            Tab(role: .search) {
                PlaceholderPage(title: "搜索", searchable: true)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
