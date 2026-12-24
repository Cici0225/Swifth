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
    static let circleDiameter: CGFloat = 44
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
        topPadding + titleRowHeight + rowSpacing + controlHeight + 8
    /// 合并态标题占宽（两汉字小字），四模块同值保胶囊等宽。
    static let compactTitleWidth: CGFloat = 68
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)
}

/// 方向累计翻转器：累计同向位移 12px 翻转 compact，
/// 顶部（offset ≤ 12）强制展开，>160px 跳变忽略（切页/回弹）。
struct TopBarScrollTracker {
    private(set) var compact = false
    private var accumulated: CGFloat = 0
    private var lastOffset: CGFloat? = nil

    mutating func update(offset: CGFloat) {
        defer { lastOffset = offset }
        guard let last = lastOffset else { return }
        if offset <= 12 {
            compact = false
            accumulated = 0
            return
        }
        let delta = offset - last
        guard abs(delta) <= 160 else { return }
        if (delta > 0) != (accumulated > 0) { accumulated = 0 }
        accumulated += delta
        if accumulated >= 12 {
            compact = true
            accumulated = 0
        } else if accumulated <= -12 {
            compact = false
            accumulated = 0
        }
    }
}

/// 页面级顶栏状态：页面持有，内容滚动回调喂入，顶栏读 compact。
@MainActor
@Observable
final class ModuleTopBarState {
    private var tracker = TopBarScrollTracker()
    var compact: Bool { tracker.compact }

    func handleScroll(offset: CGFloat) {
        let before = tracker.compact
        tracker.update(offset: offset)
        if tracker.compact != before {
            withAnimation(ModuleTopBarMetrics.spring) {}
        }
    }
}

struct ModuleTopBar<CapsuleContent: View, CircleButton: View>: View {
    let title: String
    let compact: Bool
    @ViewBuilder var capsule: () -> CapsuleContent
    @ViewBuilder var circleButton: () -> CircleButton
    @Namespace private var glassNamespace

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let m = ModuleTopBarMetrics.self
            let expandedCapsuleWidth = width - m.horizontalPadding * 2
                - m.circleDiameter - m.spacing
            let compactCapsuleX = m.horizontalPadding
                + m.compactTitleWidth + m.spacing
            let compactCapsuleWidth = width - compactCapsuleX
                - m.horizontalPadding - m.circleDiameter - m.spacing
            let capsuleY = compact
                ? m.topPadding
                : m.topPadding + m.titleRowHeight + m.rowSpacing

            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)

                // 标题：大字 scale 收缩为小字，左对齐锚点。
                Text(title)
                    .font(.system(size: m.expandedTitleFontSize,
                                  weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                    .scaleEffect(compact
                                 ? m.compactTitleFontSize
                                     / m.expandedTitleFontSize : 1,
                                 anchor: .leading)
                    .frame(width: 88, height: m.titleRowHeight,
                           alignment: .leading)
                    .offset(x: m.horizontalPadding,
                            y: compact
                                ? m.topPadding
                                    - (m.titleRowHeight - m.controlHeight) / 2
                                : m.topPadding)
                    .accessibilityAddTraits(.isHeader)

                GlassEffectContainer(spacing: m.spacing) {
                    capsule()
                        .frame(width: compact ? compactCapsuleWidth
                                              : expandedCapsuleWidth,
                               height: m.controlHeight)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .glassEffectID("topBarCapsule", in: glassNamespace)
                        .offset(x: compact ? compactCapsuleX
                                           : m.horizontalPadding,
                                y: capsuleY)

                    circleButton()
                        .frame(width: m.circleDiameter,
                               height: m.circleDiameter)
                        .background(Circle().fill(.ultraThinMaterial))
                        .clipShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                        .contentShape(Circle())
                        // 批次10：圆钮不参与 glass morph（glassEffectID
                        // 与 offset 组合真机不显形），独立玻璃圆保底可见。
                        .offset(x: width - m.horizontalPadding
                                    - m.circleDiameter,
                                y: capsuleY)
                }
            }
            .frame(width: width, height: m.expandedHeight)
            .background(alignment: .top) {
                // 状态栏沉浸（批次9）：旧底衬从安全区顶开始，
                // 状态栏下形成灰色横带硬边。新底衬向上延伸
                // 覆盖状态栏区（offset -safeTop），mask 顶部
                // 透明渐入、中段实、底部渐出，内容滚到状态栏
                // 下时玻璃模糊连续、无横带。配合内容区
                // scrollEdgeEffectStyle(.soft, for: .top)。
                let safeTop = geo.safeAreaInsets.top
                let backdropHeight = compact
                    ? m.topPadding + m.controlHeight + 10
                    : m.expandedHeight
                let totalHeight = safeTop + backdropHeight
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .frame(height: totalHeight)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black.opacity(0.55),
                                      location: totalHeight > 0
                                          ? safeTop / totalHeight : 0),
                                .init(color: .black,
                                      location: totalHeight > 0
                                          ? min((safeTop + 24)
                                                / totalHeight, 0.85)
                                          : 0.5),
                                .init(color: .black, location: 0.82),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom)
                    }
                    .offset(y: -safeTop)
                    .allowsHitTesting(false)
            }
            .animation(ModuleTopBarMetrics.spring, value: compact)
        }
        .frame(height: ModuleTopBarMetrics.expandedHeight)
    }
}

extension View {
    /// 挂四模块统一顶栏：内容顶部占位恒定，顶栏 overlay。
    func moduleTopBar<CapsuleContent: View, CircleButton: View>(
        title: String,
        state: ModuleTopBarState,
        @ViewBuilder capsule: @escaping () -> CapsuleContent,
        @ViewBuilder circleButton: @escaping () -> CircleButton
    ) -> some View {
        self
            .contentMargins(.top, ModuleTopBarMetrics.expandedHeight,
                            for: .scrollContent)
            // 顶部滚动边缘系统渐变模糊（iOS 26），与顶栏底衬
            // 渐变叠加保状态栏沉浸；内容本身 ignoresSafeArea
            // (.top) 在各页面/统一流内处理，overlay 不忽略
            // 安全区，顶栏控件不进状态栏区。
            .scrollEdgeEffectStyle(.soft, for: .top)
            .overlay(alignment: .top) {
                ModuleTopBar(title: title, compact: state.compact,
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
            .font(.body.weight(.semibold))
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
