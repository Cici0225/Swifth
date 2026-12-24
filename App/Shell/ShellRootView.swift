import SwiftUI

// 壳层根视图（batch12/bottombar）：原生 TabView minimize 底栏，禁止自绘模拟。
// 前三项去文字、只留图标；搜索 Tab(role:.search) 原样不动。
//
// 写法：Tab(content:label:) 的 label 闭包只放 Image(systemName:)，
// 不放 Text / Label 标题，系统就没有标题可渲染（区别于
// Tab("首页", systemImage:) 的 DefaultTabLabel 标题+图标）。
// 无障碍名靠 Image 上的 accessibilityLabel 保留（首页/关注/我的），
// 真机 VoiceOver 是否如实朗读见同目录 NOTES.md 验证点。
//
// 尺寸：不加 .font / .imageScale / .symbolRenderingMode 人为放大。
// 原生底栏图标（含搜索圆钮的放大镜）由系统按固定 tab 符号规格绘制，
// SwiftUI 没有公开 API 把前三项精确调到与搜索钮同尺寸；
// label 上的 font/imageScale 在普通视图里能改符号大小，
// 但底栏抽取的是符号本身，不保证生效（详见 NOTES.md）。
// 因此最接近「同尺寸」的原生方案就是四项全部交给系统同一套规格绘制，
// 不单方面放大前三项，避免与搜索钮反而拉开差距。

// batch16-a 反馈1：底栏不收缩不在本文件——.onScrollDown 已正确
// 挂在 TabView 上。根因是各 tab 主滚动容器识别（首页/搜索横向
// paging ScrollView 抢占、滚动容器 ignoresSafeArea 脱离安全区），
// 已在 HomePage/UnifiedFeed/ShellTopBar 结构修复：每 tab 一个
// 纵向主滚动容器、底部延伸到浮动底栏下。仍用原生 minimize，
// 不自绘模拟；内容过短不可滚的 tab（如占位页）系统本就不收缩。
struct ShellRootView: View {
    var body: some View {
        TabView {
            Tab {
                HomePage()
            } label: {
                Image(systemName: "house")
                    .accessibilityLabel("首页")
            }
            Tab {
                FollowingPage()
            } label: {
                Image(systemName: "person.2")
                    .accessibilityLabel("关注")
            }
            Tab {
                MyPage()
            } label: {
                Image(systemName: "person.crop.circle")
                    .accessibilityLabel("我的")
            }
            Tab(role: .search) { SearchPage() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
