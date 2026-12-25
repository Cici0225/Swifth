import SwiftUI

// 卡片类唯一实现：只认 UnifiedPost，不认平台字段。
// 对照 Swift/App/UnifiedCard.swift；原生材质 + glassEffect。
// batch16-b：三键真接线（UnifiedActionModel 乐观更新/回滚/
// 未登录提示，替代旧空闭包 onLike/onCollect）；热评区
// （反馈7）置于三键上方，无热评不占位。

struct UnifiedCard: View {
    let post: UnifiedPost
    var namespace: Namespace.ID? = nil
    @State private var actions: UnifiedActionModel

    init(post: UnifiedPost, namespace: Namespace.ID? = nil) {
        self.post = post
        self.namespace = namespace
        _actions = State(initialValue: UnifiedActionModel(post: post))
    }

    var body: some View {
        // 渲染与动作都认 actions.post（乐观更新即时反映），
        // 外部 post 刷新经 onChange 同步进模型。
        let post = actions.post
        VStack(alignment: .leading, spacing: 10) {
            if let action = post.actionText {
                Text(action).font(.caption).foregroundStyle(.secondary)
            }
            UnifiedAuthorHeader(post: post)
            if let title = post.title, !title.isEmpty {
                Text(title).font(.headline)
            }
            if !post.body.isEmpty {
                RichTextView(richText: post.body, lineLimit: 6)
                    .font(.body)
            }
            if !post.media.isEmpty {
                UnifiedMediaGrid(media: post.media)
            }
            if let quoted = post.quoted {
                UnifiedQuotedCard(post: quoted.post)
            }
            if let hot = post.hotComment {
                UnifiedHotCommentView(hot: hot)
            }
            UnifiedActionBar(
                post: post,
                commentLinkPost: post,
                onLike: { Task { await actions.toggleLike() } },
                onCollect: { Task { await actions.toggleCollect() } },
                isTogglingLike: actions.isTogglingLike,
                isTogglingCollect: actions.isTogglingCollect)
        }
        .padding(14)
        // batch18（反馈18 A/B）：卡片改实色+细描边，玻璃只留
        // 顶栏/底栏/悬浮栏，降快速滚动实时采样成本。
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .onChange(of: self.post) { _, fresh in
            actions.replacePost(fresh)
        }
        .alert("提示", isPresented: Binding(
            get: { actions.alertMessage != nil },
            set: { if !$0 { actions.alertMessage = nil } })) {
            Button("好", role: .cancel) { actions.alertMessage = nil }
        } message: {
            Text(actions.alertMessage ?? "")
        }
    }
}

/// 热评第一条（反馈7）：灰底圆角区，左上赞数徽标，
/// 「用户名：内容」三行省略（lineLimit 3，尾部 …），
/// 位于卡片三键上方；无数据时调用方不渲染、不占位。
struct UnifiedHotCommentView: View {
    let hot: UnifiedHotComment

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
            Text("\(hot.authorName)：\(hot.text)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "热评，\(hot.authorName)：\(hot.text)")
    }
}

struct UnifiedQuotedCard: View {
    let post: UnifiedPost
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("@\(post.author.name)").font(.footnote.weight(.semibold))
            RichTextView(richText: post.body, lineLimit: 3).font(.footnote)
            if !post.media.isEmpty {
                UnifiedMediaGrid(media: Array(post.media.prefix(3)))
            }
        }
        .padding(10)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}
