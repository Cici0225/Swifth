import SwiftUI

// 评论类唯一实现：列表/楼层/回复一套；无接口平台如实占位。
// 对照 Swift/App/UnifiedComment.swift。回复输入属写操作，
// 仅用户点击触发；发布功能砍掉不含发帖，评论回复保留接口位。
//
// batch16-c 评论布局：头像 | 用户名+楼主徽标 / 正文 /
// 底行左「楼主回复了」+时间，右赞+回复数。
// 数据缺项一律隐藏（不填 0、不编造）：
// - 楼主徽标：评论作者 id == 帖作者 id 才显（id 缺失不显）；
// - 「楼主回复了」：该评论的回复里有楼主才显；
// - 回复数：counts.comments（微博 childCount/X repliesCount/
//   知乎·贴吧已加载子回复数），无则隐藏；
// - 时间/赞缺失隐藏。楼层号（贴吧）保留在用户名后。
// batch16-b（反馈5）：底行赞真接线（微博/知乎/X 回复帖），
// 乐观更新+失败回滚+未登录提示；贴吧 Core 无楼层赞签名，
// 只显示赞数不给按钮。列表加载/分页/错误态由详情页驱动。

struct UnifiedCommentList: View {
    let comments: [UnifiedComment]
    /// 帖作者 id（楼主判定）；空串=未知，不显楼主徽标。
    var postAuthorID: String = ""
    /// 评论赞接线上下文：详情页传入 provider+来源帖
    /// （routeOwner 透传）；nil 时只读展示（旧调用兼容）。
    var provider: (any PlatformContentProvider)? = nil
    var post: UnifiedPost? = nil
    /// batch18（反馈16）：倒数第5条哨兵提前预加载回调。
    var onNearEnd: (() -> Void)? = nil
    /// batch41（反馈1）：评论头像/名字/@回调宿主路由
    /// 状态（详情层注册目的地）。
    var onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil

    var body: some View {
        // batch30：评论间距按酷安实测调宽至约 18pt
        // （batch29 的 12pt 真机仍偏紧）。
        LazyVStack(alignment: .leading, spacing: 18) {
            if comments.isEmpty {
                Text("暂无评论").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Array(comments.enumerated()), id: \.element.id) { index, comment in
                UnifiedCommentThread(comment: comment,
                                     postAuthorID: postAuthorID,
                                     provider: provider, post: post,
                                     onOpenAuthor: onOpenAuthor,
                                     onMention: onMention)
                    .onAppear {
                        if index >= comments.count - 5 { onNearEnd?() }
                    }
            }
        }
    }
}


/// batch28（反馈8）：楼中楼改 Push 进评论详情页——
/// 预览先显 2 条，点「共X条回复」进入详情页看全部，
/// 不再 DisclosureGroup 原地展开。
struct UnifiedCommentThread: View {
    let comment: UnifiedComment
    var postAuthorID: String = ""
    var provider: (any PlatformContentProvider)? = nil
    var post: UnifiedPost? = nil
    var onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil

    private var total: Int { comment.counts.comments ?? comment.replies.count }
    private var canExpand: Bool { comment.replies.count > 2 || total > comment.replies.count }
    private var authorReplied: Bool {
        !postAuthorID.isEmpty && postAuthorID != "0"
            && comment.replies.contains { $0.author.id == postAuthorID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UnifiedCommentRow(comment: comment, postAuthorID: postAuthorID,
                              provider: provider, post: post,
                              authorRepliedOverride: authorReplied,
                              onOpenAuthor: onOpenAuthor,
                              onMention: onMention)
            if !comment.replies.isEmpty || canExpand {
                // batch29（反馈6 酷安规格）：楼中楼灰框
                // 内边距横10纵8圆角7，条目间距6。
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(comment.replies.prefix(2))) { reply in
                        UnifiedCommentRow(comment: reply, postAuthorID: postAuthorID,
                                          provider: provider, post: post,
                                          isNested: true,
                                          onOpenAuthor: onOpenAuthor,
                                          onMention: onMention)
                    }
                    if canExpand {
                        NavigationLink {
                            UnifiedCommentDetailPage(
                                comment: comment,
                                postAuthorID: postAuthorID,
                                provider: provider, post: post)
                        } label: {
                            HStack(spacing: 4) {
                                Text("共 \(total) 条回复")
                                    .font(.caption.weight(.semibold))
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(UnifiedSurface.replyBackground,
                            in: RoundedRectangle(cornerRadius: 7))
                .padding(.leading, 42)
            }
        }
    }
}

/// 评论详情页：顶原评论 + 全部回复（childComments 分页
/// 续拉），四平台统一。
struct UnifiedCommentDetailPage: View {
    let comment: UnifiedComment
    var postAuthorID: String = ""
    var provider: (any PlatformContentProvider)? = nil
    var post: UnifiedPost? = nil
    @State private var loaded: [UnifiedComment] = []
    @State private var nextCursor: String?
    @State private var loading = false
    @State private var error: String?
    @State private var didLoad = false
    /// batch41（反馈1）：本页在栈顶时头像/@路由由
    /// 本页状态驱动（不改栈下详情页状态）。
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?

    private var total: Int { comment.counts.comments ?? shown.count }
    private var shown: [UnifiedComment] {
        var seen = Set<String>()
        return (comment.replies + loaded).filter { seen.insert($0.id).inserted }
    }
    private var needsFetch: Bool {
        provider?.supportsChildComments == true
            && (comment.counts.comments ?? 0) > shown.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                UnifiedCommentRow(comment: comment,
                                  postAuthorID: postAuthorID,
                                  provider: provider, post: post,
                                  onOpenAuthor: { authorRoute = $0 },
                                  onMention: { mentionRoute = $0 })
                Divider()
                Text("共 \(total) 条回复")
                    .font(.subheadline.weight(.semibold))
                if shown.isEmpty && !loading {
                    Text("暂无回复").font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { reply in
                    replyRow(reply)
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let error {
                    HStack(spacing: 8) {
                        Text(error).font(.caption).foregroundStyle(.red)
                        Button("重试") { Task { await load() } }
                            .font(.caption.weight(.semibold))
                    }
                }
                if nextCursor != nil && !loading {
                    Button("加载更多回复") { Task { await load() } }
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .navigationTitle("评论详情")
        .navigationBarTitleDisplayMode(.inline)
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
        .task {
            guard !didLoad else { return }
            didLoad = true
            if needsFetch { await load() }
        }
    }

    // 回复行构造（与列表同组件同语义）。
    private func replyRow(_ reply: UnifiedComment) -> some View {
        UnifiedCommentRow(comment: reply, postAuthorID: postAuthorID,
                          provider: provider, post: post,
                          isNested: true,
                          onOpenAuthor: { authorRoute = $0 },
                          onMention: { mentionRoute = $0 })
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(UnifiedSurface.replyBackground,
                        in: RoundedRectangle(cornerRadius: 7))
            .padding(.leading, 42)
    }

    private func load() async {
        guard let provider, let post, !loading else { return }
        loading = true; defer { loading = false }
        do {
            let page = try await provider.childComments(
                post: post, comment: comment, cursor: nextCursor)
            loaded += page.comments; nextCursor = page.nextCursor; error = nil
        } catch {
            self.error = UnifiedErrorMessage.text(for: error, platform: post.id.platform)
        }
    }
}

struct UnifiedCommentRow: View {
    let comment: UnifiedComment
    var postAuthorID: String = ""
    var provider: (any PlatformContentProvider)? = nil
    var post: UnifiedPost? = nil
    /// batch18（反馈17）：Thread 按预览+展开数据判定后传入。
    var authorRepliedOverride: Bool? = nil
    /// batch29（反馈6）：楼中楼行（字号小一档）。
    var isNested = false
    /// batch41（反馈1）：头像/名字/@独立 Button 回调
    /// 宿主路由状态。此前评论头像只是图片、名字纯
    /// 文本、正文没传平台，@根本没接线。
    var onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil

    @State private var isLiked: Bool
    @State private var likeCount: Int?
    @State private var isToggling = false
    @State private var alertMessage: String?
    // batch45（反馈3）：评论区翻译（同正文模型）。
    @State private var translation = UnifiedTranslationModel()
    @AppStorage(UnifiedTranslationSettings.autoTranslateKey)
    private var autoTranslate = false
    /// batch47（反馈5）：评论字号随详情字号档位
    /// 按比例调整，默认标准=现字号。
    @AppStorage(UnifiedDetailFontScale.storageKey)
    private var fontScaleRaw =
        UnifiedDetailFontScale.standard.rawValue
    private var fontScale: CGFloat {
        UnifiedDetailFontScale.from(fontScaleRaw).scale
    }

    init(comment: UnifiedComment,
         postAuthorID: String = "",
         provider: (any PlatformContentProvider)? = nil,
         post: UnifiedPost? = nil,
         authorRepliedOverride: Bool? = nil,
         isNested: Bool = false,
         onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil,
         onMention: ((UnifiedMentionRoute) -> Void)? = nil) {
        self.comment = comment
        self.postAuthorID = postAuthorID
        self.provider = provider
        self.post = post
        self.authorRepliedOverride = authorRepliedOverride
        self.isNested = isNested
        self.onOpenAuthor = onOpenAuthor
        self.onMention = onMention
        _isLiked = State(initialValue: comment.viewerState.isLiked)
        _likeCount = State(initialValue: comment.counts.likes)
    }

    private var canLike: Bool {
        provider?.supportsCommentLike == true && post != nil
    }

    private var isPostAuthor: Bool {
        !postAuthorID.isEmpty && postAuthorID != "0"
            && comment.author.id == postAuthorID
    }

    private var postAuthorReplied: Bool {
        if let authorRepliedOverride { return authorRepliedOverride }
        return !postAuthorID.isEmpty && postAuthorID != "0"
            && comment.replies.contains { $0.author.id == postAuthorID }
    }

    private var replyCount: Int? {
        if let count = comment.counts.comments, count > 0 { return count }
        return comment.replies.isEmpty ? nil : comment.replies.count
    }

    private func openAuthor() {
        guard let post else { return }
        onOpenAuthor?(UnifiedAuthorRoute(
            platform: post.id.platform,
            author: comment.author,
            routeOwner: post.routeOwner))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { openAuthor() } label: {
                UnifiedAvatarView(author: comment.author, size: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(comment.author.name)的主页")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    // batch29 酷安规格：用户名主题色
                    // 14 Medium（楼中楼 13）。
                    Button { openAuthor() } label: {
                        Text(comment.author.name)
                            .font(.system(size: (isNested ? 13 : 14) * fontScale,
                                          weight: .medium))
                            .foregroundStyle(Color.unifiedAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(comment.author.name)的主页")
                    if isPostAuthor {
                        Text("楼主")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.unifiedAccent, in: Capsule())
                    }
                    if let floor = comment.floorLabel {
                        Text(floor).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let replyTo = comment.replyToName, !replyTo.isEmpty {
                    // batch41（反馈1）：回复对象 @ 同样可点。
                    Button {
                        if let post {
                            onMention?(UnifiedMentionRoute(
                                platform: post.id.platform,
                                name: replyTo))
                        }
                    } label: {
                        Text("回复 @\(replyTo)")
                            .font(.caption)
                            .foregroundStyle(Color.unifiedAccent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(replyTo)的主页")
                }
                if translation.showingTranslated,
                   let translated = translation.translatedText {
                    Text(translated)
                        .font(.system(size: (isNested ? 14 : 15.5) * fontScale))
                        .lineSpacing((isNested ? 4.5 : 6) * fontScale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                RichTextView(richText: comment.body,
                             mentionPlatform: post?.id.platform,
                             onMention: onMention,
                             allowsTextSelection: true,
                             emoticonSize: (isNested ? 14 : 15.5)
                                 * fontScale * 1.15)
                    .font(.system(size: (isNested ? 14 : 15.5) * fontScale))
                    .lineSpacing((isNested ? 4.5 : 6) * fontScale)
                }
                if UnifiedTranslationDetector
                    .needsTranslation(comment.body.plainText,
                                      isComment: true) {
                    Button {
                        translation.toggle(
                            sourceText: comment.body.plainText,
                            isComment: true)
                    } label: {
                        Label(translation.buttonLabel,
                              systemImage: "character.bubble")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.unifiedAccent)
                    .disabled(translation.isTranslating)
                }
                bottomRow
            }
            Spacer(minLength: 0)
        }
        .unifiedTranslationTask(
            model: translation,
            sourceText: comment.body.plainText)
        .task(id: "\(autoTranslate)|\(comment.id)") {
            translation.autoStartIfNeeded(
                sourceText: comment.body.plainText,
                isComment: true)
        }
        .unifiedToastMessage($alertMessage)
    }

    /// 底行：左「楼主回复了」+时间，右赞+回复数；全缺失不占位。
    @ViewBuilder
    private var bottomRow: some View {
        if postAuthorReplied || comment.createdAt != nil
            || likeCount != nil || canLike || replyCount != nil {
            HStack(spacing: 8) {
                if postAuthorReplied {
                    Text("作者回复了")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.unifiedAccent)
                }
                if let date = comment.createdAt {
                    Text(date.formatted(.relative(presentation: .named)))
                        .font(.system(size: 12 * fontScale))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                likeButton
                if let replyCount {
                    Label("\(replyCount)", systemImage: "bubble.right")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 底行右赞（batch16-b）：可赞平台为真按钮（乐观/回滚），
    /// 不可赞（贴吧）只显示赞数；无赞数且可赞时只显图标。
    @ViewBuilder
    private var likeButton: some View {
        if canLike {
            Button {
                Task { await toggleLike() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                    if let likeCount {
                        Text(UnifiedActionBar.countText(likeCount))
                    }
                }
                .font(.caption)
                .foregroundStyle(
                    isLiked ? Color.unifiedAccent : Color.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isToggling)
            .opacity(isToggling ? 0.5 : 1)
            .accessibilityLabel(isLiked ? "取消点赞评论" : "点赞评论")
        } else if let likeCount {
            Label(UnifiedActionBar.countText(likeCount),
                  systemImage: isLiked ? "heart.fill" : "heart")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func toggleLike() async {
        guard let provider, let post, !isToggling else { return }
        isToggling = true
        defer { isToggling = false }
        let account = await provider.account()
        guard account.isLoggedIn else {
            alertMessage =
                "未登录\(post.id.platform.rawValue)，请先在「我的」登录后重试"
            return
        }
        let target = !isLiked
        let snapshotLiked = isLiked
        let snapshotCount = likeCount
        isLiked = target
        if let likeCount {
            self.likeCount = max(0, likeCount + (target ? 1 : -1))
        }
        do {
            try await provider.setCommentLiked(
                commentID: comment.id, routeOwner: post.routeOwner,
                liked: target)
        } catch {
            isLiked = snapshotLiked
            likeCount = snapshotCount
            alertMessage = UnifiedErrorMessage.text(
                for: error, platform: post.id.platform)
        }
    }
}
