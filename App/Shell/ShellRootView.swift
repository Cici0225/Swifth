import SwiftUI

// 壳层根视图（批次1）：原生 TabView minimize 底栏，
// 首页/关注/我的 + Tab(role:.search)，禁止自绘模拟。
// 替代骨架 PlaceholderPage 版 ShellRootView。

struct ShellRootView: View {
    var body: some View {
        TabView {
            Tab("首页", systemImage: "house") { HomePage() }
            Tab("关注", systemImage: "person.2") { FollowingPage() }
            Tab("我的", systemImage: "person.crop.circle") { MyPage() }
            Tab(role: .search) { SearchPage() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
