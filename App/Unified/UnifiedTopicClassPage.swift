import SwiftUI

// batch53（反馈2）：话题类页面统一顶栏。微博话题/
// 贴吧吧/知乎问题/X 标签同构：导航行只返回、信息行
// 图标64+标题三档+数据行+关注/屏蔽上下叠放、热门/
// 最新长胶囊横滑、72pt 跟手收缩合并一排。材质同
// 首页顶栏：无全宽底、soft 渐隐、控件各自玻璃。

enum UnifiedTopicSort: Int, CaseIterable {
    case hot, latest
    var title: String { self == .hot ? "热门" : "最新" }
}

/// batch58：横滑跟手进度隔离盒——滚动逐帧只失效
/// 分段胶囊，不连带双 feed/顶栏重绘（残影根因之一，
/// 同 feed offsetBox 口径）。
@MainActor
@Observable
final class UnifiedTopicPagingProgress {
    var value: CGFloat = 0
}

/// 话题图标存储（batch59 补充12/13，四平台同口径）：
/// 原生图标优先，无原生抓信息流最靠前一张可用图
/// 裁切为动态图标（刷新更新）；关注后固定（刷新不
/// 覆盖）；自定义头图（关注页编辑）最优先，由调用
/// 方在 fixed 之上叠。失败不写负缓存：dynamic/fixed
/// 只存验证下载成功的 URL，抓不到下次刷新再试。
/// 键用归一化裸名（微博/X 剥 #），旧带 # 键读时
/// 兜底、写时迁移清除。
enum UnifiedTopicIconStore {
    private static let dynamicKey = "topic.icon.dynamic.v1"
    private static let fixedKey = "topic.icon.fixed.v1"
    private static func key(_ platform: UnifiedPlatform,
                            _ name: String) -> String {
        "\(platform.rawValue)|\(UnifiedLocalTopicStore.normalizedName(platform, name))"
    }
    private static func legacyKey(_ platform: UnifiedPlatform,
                                  _ name: String) -> String {
        "\(platform.rawValue)|\(name)"
    }
    private static func dict(_ k: String) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: k)
            as? [String: String] ?? [:]
    }
    private static func lookup(_ storageKey: String,
                               _ platform: UnifiedPlatform,
                               _ name: String) -> URL? {
        let d = dict(storageKey)
        return (d[key(platform, name)] ?? d[legacyKey(platform, name)])
            .flatMap(URL.init(string:))
    }
    private static func store(_ storageKey: String,
                              _ platform: UnifiedPlatform,
                              _ name: String, url: URL?) {
        var d = dict(storageKey)
        d.removeValue(forKey: legacyKey(platform, name))
        if let url {
            d[key(platform, name)] = url.absoluteString
        } else {
            d.removeValue(forKey: key(platform, name))
        }
        UserDefaults.standard.set(d, forKey: storageKey)
    }
    static func dynamicURL(_ platform: UnifiedPlatform,
                           _ name: String) -> URL? {
        lookup(dynamicKey, platform, name)
    }
    static func setDynamic(_ platform: UnifiedPlatform,
                           _ name: String, url: URL) {
        store(dynamicKey, platform, name, url: url)
    }
    static func fixedURL(_ platform: UnifiedPlatform,
                         _ name: String) -> URL? {
        lookup(fixedKey, platform, name)
    }
    static func setFixed(_ platform: UnifiedPlatform,
                         _ name: String, url: URL?) {
        store(fixedKey, platform, name, url: url)
    }
    /// 展示解析：固定 > 原生 > 动态（自定义头图由
    /// 调用方再叠最上）。话题卡/关注块/话题头共用。
    static func resolvedURL(_ platform: UnifiedPlatform,
                            _ name: String,
                            native: URL?) -> URL? {
        fixedURL(platform, name) ?? native
            ?? dynamicURL(platform, name)
    }
}

/// 标题三档（与 Gemini 定案）：框 206×42，1–7 字
/// 28pt 一行、8–9 字 22pt 一行、10–24 字 16pt
/// 两行行高 21、≥25 字省略；英文数字半字折算。
struct UnifiedTopicTitleText: View {
    let name: String
    /// batch55（反馈4）：返回同排后标题框收窄。
    var width: CGFloat = 206
    static func weightedCount(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) {
            $0 + ($1.isASCII ? 0.5 : 1)
        }
    }
    var body: some View {
        let count = Self.weightedCount(name)
        if count <= 7 {
            Text(name)
                .font(.system(size: 28, weight: .semibold))
                .lineLimit(1)
                .frame(width: width, height: 42, alignment: .leading)
        } else if count <= 9 {
            Text(name)
                .font(.system(size: 22, weight: .semibold))
                .lineLimit(1)
                .frame(width: width, height: 42, alignment: .leading)
        } else {
            Text(name)
                .font(.system(size: 16, weight: .semibold))
                .lineSpacing(5)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(width: width, height: 42, alignment: .leading)
        }
    }
}

struct UnifiedTopicClassPage: View {
    let platform: UnifiedPlatform
    let name: String
    let query: String
    var questionID: String? = nil
    var forumID: Int64? = nil
    /// batch58（反馈4）：入口已加载的话题图标透传
    /// （话题卡/关注块），首帧直显不重抓占位。
    var initialIconURL: URL? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var sort: UnifiedTopicSort = .hot
    @State private var hotModel: UnifiedFeedModel
    @State private var latestModel: UnifiedFeedModel
    @State private var pageAssets = UnifiedArtworkAssets.fallback
    @Environment(\.colorScheme) private var systemScheme
    /// batch61（反馈6）：取色跟随系统深浅解析。
    private var resolvedAssets: UnifiedArtworkAssets {
        pageAssets.resolved(for: systemScheme)
    }
    @State private var statsLine: String?
    /// batch59 补充12/13：原生图标候选（未验证）与
    /// 验证成功后的原生/首图。候选下载失败继续往下
    /// 找后续帖子图，不定格 # 占位、不写负缓存。
    @State private var nativeCandidateURL: URL?
    @State private var verifiedNativeURL: URL?
    @State private var firstImageURL: URL?
    /// 图标解析代次（防旧任务覆盖新结果）与上次
    /// 尝试的候选集指纹（同集不重复抓，刷新强制重试）。
    @State private var iconGeneration = 0
    @State private var iconAttemptKey: String?
    @State private var followTick = 0
    /// batch58：横滑分页同首页推荐/关注——scrollID
    /// 状态真值 + paging 跟手吸附 + 进度驱动分段。
    @State private var scrollID: Int? = 0
    @State private var pagingProgress = UnifiedTopicPagingProgress()
    /// batch59（反馈5）：外层纵向 ScrollView 是本页
    /// 主滚动容器（顶栏+胶囊随纵滚、不收缩），底栏
    /// 登记跟它走；帖子区横向分页在容器内，高度按
    /// 当前页内容高定（pageHeights 实测），视口高
    /// 作帖子区最小高（顶栏可完整滚走）。
    @State private var scrollRegistrar = ContentScrollViewRegistrar()
    @State private var viewportHeight: CGFloat = 560
    @State private var pageHeights: [Int: CGFloat] = [:]
    /// 外层下拉刷新防误触（同 feed batch28 口径：
    /// 偏移只进引用盒不触发失效，快速回顶后抑制）。
    @State private var offsetBox = ScrollOffsetBox()
    @State private var suppressPullUntil: Date = .distantPast
    /// batch59 补充14：下拉抽屉限定搜索（只搜该
    /// 主题帖子）；searchText 空=resultModel nil，
    /// 恢复热门/最新横滑分页原样（sort/scrollID
    /// 状态搜索期间不触碰）。
    @State private var searchText = ""
    @State private var scopedSearch =
        UnifiedScopedSearchController()

    init(platform: UnifiedPlatform, name: String, query: String,
         questionID: String? = nil, forumID: Int64? = nil,
         initialIconURL: URL? = nil) {
        self.platform = platform
        self.name = name
        self.query = query
        self.questionID = questionID
        self.forumID = forumID
        self.initialIconURL = initialIconURL
        // batch59 补充12/13：透传图标只作首帧兜底
        // 显示，不冒充原生、不落动态缓存——此前写成
        // native 后首图兜底被挡、刷新也不更新。验证
        // 成功后才由 resolveTopicIcon 落动态缓存。
        _hotModel = State(initialValue: UnifiedFeedModel {
            await Self.load(platform: platform, name: name,
                            query: query, questionID: questionID,
                            forumID: forumID, sort: .hot)
        })
        _latestModel = State(initialValue: UnifiedFeedModel {
            await Self.load(platform: platform, name: name,
                            query: query, questionID: questionID,
                            forumID: forumID, sort: .latest)
        })
    }

    private var displayName: String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    }

    var body: some View {
        // batch57：底色三层整页，colorScheme 随底色。
        // batch59（反馈5）：顶部信息+热门/最新胶囊在
        // 横向分页容器外——外层纵向 ScrollView 承载
        // 顶栏（随纵滚走、不收缩、不横滑）+胶囊，只有
        // 下方帖子区横向分页跟手；纵/横正交原生滚动
        // 方向锁定，不打架。此前整页（含顶栏）两份
        // feed 横滑，顶栏跟着横移且双份状态。
        ZStack {
            // batch58：不透明底先行，push 转场旧页不
            // 透出叠加（残影）；三层 backdrop 叠其上。
            resolvedAssets.palette.background
                .ignoresSafeArea()
            UnifiedArtworkBackdrop(assets: resolvedAssets)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    // 零高探针登记外层纵滚为底栏主滚动
                    // 容器（底栏常驻、收缩跟纵滚走）。
                    ContentScrollViewProbe(
                        registrar: scrollRegistrar)
                        .frame(height: 0)
                    header
                    if let resultModel = scopedSearch.resultModel {
                        // batch59 补充14：搜索结果走统一
                        // 信息流，嵌入同一外层纵滚（顶栏
                        // 随滚不收缩、底栏登记不变）；搜索
                        // 期间横滑分页不挂载，纵/横不打架，
                        // 清空恢复胶囊+分页。
                        UnifiedFeedView(
                            model: resultModel,
                            registerDestinations: false,
                            backgroundOverride: .clear,
                            embeddedInOuterScroll: true)
                    } else {
                        sortCapsule
                        postsPager
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                if abs(viewportHeight - height) > 1 {
                    viewportHeight = height
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) {
                geometry in
                geometry.contentOffset.y
                    + geometry.contentInsets.top
            } action: { _, offset in
                let previousOffset = offsetBox.value
                offsetBox.value = offset
                scrollRegistrar.activate()
                if offset <= 8, previousOffset - offset > 80 {
                    suppressPullUntil = Date()
                        .addingTimeInterval(1.2)
                }
            }
            // 下拉刷新当前排序（嵌入 feed 不自带
            // refreshable，外层一份）；batch59 补充14
            // 搜索中下拉刷新结果模型（重跑限定补拉），
            // 轻拉露搜索抽屉、深拉刷新同容器共存。
            .refreshable {
                guard Date() >= suppressPullUntil else {
                    return
                }
                await (scopedSearch.resultModel ?? currentModel)
                    .refresh(manual: true)
            }
        }
        .environment(\.colorScheme, resolvedAssets.palette.colorScheme)
        // batch58：返回/分享+更多系统工具栏玻璃尺寸。
        .unifiedBoldToolbar(name: displayName,
                            shareURL: topicShareURL,
                            palette: resolvedAssets.palette)
        // batch59 补充14：原生 searchable 抽屉式，
        // 平时隐藏、微微下拉露出（MeloX「在歌单中
        // 搜索」式）；只搜该主题帖子非全站。抽屉在
        // 导航栏下，与外层纵滚/帖子区横滑正交，
        // 底栏常驻与顶栏随滚口径不改。
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(
                displayMode: .automatic),
            prompt: Text("在\(displayName)中搜索"))
        .onChange(of: searchText) { _, _ in
            updateScopedSearch(submit: false)
        }
        .onSubmit(of: .search) {
            updateScopedSearch(submit: true)
        }
        .toolbar(.visible, for: .tabBar)
        .background(InteractivePopEnabler(hidesTabBar: false))
        .background(TabBarVisibilityRestorer())
        .task {
            applyPostTopicInfo()
            Task { await resolveTopicIcon(force: false) }
            await loadStats()
        }
        // batch54（反馈2）：首图此前只认首帖 id 变化，
        // 帖子先于视图就绪时漏触发不应用；帖数/首帖
        // 变化都重取（热门+最新两流），图标/数据同步
        // 从帖子话题卡补。batch59 补充13：续拉到新帖
        // 候选集变大，没抓到时继续往下找。
        .onChange(of: hotModel.posts.count) { _, _ in
            applyPostTopicInfo()
            Task { await resolveTopicIcon(force: false) }
        }
        .onChange(of: hotModel.posts.first?.id) { _, _ in
            applyPostTopicInfo()
            Task { await resolveTopicIcon(force: false) }
        }
        .onChange(of: latestModel.posts.count) { _, _ in
            Task { await resolveTopicIcon(force: false) }
        }
        .onChange(of: latestModel.posts.first?.id) { _, _ in
            Task { await resolveTopicIcon(force: false) }
        }
        // batch59 补充12/13：刷新强制重试图标（失败
        // 不写负缓存）；未关注动态图标随刷新更新，
        // 已关注固定图不被覆盖（resolve 内守）。
        .onChange(of: hotModel.lastRefreshAt) { _, _ in
            Task {
                await loadStats()
                await resolveTopicIcon(force: true)
            }
        }
        .onChange(of: latestModel.lastRefreshAt) { _, _ in
            Task { await resolveTopicIcon(force: true) }
        }
    }

    private var currentModel: UnifiedFeedModel {
        sort == .hot ? hotModel : latestModel
    }

    /// batch59 补充14：输入先过滤热门+最新已加载
    /// 帖子（控制器内去重），防抖后带主题限定补拉
    /// （见 UnifiedScopedSearch）。
    private func updateScopedSearch(submit: Bool) {
        let platform = platform
        let name = displayName
        let questionID = questionID
        let forumID = forumID
        let remote: @Sendable (String) async -> FeedPage? = {
            keyword in
            await UnifiedScopedSearchRemote.topicPage(
                platform: platform, name: name,
                questionID: questionID, forumID: forumID,
                keyword: keyword)
        }
        let localPosts = hotModel.posts + latestModel.posts
        if submit {
            scopedSearch.submit(query: searchText,
                                localPosts: localPosts,
                                remote: remote)
        } else {
            scopedSearch.update(query: searchText,
                                localPosts: localPosts,
                                remote: remote)
        }
    }

    /// 热门/最新长胶囊（batch59 移出横滑容器，只随
    /// 纵滚走）：跟手分段同首页胶囊，thumb 随帖子区
    /// 横滑进度，点按弹簧滚页不跳页。
    private var sortCapsule: some View {
        // batch76 回退 71：下划线分段 + 玻璃
        // 胶囊套壳（batch74 原生分段撤）。
        TopBarSegmentedCapsule(
            labels: UnifiedTopicSort.allCases.map(\.title),
            progress: pagingProgress.value) { index in
            if let value = UnifiedTopicSort(rawValue: index) {
                sort = value
            }
        }
        .frame(height: 44)
        .background {
            Capsule()
                .fill(Color(uiColor: .systemBackground)
                    .opacity(0.45))
        }
        .glassEffect(.regular.interactive(),
                     in: Capsule())
        .clipShape(Capsule())
        .padding(.horizontal, 24)
        // 顶栏底边距 22 + 6 = 此前胶囊距操作排 28；
        // 胶囊下留 18 再进帖子（此前顶栏底边距 22）。
        .padding(.top, 6)
        .padding(.bottom, 18)
    }

    /// 帖子区横向分页（batch59）：同首页
    /// TopBarModeContainer 原生 paging——拖多少跟
    /// 多少、松手吸附、进度驱动分段、点按弹簧滚页。
    /// 高度=当前页内容实测高（最小一视口，顶栏可
    /// 完整滚走；切到短页不留长页空白尾，切到长页
    /// 展开），外层纵滚据此定总高。
    private var postsPager: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                feedPage(hotModel, sort: .hot)
                feedPage(latestModel, sort: .latest)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrollID)
        .scrollIndicators(.hidden)
        .clipped()
        .frame(height: max(
            viewportHeight,
            pageHeights[sort.rawValue] ?? viewportHeight))
        .animation(.smooth(duration: 0.25), value: sort)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let width = max(geometry.containerSize.width, 1)
            return min(1, max(0, geometry.contentOffset.x / width))
        } action: { _, value in
            pagingProgress.value = value
        }
        .onChange(of: scrollID) { _, id in
            if let id, let value = UnifiedTopicSort(rawValue: id),
               value != sort {
                sort = value
            }
        }
        .onChange(of: sort) { _, value in
            if scrollID != value.rawValue {
                withAnimation(ModuleTopBarMetrics.spring) {
                    scrollID = value.rawValue
                }
            }
        }
    }

    private func feedPage(_ model: UnifiedFeedModel,
                          sort pageSort: UnifiedTopicSort)
        -> some View
    {
        UnifiedFeedView(
            model: model,
            isActive: sort == pageSort,
            registerDestinations: false,
            backgroundOverride: .clear,
            embeddedInOuterScroll: true)
            .containerRelativeFrame(.horizontal)
            .frame(minHeight: viewportHeight, alignment: .top)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                // 内容高实测（加载/续拉/卡高修正后更新
                // 分页区高度）；>1pt 才写，避免抖动重绘。
                if abs((pageHeights[pageSort.rawValue] ?? 0)
                       - height) > 1 {
                    pageHeights[pageSort.rawValue] = height
                }
            }
            .id(pageSort.rawValue)
    }

    // MARK: 顶栏（batch56 MeloX 大胆布局，不收缩）

    private var topicIconURL: URL? {
        // batch59 补充12/13 优先级：关注固定图 >
        // 验证原生 > 验证首图 > 入口透传 > 动态缓存。
        // 自定义头图在 header 里再叠最上。
        UnifiedTopicIconStore.fixedURL(platform, displayName)
            ?? verifiedNativeURL
            ?? firstImageURL
            ?? initialIconURL
            ?? UnifiedTopicIconStore.dynamicURL(
                platform, displayName)
    }

    private var header: some View {
        // followTick 只作失效读，不进 identity 重建
        // 顶栏（batch58 残影：.id 变化整栏闪烁叠加）。
        let _ = followTick
        return UnifiedBoldHeader(
            imageURL: topicIconURL,
            // batch59 补充12/13：自定义头图最优先。
            // 条目 id 形态对齐关注页（微博 #名#/X #名
            // 作 query），此前 X 从卡片进页 query 裸名
            // 与关注页编辑存的头图对不上。
            customImage: FollowCustomizationStore.customImage(
                FollowSearchEntry(
                    platform: platform, title: displayName,
                    forumID: forumID,
                    query: platform == .weibo
                        ? "#\(displayName)#"
                        : platform == .x
                            ? "#\(displayName)" : query,
                    questionID: questionID)),
            placeholder: "#",
            name: displayName,
            subtitle: platform.rawValue,
            stats: statsLine,
            bio: nil,
            following: isFollowingLocal,
            blocked: UnifiedFilterStore.isTopicBlocked(
                platform, name: displayName),
            shareURL: topicShareURL,
            // batch59（反馈3）：笔记快照带回跳参数
            // （知乎 questionID 进 post.questionID、
            // 贴吧 forumID/图标进 topics 首项），笔记
            // 列表点按直达本话题页真数据源；笔记键
            // （id+routeOwner）不变，旧笔记不失效。
            notePost: UnifiedPost(
                id: UnifiedPostID(platform: platform,
                    rawID: "topic-note:\(name)"),
                author: UnifiedAuthor(name: displayName,
                                      avatarURL: topicIconURL),
                title: "\(platform.rawValue)话题 \(displayName)",
                body: RichText(segments: [.plain(displayName)]),
                questionID: questionID,
                topics: [UnifiedTopicRef(
                    name: displayName,
                    rawID: forumID.map { "\($0)" },
                    avatarURL: topicIconURL)]),
            onBack: { dismiss() },
            onToggleFollow: { toggleFollow() },
            onToggleBlock: {
                let blocked = UnifiedFilterStore.isTopicBlocked(
                    platform, name: displayName)
                UnifiedFilterStore.setTopicBlocked(
                    platform, name: displayName, blocked: !blocked)
                followTick += 1
            },
            onAssets: { pageAssets = $0 }) {
            // batch59（反馈5）：热门/最新胶囊已移出
            // 顶栏 below、横滑容器外（sortCapsule），
            // 顶栏只剩信息+操作排。
            EmptyView()
        }
    }

    private var topicShareURL: URL? {
        let encoded = displayName.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? displayName
        switch platform {
        case .weibo:
            return URL(string: "https://s.weibo.com/weibo?q=%23\(encoded)%23")
        case .tieba:
            return URL(string: "https://tieba.baidu.com/f?kw=\(encoded)")
        case .zhihu:
            if let questionID, !questionID.isEmpty {
                return URL(string: "https://www.zhihu.com/question/\(questionID)")
            }
            return URL(string: "https://www.zhihu.com/search?q=\(encoded)")
        case .x:
            return URL(string: "https://x.com/hashtag/\(encoded)")
        case .rss:
            return nil
        }
    }

    /// batch55：http 图标升 https 防 ATS 拦。
    static func httpsUpgraded(_ url: URL) -> URL {
        guard url.scheme == "http" else { return url }
        var c = URLComponents(url: url,
                              resolvingAgainstBaseURL: false)
        c?.scheme = "https"
        return c?.url ?? url
    }

    private var isFollowingLocal: Bool {
        UnifiedLocalTopicStore.isFollowing(platform, displayName)
    }

    /// 关注：同步开且有真接口走平台（贴吧吧/知乎问题），
    /// 其余本地；batch59 补充12：关注时固定当前显示
    /// 图标（原生/首图/透传/动态任一），取消清固定
    /// 恢复动态并立即重抓。当前无图时 resolve 抓到
    /// 后自动补固定（见 resolveTopicIcon）。
    private func toggleFollow() {
        let target = !isFollowingLocal
        UnifiedLocalTopicStore.toggle(platform, displayName)
        if target {
            if let url = topicIconURL {
                UnifiedTopicIconStore.setFixed(
                    platform, displayName, url: url)
            }
        } else {
            UnifiedTopicIconStore.setFixed(
                platform, displayName, url: nil)
        }
        followTick += 1
        Task { await resolveTopicIcon(force: true) }
        guard UnifiedSyncSettings.followToAccount else { return }
        Task {
            if platform == .tieba, let forumID, forumID != 0 {
                _ = try? await TiebaProvider().setForumFollowed(
                    forumID: forumID, forumName: displayName,
                    followed: target)
            } else if platform == .zhihu,
                      let questionID, !questionID.isEmpty {
                try? await ZhihuProvider().setFollowingQuestion(
                    questionID: questionID, following: target)
            }
        }
    }

    /// batch59 补充12/13：话题图标解析（四平台同
    /// 口径，含微博超话——有原生优先原生，无原生
    /// 一律首图兜底，不再宁缺显 #）。
    /// 顺序：已关注固定图（验证失败才找替代并修复
    /// 固定，刷新不覆盖）→ 原生候选验证 → 信息流
    /// 最靠前可用图逐张验证（无图/敏感跳过/下载
    /// 失败继续往下找后续帖子，热门流在前、最新
    /// 流补位，上限 30 张防扇出）→ 入口透传/动态
    /// 缓存兜底显示。只把验证成功的 URL 落 dynamic
    /// （关注中且无固定时同时落 fixed）；全失败不
    /// 写任何负缓存，刷新/续拉再试。
    private func resolveTopicIcon(force: Bool) async {
        let candidates = iconCandidates()
        let fixed = UnifiedTopicIconStore.fixedURL(
            platform, displayName)
        let attemptKey = ([fixed?.absoluteString ?? "-",
                           nativeCandidateURL?.absoluteString ?? "-"]
            + candidates.map(\.absoluteString))
            .joined(separator: "|")
        if !force, attemptKey == iconAttemptKey { return }
        iconAttemptKey = attemptKey
        iconGeneration += 1
        let generation = iconGeneration
        func stillCurrent() -> Bool {
            generation == iconGeneration
        }
        func verified(_ url: URL) async -> Bool {
            await UnifiedImagePipeline.shared.image(
                url: Self.httpsUpgraded(url), tier: .thumb) != nil
        }
        func accept(_ url: URL, source: String) {
            let upgraded = Self.httpsUpgraded(url)
            UnifiedDiagLog.log("topic-icon",
                "platform=\(platform.rawValue) name=\(displayName) source=\(source) host=\(upgraded.host ?? "-") scheme=\(upgraded.scheme ?? "-")")
            UnifiedTopicIconStore.setDynamic(
                platform, displayName, url: upgraded)
            if isFollowingLocal,
               UnifiedTopicIconStore.fixedURL(
                   platform, displayName) == nil {
                UnifiedTopicIconStore.setFixed(
                    platform, displayName, url: upgraded)
            }
        }

        // 已关注且有固定图：验证通过即定格，刷新
        // 不抓新图覆盖；固定图下载失败才往下找，
        // 找到的替代图修复固定（仍固定、不随刷新变）。
        if isFollowingLocal, let fixed {
            if await verified(fixed) { return }
            guard stillCurrent() else { return }
            if let native = nativeCandidateURL,
               await verified(native) {
                guard stillCurrent() else { return }
                verifiedNativeURL = Self.httpsUpgraded(native)
                UnifiedTopicIconStore.setFixed(
                    platform, displayName,
                    url: Self.httpsUpgraded(native))
                accept(native, source: "fixedRepairNative")
                return
            }
            for url in candidates {
                guard stillCurrent() else { return }
                if await verified(url) {
                    guard stillCurrent() else { return }
                    firstImageURL = Self.httpsUpgraded(url)
                    UnifiedTopicIconStore.setFixed(
                        platform, displayName,
                        url: Self.httpsUpgraded(url))
                    accept(url, source: "fixedRepairFirstImage")
                    return
                }
            }
            // 全失败：保留原固定图显示，下次刷新再试
            // （不写负缓存、不清固定）。
            return
        }

        // 原生优先（超话/吧/问题原生图标）。
        if let native = nativeCandidateURL {
            if await verified(native) {
                guard stillCurrent() else { return }
                verifiedNativeURL = Self.httpsUpgraded(native)
                accept(native, source: "native")
                return
            }
            guard stillCurrent() else { return }
            // 原生抓不到：清验证态，继续首图兜底。
            verifiedNativeURL = nil
        }

        // 首图兜底：逐张验证，失败继续往下找。
        for url in candidates {
            guard stillCurrent() else { return }
            if await verified(url) {
                guard stillCurrent() else { return }
                firstImageURL = Self.httpsUpgraded(url)
                accept(url, source: "firstImage")
                return
            }
        }
        guard stillCurrent() else { return }
        // 无可用首图：入口透传/动态缓存兜底显示
        // （topicIconURL 已含）；验证一下让图片管线
        // 缓存就绪，失败也不写负缓存，刷新再试。
        if let fallback = initialIconURL
            ?? UnifiedTopicIconStore.dynamicURL(
                platform, displayName) {
            _ = await verified(fallback)
        }
    }

    /// 信息流图标候选：热门流帖序在前、最新流补位，
    /// 每帖媒体+正文块图（敏感跳过、视频用封面），
    /// 去重上限 30。
    private func iconCandidates() -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for post in hotModel.posts + latestModel.posts {
            let blockMedia = (post.bodyBlocks ?? [])
                .compactMap(\.media)
            for media in post.media + blockMedia
            where !media.isSensitive {
                let url: URL?
                switch media.kind {
                case .image, .livePhoto:
                    url = media.displayURL
                case .video:
                    url = media.thumbnailURL
                }
                guard let url else { continue }
                let upgraded = Self.httpsUpgraded(url)
                if seen.insert(upgraded.absoluteString).inserted {
                    result.append(upgraded)
                    if result.count >= 30 { return result }
                }
            }
        }
        return result
    }

    /// batch54（反馈2）：贴吧吧图标/帖子/关注从
    /// 信息流帖子的话题卡透传（此前只查已关注吧，
    /// 未关注的吧图标变 #、数据行不显）。
    private func applyPostTopicInfo() {
        // batch58（反馈4）：四平台同查——帖子话题卡
        // 已带图标时补原生候选（batch59 补充13：
        // 只作候选，验证成功才落缓存/显示）。
        if platform != .tieba {
            if nativeCandidateURL == nil {
                for post in hotModel.posts + latestModel.posts {
                    if let topic = post.topics.first(where: {
                        UnifiedLocalTopicStore.normalizedName(
                            platform, $0.name) == displayName
                            && $0.avatarURL != nil
                    }), let url = topic.avatarURL {
                        nativeCandidateURL = url
                        break
                    }
                }
            }
            return
        }
        for post in hotModel.posts + latestModel.posts {
            guard let topic = post.topics.first(where: {
                $0.name == displayName
            }) ?? post.topics.first else { continue }
            if nativeCandidateURL == nil {
                nativeCandidateURL = topic.avatarURL
            }
            if statsLine == nil, let posts = topic.posts,
               let members = topic.members {
                statsLine = "\(Self.compact(Int64(posts))) 帖子 · \(Self.compact(Int64(members))) 关注"
            }
            if nativeCandidateURL != nil, statsLine != nil { return }
        }
    }

    // MARK: 数据行（左内容·右声量，禁止 0/--）

    private static func compact(_ value: Int64) -> String {
        if value >= 100_000_000 {
            return String(format: "%.1f亿", Double(value) / 1e8)
        }
        if value >= 10_000 {
            return String(format: "%.1f万", Double(value) / 1e4)
        }
        return "\(value)"
    }

    private func loadStats() async {
        switch platform {
        case .weibo:
            // batch59 补充12：裸名查统计（带 # 进页
            // 此前查不到原生图标）；原生只作候选，
            // 验证失败走首图兜底（超话同口径）。
            if let ref = await WeiboProvider()
                .topicStats(name: displayName) {
                if let avatar = ref.avatarURL {
                    nativeCandidateURL = avatar
                }
                UnifiedDiagLog.log("topic-icon",
                    "platform=weibo name=\(displayName) source=nativeCandidate host=\(ref.avatarURL?.host ?? "nil") scheme=\(ref.avatarURL?.scheme ?? "-")")
                Task { await resolveTopicIcon(force: false) }
                if let d = ref.discussions, let r = ref.reads {
                    statsLine = "\(Self.compact(d)) 讨论 · \(Self.compact(r)) 阅读"
                } else if let posts = ref.posts,
                          let members = ref.members {
                    statsLine = "\(Self.compact(Int64(posts))) 帖子 · \(Self.compact(Int64(members))) 成员"
                }
            }
        case .tieba:
            if let forums = try? await TiebaProvider()
                .followedForums(),
               let forum = forums.first(where: {
                   $0.name == displayName || $0.id == forumID
               }) {
                nativeCandidateURL = forum.avatarURL
                if let threads = forum.threadCount,
                   let members = forum.memberCount {
                    statsLine = "\(Self.compact(Int64(threads))) 帖子 · \(Self.compact(Int64(members))) 关注"
                }
            }
            applyPostTopicInfo()
            Task { await resolveTopicIcon(force: false) }
        case .zhihu:
            if let questionID, !questionID.isEmpty,
               let stats = await ZhihuProvider()
                .questionStats(questionID: questionID) {
                statsLine = "\(Self.compact(Int64(stats.answers))) 回答 · \(Self.compact(Int64(stats.followers))) 关注"
            }
        case .x:
            let trends = (try? await XProvider().trendWords()) ?? []
            let tag = displayName.lowercased()
            if trends.contains(where: {
                $0.trimmingCharacters(in: CharacterSet(
                    charactersIn: "#")).lowercased() == tag
            }) {
                statsLine = "趋势中"
            } else {
                let today = hotModel.posts.filter {
                    $0.createdAt.map {
                        Calendar.current.isDateInToday($0)
                    } ?? false
                }
                if !today.isEmpty {
                    let authors = Set(today.map(\.author.id)).count
                    statsLine = "今日 \(today.count) 帖 · \(authors) 作者"
                } else if let latest = hotModel.posts
                    .compactMap(\.createdAt).max() {
                    statsLine = "暂无统计 · 最新动态 \(latest.formatted(.relative(presentation: .named)))"
                } else {
                    statsLine = "暂无统计"
                }
            }
        case .rss:
            break
        }
    }

    // MARK: 数据源（热门/最新各自独立）

    private static func load(platform: UnifiedPlatform, name: String,
                             query: String, questionID: String?,
                             forumID: Int64?,
                             sort: UnifiedTopicSort) async -> FeedPage {
        do {
            var page: FeedPage
            var localNote: String?
            switch platform {
            case .weibo:
                page = try await WeiboProvider().search(query: query)
                if sort == .latest {
                    page.posts.sort {
                        ($0.createdAt ?? .distantPast)
                            > ($1.createdAt ?? .distantPast)
                    }
                    localNote = "微博实时排序接口未接入，最新为本页按时间排序"
                }
            case .tieba:
                if let forumID, forumID != 0 {
                    page = try await TiebaProvider().forumFeed(
                        forumID: forumID, forumName: name, cursor: nil)
                } else {
                    page = try await TiebaProvider().search(query: query)
                }
                if sort == .hot {
                    page.posts.sort { engagement($0) > engagement($1) }
                    localNote = "贴吧热门为本页按互动排序"
                } else {
                    page.posts.sort {
                        ($0.createdAt ?? .distantPast)
                            > ($1.createdAt ?? .distantPast)
                    }
                }
            case .zhihu:
                if let questionID, !questionID.isEmpty {
                    page = try await ZhihuProvider()
                        .questionAnswersFeed(questionID: questionID)
                } else {
                    page = try await ZhihuProvider().search(query: query)
                }
                if sort == .latest {
                    page.posts.sort {
                        ($0.createdAt ?? .distantPast)
                            > ($1.createdAt ?? .distantPast)
                    }
                    localNote = "知乎最新为本页按时间排序"
                }
            case .x:
                // X 搜索接口为 Latest：最新真接口，热门本页互动排序。
                page = try await XProvider().search(query: query)
                if sort == .hot {
                    page.posts.sort { engagement($0) > engagement($1) }
                    localNote = "X 热门为本页按互动排序"
                }
            case .rss:
                page = try await RSSProvider().search(query: query)
            }
            if let localNote, page.degradedNote == nil {
                page.degradedNote = localNote
            }
            return page
        } catch {
            return FeedPage(degradedNote:
                "\(platform.rawValue)话题加载失败：\(error.localizedDescription)")
        }
    }

    private static func engagement(_ post: UnifiedPost) -> Int {
        (post.counts.likes ?? 0) + (post.counts.comments ?? 0) * 2
            + (post.counts.reposts ?? 0) * 3
            + (post.counts.upvotes ?? 0)
    }
}
