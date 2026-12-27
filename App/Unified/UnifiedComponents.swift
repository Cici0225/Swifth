import SwiftUI

// 转场/通用组件类：全部系统转场与原生玻璃，禁止自绘模拟。
// 对照 Swift/App/UnifiedComponents.swift。

/// batch22（真机反馈：卡片与底色反了）：信息流表面色唯一
/// 口径，聚合/单平台/四模块共用，不在页面层另写色值。
/// 取系统 grouped 语义搭配（与「我的」页 List 的 grouped
/// 底+白行同一套）：
/// - 底 systemGroupedBackground：浅色 #F2F2F7 浅灰，
///   深色纯黑（grouped 底的系统定义）；
/// - 卡 secondarySystemGroupedBackground：浅色纯白，
///   深色 #1C1C1E，比底浅一档；
/// - 卡内灰区（热评/引用/话题卡）systemGray5：浅色
///   #E5E5EA、深色 #2C2C2E，比卡片深一档（浅色）/
///   浅一档（深色），且与底色 #F2F2F7 明确区分，
///   不用 tertiarySystemGroupedBackground（浅色与底
///   同为 #F2F2F7，会和底混）。
/// batch47（反馈5）：详情字号档位。默认标准=
/// 现字号（正文16pt）不改变排版；选择持久保存
/// 本机，详情正文与评论按比例同步调整。
enum UnifiedDetailFontScale: String, CaseIterable {
    case small
    case standard
    case large
    case extraLarge

    static let storageKey = "detail.fontScale"

    var label: String {
        switch self {
        case .small: return "小（14pt）"
        case .standard: return "标准（16pt）"
        case .large: return "大（18pt）"
        case .extraLarge: return "特大（20pt）"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.875
        case .standard: return 1
        case .large: return 1.125
        case .extraLarge: return 1.25
        }
    }

    static func from(_ raw: String) -> UnifiedDetailFontScale {
        UnifiedDetailFontScale(rawValue: raw) ?? .standard
    }
}

enum UnifiedSurface {
    static let feedBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let insetBackground = Color(.systemGray5)
    /// batch66（反馈）：楼中楼回复底改半透明融合——
    /// 此前不透明 systemGray5 压在详情取色底上成
    /// 突兀白块。primary 低透明随详情 palette 深浅
    /// 自动反向（浅底微压暗、深底微提亮），透出
    /// 取色底与页面融合，只留一层可辨的嵌套感。
    static let replyBackground = Color.primary.opacity(0.07)
}

struct RichTextView: View {
    let richText: RichText
    var lineLimit: Int? = nil
    /// batch34（反馈6）：正文话题/超话可点进话题流。
    /// 详情传平台，话题段带 swifth-topic:// 链接，
    /// 详情 onOpenURL 拦截 push 话题流；卡片不传
    /// （整卡链接优先，不抢点按）。
    var topicPlatform: UnifiedPlatform? = nil
    /// batch40（反馈9）：@用户名可点跳主页。传平台后
    /// mention 段带 swifth-mention:// 链接，宿主
    /// onOpenURL 拦截解析作者进统一主页。
    var mentionPlatform: UnifiedPlatform? = nil
    /// batch41（反馈1）：@点按走 openURL 拦截回调到
    /// 宿主路由状态（navigationDestination(item:)），
    /// 不再靠整卡/整行链接里嵌套目的地。nil 时转发
    /// 祖先 openURL（详情话题/半屏 Safari 口径不变）。
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil
    /// batch41（反馈1）：正文/评论长按复制保留，但
    /// textSelection 与链接点按冲突（@点不跳根因
    /// 之一）：含可点链接段时自动关选择保点按，
    /// 无链接段照常可长按复制/全选。
    var allowsTextSelection = false
    /// batch50（反馈1）：表情行内图边长（pt），
    /// 调用方按字号传（约字号 1.15 倍），基线
    /// 下沉对齐文字。平台缺省取 mention/topic
    /// 平台，决定微博/贴吧表情映射口径。
    var emoticonPlatform: UnifiedPlatform? = nil
    var emoticonSize: CGFloat = 20
    /// batch60（反馈5）：行首重点色前缀（热评昵称）。
    var accentPrefix: String? = nil
    @Environment(\.openURL) private var ancestorOpenURL
    @State private var emoticonRevision = 0

    private var platform: UnifiedPlatform? {
        emoticonPlatform ?? mentionPlatform ?? topicPlatform
    }

    private var segments: [RichTextSegment] {
        _ = emoticonRevision
        return UnifiedEmoticonStore.shared.expand(
            richText.segments, platform: platform)
    }

    private var emoticonURLs: [URL] {
        segments.compactMap { segment in
            if case .emoticon(_, let url) = segment {
                return url
            }
            return nil
        }
    }

    private var hasInteractiveLinks: Bool {
        richText.segments.contains { segment in
            switch segment {
            case .link(_, let url): return url != nil
            case .mention: return (mentionPlatform ?? topicPlatform) != nil
            case .topic: return topicPlatform != nil
            case .plain, .emoticon: return false
            }
        }
    }

    var body: some View {
        Group {
            if allowsTextSelection && !hasInteractiveLinks {
                composedText.textSelection(.enabled)
            } else {
                composedText.textSelection(.disabled)
            }
        }
            .lineLimit(lineLimit)
            // batch28（反馈7）：详情正文溢出左右被裁——
            // 富文本固有宽撑爆 VStack。限宽左对齐强制换行，
            // 卡片/评论同口径不受影响。
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if let route = UnifiedMentionRoute(url: url),
                   let onMention {
                    onMention(route)
                    return .handled
                }
                // 其余链接转发祖先 openURL（详情话题/
                // 半屏 Safari/系统默认口径不变）。
                ancestorOpenURL(url)
                return .handled
            })
            // batch50：表情图走统一图片管线预载，
            // 到图后 revision 触发重绘换图；未到/
            // 失败显 [表情] 文字回落不留空白。
            // 微博映射表远程更新同样触发重展开。
            .task(id: emoticonURLs.map(\.absoluteString)
                .joined(separator: "|")) {
                var loadedAny = false
                for url in emoticonURLs where
                    UnifiedImagePipeline.shared.memoryImage(
                        url: url, tier: .thumb) == nil {
                    if await UnifiedImagePipeline.shared
                        .image(url: url, tier: .thumb) != nil {
                        loadedAny = true
                    }
                }
                if loadedAny { emoticonRevision += 1 }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UnifiedEmoticonStore
                    .didChangeNotification)) { _ in
                emoticonRevision += 1
            }
    }

    private func platformKey(_ platform: UnifiedPlatform) -> String {
        switch platform {
        case .weibo: return "weibo"
        case .tieba: return "tieba"
        case .zhihu: return "zhihu"
        case .x: return "x"
        case .rss: return "rss"
        }
    }

    /// batch50：段拼接 Text——文字段 AttributedString
    /// （链接/@/话题口径不变），表情段图已缓存时
    /// Text(Image) 行内图，未缓存回落 [表情] 文字。
    private var composedText: Text {
        var result = accentPrefix.map {
            Text($0).foregroundStyle(Color.unifiedAccent)
        } ?? Text("")
        for segment in segments {
            if case .emoticon(let text, let url) = segment {
                if let url,
                   let image = UnifiedImagePipeline.shared
                    .memoryImage(url: url, tier: .thumb),
                   let sized = Self.sizedEmoticon(
                    image, size: emoticonSize) {
                    result = result + Text(Image(uiImage: sized))
                        .baselineOffset(-emoticonSize * 0.16)
                } else {
                    result = result + Text(text)
                }
                continue
            }
            result = result + Text(attributed(segment))
        }
        return result
    }

    private func attributed(
        _ segment: RichTextSegment
    ) -> AttributedString {
        var part = AttributedString(segment.text)
        switch segment {
        case .link(_, let url):
            part.foregroundColor = Color.unifiedAccent
            if let url { part.link = url }
        case .mention(let text):
            part.foregroundColor = Color.unifiedAccent
            if let platform = mentionPlatform ?? topicPlatform {
                let name = text.dropFirst()
                if let encoded = String(name)
                    .addingPercentEncoding(
                        withAllowedCharacters: .alphanumerics),
                   let url = URL(string:
                    "swifth-mention://\(platformKey(platform))/\(encoded)") {
                    part.link = url
                }
            }
        case .topic(let text):
            part.foregroundColor = Color.unifiedAccent
            if let topicPlatform,
               let encoded = text.addingPercentEncoding(
                   withAllowedCharacters: .alphanumerics) {
                let key = platformKey(topicPlatform)
                if let url = URL(string:
                    "swifth-topic://\(key)/\(encoded)") {
                    part.link = url
                }
            }
        case .plain, .emoticon:
            break
        }
        return part
    }

    /// 表情图缩到行内边长（Text(Image) 按图片
    /// 点尺寸占位），结果 NSCache 缓存防滚动重绘
    /// 反复缩放。
    private static let sizedCache =
        NSCache<NSString, UIImage>()
    private static func sizedEmoticon(
        _ image: UIImage, size: CGFloat
    ) -> UIImage? {
        let key = "\(ObjectIdentifier(image))|\(Int(size * 10))"
            as NSString
        if let hit = sizedCache.object(forKey: key) {
            return hit
        }
        let target = CGSize(width: size, height: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let resized = UIGraphicsImageRenderer(
            size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        sizedCache.setObject(resized, forKey: key)
        return resized
    }
}

struct UnifiedAuthorHeader: View {
    let post: UnifiedPost
    /// batch41（反馈1）：头像/名字改独立 Button 回调
    /// 宿主路由状态。旧写法内层 NavigationLink 嵌在
    /// 整卡链接 label 里被整卡点按吞，真机点头像
    /// 只进详情不进主页。
    var onOpenAuthor: ((UnifiedAuthorRoute) -> Void)? = nil
    var body: some View {
        HStack(spacing: 10) {
            Button {
                onOpenAuthor?(UnifiedAuthorRoute(
                    platform: post.id.platform,
                    author: post.author,
                    routeOwner: post.routeOwner))
            } label: {
                UnifiedAvatarView(author: post.author)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(post.author.name)的主页")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Button {
                        onOpenAuthor?(UnifiedAuthorRoute(
                            platform: post.id.platform,
                            author: post.author,
                            routeOwner: post.routeOwner))
                    } label: {
                        // batch60（反馈5）：发帖人昵称
                        // 应用重点色，与评论昵称一致。
                        Text(post.author.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.unifiedAccent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(post.author.name)的主页")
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
/// batch33（反馈9）：嵌套 feed 评论键改闭包链接直达
/// 详情（同卡片链接，value 目的地在嵌套 push 后失效）。
private struct UnifiedFeedUsesValueLinksKey: EnvironmentKey {
    static let defaultValue = true
}
extension EnvironmentValues {
    var unifiedFeedUsesValueLinks: Bool {
        get { self[UnifiedFeedUsesValueLinksKey.self] }
        set { self[UnifiedFeedUsesValueLinksKey.self] = newValue }
    }
}

struct UnifiedActionBar: View {
    let post: UnifiedPost
    @Environment(\.unifiedFeedUsesValueLinks)
    private var usesValueLinks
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
        // batch62（反馈1）：三键均分整行各占三分之一
        // 热区——每键 frame(maxWidth:.infinity) 锁死
        // 等分（此前靠 label 撑宽，NavigationLink/
        // Button 固有宽不同会挤偏），点三分之一区域
        // 任意处即触发，不用精准点图标；图标+数字
        // 在各自区域居中（actionLabel 同宽居中）。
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
            Group {
                if usesValueLinks {
                    NavigationLink(value: UnifiedPostRoute(
                        post: commentLinkPost.stablePushCopy(),
                        anchor: .comments)) {
                        actionLabel(icon: "bubble.right",
                                    count: post.counts.comments,
                                    active: false)
                    }
                } else {
                    NavigationLink {
                        UnifiedDetailView(
                            post: commentLinkPost.stablePushCopy(),
                            initialAnchor: .comments)
                    } label: {
                        actionLabel(icon: "bubble.right",
                                    count: post.counts.comments,
                                    active: false)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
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
        // batch51（反馈1）：三键回调合理尺寸（与
        // Gemini 商量定值）——图标 16pt、数字
        // 14pt 中等字重等宽数字、间距 5pt、视觉
        // 行高 40、点按热区 44（batch50 的
        // 20/17/48 太大、数字超正文层级倒挂）。
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 16))
                // batch60（反馈3）：点按即弹跳动画，
                // 与乐观变色同帧，不等网络。
                .symbolEffect(.bounce, value: active)
                .contentTransition(.symbolEffect(.replace))
            if let count {
                Text(Self.countText(count))
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(active ? Color.unifiedAccent : Color.secondary)
        // batch61（反馈5）：热区固定高 44 不随状态/
        // 计数位数变化，动画只作用图标（symbolEffect），
        // 容器不缩放、布局不跳。
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .contentShape(Rectangle())
    }

    private func actionButton(icon: String, count: Int?, active: Bool,
                              busy: Bool, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(icon: icon, count: count, active: active)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        // batch61（反馈5）：不再 .disabled(busy)——
        // 禁用态 Button 不吃点按，取消点赞/收藏的
        // 点按穿透整卡 onTapGesture 进详情。防重入
        // 靠 UnifiedActionModel guard，按钮恒可点、
        // 恒拦截；进行中不压暗，乐观态即最终视觉。
        .zIndex(1)
        .animation(.snappy(duration: 0.18), value: active)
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

// MARK: - batch36 补充：应用内链接系统浏览器半屏打开

import SafariServices

/// SFSafariViewController 包装（系统浏览器，半屏 sheet）。
struct UnifiedSafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context)
        -> SFSafariViewController
    {
        let config = SFSafariViewController.Configuration()
        config.barCollapsingEnabled = true
        return SFSafariViewController(url: url, configuration: config)
    }
    func updateUIViewController(
        _ controller: SFSafariViewController, context: Context) {}
}

/// http/https 链接拦截改半屏 Safari（detent medium/large，
/// 可上拉全屏）；其余 scheme 交系统默认。挂壳层根，
/// 全 App Link/富文本链接统一生效。
struct UnifiedSafariLinksModifier: ViewModifier {
    @State private var safariURL: IdentifiableURL?
    @Environment(\.openURL) private var systemOpenURL

    private struct IdentifiableURL: Identifiable {
        let url: URL
        var id: String { url.absoluteString }
    }

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "http" || url.scheme == "https" {
                    safariURL = IdentifiableURL(url: url)
                    return .handled
                }
                return .systemAction(url)
            })
            .sheet(item: $safariURL) { item in
                UnifiedSafariView(url: item.url)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .ignoresSafeArea()
            }
    }
}

extension View {
    func unifiedSafariLinks() -> some View {
        modifier(UnifiedSafariLinksModifier())
    }
}


/// batch41（反馈1）：作者主页路由状态。头像/名字
/// 独立 Button 只改宿主此状态，目的地由宿主
/// navigationDestination(item:) 注册一份，不在
/// 整卡/整行链接 label 里嵌套链接与目的地。
struct UnifiedAuthorRoute: Identifiable, Hashable {
    var platform: UnifiedPlatform
    var author: UnifiedAuthor
    var routeOwner: String = ""
    var id: String {
        "\(platform.rawValue):\(author.id):\(routeOwner)"
    }
}

/// batch41（反馈1）：作者/@两类路由目的地统一注册
/// （信息流/详情/评论详情/离线页共用，底栏常驻
/// 由作者页/解析页自身保证）。
struct UnifiedAuthorMentionDestinations: ViewModifier {
    @Binding var authorRoute: UnifiedAuthorRoute?
    @Binding var mentionRoute: UnifiedMentionRoute?
    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $authorRoute) { route in
                UnifiedAuthorPage(platform: route.platform,
                                  author: route.author,
                                  routeOwner: route.routeOwner)
            }
            .navigationDestination(item: $mentionRoute) { route in
                UnifiedMentionResolverPage(route: route)
            }
    }
}

extension View {
    func unifiedAuthorMentionDestinations(
        authorRoute: Binding<UnifiedAuthorRoute?>,
        mentionRoute: Binding<UnifiedMentionRoute?>) -> some View
    {
        modifier(UnifiedAuthorMentionDestinations(
            authorRoute: authorRoute, mentionRoute: mentionRoute))
    }
}

/// batch40（反馈9）：@提及跳转路由（平台+用户名）。
struct UnifiedMentionRoute: Identifiable, Hashable {
    var platform: UnifiedPlatform
    var name: String
    var id: String { "\(platform.rawValue)-\(name)" }

    init(platform: UnifiedPlatform, name: String) {
        self.platform = platform
        self.name = name
    }

    init?(url: URL) {
        guard url.scheme == "swifth-mention",
              let host = url.host(),
              let raw = url.path.dropFirst()
                  .removingPercentEncoding, !raw.isEmpty
        else { return nil }
        platform = switch host {
        case "tieba": .tieba
        case "zhihu": .zhihu
        case "x": .x
        default: .weibo
        }
        name = raw
    }
}

/// @用户名解析页：平台搜索找同名/同 handle 作者，
/// 找到直达统一主页；找不到如实列候选/空态，
/// 不编造主页。底栏必须存在。
struct UnifiedMentionResolverPage: View {
    let route: UnifiedMentionRoute
    @State private var resolved: UnifiedAuthor?
    @State private var candidates: [UnifiedAuthor] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if let resolved {
                UnifiedAuthorPage(platform: route.platform,
                                  author: resolved)
            } else if !loaded {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("查找 @\(route.name)…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UnifiedSurface.feedBackground)
            } else if candidates.isEmpty {
                UnifiedEmptyState(
                    title: "未找到 @\(route.name)",
                    systemImage: "person.crop.circle.badge.questionmark",
                    message: "\(route.platform.rawValue)搜索未返回该用户")
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
                    .background(UnifiedSurface.feedBackground)
            } else {
                List(candidates, id: \.id) { user in
                    // batch59 补充11：@ 候选用户行同款
                    // 关注+屏蔽（「用户」徽标让位按钮）。
                    HStack(spacing: 8) {
                        NavigationLink {
                            UnifiedAuthorPage(platform: route.platform,
                                              author: user)
                        } label: {
                            UnifiedListRow(author: user, title: user.name,
                                           subtitle: user.handle)
                        }
                        .layoutPriority(0)
                        UnifiedAuthorFollowBlockButtons(
                            platform: route.platform, author: user)
                            .layoutPriority(1)
                    }
                }
            }
        }
        .navigationTitle("@\(route.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .task { await resolve() }
    }

    private func resolve() async {
        let provider = UnifiedProviderRegistry
            .provider(for: route.platform)
        let page = try? await provider.search(query: route.name)
        var seen = Set<String>()
        let authors = (page?.posts ?? []).compactMap { post
            -> UnifiedAuthor? in
            let author = post.author
            guard !author.id.isEmpty,
                  seen.insert(author.id).inserted else { return nil }
            return author
        }
        candidates = authors
        resolved = authors.first {
            $0.name == route.name
                || $0.handle == route.name
                || $0.handle == "@\(route.name)"
        }
        loaded = true
    }
}
