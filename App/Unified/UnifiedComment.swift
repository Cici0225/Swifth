import SwiftUI

// 评论类唯一实现：列表/楼层/回复一套；无接口平台如实占位。
// 对照 Swift/App/UnifiedComment.swift。回复输入属写操作，
// 仅用户点击触发；发布功能砍掉不含发帖，评论回复保留接口位。

struct UnifiedCommentList: View {
    let comments: [UnifiedComment]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("评论").font(.headline)
            if comments.isEmpty {
                Text("暂无评论").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(comments) { comment in
                UnifiedCommentRow(comment: comment)
                if !comment.replies.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(comment.replies) { reply in
                            UnifiedCommentRow(comment: reply)
                        }
                    }
                    .padding(.leading, 44)
                }
            }
        }
    }
}

struct UnifiedCommentRow: View {
    let comment: UnifiedComment
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            UnifiedAvatarView(author: comment.author, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author.name).font(.footnote.weight(.semibold))
                    if let floor = comment.floorLabel {
                        Text(floor).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let date = comment.createdAt {
                        Text(date.formatted(.relative(presentation: .named)))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                RichTextView(richText: comment.body).font(.subheadline)
                if let likes = comment.counts.likes {
                    Label("\(likes)", systemImage: "heart")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}
