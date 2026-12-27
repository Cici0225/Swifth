import SwiftUI
import UIKit
import UserNotifications

// batch60（反馈8）：推送重建（iOS 本地通知）。
// 旧版一条通知塞五平台标题；新版每平台一条、
// 共用 threadIdentifier 锁屏折叠成一组，展开
// 五张卡（标题钩子/副标题平台·作者/正文摘要/
// 首图附件），长按收藏/稍后读/打开，点开深链
// 直达统一详情。保证准时：内容提前抓取、图片
// 前置下载落盘，预定未来 3 个时点的
// UNCalendarNotificationTrigger（到点系统必响，
// 不依赖后台刷新准点）；后台刷新/打开应用时
// 刷新预定内容。夜间时点延到次日 07:45，
// 七天内已送达不重复，没新内容不推不硬凑。

enum UnifiedNotificationSettings {
    static let enabledKey = "notifications.scheduledEnabled"
    static let hourKey = "notifications.scheduledHour"
    static let minuteKey = "notifications.scheduledMinute"
    static let timesKey = "notifications.scheduledTimes"
    static let platformsKey = "notifications.platforms"
    static let sentKey = "notifications.sentKeys.v1"
    static let requestIDPrefix = "swifth.scheduledReminder"
    static let backgroundTaskID = "come.swifth.com.hotrefresh"
    static let categoryID = "swifth.digest"
    static let threadID = "swifth-digest"
    static let openNotification = Notification.Name(
        "UnifiedNotificationOpenPost")
    static let pendingPostKey = "notifications.pendingPostJSON"
    static let pendingURLKey = "notifications.pendingURL"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    static var times: [(hour: Int, minute: Int)] {
        if let data = UserDefaults.standard.data(forKey: timesKey),
           let list = try? JSONDecoder()
               .decode([String].self, from: data),
           !list.isEmpty {
            return list.compactMap { text in
                let parts = text.split(separator: ":")
                guard parts.count == 2,
                      let hour = Int(parts[0]),
                      let minute = Int(parts[1])
                else { return nil }
                return (hour, minute)
            }
        }
        let hour = UserDefaults.standard.object(
            forKey: hourKey) as? Int ?? 9
        let minute = UserDefaults.standard.object(
            forKey: minuteKey) as? Int ?? 0
        return [(hour, minute)]
    }

    static func saveTimes(_ times: [(hour: Int, minute: Int)]) {
        let list = times.map {
            String(format: "%02d:%02d", $0.hour, $0.minute)
        }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: timesKey)
        }
    }

    /// 推送平台选择（默认五平台全开）。
    static var platforms: [UnifiedPlatform] {
        let all: [UnifiedPlatform] =
            [.weibo, .tieba, .zhihu, .x, .rss]
        guard let raw = UserDefaults.standard
            .stringArray(forKey: platformsKey) else { return all }
        let selected = all.filter { raw.contains($0.rawValue) }
        return selected.isEmpty ? all : selected
    }

    static func setPlatform(_ platform: UnifiedPlatform,
                            enabled: Bool) {
        var raw = Set(platforms.map(\.rawValue))
        if enabled { raw.insert(platform.rawValue) }
        else { raw.remove(platform.rawValue) }
        UserDefaults.standard.set(
            Array(raw), forKey: platformsKey)
    }

    /// 注册长按操作：收藏/稍后读后台存不打开
    /// 应用，打开前台深链。启动时调用。
    static func registerCategories() {
        let save = UNNotificationAction(
            identifier: "swifth.save", title: "收藏",
            options: [])
        let later = UNNotificationAction(
            identifier: "swifth.readLater", title: "稍后读",
            options: [])
        let open = UNNotificationAction(
            identifier: "swifth.open", title: "打开",
            options: [.foreground])
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: [save, later, open],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "Swifth 简报",
            categorySummaryFormat: "%u 条新动态",
            options: [])
        UNUserNotificationCenter.current()
            .setNotificationCategories([category])
    }

    // MARK: 去重（七天已送达）

    private static func sentKeys() -> [String: Double] {
        UserDefaults.standard.dictionary(forKey: sentKey)?
            .compactMapValues { $0 as? Double } ?? [:]
    }

    static func markSent(_ key: String) {
        var sent = sentKeys()
        sent[key] = Date().timeIntervalSince1970
        let cutoff = Date().addingTimeInterval(-7 * 86400)
            .timeIntervalSince1970
        sent = sent.filter { $0.value > cutoff }
        UserDefaults.standard.set(sent, forKey: sentKey)
    }

    private static func recentlySent(_ key: String) -> Bool {
        guard let at = sentKeys()[key] else { return false }
        return Date().timeIntervalSince1970 - at < 7 * 86400
    }

    // MARK: 内容抓取

    private struct DigestItem {
        var post: UnifiedPost
        var title: String
        var subtitle: String
        var body: String
        var imageURL: URL?
    }

    private static func clean(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func truncated(_ text: String,
                                  limit: Int) -> String {
        let value = clean(text)
        guard value.count > limit else { return value }
        return String(value.prefix(limit)) + "…"
    }

    private static func item(for post: UnifiedPost) -> DigestItem {
        let bodyText = clean(post.body.plainText)
        let hook = [post.title, post.article?.title]
            .compactMap { $0 }.first { !clean($0).isEmpty }
            ?? bodyText
        var subtitle = post.id.platform.rawValue
        if !post.author.name.isEmpty {
            subtitle += " · \(post.author.name)"
        }
        let summarySource = bodyText.isEmpty
            ? (post.article?.summary ?? hook) : bodyText
        return DigestItem(
            post: post,
            title: truncated(hook, limit: 22),
            subtitle: truncated(subtitle, limit: 20),
            body: truncated(summarySource, limit: 68),
            imageURL: post.media.first?.displayURL
                ?? post.article?.coverURL)
    }

    /// 单平台候选帖（推荐流前几条，去七天已推）；
    /// 6 秒超时降级空，不阻塞整批。RSS 刷新后
    /// 取未读优先。
    @MainActor
    private static func candidates(
        _ platform: UnifiedPlatform) async -> [UnifiedPost]
    {
        if platform == .rss {
            await RSSStore.shared.refreshAll()
            let unread = RSSStore.shared
                .recentArticles(unreadOnly: true)
            let articles = unread.isEmpty
                ? RSSStore.shared.recentArticles() : unread
            return articles.prefix(4).map(\.unifiedPost)
                .filter { !recentlySent($0.id.key) }
        }
        let provider = UnifiedProviderRegistry
            .provider(for: platform)
        let posts = await withTaskGroup(
            of: [UnifiedPost].self) { group in
            group.addTask {
                (try? await provider.feed(
                    mode: .recommend, cursor: nil))?.posts ?? []
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(6))
                return []
            }
            let first = await group.next() ?? []
            group.cancelAll()
            return first
        }
        return posts
            .filter { $0.id.platform == platform }
            .filter { !recentlySent($0.id.key) }
            .prefix(4).map { $0 }
    }

    /// 首图下载裁切压缩：长边 ≤1200、JPEG 质量
    /// 逐档降到 ≤800KB，落 Caches 独立目录；
    /// 失败回 nil 降级纯文本。
    private static func attachment(
        for item: DigestItem, slot: Int) async
        -> UNNotificationAttachment?
    {
        guard let url = item.imageURL,
              url.scheme == "https" || url.scheme == "http"
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared
            .data(for: request),
              let image = UIImage(data: data)
        else { return nil }
        let maxSide: CGFloat = 1200
        let scale = min(1, maxSide / max(
            image.size.width, image.size.height))
        let size = CGSize(
            width: max(1, image.size.width * scale),
            height: max(1, image.size.height * scale))
        let resized = UIGraphicsImageRenderer(size: size)
            .image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        var jpeg: Data?
        for quality in [0.82, 0.7, 0.55, 0.4] {
            if let data = resized.jpegData(
                compressionQuality: quality),
               data.count <= 800_000 {
                jpeg = data
                break
            }
            jpeg = resized.jpegData(compressionQuality: quality)
        }
        guard let jpeg else { return nil }
        let dir = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(
                "NotificationAttachments", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        let name = "\(item.post.id.platform.rawValue)-\(slot)-\(abs(item.post.id.key.hashValue)).jpg"
        let file = dir.appendingPathComponent(name)
        guard (try? jpeg.write(to: file, options: .atomic)) != nil
        else { return nil }
        return try? UNNotificationAttachment(
            identifier: name, url: file, options: nil)
    }

    /// 未来时点：各推送时间下一发生时刻起排
    /// 3 个；夜间（23:00–07:30）延到 07:45。
    private static func upcomingSlots(count: Int = 3) -> [Date] {
        let calendar = Calendar.current
        let now = Date()
        var slots: [Date] = []
        var dayOffset = 0
        while slots.count < count, dayOffset < 7 {
            for time in times {
                var components = calendar.dateComponents(
                    [.year, .month, .day],
                    from: calendar.date(
                        byAdding: .day, value: dayOffset,
                        to: now) ?? now)
                components.hour = time.hour
                components.minute = time.minute
                components.second = 0
                guard var date = calendar.date(
                    from: components) else { continue }
                if time.hour >= 23 || time.hour < 7
                    || (time.hour == 7 && time.minute < 30) {
                    // 夜间不推，延到次日（凌晨则当日）07:45。
                    let base = time.hour >= 23
                        ? calendar.date(
                            byAdding: .day, value: 1, to: date)
                            ?? date
                        : date
                    var morning = calendar.dateComponents(
                        [.year, .month, .day], from: base)
                    morning.hour = 7
                    morning.minute = 45
                    date = calendar.date(from: morning) ?? date
                }
                if date > now.addingTimeInterval(5) { // batch61:近时点不跳过
                    slots.append(date)
                }
            }
            dayOffset += 1
        }
        return Array(Set(slots)).sorted().prefix(count)
            .map { $0 }
    }

    /// 重排：关则移除全部；开则抓内容预定未来
    /// 3 个时点（每时点每选中平台一条、分组
    /// 折叠）。没新内容不排空报。返回提示文案。
    /// batch61（反馈3）：重排串行化——开关/改时间/
    /// 启动/后台多入口并发重排此前互相 removePending
    /// 把对方刚排的删掉，定了没反应。进行中再来
    /// 只记待重跑，当前轮完再跑一轮。
    @MainActor private static var rescheduling = false
    @MainActor private static var reschedulePending = false

    @discardableResult
    @MainActor
    static func reschedule(fetchHot: Bool = true) async -> String? {
        if rescheduling {
            reschedulePending = true
            return "正在排推送…"
        }
        rescheduling = true
        defer { rescheduling = false }
        var message = await rescheduleOnce(fetchHot: fetchHot)
        while reschedulePending {
            reschedulePending = false
            message = await rescheduleOnce(fetchHot: true)
        }
        return message
    }

    @discardableResult
    @MainActor
    private static func rescheduleOnce(
        fetchHot: Bool = true) async -> String? {
        registerCategories()
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(
            withIdentifiers: pending.map(\.identifier).filter {
                $0.hasPrefix(requestIDPrefix)
            })
        guard isEnabled else { return nil }
        let granted = (try? await center.requestAuthorization(
            options: [.alert, .sound, .badge])) ?? false
        guard granted else {
            return "通知权限未开启，请在下方权限区去系统设置允许 Swifth 通知"
        }
        guard fetchHot else { return nil }
        let selected = platforms
        var byPlatform: [UnifiedPlatform: [DigestItem]] = [:]
        await withTaskGroup(
            of: (UnifiedPlatform, [DigestItem]).self) { group in
            for platform in selected {
                group.addTask { // batch60编译修:去@MainActor标注避隔离检查器bug
                    (platform, await candidates(platform)
                        .map(item(for:)))
                }
            }
            for await (platform, items) in group {
                byPlatform[platform] = items
            }
        }
        let slots = upcomingSlots()
        var scheduled = 0
        for (slotIndex, slot) in slots.enumerated() {
            for platform in selected {
                // batch61（反馈3）：抓不到内容也必须有
                // 预定——此前没候选整时点不排，定了
                // 没反应。无候选降级平台简报占位，
                // 点开进应用看最新，内容后到时重排
                // 会以真帖替换（同 identifier 覆盖）。
                let items = byPlatform[platform] ?? []
                let digest = slotIndex < items.count
                    ? items[slotIndex] : nil
                let content = UNMutableNotificationContent()
                content.title = digest.map {
                    $0.title.isEmpty
                        ? "\(platform.rawValue)新动态" : $0.title
                } ?? "\(platform.rawValue)简报"
                content.subtitle = digest?.subtitle
                    ?? platform.rawValue
                content.body = digest?.body
                    ?? "打开 Swifth 查看最新动态"
                content.sound = .default
                content.threadIdentifier = threadID
                content.categoryIdentifier = categoryID
                content.summaryArgument = platform.rawValue
                content.summaryArgumentCount = 1
                var info: [String: Any] = [
                    "platform": platform.rawValue,
                ]
                if let digest {
                    info["postKey"] = digest.post.id.key
                    if let data = try? JSONEncoder()
                        .encode(digest.post) {
                        info["postJSON"] =
                            data.base64EncodedString()
                    }
                    if let url = canonicalURL(digest.post) {
                        info["url"] = url.absoluteString
                    }
                }
                content.userInfo = info
                if let digest,
                   let attachment = await attachment(
                    for: digest, slot: slotIndex) {
                    content.attachments = [attachment]
                }
                let components = Calendar.current
                    .dateComponents(
                        [.year, .month, .day, .hour, .minute],
                        from: slot)
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: components, repeats: false)
                let request = UNNotificationRequest(
                    identifier: "\(requestIDPrefix).\(slotIndex).\(platform.rawValue)",
                    content: content, trigger: trigger)
                if (try? await center.add(request)) != nil {
                    scheduled += 1
                }
            }
        }
        if scheduled == 0 {
            return "推送预定失败，请检查通知权限后重试"
        }
        let next = slots.first.map {
            $0.formatted(date: .abbreviated, time: .shortened)
        } ?? ""
        return "已预定 \(scheduled) 条，下次推送 \(next)"
    }

    static func canonicalURL(_ post: UnifiedPost) -> URL? {
        let raw = post.id.rawID
        switch post.id.platform {
        case .rss:
            return post.source?.rawID.flatMap(URL.init(string:))
        case .weibo:
            return URL(string: "https://weibo.com/detail/\(raw)")
        case .x:
            return URL(string:
                "https://x.com/i/status/\(XProvider.originalID(from: post.id))")
        case .tieba:
            return URL(string: "https://tieba.baidu.com/p/\(raw)")
        case .zhihu:
            let parts = raw.split(separator: ":", maxSplits: 1)
                .map(String.init)
            guard parts.count == 2 else { return nil }
            switch parts[0] {
            case "answer":
                if let q = post.questionID, !q.isEmpty {
                    return URL(string:
                        "https://www.zhihu.com/question/\(q)/answer/\(parts[1])")
                }
                return URL(string:
                    "https://www.zhihu.com/answer/\(parts[1])")
            case "question":
                return URL(string:
                    "https://www.zhihu.com/question/\(parts[1])")
            case "article":
                return URL(string:
                    "https://www.zhihu.com/p/\(parts[1])")
            case "pin":
                return URL(string:
                    "https://www.zhihu.com/pin/\(parts[1])")
            case "zvideo":
                return URL(string:
                    "https://www.zhihu.com/zvideo/\(parts[1])")
            default:
                return nil
            }
        }
    }

    /// 通知点按/长按动作处理（AppDelegate 转发）。
    @MainActor
    // 只收 Sendable 字符串：userInfo 字典跨隔离
    // 传递触发 Swift 6 sending 检查（batch60 编译修）。
    static func handle(actionID: String, postKey: String?,
                       postJSON: String?, url: String?) {
        if let postKey {
            markSent(postKey)
        }
        let post = postJSON
            .flatMap { Data(base64Encoded: $0) }
            .flatMap {
                try? JSONDecoder().decode(
                    UnifiedPost.self, from: $0)
            }
        switch actionID {
        case "swifth.save":
            if let post {
                UnifiedLocalStore.shared.setFavorite(
                    post, favorited: true)
                UnifiedLocalFavorites.setCollected(
                    post.id, collected: true)
            }
        case "swifth.readLater":
            if let post {
                UnifiedLocalStore.shared.saveOffline(
                    post: post, comments: [])
            }
        default:
            // 打开/点按：深链直达详情；帖快照缺失
            // 回退原文半屏浏览器（壳层消费）。
            if let post,
               let data = try? JSONEncoder().encode(post) {
                UserDefaults.standard.set(
                    data, forKey: pendingPostKey)
                UserDefaults.standard.removeObject(
                    forKey: pendingURLKey)
            } else if let url {
                UserDefaults.standard.set(
                    url, forKey: pendingURLKey)
                UserDefaults.standard.removeObject(
                    forKey: pendingPostKey)
            }
            NotificationCenter.default.post(
                name: openNotification, object: nil)
        }
        // 送达后补排下一轮，保证后续时点不断档。
        Task { await reschedule() }
    }
}

struct NotificationSettingsPage: View {
    @AppStorage(UnifiedNotificationSettings.enabledKey)
    private var enabled = false
    @State private var times: [Date] =
        UnifiedNotificationSettings.times.map { time in
            var components = DateComponents()
            components.hour = time.hour
            components.minute = time.minute
            return Calendar.current.date(from: components)
                ?? Date()
        }
    @State private var selectedPlatforms: Set<String> =
        Set(UnifiedNotificationSettings.platforms
            .map(\.rawValue))
    @State private var message: String?
    @State private var isApplying = false
    @State private var notificationStatus = "检查中…"
    @State private var pendingCount = 0
    @State private var nextPushText = "未预定"
    @Environment(\.scenePhase) private var scenePhase

    private var backgroundStatus: String {
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: return "已开启"
        case .denied: return "已关闭"
        case .restricted: return "受限制（低电量/家长控制等）"
        @unknown default: return "未知"
        }
    }

    var body: some View {
        List {
            Section {
                Toggle("定时推送", isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        Task { await apply() }
                    }
                if enabled {
                    ForEach(times.indices, id: \.self) { index in
                        DatePicker(
                            "推送时间 \(index + 1)",
                            selection: $times[index],
                            displayedComponents: .hourAndMinute)
                            .onChange(of: times[index]) {
                                _, _ in
                                saveTimes()
                                Task { await apply() }
                            }
                            .swipeActions(edge: .trailing) {
                                if times.count > 1 {
                                    Button("删除",
                                           role: .destructive) {
                                        times.remove(at: index)
                                        saveTimes()
                                        Task { await apply() }
                                    }
                                }
                            }
                    }
                    Button {
                        times.append(Date())
                        saveTimes()
                        Task { await apply() }
                    } label: {
                        Label("添加推送时间",
                              systemImage: "plus.circle")
                    }
                    HStack(spacing: 8) {
                        presetButton("早报 8:00", hour: 8)
                        presetButton("午报 12:30", hour: 12,
                                     minute: 30)
                        presetButton("晚报 20:00", hour: 20)
                    }
                }
            } header: {
                Text("推送时间")
            } footer: {
                Text("内容提前抓取预定，到点准时推送（不依赖后台刷新准点）；夜间时点延到早上 7:45。左滑删时间，至少保留一个。")
            }
            if enabled {
                Section {
                    ForEach(
                        [UnifiedPlatform.weibo, .tieba,
                         .zhihu, .x, .rss],
                        id: \.rawValue) { platform in
                        Toggle(platform.rawValue, isOn: Binding(
                            get: {
                                selectedPlatforms
                                    .contains(platform.rawValue)
                            },
                            set: { value in
                                if value {
                                    selectedPlatforms
                                        .insert(platform.rawValue)
                                } else if selectedPlatforms
                                    .count > 1 {
                                    selectedPlatforms
                                        .remove(platform.rawValue)
                                }
                                UnifiedNotificationSettings
                                    .setPlatform(
                                        platform, enabled: value)
                                Task { await apply() }
                            }))
                    }
                } header: {
                    Text("推送平台")
                } footer: {
                    Text("每平台一条，锁屏折叠成一组简报；长按可收藏、稍后读，点开直达帖子。至少保留一个平台。")
                }
            }
            Section {
                LabeledContent("已预定",
                               value: "\(pendingCount) 条")
                LabeledContent("下次推送", value: nextPushText)
                LabeledContent("通知权限",
                               value: notificationStatus)
                LabeledContent("后台刷新",
                               value: backgroundStatus)
                Button("去系统设置开启") {
                    if let url = URL(string:
                        UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            } header: {
                Text("需要的权限")
            } footer: {
                Text("通知权限：没有它推送无法显示。后台刷新：用于在推送时间前更新预定内容，让简报更新鲜；关闭也能准时推送，只是内容可能是上次打开应用时抓的。")
            }
            if isApplying {
                Section {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在抓取各平台新动态…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let message {
                Section {
                    Text(message).font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("通知")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshStatus() }
            }
        }
    }

    private func presetButton(_ title: String, hour: Int,
                              minute: Int = 0) -> some View {
        Button(title) {
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            if let date = Calendar.current
                .date(from: components),
               !times.contains(where: {
                   Calendar.current.component(.hour, from: $0)
                       == hour
                       && Calendar.current.component(
                           .minute, from: $0) == minute
               }) {
                times.append(date)
                saveTimes()
                Task { await apply() }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func refreshStatus() async {
        // batch61（反馈3）：自检——已预定条数与
        // 下次触发时间，定了没反应可直接看这里。
        let pending = await UNUserNotificationCenter.current()
            .pendingNotificationRequests()
            .filter {
                $0.identifier.hasPrefix(
                    UnifiedNotificationSettings.requestIDPrefix)
            }
        pendingCount = pending.count
        let next = pending.compactMap {
            ($0.trigger as? UNCalendarNotificationTrigger)?
                .nextTriggerDate()
        }.min()
        nextPushText = next?.formatted(
            date: .abbreviated, time: .shortened) ?? "未预定"
        let settings = await UNUserNotificationCenter
            .current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            notificationStatus = "已开启"
        case .denied:
            notificationStatus = "已关闭"
        case .notDetermined:
            notificationStatus = "尚未询问（打开推送时询问）"
        @unknown default:
            notificationStatus = "未知"
        }
    }

    private func saveTimes() {
        UnifiedNotificationSettings.saveTimes(times.map {
            let parts = Calendar.current.dateComponents(
                [.hour, .minute], from: $0)
            return (parts.hour ?? 9, parts.minute ?? 0)
        })
    }

    private func apply() async {
        isApplying = true
        message = await UnifiedNotificationSettings.reschedule()
        await refreshStatus()
        isApplying = false
    }
}
