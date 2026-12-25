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

    /// 切模式/回顶时复位展开态，避免新流顶部仍是合并顶栏。
    func reset() {
        tracker = TopBarScrollTracker()
    }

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
            let m = ModuleTopBarMetrics.self
            VStack(alignment: .leading, spacing: m.rowSpacing) {
                if !compact {
                    Text(title)
                        .font(.system(size: m.expandedTitleFontSize,
                                      weight: .bold))
                        .lineLimit(1)
                        .frame(height: m.titleRowHeight, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                // 显式 HStack 占宽（批次15）：不再靠 GlassEffectContainer
                // 内 offset 绝对定位。旧写法容器布局宽由子视图推导、
                // offset 不占宽，真机圆钮被合并/裁剪且不显形。
                // 现在：[合并标题68?] + 胶囊(maxWidth) + 间距12 + 圆48，
                // 左右 padding16，四模块公式一致、圆钮恒占宽。
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: m.spacing) {
                        if compact {
                            Text(title)
                                .font(.system(size: m.compactTitleFontSize,
                                              weight: .bold))
                                .lineLimit(1)
                                .frame(width: m.compactTitleWidth,
                                       height: m.circleDiameter,
                                       alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                        }
                        capsule()
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .layoutPriority(0)
                            .frame(height: m.controlHeight)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .glassEffectID("topBarCapsule", in: glassNamespace)
                        circleButton()
                            .frame(width: m.circleDiameter,
                                   height: m.circleDiameter)
                            .layoutPriority(1)
                            // 可见性保底：tint 玻璃 + 实色描边 + 阴影，
                            // 不再 ultraThinMaterial 双层透底衬洗白，
                            // 不 clipShape 裁玻璃高光/阴影。
                            .glassEffect(
                                .regular
                                    .tint(Color.primary.opacity(0.10))
                                    .interactive(),
                                in: Circle())
                            .glassEffectID("topBarCircle", in: glassNamespace)
                            .overlay {
                                Circle().strokeBorder(
                                    Color.primary.opacity(0.22),
                                    lineWidth: 1)
                            }
                            .shadow(color: .black.opacity(0.14),
                                    radius: 6, y: 2)
                            .contentShape(Circle())
                            .zIndex(2)
                    }
                }
                .frame(height: m.circleDiameter)
            }
            .padding(.horizontal, m.horizontalPadding)
            .padding(.top, m.topPadding)
            .frame(width: geo.size.width,
                   height: m.expandedHeight,
                   alignment: .topLeading)
            .background(alignment: .top) {
                let safeTop = geo.safeAreaInsets.top
                let backdropHeight = compact
                    ? m.topPadding + m.circleDiameter + 10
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
            // 顶/底恒定占位（反馈4）：顶=展开顶栏+间隙，初始卡不被遮；
            // 底=浮动底栏+间隙，末卡不被底栏压。contentMargins 沿
            // 环境传到页内唯一纵向主滚动容器（List/ScrollView）。
            .contentMargins(.top, ModuleTopBarMetrics.contentTopMargin,
                            for: .scrollContent)
            .contentMargins(.bottom,
                            ModuleTopBarMetrics.contentBottomMargin,
                            for: .scrollContent)
            // 顶/底滚动边缘系统渐变模糊（iOS 26）。内容滚动容器
            // 不再 ignoresSafeArea(.top)（batch16-a）：主滚动视图
            // 回到安全区内、底部自然延伸到浮动底栏下，系统才能
            // 把它认作 tab 的 contentScrollView 驱动底栏收缩。
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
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
