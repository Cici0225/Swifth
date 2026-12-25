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
    @State private var topicStats: UnifiedTopicRef?
    @State private var isFollowing: Bool
    @State private var showingMore = false
    @State private var actionMessage: String?
    @State private var isTogglingFollow = false
    @State private var commentSort: UnifiedCommentSort = .default
    @State private var commentGeneration = 0
    @State private var showingCommentComposer = false
    @State private var commentDraft = ""
    @State private var isPostingComment = false

    private enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    init(post: UnifiedPost, comments: [UnifiedComment] = [],
         initialAnchor: UnifiedPostRoute.Anchor = .top) {
        self.post = post
        self.initialAnchor = initialAnchor
        self.comments = comments
        _actions = State(initialValue: UnifiedActionModel(post: post))
        _loadedComments = State(initialValue: comments)
        _isFollowing = State(initialValue: post.viewerState.isFollowingAuthor)
    }

    private var provider: any PlatformContentProvider { actions.provider }
    /// 详情真值（actions 持有可变副本，乐观更新/详情替换后
    /// 全页以此渲染；feed 传入的 post 只作初始与身份）。
    private var currentPost: UnifiedPost { actions.post }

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

    private var topics: [UnifiedTopicRef] {
        if let topicStats, currentPost.id.platform == .weibo {
            return [topicStats]
        }
        return currentPost.topics
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !topImages.isEmpty {
                        topImagePager
                    }
                    if let title = currentPost.title, !title.isEmpty,
                       currentPost.id.platform != .zhihu || topics.isEmpty {
                        // 知乎问题标题已进话题卡，避免与正文重复
                        // 两遍；无话题卡时（文章等）标题照常显示。
                        Text(title).font(.title3.weight(.bold))
                            .textSelection(.enabled)
                    }
                    if case .failed(let message) = detailState {
                        detailErrorRow(message)
                    }
                    bodyContent
                    if !topics.isEmpty {
                        UnifiedTopicCardStrip(post: currentPost,
                                              topics: topics)
                    }
                    // batch14：知乎独有区（视频/关注问题/连续
                    // 阅读/屏蔽作者），其余平台不渲染。
                    if currentPost.id.platform == .zhihu {
                        ZhihuDetailExtrasView(post: currentPost)
                    }
                    if let quoted = currentPost.quoted {
                        UnifiedQuotedCard(post: quoted.post)
                    }
                    // batch18（反馈14）：详情去三大键，点赞/收藏
                    // 迁底部悬浮栏（反馈15），此处直接评论头。
                    commentsSection
                        .id("unified-comments")
                }
                .padding(16)
                .padding(.bottom, 72)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                floatingBar(proxy: proxy)
            }
            .task {
                if initialAnchor == .comments {
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation {
                        proxy.scrollTo("unified-comments", anchor: .top)
                    }
                }
                await loadInitial()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        // batch18（反馈15）：详情藏主底栏。
        .toolbar(.hidden, for: .tabBar)
        // batch18（反馈13）：自绘顶栏下恢复原生边缘左滑返回。
        .background(InteractivePopEnabler())
        .sheet(isPresented: $showingCommentComposer) { commentComposer }
        .sheet(isPresented: $showingMore) { moreSheet }
        .fullScreenCover(isPresented: Binding(
            get: { browserIndex != nil },
            set: { if !$0 { browserIndex = nil } })) {
            UnifiedImageBrowser(media: topImages,
                                initialIndex: browserIndex ?? 0)
        }
        .alert("提示", isPresented: Binding(
            get: { actionMessage != nil },
            set: { if !$0 { actionMessage = nil } })) {
            Button("好", role: .cancel) { actionMessage = nil }
        } message: {
            Text(actionMessage ?? "")
        }
        .onChange(of: topImages.count) { _, count in
            if imageIndex >= count { imageIndex = max(0, count - 1) }
        }
        .alert("提示", isPresented: Binding(
            get: { actions.alertMessage != nil },
            set: { if !$0 { actions.alertMessage = nil } })) {
            Button("好", role: .cancel) { actions.alertMessage = nil }
        } message: {
            Text(actions.alertMessage ?? "")
        }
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
            UnifiedAvatarView(author: currentPost.author, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(currentPost.author.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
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
            Button(isFollowing ? "已关注" : "关注") {
                Task { await toggleFollow() }
            }
            .buttonStyle(.glassProminent)
            .font(.footnote.weight(.semibold))
            .disabled(isTogglingFollow)
            .opacity(isTogglingFollow ? 0.5 : 1)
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
        .background(.ultraThinMaterial)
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

    private var topImagePager: some View {
        TabView(selection: $imageIndex) {
            ForEach(Array(topImages.enumerated()), id: \.element.id) { index, media in
                ZStack(alignment: .bottomTrailing) {
                    UnifiedImageView(media: media, opensBrowser: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    if media.isLongImage {
                        Text("长图")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(8)
                    }
                }
                .contentShape(Rectangle())
                .tag(index)
                .onTapGesture { browserIndex = index }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: topImages.count > 1 ? .always : .never))
        .aspectRatio(pagerAspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    /// pager 高度按首图比例，钳制避免长图/宽图撑爆首屏；
    /// 无尺寸数据用 4:3（与旧网格一致）。
    private var pagerAspectRatio: Double {
        let ratio = topImages.first?.aspectRatio ?? 4.0 / 3.0
        return min(max(ratio, 0.75), 1.91)
    }

    // MARK: 正文（文字在图片下；长按原生拷贝/全选）

    @ViewBuilder
    private var bodyContent: some View {
        if let blocks = currentPost.bodyBlocks, !blocks.isEmpty {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block.kind {
                case .text:
                    if let text = block.text, !text.isEmpty {
                        RichTextView(richText: RichText(parsing: text))
                            .font(.body)
                            .textSelection(.enabled)
                    }
                case .image:
                    // 图片已抽到置顶 pager；media.kind=.video 的
                    // 旧数据（贴吧曾标 image 块）走统一播放器
                    // 双保险，不进看图浏览器转圈（batch16-b）。
                    if let media = block.media, media.kind == .video {
                        UnifiedVideoView(media: media)
                    } else {
                        EmptyView()
                    }
                case .video:
                    // batch16-b（反馈8）：统一播放器替代知乎
                    // 专属块（direct/zhihu 两类 videoRef 都能
                    // 解析），封面+点按播放、失败如实报错。
                    // ZhihuVideoBlockView 本体保留，知乎独有区
                    // 仍用。
                    UnifiedVideoView(
                        media: block.media, videoRef: block.videoRef,
                        platform: currentPost.id.platform)
                }
            }
        } else {
            if !currentPost.body.isEmpty {
                RichTextView(richText: currentPost.body).font(.body)
                    .textSelection(.enabled)
            }
            // 知乎独立视频由独有区播放器承载，媒体区不再
            // 重复放同一视频封面（batch16-b 双封面修复）；
            // 其余平台视频走统一播放器网格。
            let videos = currentPost.id.platform == .zhihu
                && currentPost.videoRef != nil
                ? []
                : currentPost.media.filter { $0.kind == .video }
            if !videos.isEmpty {
                UnifiedMediaGrid(media: videos)
            }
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
                    Task { await actions.toggleCollect() }
                }
                moreItem(isBlocked ? "取消屏蔽" : "屏蔽",
                         systemImage: "person.slash") {
                    blockAuthor()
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
            Button("取消") { showingMore = false }
                .buttonStyle(.glass)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .padding(20)
        .presentationDetents([.height(190)])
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

    private var fullText: String {
        var parts: [String] = []
        if let title = currentPost.title, !title.isEmpty { parts.append(title) }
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
        guard detailState == .idle, commentState == .idle else { return }
        // 详情与评论并发：评论不被详情失败拖住，反之亦然。
        async let detail: Void = loadDetail()
        async let commentsLoad: Void = loadComments(reset: true)
        _ = await (detail, commentsLoad)
        // 微博话题阅读/讨论后补（topicHeads 接线，batch16-c），
        // 失败隐藏统计只显话题名。
        if currentPost.id.platform == .weibo,
           let name = currentPost.topics.first?.name {
            topicStats = await WeiboProvider().topicStats(name: name)
        }
    }

    private func loadDetail() async {
        detailState = .loading
        do {
            let fresh = try await provider.detail(
                postID: post.id, routeOwner: post.routeOwner,
                authorID: post.author.id)
            actions.replacePost(fresh)
            // 关注态以详情真值对齐顶栏胶囊（batch16-c 初值
            // 仅微博映射，详情刷新后自动准）。
            isFollowing = actions.post.viewerState.isFollowingAuthor
            detailState = .loaded
        } catch {
            // 保留 feed 帖正文，明示降级可重试（不删功能）。
            detailState = .failed(UnifiedErrorMessage.text(
                for: error, platform: post.id.platform))
        }
    }

    private func loadComments(reset: Bool) async {
        if reset {
            commentGeneration += 1
            commentState = .loading
            nextCommentCursor = nil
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
            let message = UnifiedErrorMessage.text(
                for: error, platform: post.id.platform)
            if reset {
                commentState = .failed(message)
            } else {
                loadMoreError = message
            }
        }
    }

    private func loadMoreComments() async {
        guard nextCommentCursor != nil, !isLoadingMoreComments else {
            return
        }
        isLoadingMoreComments = true
        defer { isLoadingMoreComments = false }
        await loadComments(reset: false)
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
            VStack(alignment: .leading, spacing: 14) {
                UnifiedCommentList(
                    comments: loadedComments,
                    postAuthorID: currentPost.author.id,
                    provider: provider, post: currentPost,
                    onNearEnd: { Task { await loadMoreComments() } })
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

    // MARK: batch18（反馈15）底部悬浮栏

    private func floatingBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Button { showingCommentComposer = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil")
                    Text("写评论").font(.subheadline)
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
                Task { await actions.toggleCollect() }
            }
            floatingAction(icon: "square.and.arrow.down", count: nil,
                           active: false, label: "保存原图") {
                Task { await saveFirstImage() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.interactive(), in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func floatingAction(icon: String, count: Int?, active: Bool,
                                label: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                if let count {
                    Text(UnifiedActionBar.countText(count))
                        .font(.caption)
                }
            }
            .foregroundStyle(active ? Color.accentColor : Color.primary)
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var commentComposer: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("写评论…", text: $commentDraft, axis: .vertical)
                    .lineLimit(3...8)
                    .textFieldStyle(.roundedBorder)
                Spacer()
            }
            .padding(16)
            .navigationTitle("写评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingCommentComposer = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isPostingComment ? "发送中…" : "发送") {
                        Task { await postComment() }
                    }
                    .disabled(isPostingComment
                              || commentDraft.trimmingCharacters(
                                  in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func postComment() async {
        guard !isPostingComment else { return }
        isPostingComment = true
        defer { isPostingComment = false }
        do {
            try await provider.postComment(
                post: currentPost,
                text: commentDraft.trimmingCharacters(
                    in: .whitespacesAndNewlines))
            commentDraft = ""
            showingCommentComposer = false
            await loadComments(reset: true)
        } catch {
            actionMessage = UnifiedErrorMessage.text(
                for: error, platform: currentPost.id.platform)
        }
    }

    /// 保存语义明确为保存首图原图到相册（与全屏长按一致）。
    private func saveFirstImage() async {
        guard let media = topImages.first else {
            actionMessage = "无可保存图片"
            return
        }
        let browser = UnifiedImageBrowser(media: [media], initialIndex: 0)
        actionMessage = await browser.saveOriginal(media)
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

    private var isBlocked: Bool {
        UnifiedFilterStore.load().blockedAuthorIDs.contains(
            "\(currentPost.id.platform.rawValue):\(currentPost.author.id)")
    }

    private func toggleFollow() async {
        guard !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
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
        do {
            try await provider.setFollowingAuthor(
                currentPost.author, routeOwner: currentPost.routeOwner,
                following: !isFollowing)
            isFollowing.toggle()
            actionMessage = nil
        } catch {
            actionMessage = "关注操作失败：\(UnifiedErrorMessage.text(for: error, platform: currentPost.id.platform))"
        }
    }

    private func blockAuthor() {
        guard !currentPost.author.id.isEmpty else {
            actionMessage = "作者 ID 缺失，无法屏蔽"
            return
        }
        var rules = UnifiedFilterStore.load()
        let key = "\(currentPost.id.platform.rawValue):\(currentPost.author.id)"
        if rules.blockedAuthorIDs.contains(key) {
            rules.blockedAuthorIDs.removeAll { $0 == key }
            UnifiedFilterStore.save(rules)
            actionMessage = "已取消屏蔽 \(currentPost.author.name)"
        } else {
            rules.blockedAuthorIDs.append(key)
            UnifiedFilterStore.save(rules)
            actionMessage = "已在 Swifth 中屏蔽 \(currentPost.author.name)"
        }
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
    func makeUIViewController(context: Context) -> UIViewController {
        PopEnablerController()
    }
    func updateUIViewController(_ controller: UIViewController,
                                context: Context) {}

    final class PopEnablerController: UIViewController,
        UIGestureRecognizerDelegate {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard let nav = navigationController,
                  let gesture = nav.interactivePopGestureRecognizer
            else { return }
            gesture.isEnabled = true
            gesture.delegate = self
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if navigationController?.interactivePopGestureRecognizer?.delegate === self {
                navigationController?.interactivePopGestureRecognizer?.delegate = nil
            }
        }
        func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
