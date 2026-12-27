import SwiftUI
import UIKit

// 详情类唯一实现（batch16-c 重排）：
// - 转场标准 push（UnifiedFeed 去 zoom）；
// - 顶栏固定：左返回圆钮（原生玻璃）紧挨头像，再右用户名列
//   （下行时间+设备/IP等杂项，无则空），右关注胶囊+更多圆钮
//   同一水平线；
// - 图片置顶：多图 TabView .page 原点指示器横滑、默认第一张，
//   单图不显指示器；文字在下；长图徽标仅尺寸可靠的长图；
// - 正文下话题卡（UnifiedTopicCardStrip），无主题不占位；
// - 更多圆钮底部面板一行五项+取消胶囊；
// - 正文长按拷贝/全选走原生 textSelection。
// 平台差异只进正文渲染与话题卡数据（bodyBlocks/topics）。
// batch16-b（反馈5/7/8）合并：进入详情即并发拉真详情
// （provider.detail，失败保留 feed 帖明示可重试）+ 评论
// commentsPage 分页（加载/错误/空/加载更多、热评回填）；
// 三键与更多面板收藏走 UnifiedActionModel 乐观更新+回滚+
// 未登录提示（微博/X 本地收藏）；正文视频块走统一播放器
// UnifiedVideoView（direct/zhihu videoRef），知乎独有区
// （batch14 ZhihuDetailExtrasView）保留。

struct UnifiedDetailView: View {
    let post: UnifiedPost
    /// batch18（反馈9）：评论键入口定位评论头。
    var initialAnchor: UnifiedPostRoute.Anchor = .top
    /// 兼容旧调用的预置评论（现无调用方传）；非空时作为
    /// 首屏展示，仍会拉真评论覆盖。
    var comments: [UnifiedComment] = []
    /// batch24（定案10）：离线快照详情，正文/评论/笔记
    /// 全走本地，不发网络请求。
    var isOfflineSnapshot = false
    /// batch43：RSS 文章详情同其他平台布局/悬浮栏/
    /// 图片处理，只是没有评论区（不拉评论、不显评论头）。
    var hidesComments = false

    @Environment(\.dismiss) private var dismiss
    @State private var actions: UnifiedActionModel
    @State private var detailState: LoadState = .idle
    @State private var commentState: LoadState = .idle
    @State private var loadedComments: [UnifiedComment]
    @State private var nextCommentCursor: String?
    @State private var isLoadingMoreComments = false
    @State private var loadMoreError: String?
    @State private var imageIndex = 0
    @State private var browserIndex: Int?
    /// batch35：话题统计按名存（多话题逐个后补），
    /// 此前单值且 topics 计算属性整表替换为 [stats]，
    /// 多话题详情只剩第一个。
    @State private var topicStatsByName: [String: UnifiedTopicRef] = [:]
    @State private var isFollowing: Bool
    @State private var showingMore = false
    @State private var actionMessage: String?
    @State private var isTogglingFollow = false
    @State private var commentSort: UnifiedCommentSort = .default
    @State private var commentGeneration = 0
    @State private var showingNoteEditor = false
    /// batch42（反馈1）：写评论按钮去掉（本地评论
    /// 已存的仍在评论区顶部回显可删，不再新增）。
    /// batch42（反馈2/7）：详情翻译状态。
    @State private var translation = UnifiedTranslationModel()
    @AppStorage(UnifiedTranslationSettings.autoTranslateKey)
    private var autoTranslate = false
    /// batch47（反馈5）：详情字号档位，持久本机，
    /// 默认标准=现字号；正文/评论按比例调整。
    @AppStorage(UnifiedDetailFontScale.storageKey)
    private var fontScaleRaw =
        UnifiedDetailFontScale.standard.rawValue
    private var fontScale: CGFloat {
        UnifiedDetailFontScale.from(fontScaleRaw).scale
    }
    @State private var recordedHistory = false
    /// batch57：底色三层（MeloX）——顶部媒体首图
    /// 取色混底+模糊 0.22+渐变罩，无图默认底。
    @State private var pageAssets = UnifiedArtworkAssets.fallback
    @Environment(\.colorScheme) private var systemScheme
    /// batch61（反馈6）：取色跟随系统深浅解析。
    private var resolvedAssets: UnifiedArtworkAssets {
        pageAssets.resolved(for: systemScheme)
    }
    /// batch36 补充：正文链接半屏 Safari。
    @State private var safariLink: URL?
    @State private var localCommentTick = 0
    /// batch34（反馈6）：正文话题点按 push 话题流。
    @State private var topicRoute: TopicRoute?
    @State private var mentionRoute: UnifiedMentionRoute?
    /// batch41（反馈1）：顶栏头像/评论头像路由状态。
    @State private var authorRoute: UnifiedAuthorRoute?
    /// batch41（反馈2）：保存视频开始下载/结果提示
    /// （玻璃胶囊 toast，不再等下载完才弹 alert）。
    @State private var saveToast: String?
    @State private var isSavingVideo = false

    private struct TopicRoute: Identifiable, Hashable {
        let platform: UnifiedPlatform
        let name: String
        var id: String { "\(platform.rawValue):\(name)" }
    }
    @State private var isSavingOffline = false
    /// batch24（反馈7）：全屏图片原生 Zoom 转场命名空间
    /// （详情顶图单点保留）。batch25（反馈2）：详情媒体
    /// 第一帧锁死原图比例，不再先对齐后展开。
    @Namespace private var imageZoomNamespace
    /// batch25（反馈7）：用户已手动切换关注后，详情异步
    /// 回填不得覆盖关注态（回滚根因）。
    @State private var followTouched = false
    /// batch27（反馈2）：屏蔽态本地真值，正文下按钮与更多
    /// 面板共用，再点取消。
    @State private var blockedState: Bool
    /// batch27（反馈8）：全屏 Zoom 源 id 在点按瞬间定死，
    /// 不在 cover 内容里读可变 browserIndex（旧写法源/目标
    /// id 可能错位，Zoom 不生效退化上浮/下沉）。
    @State private var browserSourceID = ""
    /// batch28（反馈4）：详情图比例首帧锁死。贴吧信息流
    /// 媒体无宽高（首帧锁 4:3），详情正文块带真宽高，
    /// 此前 pagerAspectRatio 随 currentPost 变化，详情
    /// 落地时图片尺寸缩放跳变。锁初始帖比例全程不变，
    /// 换像素不改框（fill 裁切）。
    /// batch35（反馈3）：初始无尺寸锁的 4:3 是猜的，
    /// 详情真比例到达后校正一次（aspectIsFallback），
    /// 否则宽图/竖图整页放大裁边、比例错乱；初始有
    /// 真比例时仍全程锁死不跳。
    @State private var lockedAspectRatio: Double
    @State private var aspectIsFallback: Bool
    /// batch53（反馈1）：详情顶部图到判定超长。
    @State private var topLoadedLong = false
    /// batch30：pop 进度（0 停留详情 / 1 已退出），驱动
    /// 悬浮栏同步淡出下移；底栏由 UIKit transition
    /// coordinator 同步淡入上移，不提前出现。
    @State private var popProgress: Double = 0
    /// batch30：底栏实测尺寸（高/下沿距屏底），
    /// InteractivePopEnabler 隐藏前量取回填；缺省为
    /// iOS 26 浮动底栏胶囊估值。
    @State private var tabBarHeight: Double = 62
    @State private var tabBarBottomInset: Double = 21
    /// batch33：全屏右滑返回开关（设置页绑定，默认开）。
    @AppStorage(UnifiedFeedSettings.fullScreenPopKey)
    private var fullScreenPopEnabled = true

    private enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    init(post: UnifiedPost, comments: [UnifiedComment] = [],
         initialAnchor: UnifiedPostRoute.Anchor = .top,
         isOfflineSnapshot: Bool = false,
         hidesComments: Bool = false) {
        self.post = post
        self.initialAnchor = initialAnchor
        self.comments = comments
        self.isOfflineSnapshot = isOfflineSnapshot
        self.hidesComments = hidesComments
        _actions = State(initialValue: UnifiedActionModel(post: post))
        _loadedComments = State(initialValue: comments)
        _commentState = State(initialValue:
            isOfflineSnapshot ? .loaded : .idle)
        _detailState = State(initialValue:
            isOfflineSnapshot ? .loaded : .idle)
        _isFollowing = State(initialValue:
            UnifiedSyncSettings.followToAccount
                ? post.viewerState.isFollowingAuthor
                : UnifiedLocalFollows.isFollowing(
                    post.id.platform, authorID: post.author.id))
        _lockedAspectRatio = State(initialValue:
            Self.initialAspectRatio(of: post))
        _aspectIsFallback = State(initialValue:
            Self.firstImageAspect(of: post) == nil)
        // batch48（反馈7）：详情屏蔽=屏蔽该条信息，
        // 状态认帖 ID 不再认作者。
        _blockedState = State(initialValue:
            UnifiedFilterStore.isPostBlocked(post))
    }

    private var provider: any PlatformContentProvider { actions.provider }
    /// 详情真值（actions 持有可变副本，乐观更新/详情替换后
    /// 全页以此渲染；feed 传入的 post 只作初始与身份）。
    private var currentPost: UnifiedPost { actions.post }

    /// batch57：底色取图——顶部媒体首图优先，
    /// 其次视频封面/文章封面/作者头像，无图默认底。
    private var backdropImageURL: URL? {
        topImages.first?.displayURL
            ?? topVideos.first?.displayURL
            ?? currentPost.article?.coverURL
            ?? currentPost.author.avatarURL
    }

    /// 置顶图片：正文块图片抽到顶部（图文混排统一图上文下），
    /// 无正文块时用 media；视频不进图片 pager（正文块视频
    /// 仍在文字区，media 视频保留网格原样在文字下）。
    private var topImages: [UnifiedMedia] {
        if let blocks = currentPost.bodyBlocks, !blocks.isEmpty {
            // 视频媒体不进图片 pager（正文区走统一播放器）。
            return blocks.compactMap {
                $0.kind == .image && $0.media?.kind != .video
                    ? $0.media : nil
            }
        }
        return currentPost.media.filter { $0.kind != .video }
    }

    /// batch24（真机反馈5）：视频同图片置顶（媒体上、文字下），
    /// 四平台统一。此前 topImages 只收图片，微博视频留在
    /// 正文下网格。知乎独立视频由独有区承载不重复。
    private var topVideos: [UnifiedMedia] {
        if currentPost.id.platform == .zhihu,
           currentPost.videoRef != nil { return [] }
        if let blocks = currentPost.bodyBlocks, !blocks.isEmpty {
            return blocks.compactMap { block in
                if block.kind == .video {
                    return block.media ?? UnifiedMedia(
                        kind: .video,
                        url: URL(string: "about:blank")!,
                        videoRef: block.videoRef)
                }
                if block.kind == .image, block.media?.kind == .video {
                    return block.media
                }
                return nil
            }
        }
        return currentPost.media.filter { $0.kind == .video }
    }

    private var topics: [UnifiedTopicRef] {
        // batch35：统计按名合并进原话题列，全量保留
        // 顺序与个数；无统计的话题照常显示不丢弃。
        // topics 为空时（旧快照/合并丢字段）微博/X 从
        // 正文话题段兜底重建。
        var base = currentPost.topics
        if base.isEmpty,
           currentPost.id.platform == .weibo
            || currentPost.id.platform == .x {
            base = currentPost.body.topicTexts.map { text in
                UnifiedTopicRef(
                    name: currentPost.id.platform == .weibo
                        ? text.trimmingCharacters(
                            in: CharacterSet(charactersIn: "#"))
                        : text)
            }
        }
        guard currentPost.id.platform == .weibo,
              !topicStatsByName.isEmpty else { return base }
        return base.map { topic in
            guard let stats = topicStatsByName[topic.name]
            else { return topic }
            var merged = topic
            if merged.reads == nil { merged.reads = stats.reads }
            if merged.discussions == nil {
                merged.discussions = stats.discussions
            }
            if merged.avatarURL == nil {
                merged.avatarURL = stats.avatarURL
            }
            if merged.subtitle == nil {
                merged.subtitle = stats.subtitle
            }
            return merged
        }
    }

    var body: some View {
        ZStack {
            UnifiedArtworkBackdrop(assets: resolvedAssets)
            detailScroll
        }
        .environment(\.colorScheme, resolvedAssets.palette.colorScheme)
        .task(id: backdropImageURL?.absoluteString) {
            pageAssets = await UnifiedArtworkPaletteProvider.shared
                .assets(for: backdropImageURL.map(
                    UnifiedTopicClassPage.httpsUpgraded))
        }
    }

    private var detailScroll: some View {
        ScrollViewReader { proxy in
          // batch44（反馈4）：内容列宽度锁死容器宽。
          // RSS 大图固有宽此前撑爆 VStack，整页比屏
          // 宽、左右被裁（文字溢出+悬浮栏错位同源）。
          GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !topImages.isEmpty {
                        topImagePager
                    }
                    // batch24（反馈5）：视频置顶，文字在下。
                    ForEach(topVideos) { video in
                        UnifiedVideoView(
                            media: video,
                            platform: currentPost.id.platform)
                    }
                    if let title = currentPost.title, !title.isEmpty,
                       !translation.showingTranslated
                        || translation.translatedText == nil,
                       currentPost.id.platform != .zhihu || topics.isEmpty {
                        // 知乎问题标题已进话题卡，避免与正文重复
                        // 两遍；无话题卡时（文章等）标题照常显示。
                        Text(title).font(.system(size: 20 * fontScale, weight: .bold))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false,
                                       vertical: true)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                    // batch47（反馈2）：X 文章全文标题
                    // （正文块不含标题，单独显一行）。
                    if let article = currentPost.article,
                       article.hasFullText,
                       let articleTitle = article.title,
                       !articleTitle.isEmpty,
                       !translation.showingTranslated {
                        Text(articleTitle)
                            .font(.system(size: 20 * fontScale, weight: .bold))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false,
                                       vertical: true)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                    if case .failed(let message) = detailState {
                        detailErrorRow(message)
                    }
                    if translation.showingTranslated,
                       let translated = translation.translatedText {
                        Text(translated)
                            .font(.system(size: 16 * fontScale))
                            .lineSpacing(7 * fontScale)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false,
                                       vertical: true)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    } else {
                        bodyContent
                    }
                    // batch48（反馈1）：普通帖翻译钮在正文下；
                    // 文章帖挪到正文底部评论区上方固定
                    // （见下方 articleTranslationButton）。
                    if currentPost.article == nil {
                        translationButton
                    }
                    // batch14：知乎独有区（视频/关注问题/连续
                    // 阅读/屏蔽作者），其余平台不渲染。
                    if currentPost.id.platform == .zhihu {
                        ZhihuDetailExtrasView(post: currentPost)
                    }
                    if let quoted = currentPost.quoted {
                        UnifiedQuotedCard(
                            post: quoted.post,
                            onMention: { mentionRoute = $0 })
                    }
                    // batch27（反馈10）：投票卡正文下四平台统一。
                    if let poll = currentPost.poll {
                        UnifiedPollView(poll: poll)
                    }
                    if let space = currentPost.space {
                        UnifiedSpaceCardView(space: space)
                    }
                    // batch47（反馈2）：X 文章无全文时详情
                    // 显标题摘要封面+打开原文（半屏浏览器）；
                    // 有全文时正文块已在上方渲染，不重复卡。
                    if let article = currentPost.article,
                       !article.hasFullText {
                        UnifiedArticleCardView(
                            article: article,
                            showsOriginalLink: true)
                    }
                    // batch33（反馈4）：话题卡在全部正文内容
                    // （含投票/引用）下方。此前微博话题卡夹在
                    // 正文与投票之间，位置错误。
                    if !topics.isEmpty {
                        UnifiedTopicCardStrip(post: currentPost,
                                              topics: topics)
                    }
                    // batch34（反馈5）：屏蔽该作者挪个人
                    // 主页，详情正文下不再放屏蔽行（更多
                    // 面板屏蔽入口保留）。
                    // batch18（反馈14）：详情去三大键，点赞/收藏
                    // 迁底部悬浮栏（反馈15），此处直接评论头。
                    if currentPost.article != nil {
                        translationButton
                    }
                    if hidesComments {
                        // 无评论区：悬浮栏评论键滚到文末。
                        Color.clear.frame(height: 1)
                            .id("unified-comments")
                    } else {
                        commentsSection
                            .id("unified-comments")
                    }
                }
                // batch28（反馈7）+batch44（反馈4）：
                // 内容列限宽锁死，任一子视图固有宽
                // 不得撑爆整列致正文左右被裁。
                .frame(width: max(0, geo.size.width - 32),
                       alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            // batch44（反馈4）：悬浮栏改 safeAreaInset
            // （Gemini/社区口径）——系统为滚动内容预留
            // 底部空间、安全区自动避让，不再 overlay
            // 绝对定位被内容宽撑错位。batch30 的
            // overlay 贴屏底对齐底栏下沿让位于此。
            .safeAreaInset(edge: .bottom, spacing: 0) {
                floatingBar(proxy: proxy)
                    .opacity(1 - popProgress)
                    .offset(y: popProgress * 12)
                    .allowsHitTesting(popProgress < 0.5)
            }
            // batch41（反馈2）：保存视频 toast，点按生效
            // 立即显「开始下载…」，完成换结果自动收。
            .overlay(alignment: .bottom) {
                if let saveToast {
                    Text(saveToast).font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 120)
                        .task(id: saveToast) {
                            guard !saveToast.hasPrefix("开始下载")
                            else { return }
                            try? await Task.sleep(for: .seconds(2.5))
                            if self.saveToast == saveToast {
                                self.saveToast = nil
                            }
                        }
                }
            }
            .unifiedTranslationTask(model: translation,
                                    sourceText: fullText)
            .task(id: "\(autoTranslate)|\(fullText)") {
                translation.autoStartIfNeeded(
                    sourceText: fullText)
            }
            .task {
                // batch42（反馈3）：浏览记录全平台，
                // 详情打开即记整帖快照。
                if !recordedHistory {
                    recordedHistory = true
                    UnifiedLocalStore.shared.recordHistory(currentPost)
                }
                if initialAnchor == .comments {
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation {
                        proxy.scrollTo("unified-comments", anchor: .top)
                    }
                }
                await loadInitial()
            }
          }
        }
        // batch29（反馈4）：详情顶栏同首页新顶栏——
        // safeAreaBar 只放控件、去全宽底、soft 渐隐
        // （关注/我的/搜索已走 moduleTopBar 同材质）。
        .safeAreaBar(edge: .top, spacing: 0) { topBar }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        // batch18（反馈15）：详情藏主底栏。batch27（反馈1）：
        // .toolbar(.hidden) 被根页 .toolbar(.visible) 覆盖
        // 不生效（底栏与悬浮栏重叠），InteractivePopEnabler
        // 内 UIKit 引用计数隐藏兜底，双保险。
        // batch18（反馈13）：自绘顶栏下恢复原生边缘左滑返回。
        .background(InteractivePopEnabler(
            onPopProgress: { popProgress = $0 },
            onTabBarMetrics: { height, bottomInset in
                tabBarHeight = height
                tabBarBottomInset = bottomInset
            },
            hidesTabBar: true,
            fullScreenPop: fullScreenPopEnabled))
        .onOpenURL { url in
            // batch34（反馈6）：正文超话/话题链接拦截
            // push 话题流，其余链接交系统（openURL 默认
            // 行为被覆盖后需手动打开 http 链接）。
            if url.scheme == "swifth-topic",
               let host = url.host(),
               let raw = url.path.dropFirst()
                   .removingPercentEncoding, !raw.isEmpty {
                let platform: UnifiedPlatform = switch host {
                case "tieba": .tieba
                case "zhihu": .zhihu
                case "x": .x
                default: .weibo
                }
                let name = raw.trimmingCharacters(
                    in: CharacterSet(charactersIn: "#"))
                topicRoute = TopicRoute(platform: platform, name: name)
            } else if let route = UnifiedMentionRoute(url: url) {
                // batch40（反馈9）：详情正文 @ 同样跳主页。
                mentionRoute = route
            } else if url.scheme == "http" || url.scheme == "https" {
                safariLink = url
            }
        }
        .navigationDestination(item: $topicRoute) { route in
            UnifiedSearchFeedPage(
                platform: route.platform,
                query: route.platform == .weibo
                    ? "#\(route.name)#" : route.name,
                title: route.platform == .weibo
                    ? "#\(route.name)#" : route.name,
                topicName: route.name)
        }
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
        .sheet(isPresented: $showingNoteEditor) {
            UnifiedNoteEditorView(post: currentPost)
        }
        .sheet(isPresented: $showingMore) { moreSheet }
        .sheet(item: Binding(
            get: { safariLink.map { SafariLinkItem(url: $0) } },
            set: { safariLink = $0?.url })) { item in
            UnifiedSafariView(url: item.url)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: Binding(
            get: { browserIndex != nil },
            set: { if !$0 { browserIndex = nil } })) {
            UnifiedImageBrowser(media: topImages,
                                initialIndex: browserIndex ?? 0)
                .navigationTransition(.zoom(
                    sourceID: browserSourceID,
                    in: imageZoomNamespace))
        }
        .unifiedToastMessage($actionMessage)
        .onChange(of: topImages.count) { _, count in
            if imageIndex >= count { imageIndex = max(0, count - 1) }
        }
        // batch35（反馈3）：初始比例是 4:3 猜测值时，
        // 详情真宽高到达后校正一次并锁死，不再整页
        // 放大裁切；初始即真比例时不触发、不跳变。
        .onChange(of: topImages.first?.aspectRatio) { _, aspect in
            guard aspectIsFallback, let aspect else { return }
            aspectIsFallback = false
            withAnimation(.smooth(duration: 0.25)) {
                lockedAspectRatio = Self.clampedAspect(aspect)
            }
        }
        .onChange(of: actions.alertMessage) { _, new in
            if let new {
                UnifiedToastCenter.shared.show(new)
                actions.alertMessage = nil
            }
        }
        // batch59（反馈7）：同步关收藏先选本地夹。
        .unifiedCollectFolderPicker(actions: actions)
    }

    // MARK: 固定顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .clipShape(Circle())
            .accessibilityLabel("返回")
            // batch41（反馈1）：头像/名字独立 Button 改
            // 路由状态，同评论区口径。
            Button {
                authorRoute = UnifiedAuthorRoute(
                    platform: currentPost.id.platform,
                    author: currentPost.author,
                    routeOwner: currentPost.routeOwner)
            } label: {
                UnifiedAvatarView(author: currentPost.author, size: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("作者主页")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Button {
                        authorRoute = UnifiedAuthorRoute(
                            platform: currentPost.id.platform,
                            author: currentPost.author,
                            routeOwner: currentPost.routeOwner)
                    } label: {
                        Text(currentPost.author.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("作者主页")
                    if currentPost.author.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                // 下行：时间 + 设备/IP等杂项；全无则空行不占位
                // 之外不编造（X/知乎/贴吧暂无设备/IP字段）。
                if !metaLine.isEmpty {
                    Text(metaLine).font(.caption)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            // batch59 补充11：详情顶栏关注同大胆版
            // （regular 档，图标+文字黑白胶囊）；定宽
            // 防文案切换跳动在统一组件内，进行中 busy
            // 禁用防双击双请求（batch25 反馈7）。
            UnifiedFollowButton(
                following: isFollowing, busy: isTogglingFollow) {
                Task { await toggleFollow() }
            }
            Button { showingMore = true } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .clipShape(Circle())
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // batch29：去 ultraThinMaterial 全宽底，控件
        // 各自 glass，渐隐交 scrollEdgeEffect(.soft)。
    }

    private var metaLine: String {
        var parts: [String] = []
        if let date = currentPost.createdAt {
            parts.append(date.formatted(.relative(presentation: .named)))
        }
        if let meta = currentPost.metaText, !meta.isEmpty {
            parts.append(meta)
        } else if let handle = currentPost.author.handle, !handle.isEmpty {
            parts.append(handle)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: 置顶图片

    @ViewBuilder
    private var topImagePager: some View {
        // batch19（真机反馈8）：单图不用 TabView .page——其
        // 横向滚动容器会吃掉左边缘返回手势（微博详情多为
        // 单图/视频封面，故微博无返回手势、贴吧知乎有）。
        // 单图直显，多图才 paging。
        if topImages.count == 1, let media = topImages.first {
            // batch54（反馈1）：单图高封顶 520 居中
            // 收窄，普通竖图不占大半屏、不裁边；
            // 超长图框比 0.8 满宽顶部裁切。
            topImagePage(media, index: 0)
                .aspectRatio(pagerAspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 520)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            // batch28（反馈2）：圆点指示器放图下方不压图。
            // 系统 page 指示器只能叠图内，改 indexDisplayMode
            // .never + 图下圆点行（当前点高亮）。
            VStack(spacing: 8) {
                TabView(selection: $imageIndex) {
                    ForEach(Array(topImages.enumerated()),
                            id: \.element.id) { index, media in
                        topImagePage(media, index: index)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .aspectRatio(pagerAspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                HStack(spacing: 6) {
                    ForEach(topImages.indices, id: \.self) { index in
                        Circle()
                            .fill(index == imageIndex
                                  ? Color.primary
                                  : Color.secondary.opacity(0.35))
                            .frame(width: 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(
                    "第 \(imageIndex + 1) 张，共 \(topImages.count) 张")
            }
        }
    }

    private func topImagePage(_ media: UnifiedMedia,
                              index: Int) -> some View {
        ZStack(alignment: .bottomTrailing) {
            // batch25（反馈2）：缩略图垫底、原图淡入，框由
            // pagerAspectRatio 第一帧锁死，换像素不改框。
            UnifiedHeroImageView(
                media: media,
                // batch53（反馈1）：超长图满宽 fill 顶部
                // 裁切+长图标记，同信息流口径；普通无
                // 比例图仍 fit。
                contentMode: (media.isLongImage || topLoadedLong)
                    ? .fill
                    : (media.aspectRatio == nil ? .fit : .fill),
                alignment: (media.isLongImage || topLoadedLong)
                    ? .top : .center,
                onImageSize: { size in
                    if size.width > 0,
                       size.height > size.width * 2.5 {
                        topLoadedLong = true
                    }
                    // batch44（反馈3）：数据没带宽高
                    // （RSS 常见）时，图到后按真实像素
                    // 比例校正锁框一次，不再 4:3 猜框
                    // fill 裁切糊成一片。
                    guard aspectIsFallback, index == 0,
                          size.width > 0, size.height > 0
                    else { return }
                    aspectIsFallback = false
                    withAnimation(.smooth(duration: 0.25)) {
                        lockedAspectRatio = Self.clampedAspect(
                            Double(size.width / size.height))
                    }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            if media.isLongImage || topLoadedLong {
                Text("长图")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
        }
        .contentShape(Rectangle())
        // batch24（反馈7）：原生 Zoom 转场源，图片从原位
        // 放大到全屏、退出缩回，不再上浮/下沉。
        .matchedTransitionSource(
            id: "detail-image-\(index)-\(media.id)",
            in: imageZoomNamespace)
        .onTapGesture {
            browserSourceID = "detail-image-\(index)-\(media.id)"
            browserIndex = index
        }
    }

    /// batch25（反馈2 图片跳）：pager 比例第一帧锁死为
    /// 首图原图比例（数据带宽高比，钳制 0.6–2.2 防长图/
    /// 宽图撑爆首屏；无尺寸数据锁 4:3）。图片加载前后
    /// 框高恒定，缩略图垫底、原图淡入只换像素不改框；
    /// 标准 Push 进详情，酷安式第一帧即最终尺寸。
    private var pagerAspectRatio: Double { lockedAspectRatio }

    /// 初始帖首图比例（与 topImages 同口径抽取），钳制
    /// 0.6–2.2；无尺寸数据锁 4:3，图到后按真实
    /// 像素校正一次（batch44）。
    private static func initialAspectRatio(
        of post: UnifiedPost) -> Double {
        clampedAspect(firstImageAspect(of: post) ?? 4.0 / 3.0)
    }

    /// batch54（反馈1）：详情框比例钳制——普通
    /// 竖图真实比例（下限 0.4）+高封顶收窄；
    /// 超长图（<0.4）框比 0.8 满宽顶部裁切；
    /// 宽图上限 2.2 不变。
    private static func clampedAspect(_ aspect: Double) -> Double {
        if aspect < 0.4 { return 0.8 }
        return min(max(aspect, 0.4), 2.2)
    }

    /// batch35：首图真宽高比（无尺寸 nil，区分猜测值）。
    private static func firstImageAspect(
        of post: UnifiedPost) -> Double? {
        let first: UnifiedMedia?
        if let blocks = post.bodyBlocks, !blocks.isEmpty {
            first = blocks.compactMap {
                $0.kind == .image && $0.media?.kind != .video
                    ? $0.media : nil
            }.first
        } else {
            first = post.media.first { $0.kind != .video }
        }
        return first?.aspectRatio
    }

    /// batch48（反馈1）：详情翻译/显示原文钮。
    /// 文章帖固定在正文底部评论区上方，译文/翻译中/
    /// 失败状态下也常显可切回，不因检测口径消失。
    @ViewBuilder
    private var translationButton: some View {
        if UnifiedTranslationDetector.needsTranslation(fullText)
            || translation.translatedText != nil
            || translation.isTranslating
            || translation.failed {
            Button {
                translation.toggle(sourceText: fullText)
            } label: {
                Label(translation.buttonLabel,
                      systemImage: "character.bubble")
                    .font(.subheadline)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.unifiedAccent)
            .disabled(translation.isTranslating)
        }
    }

    // MARK: 正文（文字在图片下；长按原生拷贝/全选）

    @ViewBuilder
    private var bodyContent: some View {
        if let blocks = currentPost.bodyBlocks, !blocks.isEmpty {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block.kind {
                case .text:
                    if let text = block.text, !text.isEmpty {
                        RichTextView(richText: RichText(parsing: text),
                                         topicPlatform: currentPost.id.platform,
                                         onMention: { mentionRoute = $0 },
                                         allowsTextSelection: true,
                                         emoticonSize: 16 * fontScale * 1.15)
                            // batch30：正文 16pt / 行距 7（酷安实测）。
                            .font(.system(size: 16 * fontScale))
                            .lineSpacing(7 * fontScale)
                    }
                case .image, .video:
                    // batch24（反馈5）：图片/视频已抽到顶部
                    // （媒体上、文字下），正文区只留文字。
                    EmptyView()
                }
            }
        } else {
            if !currentPost.body.isEmpty {
                RichTextView(richText: currentPost.body,
                                 topicPlatform: currentPost.id.platform,
                                 onMention: { mentionRoute = $0 },
                                 allowsTextSelection: true,
                                 emoticonSize: 16 * fontScale * 1.15)
                    .font(.system(size: 16 * fontScale))
                    .lineSpacing(7 * fontScale)
            }
            // 知乎独立视频由独有区播放器承载，媒体区不再
            // 重复放同一视频封面（batch16-b 双封面修复）；
            // 其余平台视频走统一播放器网格。
            // batch24（反馈5）：视频已置顶，正文下不再重复。
        }
    }

    // MARK: 更多面板（一行五项 + 取消胶囊；无举报/微信朋友圈）

    private var moreSheet: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                moreItem("复制", systemImage: "doc.on.doc") {
                    if fullText.isEmpty {
                        actionMessage = "无可复制文本"
                    } else {
                        UIPasteboard.general.string = fullText
                        actionMessage = "已复制全文"
                    }
                    showingMore = false
                }
                // 收藏与三键同走 UnifiedActionModel（乐观/
                // 回滚/未登录提示；微博/X 本地收藏 batch16-b）。
                moreItem(currentPost.viewerState.isCollected
                             ? "已收藏" : "收藏",
                         systemImage: currentPost.viewerState.isCollected
                             ? "star.fill" : "star") {
                    showingMore = false
                    Task { await actions.requestToggleCollect() }
                }
                // batch48（反馈7）：详情页屏蔽=屏蔽该条
                // 信息（屏蔽人去个人主页）。
                moreItem(isBlocked ? "取消屏蔽该信息" : "屏蔽该信息",
                         systemImage: "person.slash") {
                    blockPost()
                    showingMore = false
                }
                moreItem("复制链接", systemImage: "link") {
                    UIPasteboard.general.string = canonicalURL?.absoluteString
                    actionMessage = canonicalURL == nil ? "无可复制链接" : "已复制链接"
                    showingMore = false
                }
                // 更多 = 系统分享（ShareLink 原生分享面板）
                VStack(spacing: 6) {
                    if let canonicalURL {
                        ShareLink(item: canonicalURL) {
                            moreIcon("ellipsis.circle")
                        }
                    } else {
                        ShareLink(item: fullText) {
                            moreIcon("ellipsis.circle")
                        }
                    }
                    Text("更多").font(.caption)
                }
                .frame(maxWidth: .infinity)
            }
            if let video = firstVideoMedia {
                Button {
                    showingMore = false
                    // batch41（反馈2）：点按生效立即提示
                    // 开始下载，完成换结果；防重复点。
                    guard !isSavingVideo else { return }
                    isSavingVideo = true
                    saveToast = "开始下载视频…"
                    Task {
                        saveToast = await UnifiedVideoSaver.save(
                            media: video, videoRef: video.videoRef,
                            platform: currentPost.id.platform)
                        isSavingVideo = false
                    }
                } label: {
                    Label("保存视频到相册",
                          systemImage: "square.and.arrow.down")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glass)
            }
            Button("取消") { showingMore = false }
                .buttonStyle(.glass)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .padding(20)
        .presentationDetents([.height(firstVideoMedia == nil ? 190 : 250)])
        .presentationDragIndicator(.visible)
    }

    private func moreItem(_ title: String, systemImage: String,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                moreIcon(systemImage)
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func moreIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.title3)
            .frame(width: 52, height: 52)
            .glassEffect(.regular, in: Circle())
    }

    /// batch36 补充：更多面板保存视频（帖内首个视频）。
    private var firstVideoMedia: UnifiedMedia? {
        if let media = currentPost.media.first(
            where: { $0.kind == .video }) {
            return media
        }
        if let blocks = currentPost.bodyBlocks {
            for block in blocks where block.kind == .video {
                if var media = block.media {
                    if media.videoRef == nil {
                        media.videoRef = block.videoRef
                    }
                    return media
                }
                if let ref = block.videoRef,
                   let url = URL(string: "https://example.invalid/video.mp4") {
                    return UnifiedMedia(kind: .video, url: url,
                                        videoRef: ref)
                }
            }
        }
        if let ref = currentPost.videoRef,
           let url = URL(string: "https://example.invalid/video.mp4") {
            return UnifiedMedia(kind: .video, url: url, videoRef: ref)
        }
        return nil
    }

    private var fullText: String {
        var parts: [String] = []
        if let title = currentPost.title, !title.isEmpty { parts.append(title) }
        // batch47（反馈2）：文章标题/摘要进翻译与复制
        // 全文（无全文块时摘要也译，不只译空正文）。
        if let article = currentPost.article {
            if let t = article.title, !t.isEmpty { parts.append(t) }
            if !article.hasFullText,
               let s = article.summary, !s.isEmpty {
                parts.append(s)
            }
        }
        if let blocks = currentPost.bodyBlocks, !blocks.isEmpty {
            parts += blocks.compactMap { $0.kind == .text ? $0.text : nil }
        } else if !currentPost.body.isEmpty {
            parts.append(currentPost.body.plainText)
        }
        return parts.joined(separator: "\n")
    }

    /// 四平台规范链接（复制链接/系统分享共用）；拼不出返回 nil
    /// 如实提示，不编造短链。
    private var canonicalURL: URL? {
        let raw = currentPost.id.rawID
        switch currentPost.id.platform {
        case .rss:
            return currentPost.source?.rawID
                .flatMap(URL.init(string:))
        case .weibo:
            return URL(string: "https://weibo.com/detail/\(raw)")
        case .x:
            return URL(string: "https://x.com/i/status/\(XProvider.originalID(from: currentPost.id))")
        case .tieba:
            return URL(string: "https://tieba.baidu.com/p/\(raw)")
        case .zhihu:
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            switch parts[0] {
            case "answer":
                if let q = currentPost.questionID, !q.isEmpty {
                    return URL(string: "https://www.zhihu.com/question/\(q)/answer/\(parts[1])")
                }
                return URL(string: "https://www.zhihu.com/answer/\(parts[1])")
            case "question":
                return URL(string: "https://www.zhihu.com/question/\(parts[1])")
            case "article":
                return URL(string: "https://www.zhihu.com/p/\(parts[1])")
            case "pin":
                return URL(string: "https://www.zhihu.com/pin/\(parts[1])")
            case "zvideo":
                return URL(string: "https://www.zhihu.com/zvideo/\(parts[1])")
            default:
                return nil
            }
        }
    }

    // MARK: 数据与写操作（用户点按触发；失败如实提示不假成功）

    // provider = actions.provider（同一实例：贴吧详情登记的
    // firstPostID 供后续写操作用，见 UnifiedActionModel）。

    private func loadInitial() async {
        // batch24（定案10）：离线快照不发请求。
        guard !isOfflineSnapshot else { return }
        guard detailState == .idle, commentState == .idle else { return }
        // batch33（反馈7）：话题统计与详情/评论并发拉取
        // （此前串行等两者完成才拉、预取命中路径直接
        // 跳过，话题卡统计慢/不显）；缓存命中同帧上屏。
        // batch35：全部话题逐个拉统计（缓存命中同帧，
        // 未命中并发后补按名合并），不再只拉第一个。
        if currentPost.id.platform == .weibo {
            for topic in topics {
                let name = topic.name
                if let cached = UnifiedTopicStatsCache.lookup(name) {
                    topicStatsByName[name] = cached
                } else {
                    Task { @MainActor in
                        if let fetched = await UnifiedTopicStatsCache
                            .fetch(name) {
                            topicStatsByName[name] = fetched
                        }
                    }
                }
            }
        }
        // batch25（反馈4 详情秒开）：预取缓存命中同帧上屏
        // （正文+评论），随后静默校准，不显加载态。
        if let cached = UnifiedDetailPrefetchCache.lookup(post) {
            actions.replacePost(cached.post)
            if !followTouched {
                isFollowing = actions.post.viewerState.isFollowingAuthor
            }
            if !cached.comments.isEmpty {
                loadedComments = cached.comments
                nextCommentCursor = cached.nextCursor
            }
            detailState = .loaded
            commentState = .loaded
            if hidesComments {
                await loadDetail(silent: true)
            } else {
                async let detail: Void = loadDetail(silent: true)
                async let commentsLoad: Void = loadComments(
                    reset: true, silent: true)
                _ = await (detail, commentsLoad)
            }
            return
        }
        if hidesComments {
            commentState = .loaded
            await loadDetail()
            return
        }
        // 详情与评论并发：评论不被详情失败拖住，反之亦然。
        async let detail: Void = loadDetail()
        async let commentsLoad: Void = loadComments(reset: true)
        _ = await (detail, commentsLoad)
    }

    /// batch38（反馈5）：CancellationError 不再当失败
    /// 显示——请求被取消（任务重启/预取竞态）时静默
    /// 自动重试（新任务，避开已取消的父任务），最多
    /// 2 次；重试期间保持加载态，真失败才显错误行。
    private func loadDetail(silent: Bool = false,
                            attempt: Int = 0) async {
        if !silent { detailState = .loading }
        do {
            let fresh = try await provider.detail(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id)
            actions.replacePost(fresh)
            // batch42（反馈3）：详情全文到达后更新
            // 浏览记录快照（列表摘要换全文）。
            UnifiedLocalStore.shared.recordHistory(actions.post)
            // 关注态以详情真值对齐顶栏胶囊；batch25：用户已
            // 手动切换后异步回填不覆盖（点关注变已关注又被
            // 旧详情真值打回的回滚根因）。
            if !followTouched {
                isFollowing = actions.post.viewerState.isFollowingAuthor
            }
            detailState = .loaded
        } catch {
            if UnifiedErrorMessage.isCancellation(error),
               attempt < 2 {
                Task { @MainActor in
                    try? await Task.sleep(
                        for: .milliseconds(400 * (attempt + 1)))
                    await loadDetail(silent: silent,
                                     attempt: attempt + 1)
                }
                return
            }
            // 静默校准失败保留缓存/列表内容，不报错打扰；
            // 取消重试耗尽也不显 CancellationError。
            if !silent,
               !UnifiedErrorMessage.isCancellation(error) {
                detailState = .failed(UnifiedErrorMessage.text(
                    for: error, platform: post.id.platform))
            } else if detailState == .loading {
                detailState = .loaded
            }
        }
    }

    private func loadComments(reset: Bool, silent: Bool = false,
                              attempt: Int = 0) async {
        if reset {
            commentGeneration += 1
            if !silent { commentState = .loading }
            if !silent { nextCommentCursor = nil }
            loadMoreError = nil
        }
        let gen = commentGeneration
        let sort = commentSort
        do {
            let page = try await provider.commentsPage(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id,
                cursor: reset ? nil : nextCommentCursor, sort: sort)
            guard gen == commentGeneration else { return }
            if reset {
                loadedComments = page.comments
                // batch17：热评同 feed pick 口径并写共享缓存，
                // 返回列表 onAppear 贴回卡片（此前贴吧回填 2 楼）。
                let hot = UnifiedHotComment.pick(
                    from: page.comments, platform: post.id.platform)
                actions.setHotCommentIfMissing(hot)
                if let hot { UnifiedHotCommentCache.store(hot, for: post) }
            } else {
                let known = Set(loadedComments.map(\.id))
                loadedComments += page.comments.filter {
                    !known.contains($0.id)
                }
            }
            // 游标不前进（后端重复页）时停分页，防自动加载死循环。
            nextCommentCursor = page.nextCursor == (reset ? nil : nextCommentCursor)
                && !reset ? nil : page.nextCursor
            commentState = .loaded
            loadMoreError = nil
        } catch {
            guard gen == commentGeneration else { return }
            // batch38（反馈5）：评论取消同详情静默自动
            // 重试不显失败；分页取消经 loadMoreComments
            // 重进保加载态。重试耗尽的取消也不显错误。
            if UnifiedErrorMessage.isCancellation(error),
               attempt < 2 {
                Task { @MainActor in
                    try? await Task.sleep(
                        for: .milliseconds(400 * (attempt + 1)))
                    if reset {
                        await loadComments(
                            reset: true, silent: silent,
                            attempt: attempt + 1)
                    } else {
                        await loadMoreComments(attempt: attempt + 1)
                    }
                }
                return
            }
            if UnifiedErrorMessage.isCancellation(error) {
                if reset, commentState == .loading {
                    commentState = .loaded
                }
                return
            }
            let message = UnifiedErrorMessage.text(
                for: error, platform: post.id.platform)
            if reset && !silent {
                commentState = .failed(message)
            } else if !reset {
                loadMoreError = message
            }
        }
    }

    private func loadMoreComments(attempt: Int = 0) async {
        guard nextCommentCursor != nil, !isLoadingMoreComments else {
            return
        }
        isLoadingMoreComments = true
        defer { isLoadingMoreComments = false }
        await loadComments(reset: false, attempt: attempt)
    }

    // MARK: 评论区（加载/错误/空/分页，batch16-b；布局 batch16-c）

    /// batch18（反馈14）：统一评论头 共X回复 + 原生 segmented
    /// 默认/最新/热门；总数未知不编造（已加载数兜底标注）。
    private var commentHeader: some View {
        HStack(spacing: 12) {
            Text(commentCountText).font(.headline)
            Spacer()
            Picker("评论排序", selection: $commentSort) {
                ForEach(UnifiedCommentSort.allCases, id: \.self) { sort in
                    Text(sort.rawValue).tag(sort)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
            .onChange(of: commentSort) { _, _ in
                Task { await loadComments(reset: true) }
            }
        }
    }

    private var commentCountText: String {
        if let total = currentPost.counts.comments {
            return "共 \(total) 回复"
        }
        return loadedComments.isEmpty ? "评论" : "共 \(loadedComments.count) 回复"
    }

    @ViewBuilder
    private var commentsSection: some View {
        switch commentState {
        case .idle, .loading:
            VStack(alignment: .leading, spacing: 14) {
                commentHeader
                HStack(spacing: 8) {
                    ProgressView()
                    Text("评论加载中…")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                commentHeader
                Text("评论加载失败：\(message)")
                    .font(.footnote).foregroundStyle(.red)
                Button("重试") {
                    Task { await loadComments(reset: true) }
                }
                .buttonStyle(.glass)
            }
        case .loaded:
            // batch19（真机反馈7）：loaded 分支漏了评论头，
            // 评论加载成功的贴吧/知乎没头，失败的微博反而有；
            // 四平台统一补齐。
            VStack(alignment: .leading, spacing: 14) {
                commentHeader
                localCommentsList
                UnifiedCommentList(
                    comments: loadedComments,
                    postAuthorID: currentPost.author.id,
                    provider: provider, post: currentPost,
                    onNearEnd: { Task { await loadMoreComments() } },
                    onOpenAuthor: { authorRoute = $0 },
                    onMention: { mentionRoute = $0 })
                if let loadMoreError {
                    HStack(spacing: 12) {
                        Text("加载更多失败：\(loadMoreError)")
                            .font(.footnote).foregroundStyle(.red)
                        Button("重试") {
                            Task { await loadMoreComments() }
                        }
                        .font(.footnote)
                    }
                } else if isLoadingMoreComments {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                } else if !loadedComments.isEmpty {
                    Text("没有更多评论了")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// batch36：本地评论回显（标注本地，可删）。
    @ViewBuilder
    private var localCommentsList: some View {
        let records = UnifiedLocalComments.comments(for: currentPost)
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(records) { record in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("我的评论 · 本地")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(record.text).font(.subheadline)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            UnifiedLocalComments.delete(id: record.id)
                            localCommentTick += 1
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除本地评论")
                    }
                }
            }
            .id(localCommentTick)
        }
    }

    // MARK: batch18（反馈15）底部悬浮栏

    private func floatingBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            // batch24（定案9）：写评论改记笔记，本地存不发平台。
            Button { showingNoteEditor = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                    Text("记笔记").font(.subheadline)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            floatingAction(
                icon: currentPost.id.platform == .zhihu
                    ? (currentPost.viewerState.vote > 0
                       ? "hand.thumbsup.fill" : "hand.thumbsup")
                    : (currentPost.viewerState.isLiked
                       ? "heart.fill" : "heart"),
                count: currentPost.id.platform == .zhihu
                    ? currentPost.counts.upvotes : currentPost.counts.likes,
                active: currentPost.viewerState.isLiked
                    || currentPost.viewerState.vote > 0,
                label: "点赞") {
                Task { await actions.toggleLike() }
            }
            floatingAction(icon: "bubble.right",
                           count: currentPost.counts.comments,
                           active: false, label: "评论") {
                withAnimation {
                    proxy.scrollTo("unified-comments", anchor: .top)
                }
            }
            floatingAction(
                icon: currentPost.viewerState.isCollected
                    ? "star.fill" : "star",
                count: currentPost.counts.favorites,
                active: currentPost.viewerState.isCollected,
                label: "收藏") {
                Task { await actions.requestToggleCollect() }
            }
            // batch48（反馈2）：离线缓存与字号位置交换。
            // batch24（定案10）：离线缓存正文+评论+笔记，
            // 不再走相册保存（旧点按闪退且存的东西不对）。
            floatingAction(
                icon: UnifiedLocalStore.shared.isOfflineSaved(currentPost)
                    ? "arrow.down.doc.fill" : "arrow.down.doc",
                count: nil,
                active: UnifiedLocalStore.shared.isOfflineSaved(currentPost),
                label: "离线缓存") {
                Task { await saveOffline() }
            }
            // batch47（反馈5）：字号选择原生 Menu，
            // 当前档打勾；正文与评论按比例调整并
            // 持久保存，悬浮栏高度/下沿不变。
            Menu {
                ForEach(UnifiedDetailFontScale.allCases,
                        id: \.self) { option in
                    Button {
                        fontScaleRaw = option.rawValue
                    } label: {
                        if option.rawValue == fontScaleRaw {
                            Label(option.label,
                                  systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                Image(systemName: "textformat.size")
                    .foregroundStyle(Color.primary)
                    .frame(minWidth: 40, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("字号")
        }
        .padding(.horizontal, 10)
        // batch44（反馈4）：safeAreaInset 承载，
        // 高仍对齐底栏实测（隐藏前量取，缺省 62），
        // 宽度锁满容器不再被内容撑宽，下沿由安全区
        // 自动避让（距安全区底 6）。
        .frame(maxWidth: .infinity)
        .frame(height: tabBarHeight)
        .glassEffect(.regular.interactive(), in: Capsule())
        .padding(.horizontal, 16)
        // batch45（反馈1）：下移贴近底栏位置
        // （safeAreaInset 原距安全区 6 太靠上）。
        .padding(.bottom, 2)
        .offset(y: 14)
    }

    private func floatingAction(icon: String, count: Int?, active: Bool,
                                label: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                // batch60（反馈3）：悬浮栏同乐观动画。
                Image(systemName: icon)
                    .symbolEffect(.bounce, value: active)
                    .contentTransition(.symbolEffect(.replace))
                if let count {
                    Text(UnifiedActionBar.countText(count))
                        .font(.caption)
                }
            }
            .foregroundStyle(active ? Color.unifiedAccent : Color.primary)
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// batch24（定案10）：离线保存正文全文+评论+笔记。
    /// 评论未加载完先拉首屏再存；拉取失败仍存正文+笔记
    /// 并如实提示评论未存全，不闪退不假成功。
    private func saveOffline() async {
        guard !isSavingOffline else { return }
        isSavingOffline = true
        defer { isSavingOffline = false }
        var note = ""
        if !isOfflineSnapshot, loadedComments.isEmpty,
           (currentPost.counts.comments ?? 0) > 0 {
            await loadComments(reset: true)
            if loadedComments.isEmpty {
                note = "（评论加载失败，未存入）"
            }
        }
        UnifiedLocalStore.shared.saveOffline(
            post: currentPost, comments: loadedComments)
        actionMessage = "已离线缓存正文、\(loadedComments.count) 条评论"
            + (UnifiedLocalStore.shared.note(for: currentPost) != nil
               ? "与笔记" : "") + note
    }

    private func detailErrorRow(_ message: String) -> some View {
        HStack(spacing: 12) {
            Label("详情加载失败，当前为列表内容：\(message)",
                  systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Button("重试") { Task { await loadDetail() } }
                .font(.footnote)
        }
    }

    private var isBlocked: Bool { blockedState }

    private func toggleFollow() async {
        guard !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        // batch36：关注默认留本地，不登录不发请求。
        // batch43：RSS 无账号，关注订阅源恒留本地。
        if !UnifiedSyncSettings.followToAccount
            || currentPost.id.platform == .rss {
            let target = !isFollowing
            followTouched = true
            withAnimation(.snappy(duration: 0.2)) {
                isFollowing = target
            }
            actions.setFollowingAuthor(target)
            UnifiedLocalFollows.setFollowing(
                currentPost.id.platform, author: currentPost.author,
                following: target)
            return
        }
        let account = await provider.account()
        guard account.isLoggedIn else {
            actionMessage = "未登录\(currentPost.id.platform.rawValue)，请先在「我的」登录后重试"
            return
        }
        if let selfID = account.author?.id, !selfID.isEmpty,
           selfID == currentPost.author.id {
            actionMessage = "不能关注自己"
            return
        }
        // batch25（反馈7）：乐观更新立即落位并标记手动
        // 切换，详情异步回填不再覆盖；仅请求失败才回滚
        // 并如实提示。此前等请求回来才翻转、且 loadDetail
        // 后到用旧真值覆盖，表现为闪烁+自动变回。
        let target = !isFollowing
        followTouched = true
        withAnimation(.snappy(duration: 0.2)) { isFollowing = target }
        actions.setFollowingAuthor(target)
        do {
            try await provider.setFollowingAuthor(
                currentPost.author, routeOwner: currentPost.routeOwner,
                following: target)
            actionMessage = nil
        } catch {
            withAnimation(.snappy(duration: 0.2)) {
                isFollowing = !target
            }
            actions.setFollowingAuthor(!target)
            actionMessage = "关注操作失败：\(UnifiedErrorMessage.text(for: error, platform: currentPost.id.platform))"
        }
    }

    /// batch48（反馈5/7）+batch49（反馈2）：详情
    /// 屏蔽该条信息，存帖快照记录；不弹窗不
    /// toast，退回信息流后该卡原生动画消失
    /// （UnifiedFeedModel 待移除队列）。屏蔽人
    /// 去个人主页，话题去话题卡。
    private func blockPost() {
        let target = !blockedState
        UnifiedFilterStore.setPostBlocked(
            currentPost, blocked: target)
        blockedState = target
    }
}

extension UnifiedMedia {
    /// 长图判定：仅宽高数据齐全且高≥2.5×宽才算；尺寸缺失
    /// （知乎 feed 图/X 部分图）判定不可靠，不显徽标。
    var isLongImage: Bool {
        guard let width, let height, width > 0 else { return false }
        return Double(height) >= Double(width) * 2.5
    }
}


/// batch18（反馈13）：自绘顶栏隐藏原生返回钮后，重新启用
/// UINavigationController 原生 interactive pop 手势（系统方案，
/// 无 SwiftUI 等价 API）。栈深 >1 才允许，离开恢复默认 delegate。
struct InteractivePopEnabler: UIViewControllerRepresentable {
    /// batch30：pop 进度回传 SwiftUI 驱动悬浮栏淡出。
    var onPopProgress: (Double) -> Void = { _ in }
    /// batch30：底栏实测（高, 下沿距屏底）回传对齐悬浮栏。
    var onTabBarMetrics: (Double, Double) -> Void = { _, _ in }
    /// batch33（反馈1/10）：是否隐藏底栏。仅详情页隐藏；
    /// 吧页/话题流/搜索流等信息流页只启用返回手势、底栏
    /// 必须存在（此前这些页挂同一组件把底栏一并藏了，
    /// 且计数泄漏后回首页/退出话题底栏不恢复）。
    var hidesTabBar = true
    /// batch33：全屏右滑返回（设置开关，详情页传）。
    var fullScreenPop = false

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = PopEnablerController()
        controller.onPopProgress = onPopProgress
        controller.onTabBarMetrics = onTabBarMetrics
        controller.hidesTabBar = hidesTabBar
        controller.fullScreenPop = fullScreenPop
        return controller
    }
    func updateUIViewController(_ controller: UIViewController,
                                context: Context) {
        guard let controller = controller as? PopEnablerController
        else { return }
        controller.onPopProgress = onPopProgress
        controller.onTabBarMetrics = onTabBarMetrics
        controller.hidesTabBar = hidesTabBar
        controller.fullScreenPop = fullScreenPop
    }
    static func dismantleUIViewController(
        _ controller: UIViewController, coordinator: ()) {
        // batch33：视图被拆时兜底恢复，计数不得泄漏到
        // 下一页（进帖返回底栏消失根因之一）。
        (controller as? PopEnablerController)?.restoreTabBarForDismantle()
    }

    final class PopEnablerController: UIViewController,
        UIGestureRecognizerDelegate {
        var onPopProgress: (Double) -> Void = { _ in }
        var onTabBarMetrics: (Double, Double) -> Void = { _, _ in }
        var hidesTabBar = true
        var fullScreenPop = false
        private var panGesture: UIPanGestureRecognizer?
        private var didTriggerFullScreenPop = false
        // batch27（反馈1）：详情底栏隐藏引用计数。嵌套详情
        // （详情→详情）计数>0 保持隐藏。
        // batch30：pop 时不再 willDisappear 立即恢复（底栏
        // 提前出现压在详情上）；改 transitionCoordinator
        // alongside 动画：底栏 alpha 0→1 + 下移 12→0 随
        // pop 进度淡入上移，交互取消则回滚隐藏；悬浮栏
        // 经 onPopProgress 同步淡出下移。
        private static var tabBarHideCount = 0
        private var didHideTabBar = false

        private func measureTabBar() {
            guard let tabBar = tabBarController?.tabBar,
                  let window = tabBar.window ?? view.window
            else { return }
            let frame = tabBar.convert(tabBar.bounds, to: window)
            let height = Double(frame.height)
            let bottomInset = Double(window.bounds.height - frame.maxY)
            // 仅采信胶囊形实测（高 50–70 / 下沿 10–35）；
            // frame 含安全区等异常形态时保留缺省估值。
            if (50...70).contains(height),
               (10...35).contains(bottomInset) {
                onTabBarMetrics(height, bottomInset)
            }
        }

        /// batch33：非详情页出现时强制恢复底栏并清计数
        /// （TabBarVisibilityRestorer 调用，viewDidAppear
        /// 时机不打断 pop 淡入动画）。
        static func forceRestoreTabBar(from controller: UIViewController) {
            tabBarHideCount = 0
            guard let tabBar = controller.tabBarController?.tabBar
            else { return }
            tabBar.isHidden = false
            tabBar.alpha = 1
            tabBar.transform = .identity
        }

        func restoreTabBarForDismantle() {
            guard didHideTabBar else { return }
            didHideTabBar = false
            Self.tabBarHideCount = max(0, Self.tabBarHideCount - 1)
            if Self.tabBarHideCount == 0,
               let tabBar = tabBarController?.tabBar {
                tabBar.isHidden = false
                tabBar.alpha = 1
                tabBar.transform = .identity
            }
        }

        private func hideTabBar() {
            guard hidesTabBar else { return }
            // 已计数时仍重申隐藏（切 tab 回来底栏可能被
            // 其他页恢复器显示，详情页必须再藏）。
            if didHideTabBar {
                tabBarController?.tabBar.isHidden = true
                return
            }
            measureTabBar()
            didHideTabBar = true
            Self.tabBarHideCount += 1
            if let tabBar = tabBarController?.tabBar {
                tabBar.isHidden = true
                tabBar.alpha = 1
                tabBar.transform = .identity
            }
            onPopProgress(0)
        }

        private func restoreTabBar(animated: Bool) {
            guard didHideTabBar else { return }
            didHideTabBar = false
            Self.tabBarHideCount = max(0, Self.tabBarHideCount - 1)
            guard Self.tabBarHideCount == 0,
                  let tabBar = tabBarController?.tabBar
            else { return }
            guard animated, let coordinator = transitionCoordinator
            else {
                tabBar.isHidden = false
                tabBar.alpha = 1
                tabBar.transform = .identity
                onPopProgress(1)
                return
            }
            // 底栏随 pop 进度淡入上移（alongside 动画被
            // 交互手势 scrub 驱动，不提前整块出现）。
            tabBar.isHidden = false
            tabBar.alpha = 0
            tabBar.transform = CGAffineTransform(
                translationX: 0, y: 12)
            coordinator.animate(alongsideTransition: { _ in
                tabBar.alpha = 1
                tabBar.transform = .identity
            }, completion: { [weak self] context in
                if context.isCancelled {
                    tabBar.isHidden = true
                    tabBar.alpha = 1
                    tabBar.transform = .identity
                    // viewWillAppear 可能已先行 hideTabBar
                    // 计数，避免重复 +1 泄漏。
                    if self?.didHideTabBar == false {
                        self?.didHideTabBar = true
                        Self.tabBarHideCount += 1
                    }
                    self?.onPopProgress(0)
                }
            })
            // 悬浮栏同步淡出：交互中按 percentComplete，
            // 非交互（点返回）按转场时长动画到 1。
            if coordinator.isInteractive {
                coordinator.notifyWhenInteractionChanges {
                    [weak self] context in
                    if context.isCancelled {
                        self?.onPopProgress(0)
                    } else {
                        self?.onPopProgress(
                            Double(context.percentComplete))
                    }
                }
            } else {
                let duration = coordinator.transitionDuration
                DispatchQueue.main.async { [weak self] in
                    withAnimation(.easeInOut(duration: duration)) {
                        self?.onPopProgress(1)
                    }
                }
            }
        }
        // batch19（真机反馈8）：background 挂载时 viewWillAppear
        // 可能早于入栈、navigationController 为 nil 而漏启用；
        // viewDidAppear 再补一次，四平台同一详情统一生效。
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            enablePop()
            hideTabBar()
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enablePop()
            hideTabBar()
            installFullScreenPopIfNeeded()
        }
        private func enablePop() {
            guard let nav = navigationController,
                  let gesture = nav.interactivePopGestureRecognizer
            else { return }
            gesture.isEnabled = true
            gesture.delegate = self
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // batch33（反馈1）：本控制器是 background 挂载的
            // 子 VC，pop 时 isMovingFromParent 常为 false，
            // 旧判定漏恢复、计数泄漏，进帖返回/搜索进话题
            // 退出后底栏消失。改按导航栈包含关系判定：
            // 祖先 VC 已不在栈内=真 pop（恢复）；仍在栈内
            // =push 进下级（保持隐藏）。
            if isPopping {
                restoreTabBar(animated: animated)
            }
            // 全屏手势装在导航视图上，离开本页即摘除，
            // 不得残留到信息流页误触返回。
            if let panGesture {
                panGesture.view?.removeGestureRecognizer(panGesture)
                self.panGesture = nil
            }
            if navigationController?.interactivePopGestureRecognizer?.delegate === self {
                navigationController?.interactivePopGestureRecognizer?.delegate = nil
            }
        }

        private var isPopping: Bool {
            if isMovingFromParent || isBeingDismissed { return true }
            guard let nav = navigationController else { return true }
            var current: UIViewController? = self
            while let vc = current {
                if nav.viewControllers.contains(vc) { return false }
                current = vc.parent
            }
            return true
        }

        // batch33：全屏右滑返回。横向占优且位移过阈值才
        // pop，纵滚/横滑分页不误触；与原生边缘手势并存，
        // 设置可关（fullScreenPop=false 不装手势）。
        private func installFullScreenPopIfNeeded() {
            guard fullScreenPop, panGesture == nil,
                  let navView = navigationController?.view
            else { return }
            let pan = UIPanGestureRecognizer(
                target: self, action: #selector(handleFullScreenPan(_:)))
            pan.delegate = self
            pan.cancelsTouchesInView = false
            navView.addGestureRecognizer(pan)
            panGesture = pan
        }

        @objc private func handleFullScreenPan(
            _ gesture: UIPanGestureRecognizer) {
            guard fullScreenPop, !didTriggerFullScreenPop,
                  let nav = navigationController,
                  nav.viewControllers.count > 1
            else { return }
            let translation = gesture.translation(in: gesture.view)
            let velocity = gesture.velocity(in: gesture.view)
            if gesture.state == .changed || gesture.state == .ended {
                if translation.x > 90,
                   abs(translation.y) < 60,
                   velocity.x > -100 {
                    didTriggerFullScreenPop = true
                    nav.popViewController(animated: true)
                }
            }
            if gesture.state == .ended || gesture.state == .cancelled {
                didTriggerFullScreenPop = false
            }
        }
        func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
        // 边缘返回与内容横向滚动（多图 pager）同时识别，
        // 边缘起手归系统 pop，不被 pager 抢走。
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

/// batch33（反馈1/10）：非详情页底栏恢复器。信息流/个人
/// 空间/联系人/热榜/话题流等页面出现（viewDidAppear，
/// 转场已完成）即强制底栏可见并清隐藏计数，详情隐藏
/// 泄漏不再带回这些页面。仅详情页隐藏底栏。
struct TabBarVisibilityRestorer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        RestorerController()
    }
    func updateUIViewController(_ controller: UIViewController,
                                context: Context) {}

    final class RestorerController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            InteractivePopEnabler.PopEnablerController
                .forceRestoreTabBar(from: self)
        }
    }
}


/// batch36 补充：详情链接 sheet 身份包装。
private struct SafariLinkItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
