import SwiftUI

// 四模块统一顶栏（2026-12-24 新方案，琦琦确认）：
// 首页/关注/我的/搜索一致。展开两栏：第一行左侧大字标题无其他，
// 第二行工具栏长条胶囊 + 右侧圆形，四模块等宽（同一公式）。
// 上滑：大字收缩小字，长条收缩上移合并一栏（左汉字中长条右圆形）；
// 下滑恢复两栏。单一 compact 态，方向累计 12px 翻转 + 弹簧落位，
// 与底栏 tabBarMinimizeBehavior(.onScrollDown) 同语义近似同步
// （系统 minimize 无 progress 回调，不能逐帧锁相，见 docs/TOPBAR.md）。
// 占位恒定：内容区 contentMargins 顶部恒定 expandedHeight，顶栏
// overlay 在其上，合并时内容从顶栏下方透出滚动，断反馈环。
// 胶囊/圆形同一 GlassEffectContainer + glassEffectID morph。

enum ModuleTopBarMetrics {
    static let horizontalPadding: CGFloat = 16
    static let controlHeight: CGFloat = 44
    static let circleDiameter: CGFloat = 48
    static let spacing: CGFloat = 12
    static let titleRowHeight: CGFloat = 52
    /// 展开大字 / 合并小字字号（两态都放大；合并 32pt 两汉字
    /// 在 44 高行内居中，字高与同排 44 控件匹配）。
    static let expandedTitleFontSize: CGFloat = 40
    static let compactTitleFontSize: CGFloat = 32
    static let rowSpacing: CGFloat = 8
    static let topPadding: CGFloat = 4
    /// 内容区顶部恒定占位（展开高），四模块一致。
    static let expandedHeight: CGFloat =
        topPadding + titleRowHeight + rowSpacing + circleDiameter + 8
    /// 合并态标题占宽（两汉字小字），四模块同值保胶囊等宽。
    static let compactTitleWidth: CGFloat = 68
    /// 内容区顶部占位 = 展开顶栏高 + 间隙，初始卡不被顶栏遮（反馈4）。
    static let contentTopMargin: CGFloat = expandedHeight + 8
    /// 内容区底部占位：浮动底栏高 + 间隙，末卡可滚出底栏上方（反馈4）。
    /// 底栏收缩后系统 safe area 变小，此恒定值只多留白、不遮挡。
    static let contentBottomMargin: CGFloat = 88
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)
}

/// batch18（反馈4）：连续进度 0=展开 1=合并。滚动量直接驱动：
/// 下滚 progress 增、上滚减（72pt 走满），顶部强制 0，
/// >160px 跳变忽略（切页/回弹）。不再 Bool 二态翻转。
struct TopBarScrollTracker {
    private(set) var progress: CGFloat = 0
    var compact: Bool { progress > 0.5 }
    private var lastOffset: CGFloat? = nil

    mutating func update(offset: CGFloat) {
        defer { lastOffset = offset }
        guard let last = lastOffset else { return }
        if offset <= 12 {
            progress = 0
            return
        }
        let delta = offset - last
        guard abs(delta) <= 160 else { return }
        progress = min(1, max(0, progress + delta / 72))
    }

    mutating func snap() {
        progress = progress.rounded()
    }
}

/// 页面级顶栏状态：页面持有，内容滚动回调喂入，顶栏读 compact。
@MainActor
@Observable
final class ModuleTopBarState {
    private var tracker = TopBarScrollTracker()
    private var snapTask: Task<Void, Never>?
    var progress: CGFloat { tracker.progress }
    var compact: Bool { tracker.compact }

    func reset() {
        snapTask?.cancel()
        tracker = TopBarScrollTracker()
    }

    func handleScroll(offset: CGFloat) {
        tracker.update(offset: offset)
        // 松手吸附：滚动停稳 250ms 后 progress 弹簧落到 0/1。
        snapTask?.cancel()
        snapTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            withAnimation(ModuleTopBarMetrics.spring) {
                self.tracker.snap()
            }
        }
    }
}

struct ModuleTopBar<CapsuleContent: View, CircleButton: View>: View {
    let title: String
    /// batch18（反馈4）：连续进度 0=展开 1=合并，汉字一棵 Text
    /// 字号/位置/占宽与长胶囊左缘同源插值、同帧同步。
    let progress: CGFloat
    /// 首页聚合 Menu 自带玻璃圆钮样式时为 true，不再外加玻璃。
    var circleUsesOwnStyle = false
    @ViewBuilder var capsule: () -> CapsuleContent
    @ViewBuilder var circleButton: () -> CircleButton
    @Namespace private var glassNamespace

    private func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        a + (b - a) * progress
    }

    var body: some View {
        let m = ModuleTopBarMetrics.self
        let capsuleRowY = m.topPadding + m.titleRowHeight + m.rowSpacing
        ZStack(alignment: .topLeading) {
            // 长胶囊 + 圆钮行：左缘随 progress 让出合并标题占宽。
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: m.spacing) {
                    Color.clear
                        .frame(width: progress * m.compactTitleWidth,
                               height: m.circleDiameter)
                    capsule()
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .layoutPriority(0)
                        .frame(height: m.controlHeight)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .glassEffectID("topBarCapsule", in: glassNamespace)
                    circle
                }
            }
            .frame(height: m.circleDiameter)
            .padding(.horizontal, m.horizontalPadding)
            .offset(y: capsuleRowY)
            // 一棵汉字 Text：展开在第一行大字，合并时滑到胶囊行左侧小字。
            Text(title)
                .font(.system(
                    size: lerp(m.expandedTitleFontSize,
                               m.compactTitleFontSize),
                    weight: .bold))
                .lineLimit(1)
                .frame(width: lerp(160, m.compactTitleWidth),
                       height: lerp(m.titleRowHeight, m.circleDiameter),
                       alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, m.horizontalPadding)
                .offset(y: lerp(m.topPadding, capsuleRowY))
                .allowsHitTesting(false)
        }
        .frame(height: m.expandedHeight, alignment: .top)
        // batch18（反馈3）：删自绘 ultraThinMaterial 底衬，
        // 模糊交给系统 scrollEdgeEffect（safeAreaBar 延伸）。
    }

    @ViewBuilder
    private var circle: some View {
        let m = ModuleTopBarMetrics.self
        if circleUsesOwnStyle {
            circleButton()
                .frame(width: m.circleDiameter, height: m.circleDiameter)
                .layoutPriority(1)
                .zIndex(2)
        } else {
            circleButton()
                .frame(width: m.circleDiameter, height: m.circleDiameter)
                .layoutPriority(1)
                .glassEffect(
                    .regular.tint(Color.primary.opacity(0.10)).interactive(),
                    in: Circle())
                .glassEffectID("topBarCircle", in: glassNamespace)
                .overlay {
                    Circle().strokeBorder(
                        Color.primary.opacity(0.22), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
                .contentShape(Circle())
                .zIndex(2)
        }
    }
}

extension View {
    /// 挂四模块统一顶栏。batch18（反馈1/3）：顶栏走 iOS 26
    /// 原生 safeAreaBar（inset safe area，scrollEdgeEffect 自动
    /// 延伸到 bar 高度），删 overlay + 恒定 contentMargins；
    /// 底部恒定 margin 88 一并删除（底栏展开 A/B 第一步：
    /// 回收后 safe area 几何恢复普通页）。
    func moduleTopBar<CapsuleContent: View, CircleButton: View>(
        title: String,
        state: ModuleTopBarState,
        circleUsesOwnStyle: Bool = false,
        @ViewBuilder capsule: @escaping () -> CapsuleContent,
        @ViewBuilder circleButton: @escaping () -> CircleButton
    ) -> some View {
        self
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .top, spacing: 0) {
                ModuleTopBar(title: title, progress: state.progress,
                             circleUsesOwnStyle: circleUsesOwnStyle,
                             capsule: capsule, circleButton: circleButton)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - 胶囊内容：跟手分段（首页推荐/关注、搜索热榜/话题）

/// 等宽两段 + 玻璃 thumb，progress 由内容横向 paging 跟手驱动，
/// 点按经 onSelect 滚到对应页。thumb 与标签分离，拖动零文本成本。
struct TopBarSegmentedCapsule: View {
    let labels: [String]
    /// 0...1 跟手进度（0=第一段，1=第二段）。
    let progress: CGFloat
    let onSelect: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let segmentWidth = (geo.size.width - 8) / CGFloat(labels.count)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: segmentWidth,
                           height: ModuleTopBarMetrics.controlHeight - 8)
                    .offset(x: 4 + progress * segmentWidth)
                HStack(spacing: 0) {
                    ForEach(Array(labels.enumerated()), id: \.offset) {
                        index, label in
                        Button { onSelect(index) } label: {
                            Text(label)
                                .font(.subheadline.weight(
                                    isSelected(index) ? .semibold : .regular))
                                .foregroundStyle(isSelected(index)
                                                 ? .primary : .secondary)
                                .frame(width: segmentWidth,
                                       height: ModuleTopBarMetrics
                                           .controlHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected(index)
                                                ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func isSelected(_ index: Int) -> Bool {
        Int(progress.rounded()) == index
    }
}

// MARK: - 胶囊内容：搜索框（关注/我的）与搜索入口

struct TopBarSearchFieldCapsule: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(focused ? .primary : .secondary)
            TextField(placeholder, text: $text)
                .font(.subheadline)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: ModuleTopBarMetrics.controlHeight)
        .contentShape(Capsule())
    }
}

struct TopBarSearchEntryCapsule: View {
    let placeholder: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(placeholder)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: ModuleTopBarMetrics.controlHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct TopBarCircleIcon: View {
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: ModuleTopBarMetrics.circleDiameter,
                   height: ModuleTopBarMetrics.circleDiameter)
            .contentShape(Circle())
    }
}

// MARK: - 弹框内搜索框（沿用批次1b 形态）

enum ShellTopBarMetrics {
    static let height: CGFloat = 48
    static let controlHeight: CGFloat = 40
    static let horizontalPadding: CGFloat = 16
    static let titleFont = Font.system(size: 20, weight: .bold)
}

struct ShellTopBarSearchField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: (() -> Void)? = nil
    @FocusState private var focused: Bool
    @Namespace private var glassNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                fieldCapsule.glassEffectID("searchField", in: glassNamespace)
                if focused {
                    closeButton.glassEffectID("searchClose", in: glassNamespace)
                }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: focused)
    }

    private var fieldCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(focused ? .primary : .secondary)
            TextField(placeholder, text: $text)
                .font(.subheadline)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focused)
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空")
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 180, maxWidth: 320)
        .frame(height: ShellTopBarMetrics.controlHeight)
        .background {
            if !focused { Capsule().fill(Color(.secondarySystemBackground)) }
        }
        .glassEffect(focused ? .regular.interactive() : .identity, in: Capsule())
        .contentShape(Capsule())
    }

    private var closeButton: some View {
        Button { text = ""; focused = false } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: ShellTopBarMetrics.controlHeight,
                       height: ShellTopBarMetrics.controlHeight)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("关闭搜索")
    }
}
