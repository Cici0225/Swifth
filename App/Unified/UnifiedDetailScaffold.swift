import SwiftUI

// 详情类唯一实现（骨架）：顶栏/正文/评论区一套，
// 平台差异只进正文渲染（bodyBlocks 图文块）。
// 对照 Swift/App/UnifiedDetailScaffold.swift + UnifiedDetailChrome.swift。

struct UnifiedDetailView: View {
    let post: UnifiedPost
    var comments: [UnifiedComment] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                UnifiedAuthorHeader(post: post)
                if let title = post.title, !title.isEmpty {
                    Text(title).font(.title3.weight(.bold))
                }
                bodyContent
                if let quoted = post.quoted {
                    UnifiedQuotedCard(post: quoted.post)
                }
                UnifiedActionBar(post: post)
                Divider()
                UnifiedCommentList(comments: comments)
            }
            .padding(16)
        }
        .navigationTitle(post.id.platform.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("分享", systemImage: "square.and.arrow.up") {}
                    Button("收藏", systemImage: "star") {}
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let blocks = post.bodyBlocks, !blocks.isEmpty {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block.kind {
                case .text:
                    if let text = block.text {
                        RichTextView(richText: RichText(parsing: text)).font(.body)
                    }
                case .image:
                    if let media = block.media {
                        UnifiedImageView(media: media)
                            .aspectRatio(media.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
                    }
                }
            }
        } else {
            if !post.body.isEmpty {
                RichTextView(richText: post.body).font(.body)
            }
            if !post.media.isEmpty {
                UnifiedMediaGrid(media: post.media)
            }
        }
    }
}
