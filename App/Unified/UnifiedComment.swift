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

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if comments.isEmpty {
                Text("暂无评论").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Array(comments.enumerated()), id: \.element.id) { index, comment in
                UnifiedCommentThread(comment: comment,
                                     postAuthorID: postAuthorID,
                                     provider: provider, post: post)
                    .onAppear {
                        if index >= comments.count - 5 { onNearEnd?() }
                    }
            }
        }
    }
}


/// batch17 楼中楼：预览先显 2 条，原生 DisclosureGroup 原地
/// 展开拉全量（childComments 分页），无预览但总数>0 也可展开。
struct UnifiedCommentThread: View {
    let comment: UnifiedComment
    var postAuthorID: String = ""
    var provider: (any PlatformContentProvider)? = nil
    var post: UnifiedPost? = nil
    @State private var expanded = false
    @State private var loaded: [UnifiedComment] = []
    @State private var nextCursor: String?
    @State private var loading = false
    @State private var error: String?

    private var total: Int { comment.counts.comments ?? comment.replies.count }
    /// batch18（反馈17）：预览已含全部时也能展开看超 2 条部分；
    /// 需拉取才算 hasMore（决定是否请求 childComments）。
    private var canExpand: Bool { shown.count > 2 || total > shown.count }
    private var needsFetch: Bool {
        provider?.supportsChildComments == true && total > shown.count
    }
    private var authorReplied: Bool {
        !postAuthorID.isEmpty && postAuthorID != "0"
            && shown.contains { $0.author.id == postAuthorID }
    }
    private var shown: [UnifiedComment] {
        var seen = Set<String>()
        return (comment.replies + loaded).filter { seen.insert($0.id).inserted }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UnifiedCommentRow(comment: comment, postAuthorID: postAuthorID,
                              provider: provider, post: post,
                              authorRepliedOverride: authorReplied)
            if !shown.isEmpty || canExpand {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(expanded ? shown : Array(shown.prefix(2))) { reply in
                        UnifiedCommentRow(comment: reply, postAuthorID: postAuthorID,
                                          provider: provider, post: post)
                    }
                    if canExpand {
                        DisclosureGroup(isExpanded: $expanded) {
                            VStack(alignment: .leading, spacing: 8) {
                                if loading { ProgressView() }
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
                                }
                            }
                        } label: {
                            Text(expanded ? "收起回复"
                                 : "展开全部 \(total) 条回复")
                                .font(.caption.weight(.semibold))
                        }
                        .onChange(of: expanded) { _, on in
                            if on && needsFetch && loaded.isEmpty {
                                Task { await load() }
                            }
                        }
                    }
                }
                .padding(.leading, 44)
            }
        }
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

    @State private var isLiked: Bool
    @State private var likeCount: Int?
    @State private var isToggling = false
    @State private var alertMessage: String?

    init(comment: UnifiedComment,
         postAuthorID: String = "",
         provider: (any PlatformContentProvider)? = nil,
         post: UnifiedPost? = nil,
         authorRepliedOverride: Bool? = nil) {
        self.comment = comment
        self.postAuthorID = postAuthorID
        self.provider = provider
        self.post = post
        self.authorRepliedOverride = authorRepliedOverride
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

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            UnifiedAvatarView(author: comment.author, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author.name)
                        .font(.footnote.weight(.semibold)).lineLimit(1)
                    if isPostAuthor {
                        Text("楼主")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.accentColor, in: Capsule())
                    }
                    if let floor = comment.floorLabel {
                        Text(floor).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let replyTo = comment.replyToName, !replyTo.isEmpty {
                    Text("回复 @\(replyTo)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                RichTextView(richText: comment.body).font(.subheadline)
                    .textSelection(.enabled)
                bottomRow
            }
            Spacer(minLength: 0)
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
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
                        .foregroundStyle(Color.accentColor)
                }
                if let date = comment.createdAt {
                    Text(date.formatted(.relative(presentation: .named)))
                        .font(.caption2).foregroundStyle(.secondary)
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
                    isLiked ? Color.accentColor : Color.secondary)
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
