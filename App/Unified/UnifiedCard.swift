import SwiftUI

// 卡片类唯一实现：只认 UnifiedPost，不认平台字段。
// 对照 Swift/App/UnifiedCard.swift；原生材质 + glassEffect。
// batch16-b：三键真接线（UnifiedActionModel 乐观更新/回滚/
// 未登录提示，替代旧空闭包 onLike/onCollect）；热评区
// （反馈7）置于三键上方，无热评不占位。

struct UnifiedCard: View, Equatable {
    // batch20（反馈18 残影）：帖数据未变时整卡跳过重绘
    // （富文本 AttributedString/媒体网格不再逐帧重算）。
    // 动作态（点赞/收藏/提示）走 @State 模型，不受影响；
    // post 变化（热评落表/刷新）不等、正常重绘。
    nonisolated static func == (lhs: UnifiedCard, rhs: UnifiedCard) -> Bool {
        lhs.post == rhs.post
    }

    let post: UnifiedPost
    var namespace: Namespace.ID? = nil
    /// batch41（反馈1）：头像/@/评论键只回调宿主路由
    /// 状态，卡片内不再嵌套链接与目的地（旧写法被
    /// 整卡链接吞，真机点头像/@不跳主页）。
    var onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil
    var onOpenComments: (() -> Void)? = nil
    /// batch42（反馈5）：收藏页展示全文传 nil，
    /// 信息流默认 6 行省略。
    var bodyLineLimit: Int? = 6
    @State private var actions: UnifiedActionModel

    init(post: UnifiedPost, namespace: Namespace.ID? = nil,
         onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil,
         onMention: ((UnifiedMentionRoute) -> Void)? = nil,
         onOpenComments: (() -> Void)? = nil,
         bodyLineLimit: Int? = 6) {
        self.post = post
        self.namespace = namespace
        self.onOpenAuthor = onOpenAuthor
        self.onMention = onMention
        self.onOpenComments = onOpenComments
        self.bodyLineLimit = bodyLineLimit
        _actions = State(initialValue: UnifiedActionModel(post: post))
    }

    /// batch35：X 卡片标签名全量，topics 优先、正文
    /// 话题段兜底（旧快照帖 topics 为空也显）。
    private var xTagNames: [String] {
        let post = actions.post
        if !post.topics.isEmpty { return post.topics.map(\.name) }
        return post.body.topicTexts
    }

    var body: some View {
        // 渲染与动作都认 actions.post（乐观更新即时反映），
        // 外部 post 刷新经 onChange 同步进模型。
        let post = actions.post
        VStack(alignment: .leading, spacing: 10) {
            if let action = post.actionText {
                Text(action).font(.caption).foregroundStyle(.secondary)
            }
            UnifiedAuthorHeader(post: post,
                                onOpenAuthor: onOpenAuthor)
            // batch42（反馈2/7）：标题+正文翻译区，
            // 外文出翻译按钮、自动翻译开时自动译。
            if (post.title?.isEmpty == false) || !post.body.isEmpty {
                UnifiedTranslatableCardText(
                    title: post.title, body: post.body,
                    bodyLineLimit: bodyLineLimit,
                    mentionPlatform: post.id.platform,
                    onMention: onMention)
            }
            if !post.media.isEmpty {
                UnifiedMediaGrid(media: post.media)
            }
            // batch34（反馈2）：X 标签此前只进详情话题卡，
            // 信息流卡片不露面，真机一直「没看到标签」。
            // 卡片正文下横滑标签胶囊（只显，点卡进详情
            // 话题卡可关注/进标签流，不抢整卡点按）。
            // batch35：topics 为空时（旧快照帖/详情合并
            // 丢字段）从正文话题段兜底显胶囊，不再整帖
            // 无标签；全量横滑不截断。
            if post.id.platform == .x, !xTagNames.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(xTagNames, id: \.self) { name in
                            Text(name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.unifiedAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Color.unifiedAccent.opacity(0.12),
                                    in: Capsule())
                        }
                    }
                }
            }
            // batch47（反馈2）：X 文章卡封面+标题+摘要，
            // 点卡进统一详情看全文。
            if let article = post.article {
                UnifiedArticleCardView(article: article)
            }
            if let quoted = post.quoted {
                UnifiedQuotedCard(post: quoted.post,
                                  onMention: onMention)
            }
            if let poll = post.poll {
                UnifiedPollView(poll: poll)
            }
            // batch42（反馈9）：Space 录制回放卡信息流
            // 显示播放行，点按解析回放流全屏播放。
            if let space = post.space {
                UnifiedSpaceCardView(space: space)
            }
            if let hot = post.hotComment {
                UnifiedHotCommentView(hot: hot,
                                 platform: post.id.platform)
            }
            UnifiedActionBar(
                post: post,
                // batch41：宿主给评论回调时评论键走独立
                // Button 改路由状态；无回调才旧链接兜底。
                commentLinkPost: onOpenComments == nil ? post : nil,
                onComment: { onOpenComments?() },
                onLike: { Task { await actions.toggleLike() } },
                onCollect: { Task { await actions.requestToggleCollect() } },
                isTogglingLike: actions.isTogglingLike,
                isTogglingCollect: actions.isTogglingCollect)
            // batch62（反馈1）：三大键与图片/正文距离
            // 留大（VStack 间距 10 + 此处 8 = 18），
            // 与卡片底部间距缩小（见下 bottom 4）。
            .padding(.top, 8)
        }
        // batch22：卡内边距左右 14→13（参照图估算）。
        // batch62（反馈1）：上 14、下 4——三大键贴近
        // 卡片底部，不再悬空一大截。
        .padding(.horizontal, 13)
        .padding(.top, 14)
        .padding(.bottom, 4)
        // batch34（反馈3）：卡宽锁满列宽。嵌套 feed
        // （吧页）进详情回退后卡片按内容固有宽收缩/
        // 拉伸、比例错乱；满宽后列宽恒定。
        .frame(maxWidth: .infinity, alignment: .leading)
        // batch18（反馈18 A/B）：卡片改实色+细描边，玻璃只留
        // 顶栏/底栏/悬浮栏，降快速滚动实时采样成本。
        // batch22：卡片白（secondarySystemGroupedBackground），
        // 底浅灰在 UnifiedFeedView，口径见 UnifiedSurface。
        .background(UnifiedSurface.cardBackground,
                    in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        // batch20（反馈18）：整卡合成一层，快速滚动重排时
        // 不逐子视图重绘残留；不用 drawingGroup（栅格化
        // 文字在缩放/深色切换下易糊）。
        .compositingGroup()
        .onChange(of: self.post) { _, fresh in
            actions.replacePost(fresh)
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
}

/// 热评第一条（反馈7）：灰底圆角区，左上赞数徽标，
/// 「用户名：内容」三行省略（lineLimit 3，尾部 …），
/// 位于卡片三键上方；无数据时调用方不渲染、不占位。
struct UnifiedHotCommentView: View {
    let hot: UnifiedHotComment
    /// batch50：热评表情按帖平台映射行内出图。
    var platform: UnifiedPlatform? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let likes = hot.likeCount {
                Label(UnifiedActionBar.countText(likes),
                      systemImage: "heart.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.secondary.opacity(0.15), in: Capsule())
            }
            // batch60（反馈5）：热评昵称重点色，
            // 正文保持 secondary。
            RichTextView(
                richText: RichText(parsing:
                    "：\(hot.text)"),
                lineLimit: 3,
                emoticonPlatform: platform,
                emoticonSize: 15,
                accentPrefix: hot.authorName)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        // batch22：卡内灰区比白卡深一档、与浅灰底区分。
        .background(UnifiedSurface.insetBackground,
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "热评，\(hot.authorName)：\(hot.text)")
    }
}

struct UnifiedQuotedCard: View {
    let post: UnifiedPost
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // batch41（反馈1）：引用作者名同 @ 口径可点。
            Button {
                onMention?(UnifiedMentionRoute(
                    platform: post.id.platform,
                    name: post.author.name))
            } label: {
                Text("@\(post.author.name)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.unifiedAccent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(post.author.name)的主页")
            RichTextView(richText: post.body, lineLimit: 3,
                         mentionPlatform: post.id.platform,
                         onMention: onMention,
                         emoticonSize: 15)
                .font(.footnote)
            if !post.media.isEmpty {
                UnifiedMediaGrid(media: Array(post.media.prefix(3)))
            }
            // batch47（反馈2）：引用帖里的文章同样识别。
            if let article = post.article {
                UnifiedArticleCardView(article: article)
            }
            if let space = post.space {
                UnifiedSpaceCardView(space: space)
            }
        }
        .padding(10)
        // batch22：引用卡同热评灰区口径。
        .background(UnifiedSurface.insetBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// batch27（反馈10）：统一投票卡。选项+票数+占比条，
/// 总票数有则显；票数缺失只显选项不编造占比。
/// 只展示不投票（投票写操作未定案，不假装可投）。
struct UnifiedPollView: View {
    let poll: UnifiedPoll

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(.secondary)
                Text(poll.title ?? "投票")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let total = poll.resolvedTotal {
                    Text("\(UnifiedActionBar.countText(total)) 人参与")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(poll.options) { option in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(option.text).font(.subheadline)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        if let votes = option.votes {
                            Text(votesText(votes))
                                .font(.caption).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    if let fraction = fraction(option) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.secondary.opacity(0.15))
                                Capsule()
                                    .fill(Color.unifiedAccent.opacity(0.55))
                                    .frame(width: max(
                                        geo.size.width * fraction, 4))
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
            if let note = poll.note, !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(UnifiedSurface.insetBackground,
                    in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private func fraction(_ option: UnifiedPoll.Option) -> CGFloat? {
        guard let votes = option.votes,
              let total = poll.resolvedTotal, total > 0 else { return nil }
        return min(max(CGFloat(votes) / CGFloat(total), 0), 1)
    }

    private func votesText(_ votes: Int) -> String {
        if let total = poll.resolvedTotal, total > 0 {
            let percent = Int((Double(votes) / Double(total) * 100).rounded())
            return "\(UnifiedActionBar.countText(votes)) 票 · \(percent)%"
        }
        return "\(UnifiedActionBar.countText(votes)) 票"
    }

    private var accessibilityText: String {
        let parts = poll.options.map { option in
            option.votes.map { "\(option.text) \($0)票" } ?? option.text
        }
        return "投票，" + parts.joined(separator: "，")
    }
}

/// batch42（反馈9）：X Space 卡播放行。灰底圆角行：
/// 左波形图标+标题/状态，右侧统一播放器点按区
/// （解析 AudioSpaceById 回放流后全屏播放，
/// 失败在行下如实报错可重试）。信息流与详情共用。
struct UnifiedSpaceCardView: View {
    let space: UnifiedSpaceRef
    var body: some View {
        ZStack(alignment: .leading) {
            UnifiedVideoView(videoRef: space.videoRef,
                             platform: .x,
                             cornerRadius: 12,
                             fillsFrame: true,
                             // batch54（反馈4）：Space 纯音频
                             // 走自带进度条播放器。
                             audioOnly: true,
                             audioIsLive: space.stateLabel == "直播中",
                             audioTitle: space.title)
                .frame(height: 76)
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.title3)
                    .foregroundStyle(Color.unifiedAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(space.title?.isEmpty == false
                         ? space.title! : "X Space")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(space.stateLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .allowsHitTesting(false)
        }
        .accessibilityLabel(
            "\(space.title ?? "X Space")，\(space.stateLabel)，点按播放")
    }
}

/// batch47（反馈2）：X 文章卡。封面图+标题+摘要，
/// 信息流/引用卡只展示（点卡进详情）；详情无全文
/// 时带「打开原文」半屏系统浏览器，不编造正文。
struct UnifiedArticleCardView: View {
    let article: UnifiedArticleRef
    var showsOriginalLink: Bool = false
    @State private var showingOriginal = false
    // batch48（反馈1）：文章卡标题+摘要进翻译检测，
    // 英文文章信息流也有翻译按钮（此前摘要不在
    // 检测源，整卡无按钮）；译文替换标题摘要。
    @State private var translation = UnifiedTranslationModel()
    @AppStorage(UnifiedTranslationSettings.autoTranslateKey)
    private var autoTranslate = false

    private var sourceText: String {
        [article.title, article.summary]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let coverURL = article.coverURL {
                UnifiedCachedImage(url: coverURL, tier: .full)
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Label("X 文章", systemImage: "doc.text")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.unifiedAccent)
            if translation.showingTranslated,
               let translated = translation.translatedText {
                Text(translated)
                    .font(.subheadline)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if let title = article.title, !title.isEmpty {
                    Text(title)
                        .font(.headline)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let summary = article.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if UnifiedTranslationDetector
                .needsTranslation(sourceText) {
                Button {
                    translation.toggle(sourceText: sourceText)
                } label: {
                    Label(translation.buttonLabel,
                          systemImage: "character.bubble")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.unifiedAccent)
                .disabled(translation.isTranslating)
            }
            if showsOriginalLink, article.url != nil {
                Button {
                    showingOriginal = true
                } label: {
                    Label("打开原文", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.glass)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UnifiedSurface.insetBackground,
                    in: RoundedRectangle(cornerRadius: 14))
        .sheet(isPresented: $showingOriginal) {
            if let url = article.url {
                UnifiedSafariView(url: url)
                    .presentationDetents([.medium, .large])
            }
        }
        .unifiedTranslationTask(model: translation,
                                sourceText: sourceText)
        .task(id: "\(autoTranslate)|\(sourceText)") {
            translation.autoStartIfNeeded(
                sourceText: sourceText)
        }
    }
}
