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
                        .background(.secondary.opacity(0.12), in: Capsule())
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

/// 三键（batch16-b 反馈6）：去玻璃改普通图标+数字，
/// 顺序四平台统一 评论 / 点赞 / 收藏（右键是收藏不是转发；
/// 转发数只在详情/引用语境展示，不占卡片三键）。
/// 知乎点赞位为赞同（vote），图标用 thumbsup 与其余平台
/// heart 区分语义、位置一致。计数 nil 时只显示图标不编造 0；
/// 进行中禁用防重入，active 态填充图标+强调色。
struct UnifiedActionBar: View {
    let post: UnifiedPost
    /// 卡片场景传帖子本身：评论键即 NavigationLink 进详情
    /// （目的地由 UnifiedFeedView 注册）；详情场景传 nil
    /// 并用 onComment 滚动到评论区。
    var commentLinkPost: UnifiedPost? = nil
    var onComment: () -> Void = {}
    var onLike: () -> Void = {}
    var onCollect: () -> Void = {}
    var isTogglingLike = false
    var isTogglingCollect = false

    var body: some View {
        // batch18（反馈9）：三键等宽占满整行、各自居中。
        HStack(spacing: 0) {
            commentButton
            if post.id.platform == .zhihu {
                actionButton(
                    icon: post.viewerState.vote > 0
                        ? "hand.thumbsup.fill" : "hand.thumbsup",
                    count: post.counts.upvotes,
                    active: post.viewerState.vote > 0,
                    busy: isTogglingLike,
                    label: post.viewerState.vote > 0 ? "取消赞同" : "赞同",
                    action: onLike)
            } else {
                actionButton(
                    icon: post.viewerState.isLiked ? "heart.fill" : "heart",
                    count: post.counts.likes,
                    active: post.viewerState.isLiked,
                    busy: isTogglingLike,
                    label: post.viewerState.isLiked ? "取消点赞" : "点赞",
                    action: onLike)
            }
            actionButton(
                icon: post.viewerState.isCollected ? "star.fill" : "star",
                count: post.counts.favorites,
                active: post.viewerState.isCollected,
                busy: isTogglingCollect,
                label: post.viewerState.isCollected ? "取消收藏" : "收藏",
                action: onCollect)
        }
    }

    @ViewBuilder
    private var commentButton: some View {
        if let commentLinkPost {
            // 反馈9：评论键进详情直接定位评论头。
            NavigationLink(value: UnifiedPostRoute(
                post: commentLinkPost.freshPushCopy(), anchor: .comments)) {
                actionLabel(icon: "bubble.right",
                            count: post.counts.comments, active: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                post.counts.comments.map { "评论，\($0)" } ?? "评论")
        } else {
            actionButton(
                icon: "bubble.right", count: post.counts.comments,
                active: false, busy: false,
                label: "评论", action: onComment)
        }
    }

    private func actionLabel(icon: String, count: Int?,
                             active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            if let count {
                Text(Self.countText(count))
            }
        }
        .font(.footnote)
        .foregroundStyle(active ? Color.accentColor : Color.secondary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func actionButton(icon: String, count: Int?, active: Bool,
                              busy: Bool, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(icon: icon, count: count, active: active)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
        .accessibilityLabel(
            count.map { "\(label)，\($0)" } ?? label)
    }

    /// 计数缩写：1.2万 / 3.4亿 口径，四平台一致。
    static func countText(_ count: Int) -> String {
        switch count {
        case ..<10_000:
            return "\(count)"
        case ..<100_000_000:
            return trimmed(Double(count) / 10_000) + "万"
        default:
            return trimmed(Double(count) / 100_000_000) + "亿"
        }
    }

    private static func trimmed(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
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
