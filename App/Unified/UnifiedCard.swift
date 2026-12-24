import SwiftUI

// 卡片类唯一实现：只认 UnifiedPost，不认平台字段。
// 对照 Swift/App/UnifiedCard.swift；原生材质 + glassEffect。

struct UnifiedCard: View {
    let post: UnifiedPost
    var namespace: Namespace.ID? = nil
    var onLike: () -> Void = {}
    var onCollect: () -> Void = {}

    var body: some View {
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
            UnifiedActionBar(post: post, onLike: onLike, onCollect: onCollect)
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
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
