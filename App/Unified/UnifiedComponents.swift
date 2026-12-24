import SwiftUI

// 转场/通用组件类：全部系统转场与原生玻璃，禁止自绘模拟。
// 对照 Swift/App/UnifiedComponents.swift。

struct RichTextView: View {
    let richText: RichText
    var lineLimit: Int? = nil

    var body: some View {
        Text(attributed)
            .lineLimit(lineLimit)
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        for segment in richText.segments {
            var part = AttributedString(segment.text)
            switch segment {
            case .link(_, let url):
                part.foregroundColor = .accentColor
                if let url { part.link = url }
            case .mention, .topic:
                part.foregroundColor = .accentColor
            case .plain, .emoticon:
                break
            }
            result += part
        }
        return result
    }
}

struct UnifiedAuthorHeader: View {
    let post: UnifiedPost
    var body: some View {
        HStack(spacing: 10) {
            UnifiedAvatarView(author: post.author)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(post.author.name).font(.subheadline.weight(.semibold))
                    if post.author.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Text(post.id.platform.rawValue)
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .glassEffect(.regular, in: Capsule())
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let kind = post.kindLabel {
                Text(kind).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let handle = post.author.handle { parts.append(handle) }
        if let source = post.source { parts.append(source.name) }
        if let date = post.createdAt {
            parts.append(date.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }
}

/// 三大键：语义四平台一致（评论/转发或赞同/点赞收藏），玻璃按钮组。
struct UnifiedActionBar: View {
    let post: UnifiedPost
    var onComment: () -> Void = {}
    var onLike: () -> Void = {}
    var onCollect: () -> Void = {}

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                actionButton("bubble.right", count: post.counts.comments, active: false, action: onComment)
                if post.id.platform == .zhihu {
                    actionButton("arrowtriangle.up.fill", count: post.counts.upvotes,
                                 active: post.viewerState.vote > 0, action: onLike)
                } else {
                    actionButton(post.viewerState.isLiked ? "heart.fill" : "heart",
                                 count: post.counts.likes, active: post.viewerState.isLiked, action: onLike)
                }
                actionButton(post.viewerState.isCollected ? "star.fill" : "star",
                             count: post.counts.favorites, active: post.viewerState.isCollected, action: onCollect)
                Spacer()
            }
        }
    }

    private func actionButton(_ icon: String, count: Int?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(count.map { "\($0)" } ?? "", systemImage: icon)
                .font(.footnote)
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.glass)
    }
}

struct UnifiedEmptyState: View {
    let title: String
    var systemImage: String = "tray"
    var message: String? = nil
    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage,
                               description: message.map { Text($0) })
    }
}
