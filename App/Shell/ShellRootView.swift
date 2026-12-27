import SwiftUI

// 壳层根视图（batch12/bottombar）：原生 TabView minimize 底栏，禁止自绘模拟。
// 前三项去文字、只留图标；搜索 Tab(role:.search)。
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
private struct PushURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShellRootView: View {
    @State private var selection = 0
    /// batch25（反馈8）：双击底栏首页/关注刷新令牌。
    @State private var homeRefreshRequest = 0
    @State private var followingRefreshRequest = 0
    @State private var lastReselectTab: Int? = nil
    /// batch60（反馈8）：推送深链待打开帖/原文。
    @State private var pushPost: UnifiedPost?
    @State private var pushURL: PushURL?
    @State private var lastReselectAt: Date? = nil

    var body: some View {
        TabView(selection: selectionBinding) {
            Tab(value: 0) {
                HomePage(externalRefreshRequest: homeRefreshRequest)
            } label: {
                Image(systemName: "house")
                    .accessibilityLabel("首页")
            }
            Tab(value: 1) {
                FollowingPage(
                    externalRefreshRequest: followingRefreshRequest)
            } label: {
                Image(systemName: "person.2")
                    .accessibilityLabel("话题")
            }
            // batch42（反馈11）：底栏 RSS 订阅模块
            // （今天/未读/收藏/订阅），未读数角标只
            // 反映真实未读（项目宪法）。
            Tab(value: 4) {
                RSSPage()
            } label: {
                Image(systemName: "dot.radiowaves.up.forward")
                    .accessibilityLabel("RSS")
            }
            .badge(RSSStore.shared.unreadCount)
            Tab(value: 2) {
                MyPage()
            } label: {
                Image(systemName: "person.crop.circle")
                    .accessibilityLabel("我的")
            }
            // batch76 回退 batch72：底栏搜索恢复
            // Tab(role:.search)（71 基线），不用
            // iOS 27 prominent 分离圆钮；回收
            // （minimize）动画不变。
            Tab(value: 3, role: .search) {
                SearchPage()
            } label: {
                Image(systemName: "magnifyingglass")
                    .accessibilityLabel("搜索")
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // batch61（反馈1）：底部一行 toast 全局 overlay。
        .overlay { UnifiedToastOverlay() }
        .unifiedSafariLinks()
        // batch40（反馈8）：桌面菜单跳转先回首页 tab，
        // 平台选择由首页消费同一待处理项。
        .onReceive(NotificationCenter.default.publisher(
            for: ShortcutRouter.notification)) { _ in
            selection = 0
        }
        .onAppear {
            if UserDefaults.standard.string(
                forKey: ShortcutRouter.pendingKey) != nil {
                selection = 0
            }
            consumePushDeepLink()
        }
        // batch60（反馈8）：推送点开直达统一详情；
        // 快照缺失回退原文半屏浏览器。
        .onReceive(NotificationCenter.default.publisher(
            for: UnifiedNotificationSettings
                .openNotification)) { _ in
            consumePushDeepLink()
        }
        .sheet(item: $pushPost) { post in
            NavigationStack {
                UnifiedDetailView(
                    post: post,
                    hidesComments: post.id.platform == .rss)
            }
        }
        .sheet(item: $pushURL) { item in
            UnifiedSafariView(url: item.url)
                .presentationDetents([.medium, .large])
        }
        // batch54（反馈3）：每次打开应用刷新 RSS，
        // 抓源提供的矩形图更新头像（缓存图先显）。
        .task { await RSSStore.shared.refreshAll() }
    }

    private func consumePushDeepLink() {
        if let data = UserDefaults.standard.data(
            forKey: UnifiedNotificationSettings.pendingPostKey),
           let post = try? JSONDecoder().decode(
               UnifiedPost.self, from: data) {
            UserDefaults.standard.removeObject(
                forKey: UnifiedNotificationSettings
                    .pendingPostKey)
            pushPost = post
        } else if let raw = UserDefaults.standard.string(
            forKey: UnifiedNotificationSettings.pendingURLKey),
                  let url = URL(string: raw) {
            UserDefaults.standard.removeObject(
                forKey: UnifiedNotificationSettings
                    .pendingURLKey)
            pushURL = PushURL(url: url)
        }
    }

    /// 已选 tab 再次点按经 binding setter 回调：450ms 内
    /// 连点两次同一 tab（首页/关注）触发刷新令牌；
    /// 单击已选 tab 只记录不刷新。顶栏标题双击为并行入口
    /// （HomePage/FollowingPage），两路同效。
    private var selectionBinding: Binding<Int> {
        Binding(
            get: { selection },
            set: { newValue in
                // batch66（定案）：取消再次点按搜索
                // 按钮搜索手势，搜索只从搜索页
                // 常驻搜索框进入。
                if newValue == selection,
                          newValue == 0 || newValue == 1 {
                    let now = Date()
                    if lastReselectTab == newValue,
                       let last = lastReselectAt,
                       now.timeIntervalSince(last) < 0.45 {
                        if newValue == 0 {
                            homeRefreshRequest += 1
                        } else {
                            followingRefreshRequest += 1
                        }
                        lastReselectTab = nil
                        lastReselectAt = nil
                    } else {
                        lastReselectTab = newValue
                        lastReselectAt = now
                    }
                } else {
                    selection = newValue
                    lastReselectTab = nil
                    lastReselectAt = nil
                }
            })
    }
}
