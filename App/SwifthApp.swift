import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications

/// Swifth 入口（批次0骨架）。
/// batch39（阶段4）：外观模式（白/黑/跟随系统）与
/// 主题色在壳层根全局生效（preferredColorScheme +
/// tint），设置页改存储即时刷新整树。
/// batch40（反馈8）：桌面长按上下文菜单四项
/// 聚合/微博/贴吧/知乎（配图标），点按直达首页
/// 对应平台。动态 shortcutItems 每次启动刷新。
final class SwifthAppDelegate: NSObject, UIApplicationDelegate,
    UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.shortcutItems = [
            PlatformTab.aggregate, .weibo, .tieba, .zhihu,
        ].map { tab in
            UIApplicationShortcutItem(
                type: tab.shortcutType,
                localizedTitle: tab.rawValue,
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(
                    systemImageName: tab.shortcutSystemImage),
                userInfo: nil)
        }
        if let item = launchOptions?[.shortcutItem]
            as? UIApplicationShortcutItem {
            ShortcutRouter.handle(type: item.type)
        }
        // batch42（阶段5）：定时推送前台也呈现横幅；
        // 启动时按已存开关/时间重排（改时间/重装后
        // 不丢，关则清掉旧请求）。
        UNUserNotificationCenter.current().delegate = self
        // batch60（反馈8）：注册长按操作类别；
        // 启动刷新预定推送内容（到点准时响）。
        UnifiedNotificationSettings.registerCategories()
        Task { await UnifiedNotificationSettings.reschedule() }
        // batch44（反馈6）：后台刷新热门内容重排
        // 推送（系统调度，不保证准点）；每次启动
        // 重新提交下一次刷新请求。
        Self.scheduleHotRefresh()
        return true
    }

    nonisolated static func scheduleHotRefresh() {
        guard UnifiedNotificationSettings.isEnabled else { return }
        let request = BGAppRefreshTaskRequest(
            identifier: UnifiedNotificationSettings
                .backgroundTaskID)
        // 下一个推送时间前约 15 分钟为最早刷新点；
        // 已过则 1 小时后，系统按使用习惯再调度。
        let now = Date()
        let calendar = Calendar.current
        let next = UnifiedNotificationSettings.times
            .compactMap { time in
                calendar.nextDate(
                    after: now,
                    matching: DateComponents(
                        hour: time.hour, minute: time.minute),
                    matchingPolicy: .nextTime)
            }
            .min()
        request.earliestBeginDate = next.map {
            max($0.addingTimeInterval(-900),
                now.addingTimeInterval(3600))
        } ?? now.addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if let key = notification.request.content
            .userInfo["postKey"] as? String {
            UnifiedNotificationSettings.markSent(key)
        }
        return [.banner, .sound]
    }

    // batch60（反馈8）：点按深链直达详情，长按
    // 收藏/稍后读后台存不打开应用。
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let userInfo = response.notification.request
            .content.userInfo
        let postKey = userInfo["postKey"] as? String
        let postJSON = userInfo["postJSON"] as? String
        let url = userInfo["url"] as? String
        await MainActor.run {
            UnifiedNotificationSettings.handle(
                actionID: actionID, postKey: postKey,
                postJSON: postJSON, url: url)
        }
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        ShortcutRouter.handle(type: shortcutItem.type)
        completionHandler(true)
    }
}

@main
struct SwifthApp: App {
    @UIApplicationDelegateAdaptor(SwifthAppDelegate.self)
    private var appDelegate
    /// batch27（反馈3）：开屏短动画，约 0.9 秒淡出；
    /// 首页在开屏下同步建模读快照，动画为缓存争取时间
    /// 但不阻塞进入（到时必退，不等网络）。
    /// batch39（反馈1）：开屏期间并行预载关注页，
    /// 动画结束前尽量做完（上限 2.2 秒防慢网拖死
    /// 进入；超时也有落盘快照首帧直显无刷新闪）。
    @State private var showingSplash = true
    /// batch80：外部 OPML 文件（分享菜单/文件 App
    /// 用 Swifth 打开）待导入条目与选择页。
    @State private var pendingOPMLPayload:
        OPMLImportPayload?
    @AppStorage(UnifiedAppearanceStore.modeKey)
    private var appearanceModeRaw = UnifiedAppearanceMode.system.rawValue
    @AppStorage(UnifiedAppearanceStore.themeKey)
    private var themeRaw = UnifiedThemeColor.blue.rawValue
    @AppStorage(UnifiedAppearanceStore.customRedKey)
    private var customRed = 0.0
    @AppStorage(UnifiedAppearanceStore.customGreenKey)
    private var customGreen = 0.48
    @AppStorage(UnifiedAppearanceStore.customBlueKey)
    private var customBlue = 1.0

    private var appearanceMode: UnifiedAppearanceMode {
        UnifiedAppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                ShellRootView()
                if showingSplash {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .preferredColorScheme(appearanceMode.colorScheme)
            // batch80：注册为 OPML 打开方式后，外部
            // 点开 .opml 文件直达导入选择页。
            .onOpenURL { url in
                handleExternalOPML(url)
            }
            // batch81：sheet(item:) 原子携带条目，
            // 防选择页拿到旧空数组空白。
            .sheet(item: $pendingOPMLPayload) { payload in
                OPMLImportSelectionView(
                    entries: payload.entries
                ) { _ in }
            }
            .tint(UnifiedAppearanceStore.accent)
            .task {
                // 关注页预载与开屏动画并行；最短 900ms
                // 保动画完整，预载未完最多等到 2.2s。
                let preload = Task {
                    // batch40（反馈3）：关注与搜索页都
                    // 进应用即加载，开屏期间并行预载。
                    async let following: Void =
                        FollowingPreloadStore.shared.preload()
                    async let search: Void =
                        SearchPreloadStore.shared.preload()
                    _ = await (following, search)
                }
                try? await Task.sleep(for: .milliseconds(900))
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { _ = await preload.value }
                    group.addTask {
                        try? await Task.sleep(
                            for: .milliseconds(1300))
                    }
                    _ = await group.next()
                    group.cancelAll()
                }
                withAnimation(.easeOut(duration: 0.3)) {
                    showingSplash = false
                }
            }
        }
        // batch44（反馈6）：后台抓五平台热门重排
        // 推送内容，跑完再排下一次（Scene 修饰符）。
        .backgroundTask(.appRefresh(
            UnifiedNotificationSettings.backgroundTaskID)) {
            await UnifiedNotificationSettings.reschedule()
            SwifthAppDelegate.scheduleHotRefresh()
        }
    }
    /// batch80：读外部 OPML 文件并弹导入选择页。
    private func handleExternalOPML(_ url: URL) {
        guard url.isFileURL,
              ["opml", "xml"].contains(
                url.pathExtension.lowercased())
        else { return }
        let accessed =
            url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url)
        else { return }
        let parsed = RSSFetcher.parseOPML(data)
        guard !parsed.isEmpty else { return }
        showingSplash = false
        DispatchQueue.main.asyncAfter(
            deadline: .now() + 0.45
        ) {
            pendingOPMLPayload = OPMLImportPayload(
                entries: parsed)
        }
    }

}
