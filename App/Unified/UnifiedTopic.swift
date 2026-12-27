import SwiftUI

// 统一话题/来源页骨架：对照 Swift/App/UnifiedTopic.swift。

/// batch32：本地关注话题（旧 Swift LocalTopicStore 同口径，
/// 按平台分开存）。微博/X 无关注话题/标签列表接口（微博
/// trends 需 OAuth 高级权限、X 无此面），话题卡点「关注」
/// 本地记录，关注页对应区读此列；不冒充平台同步。
enum UnifiedLocalTopicStore {
    private static func key(_ platform: UnifiedPlatform) -> String {
        "shell.localFollowedTopics.\(platform.rawValue).v1"
    }
    /// batch59 补充12/13：话题名归一化——微博
    /// 「#名#」/X「#名」与卡片裸名是同一话题，关注/
    /// 屏蔽/图标存储共用裸名键（此前关注页带 # 进
    /// 话题页与卡片裸名对不上，关注态/固定图失效）。
    /// 贴吧/知乎名含 # 是原名，不剥。
    static func normalizedName(
        _ platform: UnifiedPlatform, _ name: String) -> String {
        switch platform {
        case .weibo, .x:
            return name.trimmingCharacters(
                in: CharacterSet(charactersIn: "#"))
        case .tieba, .zhihu, .rss:
            return name
        }
    }
    static func topics(_ platform: UnifiedPlatform) -> [String] {
        UserDefaults.standard.stringArray(forKey: key(platform)) ?? []
    }
    static func isFollowing(_ platform: UnifiedPlatform, _ name: String) -> Bool {
        let normalized = normalizedName(platform, name)
        return topics(platform).contains {
            normalizedName(platform, $0) == normalized
        }
    }
    @discardableResult
    static func toggle(_ platform: UnifiedPlatform, _ name: String) -> Bool {
        let normalized = normalizedName(platform, name)
        var list = topics(platform)
        if list.contains(where: {
            normalizedName(platform, $0) == normalized
        }) {
            list.removeAll {
                normalizedName(platform, $0) == normalized
            }
            UserDefaults.standard.set(list, forKey: key(platform))
            return false
        }
        list.insert(normalized, at: 0)
        UserDefaults.standard.set(list, forKey: key(platform))
        return true
    }
}

/// batch33（反馈7）：微博话题统计缓存+曝光预取。信息流
/// 曝光停留时预拉阅读/讨论，详情打开同帧显示，不再
/// 打开后才请求。10 分钟 TTL，同名请求合并。
@MainActor
enum UnifiedTopicStatsCache {
    private static var cache: [String: (ref: UnifiedTopicRef, at: Date)] = [:]
    private static var inFlight: [String: Task<UnifiedTopicRef?, Never>] = [:]

    static func lookup(_ name: String) -> UnifiedTopicRef? {
        guard let hit = cache[name],
              Date().timeIntervalSince(hit.at) < 600 else { return nil }
        return hit.ref
    }

    static func fetch(_ name: String) async -> UnifiedTopicRef? {
        if let hit = lookup(name) { return hit }
        if let task = inFlight[name] { return await task.value }
        let task = Task { @MainActor in
            await WeiboProvider().topicStats(name: name)
        }
        inFlight[name] = task
        let result = await task.value
        inFlight[name] = nil
        if let result { cache[name] = (result, Date()) }
        return result
    }

    /// 信息流曝光预取（微博帖带话题时调用，fire-and-forget）。
    /// batch35：全部话题都预取（此前只预取第一个，
    /// 多话题其余进详情才拉、统计慢）。
    static func prefetch(_ post: UnifiedPost) {
        guard post.id.platform == .weibo else { return }
        for topic in post.topics
        where lookup(topic.name) == nil && inFlight[topic.name] == nil {
            let name = topic.name
            Task { @MainActor in _ = await fetch(name) }
        }
    }
}

struct UnifiedTopicPage: View {
    let platform: UnifiedPlatform
    let source: UnifiedSourceRef
    let model: UnifiedFeedModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                UnifiedCachedImage(url: source.avatarURL, tier: .thumb)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading) {
                    Text(source.name).font(.headline)
                    Text(platform.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            UnifiedFeedView(model: model, registerDestinations: false)
        }
        // batch22：话题页头与信息流同底，不留白带。
        .background(UnifiedSurface.feedBackground)
        .navigationTitle(source.name)
        .navigationBarTitleDisplayMode(.inline)
        // batch33（反馈10）：话题信息流底栏必须存在。
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
    }
}

// MARK: - batch16-c 详情话题卡

/// 正文下话题卡：无主题时调用方不渲染（不占位）；统计缺失
/// 隐藏不填 0。
/// - 微博：话题名 + 阅读/讨论（topicHeads 后补）；
/// - X：前几位标签横滑（多卡圆点指示器），副标题=其余标签，
///   只显不可点；
/// - 知乎：问题标题 + 回答/关注；
/// - 贴吧：吧名 + 关注/帖子（暂无数据隐藏），点按进吧。
struct UnifiedTopicCardStrip: View {
    let post: UnifiedPost
    let topics: [UnifiedTopicRef]
    @State private var index = 0
    @State private var followTick = 0

    var body: some View {
        if topics.count > 1 {
            // batch35（反馈6）：多话题只显第一个——数据层
            // 已全量（微博/X 映射+详情统计合并），渲染层
            // 再把 TabView .page 换原生横向分页 ScrollView
            // （scrollTargetBehavior .paging，iOS 17+ 系统
            // 方案）：TabView 嵌详情纵向 ScrollView 时
            // 横滑手势常被纵滚/全屏返回吞掉、翻不到第二
            // 张；横向 ScrollView 与纵滚方向正交原生共存。
            // 每页 containerRelativeFrame 锁一屏宽，圆点
            // 图下自绘行随 scrollPosition 同步。
            VStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(topics.enumerated()),
                                id: \.element.id) { i, topic in
                            card(topic)
                                .containerRelativeFrame(.horizontal)
                                .id(i)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: scrollPositionBinding)
                .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    ForEach(topics.indices, id: \.self) { i in
                        Circle()
                            .fill(i == index
                                  ? Color.primary
                                  : Color.secondary.opacity(0.35))
                            .frame(width: 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(
                    "第 \(index + 1) 个话题，共 \(topics.count) 个")
            }
            .frame(maxWidth: .infinity)
        } else if let topic = topics.first {
            card(topic)
        }
    }

    private var scrollPositionBinding: Binding<Int?> {
        Binding(
            get: { index },
            set: { if let value = $0 { index = value } })
    }

    // batch33（反馈2/4）：话题卡全平台可点进话题流
    // （此前仅贴吧有链接，微博/X/知乎点不进去）；关注钮
    // 移到链接外独立排布，按钮与链接不再互相吞点按。
    // 贴吧关注走真接口（吧关注/取关），微博/X 本地关注。
    @ViewBuilder
    private func card(_ topic: UnifiedTopicRef) -> some View {
        HStack(spacing: 12) {
            NavigationLink {
                destination(topic)
            } label: {
                HStack(spacing: 12) {
                    // batch59 补充12/13：卡片图标同口径——
                    // 固定图 > 原生 > 本帖首图兜底 >
                    // 动态缓存，无图才显平台图标占位。
                    if let avatarURL = cardIconURL(topic) {
                        UnifiedCachedImage(
                            url: avatarURL, tier: .thumb,
                            placeholderSystemImage: "number")
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        Image(systemName: iconName)
                            .font(.title3).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .background(.secondary.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        // batch34（反馈1）：长题截断，关注/
                        // 屏蔽按钮定宽不被挤出/重叠。
                        Text(displayName(topic))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        if let stats = statsLine(topic) {
                            Text(stats).font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let subtitle = topic.subtitle, !subtitle.isEmpty,
                           post.id.platform == .x || statsLine(topic) == nil {
                            Text(subtitle).font(.caption)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(0)
            followButton(topic)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            UnifiedTopicBlockButton(platform: post.id.platform,
                                    name: topic.name)
                .layoutPriority(1)
            Image(systemName: "chevron.right")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UnifiedSurface.insetBackground,
                    in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func destination(_ topic: UnifiedTopicRef) -> some View {
        switch post.id.platform {
        case .tieba:
            if let forumID = topic.rawID.flatMap(Int64.init) {
                UnifiedForumFeedPage(forumID: forumID,
                                     forumName: topic.name,
                                     iconURL: cardIconURL(topic))
            } else {
                UnifiedSearchFeedPage(platform: .tieba,
                                      query: topic.name,
                                      title: topic.name,
                                      topicName: topic.name,
                                      topicIconURL: cardIconURL(topic))
            }
        case .weibo:
            UnifiedSearchFeedPage(platform: .weibo,
                                  query: "#\(topic.name)#",
                                  title: "#\(topic.name)#",
                                  topicName: topic.name,
                                  topicIconURL: cardIconURL(topic))
        case .x:
            UnifiedSearchFeedPage(platform: .x,
                                  query: topic.name,
                                  title: topic.name,
                                  topicName: topic.name,
                                  topicIconURL: cardIconURL(topic))
        case .zhihu:
            UnifiedSearchFeedPage(platform: .zhihu,
                                  query: topic.name,
                                  title: topic.name,
                                  topicName: topic.name,
                                  questionID: topic.rawID,
                                  topicIconURL: cardIconURL(topic))
        case .rss:
            UnifiedSearchFeedPage(platform: .rss,
                                  query: topic.name,
                                  title: topic.name,
                                  topicName: topic.name,
                                  topicIconURL: cardIconURL(topic))
        }
    }

    /// batch59 补充12/13：话题卡图标解析——关注
    /// 固定图优先（不被刷新覆盖），其次原生图标，
    /// 无原生用本帖最靠前一张非敏感图裁切兜底
    /// （超话无原生同此口径，不再宁缺显 #），
    /// 再其次话题页抓到的动态缓存。
    private func cardIconURL(_ topic: UnifiedTopicRef) -> URL? {
        UnifiedTopicIconStore.fixedURL(post.id.platform, topic.name)
            ?? topic.avatarURL
            ?? Self.postFirstImageURL(post)
            ?? UnifiedTopicIconStore.dynamicURL(
                post.id.platform, topic.name)
    }

    /// 帖内最靠前一张可用图（媒体+正文块，敏感
    /// 跳过，视频用封面缩略图）。
    static func postFirstImageURL(_ post: UnifiedPost) -> URL? {
        let blockMedia = (post.bodyBlocks ?? []).compactMap(\.media)
        for media in post.media + blockMedia where !media.isSensitive {
            switch media.kind {
            case .image, .livePhoto:
                return media.displayURL
            case .video:
                if let thumb = media.thumbnailURL { return thumb }
            }
        }
        return nil
    }

    /// batch59 补充12：卡片关注即固定当前图标，
    /// 取消关注清固定恢复动态（同话题页口径）。
    private func applyFollowIconFix(
        _ topic: UnifiedTopicRef, following: Bool) {
        if following {
            if let url = cardIconURL(topic) {
                UnifiedTopicIconStore.setFixed(
                    post.id.platform, topic.name, url: url)
            }
        } else {
            UnifiedTopicIconStore.setFixed(
                post.id.platform, topic.name, url: nil)
        }
    }

    @ViewBuilder
    private func followButton(_ topic: UnifiedTopicRef) -> some View {
        switch post.id.platform {
        case .weibo, .x, .rss:
            // batch32：本地关注话题/标签，关注页对应区显示。
            let following = UnifiedLocalTopicStore.isFollowing(
                post.id.platform, topic.name)
            UnifiedFollowButton(following: following) {
                let now = UnifiedLocalTopicStore.toggle(
                    post.id.platform, topic.name)
                applyFollowIconFix(topic, following: now)
                followTick += 1
            }
            .id(followTick)
        case .tieba:
            // batch36：关注默认留本地，同步开才走吧关注接口。
            if UnifiedSyncSettings.followToAccount {
                TiebaForumFollowButton(
                    forumID: topic.rawID.flatMap(Int64.init) ?? 0,
                    forumName: topic.name,
                    onFollowChanged: {
                        applyFollowIconFix(topic, following: $0)
                    })
            } else {
                localFollowButton(topic)
            }
        case .zhihu:
            // batch34（反馈1）：知乎问题卡此前无关注钮
            // （只有独有区关注问题），补真接口关注/取关；
            // 无 questionID 时本地关注兜底不冒充同步。
            if UnifiedSyncSettings.followToAccount,
               let qid = topic.rawID, !qid.isEmpty {
                ZhihuQuestionFollowButton(
                    questionID: qid,
                    onFollowChanged: {
                        applyFollowIconFix(topic, following: $0)
                    })
            } else {
                localFollowButton(topic)
            }
        }
    }

    private func localFollowButton(_ topic: UnifiedTopicRef) -> some View {
        let following = UnifiedLocalTopicStore.isFollowing(
            post.id.platform, topic.name)
        return UnifiedFollowButton(following: following) {
            let now = UnifiedLocalTopicStore.toggle(
                post.id.platform, topic.name)
            applyFollowIconFix(topic, following: now)
            followTick += 1
        }
        .id(followTick)
    }

    private var iconName: String {
        switch post.id.platform {
        case .weibo, .x: return "number"
        case .zhihu: return "questionmark.circle"
        case .tieba: return "person.3"
        case .rss: return "dot.radiowaves.up.forward"
        }
    }

    private func displayName(_ topic: UnifiedTopicRef) -> String {
        switch post.id.platform {
        case .weibo: return "#\(topic.name)#"
        case .tieba: return "\(topic.name)吧"
        case .x, .zhihu, .rss: return topic.name
        }
    }

    /// 统计行：只拼有值项，全缺失返回 nil 整行隐藏。
    private func statsLine(_ topic: UnifiedTopicRef) -> String? {
        var parts: [String] = []
        if let reads = topic.reads { parts.append("\(Self.compact(reads)) 阅读") }
        if let discussions = topic.discussions {
            parts.append("\(Self.compact(discussions)) 讨论")
        }
        if let answers = topic.answers { parts.append("\(answers) 回答") }
        if let followers = topic.followers { parts.append("\(followers) 关注") }
        if let members = topic.members { parts.append("\(members) 关注") }
        if let posts = topic.posts { parts.append("\(posts) 帖子") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func compact(_ value: Int64) -> String {
        if value >= 100_000_000 {
            return String(format: "%.1f亿", Double(value) / 100_000_000)
        }
        if value >= 10_000 {
            return String(format: "%.1f万", Double(value) / 10_000)
        }
        return "\(value)"
    }
}


/// batch33（反馈2）：贴吧吧关注/取关按钮。成员态真接口
/// 查询（forumMembership），点按走 /c/c/forum/like 与
/// unfavolike；未登录/失败如实提示不假成功。话题卡与
/// 吧页共用。
struct TiebaForumFollowButton: View {
    let forumID: Int64
    let forumName: String
    /// batch59 补充12：关注态变化回调（卡片固定/
    /// 清固定图标用）。
    var onFollowChanged: ((Bool) -> Void)? = nil
    @State private var followed: Bool?
    @State private var busy = false
    @State private var errorMessage: String?

    var body: some View {
        // batch59 补充11：卡片/吧页工具栏同统一关注
        // 组件，不再工具栏 plain 另造样式。
        UnifiedFollowButton(
            following: followed == true, busy: busy) {
            Task { await toggle() }
        }
        .task {
            // batch36：关注默认留本地，不查平台成员态。
            if UnifiedSyncSettings.followToAccount {
                followed = try? await TiebaProvider()
                    .forumFollowed(forumID: forumID,
                                   forumName: forumName)
            } else {
                followed = UnifiedLocalTopicStore.isFollowing(
                    .tieba, forumName)
            }
        }
        .unifiedToastMessage($errorMessage)
    }

    private func toggle() async {
        busy = true
        defer { busy = false }
        let target = !(followed ?? false)
        if !UnifiedSyncSettings.followToAccount {
            UnifiedLocalTopicStore.toggle(.tieba, forumName)
            followed = target
            onFollowChanged?(target)
            return
        }
        do {
            followed = try await TiebaProvider().setForumFollowed(
                forumID: forumID, forumName: forumName,
                followed: target)
            if let followed { onFollowChanged?(followed) }
        } catch {
            errorMessage = "贴吧关注操作失败：\(error.localizedDescription)"
        }
    }
}

/// batch26（反馈7）：详情话题卡进吧页。模型稳定持有、
/// 不重复注册导航目的地（根 feed 一份全栈共用）、
/// 原生侧滑返回、回本页底栏恢复（详情页藏栏）。
struct UnifiedForumFeedPage: View {
    let forumID: Int64
    let forumName: String
    /// batch58（反馈4）：话题卡已加载吧图标透传。
    var iconURL: URL? = nil
    var body: some View {
        // batch53（反馈2）：吧页归入话题类页面统一顶栏。
        UnifiedTopicClassPage(platform: .tieba, name: forumName,
                              query: forumName, forumID: forumID,
                              initialIconURL: iconURL)
    }
}


/// batch34（反馈1）：话题/吧/问题屏蔽钮统一组件（卡片/
/// 话题页头/吧页工具栏共用），再点取消，本地过滤立即
/// 生效；平台无话题屏蔽同步接口，如实本地。
struct UnifiedTopicBlockButton: View {
    let platform: UnifiedPlatform
    let name: String
    @State private var tick = 0

    var body: some View {
        let blocked = UnifiedFilterStore.isTopicBlocked(
            platform, name: name)
        // batch59 补充11：屏蔽同统一 glass 圆钮
        // （此前 plain 图标无玻璃底）。
        UnifiedBlockButton(
            blocked: blocked, kind: .topic,
            accessibilityLabel: blocked
                ? "取消屏蔽该话题" : "屏蔽该话题") {
            // batch48（反馈5/7）：话题卡屏蔽=屏蔽话题，
            // 存记录，信息流立刻移除含话题帖子。
            UnifiedFilterStore.setTopicBlocked(
                platform, name: name, blocked: !blocked)
            tick += 1
        }
        .id(tick)
    }
}

/// batch34（反馈1）：知乎问题关注/取关（真接口）。
/// 状态未知先查真值，查不到点按时再查，绝不盲目 toggle；
/// 失败如实提示不假成功。
struct ZhihuQuestionFollowButton: View {
    let questionID: String
    /// batch59 补充12：关注态变化回调（固定图标用）。
    var onFollowChanged: ((Bool) -> Void)? = nil
    @State private var following: Bool?
    @State private var busy = false
    @State private var errorMessage: String?

    var body: some View {
        // batch59 补充11：同统一关注组件。
        UnifiedFollowButton(
            following: following == true, busy: busy) {
            Task { await toggle() }
        }
        .fixedSize(horizontal: true, vertical: false)
        .task {
            if following == nil {
                following = try? await ZhihuProvider()
                    .questionFollowState(questionID: questionID)
            }
        }
        .unifiedToastMessage($errorMessage)
    }

    private func toggle() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let current: Bool
            if let following {
                current = following
            } else {
                current = try await ZhihuProvider()
                    .questionFollowState(questionID: questionID)
            }
            try await ZhihuProvider().setFollowingQuestion(
                questionID: questionID, following: !current)
            following = !current
            onFollowChanged?(!current)
        } catch {
            errorMessage = "知乎关注问题失败：\(error.localizedDescription)"
        }
    }
}

/// batch34（反馈1）：话题/超话/问题/标签页头——标题截断
/// 留关注+屏蔽按钮（此前进话题页无关注/屏蔽入口）。
/// 微博/X 本地关注，知乎有 questionID 走真接口、无则
/// 本地，贴吧走吧关注真接口（forumID 缺失时本地）。
struct UnifiedTopicHeader: View {
    let platform: UnifiedPlatform
    let name: String
    var questionID: String? = nil
    var forumID: Int64? = nil
    @State private var tick = 0

    var body: some View {
        HStack(spacing: 12) {
            // batch59 补充12/13：话题头图标同解析
            // （固定>动态），无图才 # 占位。
            if let iconURL = UnifiedTopicIconStore.resolvedURL(
                platform, name, native: nil) {
                UnifiedCachedImage(
                    url: iconURL, tier: .thumb,
                    placeholderSystemImage: "number")
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: "number")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10))
            }
            Text(displayName)
                .font(.headline)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            followButton
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            UnifiedTopicBlockButton(platform: platform, name: name)
                .layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UnifiedSurface.feedBackground)
    }

    private var displayName: String {
        switch platform {
        case .weibo: return "#\(name)#"
        case .tieba: return "\(name)吧"
        case .x, .zhihu, .rss: return name
        }
    }

    @ViewBuilder
    private var followButton: some View {
        switch platform {
        case .zhihu:
            if UnifiedSyncSettings.followToAccount,
               let questionID, !questionID.isEmpty {
                ZhihuQuestionFollowButton(questionID: questionID)
            } else {
                localButton
            }
        case .tieba:
            if UnifiedSyncSettings.followToAccount,
               let forumID, forumID != 0 {
                TiebaForumFollowButton(forumID: forumID,
                                       forumName: name)
            } else {
                localButton
            }
        case .weibo, .x, .rss:
            localButton
        }
    }

    private var localButton: some View {
        let following = UnifiedLocalTopicStore.isFollowing(platform, name)
        return UnifiedFollowButton(following: following) {
            let now = UnifiedLocalTopicStore.toggle(platform, name)
            // batch59 补充12：关注固定当前图标/取消清固定。
            if now {
                if let url = UnifiedTopicIconStore.resolvedURL(
                    platform, name, native: nil) {
                    UnifiedTopicIconStore.setFixed(
                        platform, name, url: url)
                }
            } else {
                UnifiedTopicIconStore.setFixed(
                    platform, name, url: nil)
            }
            tick += 1
        }
        .id(tick)
    }
}
