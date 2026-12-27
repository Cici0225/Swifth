import SwiftUI

// batch59 补充11：关注/屏蔽全应用同款，唯一落点。
// 按个人主页大胆版（UnifiedBoldHeader / MeloX
// MusicCollectionPrimaryActions）：关注 =
// glassProminent 胶囊 + 图标文字，黑白随底色
// （深底白胶囊黑字 / 浅底黑胶囊白字，已关注同款
// 带勾）；屏蔽 = glass 圆钮图标，已屏蔽红。
// 尺寸只按场景 controlSize 等比（large=大胆顶栏，
// regular=卡片/顶栏/列表行），不另造样式。话题卡、
// 话题页、详情顶栏、联系人/关注列表、搜索结果、
// 我的屏蔽全部复用本文件组件。

/// 统一关注按钮。prefersDarkBackground nil 时按当前
/// colorScheme 推底色（大胆页 palette 深浅已注入
/// environment；BoldHeader 显式传 palette 值）。
struct UnifiedFollowButton: View {
    var following: Bool
    var busy: Bool = false
    var controlSize: ControlSize = .regular
    var prefersDarkBackground: Bool? = nil
    var followTitle: String = "关注"
    var followingTitle: String = "已关注"
    var action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var darkBackground: Bool {
        prefersDarkBackground ?? (colorScheme == .dark)
    }
    private var isLarge: Bool { controlSize == .large }

    var body: some View {
        Button(action: action) {
            if busy {
                ProgressView()
                    .controlSize(.small)
                    .tint(darkBackground ? .black : .white)
                    .frame(minWidth: isLarge ? 116 : 76,
                           minHeight: isLarge ? 30 : 24)
            } else {
                Label(following ? followingTitle : followTitle,
                      systemImage: following
                        ? "checkmark" : "person.badge.plus")
                    .font(isLarge
                          ? .title3.weight(.bold)
                          : .subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minWidth: isLarge ? 116 : 76,
                           minHeight: isLarge ? 30 : 24)
            }
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(controlSize)
        .tint(darkBackground ? .white : .black)
        .foregroundStyle(darkBackground ? .black : .white)
        .disabled(busy)
        .animation(.snappy(duration: 0.2), value: following)
        .accessibilityLabel(following ? followingTitle : followTitle)
    }
}

/// 统一屏蔽按钮：glass 圆钮图标。batch60（反馈4）：
/// 图标全应用统一 person.slash 款（话题卡此前
/// hand.raised 与主页不同），对象语义靠无障碍
/// 标签区分，不再换图标。已屏蔽红。
struct UnifiedBlockButton: View {
    enum Kind {
        case author, topic, post
    }

    var blocked: Bool
    var kind: Kind = .author
    var controlSize: ControlSize = .regular
    var accessibilityLabel: String? = nil
    var action: () -> Void

    private var isLarge: Bool { controlSize == .large }

    private var iconName: String {
        blocked ? "person.crop.circle.badge.checkmark"
            : "person.slash"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: iconName)
                .font(isLarge
                      ? .title2.weight(.semibold)
                      : .body.weight(.semibold))
                .frame(width: isLarge ? 30 : 24,
                       height: isLarge ? 30 : 24)
                .contentShape(Circle())
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(controlSize)
        .foregroundStyle(blocked ? Color.red : Color.primary)
        .accessibilityLabel(accessibilityLabel
            ?? (blocked ? "取消屏蔽" : "屏蔽"))
    }
}

/// 作者行关注+屏蔽（联系人/关注列表/搜索结果共用）：
/// 逻辑同个人主页——关注默认留本地，同步开走平台
/// 真接口失败回滚如实提示；屏蔽走
/// UnifiedFilterStore 集中入口（本地立即过滤，
/// 同步开时账号同步集中触发，见 batch59 反馈8）。
/// initialFollowing 只在同步开时作已知真值（如关注
/// 列表/账号关注区）；同步关恒以本地关注为准。
/// 同步开且真值未知时点按先查真值，不盲目 toggle。
struct UnifiedAuthorFollowBlockButtons: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    var routeOwner: String = ""
    var initialFollowing: Bool? = nil
    var controlSize: ControlSize = .regular

    @State private var following: Bool
    @State private var followingKnown: Bool
    @State private var busy = false
    @State private var blocked: Bool
    @State private var message: String?

    init(platform: UnifiedPlatform, author: UnifiedAuthor,
         routeOwner: String = "",
         initialFollowing: Bool? = nil,
         controlSize: ControlSize = .regular) {
        self.platform = platform
        self.author = author
        self.routeOwner = routeOwner
        self.initialFollowing = initialFollowing
        self.controlSize = controlSize
        if UnifiedSyncSettings.followToAccount {
            _following = State(initialValue: initialFollowing ?? false)
            _followingKnown = State(
                initialValue: initialFollowing != nil)
        } else {
            _following = State(initialValue:
                UnifiedLocalFollows.isFollowing(
                    platform, authorID: author.id))
            _followingKnown = State(initialValue: true)
        }
        _blocked = State(initialValue:
            UnifiedFilterStore.isAuthorBlocked(
                platform, authorID: author.id))
    }

    var body: some View {
        HStack(spacing: 8) {
            if !author.id.isEmpty, author.id != "0" {
                UnifiedFollowButton(
                    following: following, busy: busy,
                    controlSize: controlSize) {
                    Task { await toggleFollow() }
                }
                UnifiedBlockButton(
                    blocked: blocked, kind: .author,
                    controlSize: controlSize) {
                    let target = !blocked
                    UnifiedFilterStore.setAuthorBlocked(
                        platform, author: author, blocked: target)
                    blocked = target
                }
            }
        }
        // 同步开且关注真值未知（粉丝列表/搜索结果）
        // 不逐行自动查资料（列表扇出请求），点按时
        // toggleFollow 内先查真值再切换，不盲目 toggle。
        .unifiedToastMessage($message)
    }

    private func toggleFollow() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if !UnifiedSyncSettings.followToAccount
            || platform == .rss {
            let target = !following
            UnifiedLocalFollows.setFollowing(
                platform, author: author, following: target)
            following = target
            followingKnown = true
            return
        }
        let provider = UnifiedProviderRegistry.provider(for: platform)
        let account = await provider.account()
        guard account.isLoggedIn else {
            message = "未登录\(platform.rawValue)，请先在「我的」登录后重试"
            return
        }
        if let selfID = account.author?.id, !selfID.isEmpty,
           selfID == author.id {
            message = "不能关注自己"
            return
        }
        if !followingKnown {
            let info = await provider.authorProfileInfo(
                author: author, routeOwner: routeOwner)
            guard let remote = info.isFollowing else {
                message = "无法确认关注状态，请进作者主页重试"
                return
            }
            following = remote
            followingKnown = true
        }
        let target = !following
        following = target
        do {
            try await provider.setFollowingAuthor(
                author, routeOwner: routeOwner, following: target)
        } catch {
            following = !target
            message = "关注操作失败：\(UnifiedErrorMessage.text(for: error, platform: platform))"
        }
    }
}
