import SwiftUI

// 统一话题/来源页骨架：对照 Swift/App/UnifiedTopic.swift。

struct UnifiedTopicPage: View {
    let platform: UnifiedPlatform
    let source: UnifiedSourceRef
    @State var model: UnifiedFeedModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AsyncImage(url: source.avatarURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading) {
                    Text(source.name).font(.headline)
                    Text(platform.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            UnifiedFeedView(model: model)
        }
        .navigationTitle(source.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - batch16-c 详情话题卡

/// 正文下话题卡：无主题时调用方不渲染（不占位）；统计缺失
/// 隐藏不填 0。
/// - 微博：话题名 + 阅读/讨论（topicHeads 后补）；
/// - X：前几位标签横滑（多卡圆点指示器），副标题=其余标签，
///   只显不可点；
/// - 知乎：问题标题 + 回答/关注；
/// - 贴吧：吧名 + 关注/帖子（暂无数据隐藏），点按进吧。
struct UnifiedTopicCardStrip: View {
    let post: UnifiedPost
    let topics: [UnifiedTopicRef]
    @State private var index = 0

    var body: some View {
        if topics.count > 1 {
            TabView(selection: $index) {
                ForEach(Array(topics.enumerated()), id: \.element.id) { i, topic in
                    card(topic).padding(.bottom, 20).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 92)
        } else if let topic = topics.first {
            card(topic)
        }
    }

    @ViewBuilder
    private func card(_ topic: UnifiedTopicRef) -> some View {
        let content = HStack(spacing: 12) {
            if let avatarURL = topic.avatarURL {
                AsyncImage(url: avatarURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: iconName)
                    .font(.title3).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName(topic))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                if let stats = statsLine(topic) {
                    Text(stats).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let subtitle = topic.subtitle, !subtitle.isEmpty,
                   post.id.platform == .x || statsLine(topic) == nil {
                    // X 副标题=其余标签；微博导语仅在无统计时占
                    // 一行，避免卡片过高。均只显不可点。
                    Text(subtitle).font(.caption)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if post.id.platform == .tieba {
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14))

        if post.id.platform == .tieba, let forumID = topic.rawID.flatMap(Int64.init) {
            NavigationLink {
                UnifiedFeedView(model: UnifiedFeedModel {
                    let provider = TiebaProvider()
                    return (try? await provider.forumFeed(
                        forumID: forumID, forumName: topic.name, cursor: nil))
                        ?? FeedPage(degradedNote: "进吧加载失败")
                })
                .navigationTitle(topic.name)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var iconName: String {
        switch post.id.platform {
        case .weibo, .x: return "number"
        case .zhihu: return "questionmark.circle"
        case .tieba: return "person.3"
        }
    }

    private func displayName(_ topic: UnifiedTopicRef) -> String {
        switch post.id.platform {
        case .weibo: return "#\(topic.name)#"
        case .tieba: return "\(topic.name)吧"
        case .x, .zhihu: return topic.name
        }
    }

    /// 统计行：只拼有值项，全缺失返回 nil 整行隐藏。
    private func statsLine(_ topic: UnifiedTopicRef) -> String? {
        var parts: [String] = []
        if let reads = topic.reads { parts.append("\(Self.compact(reads)) 阅读") }
        if let discussions = topic.discussions {
            parts.append("\(Self.compact(discussions)) 讨论")
        }
        if let answers = topic.answers { parts.append("\(answers) 回答") }
        if let followers = topic.followers { parts.append("\(followers) 关注") }
        if let members = topic.members { parts.append("\(members) 关注") }
        if let posts = topic.posts { parts.append("\(posts) 帖子") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func compact(_ value: Int64) -> String {
        if value >= 100_000_000 {
            return String(format: "%.1f亿", Double(value) / 100_000_000)
        }
        if value >= 10_000 {
            return String(format: "%.1f万", Double(value) / 10_000)
        }
        return "\(value)"
    }
}
