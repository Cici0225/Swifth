import SwiftUI
import UIKit

// 五模块统一顶栏（batch76：以 batch71 为
// 基线，batch72-74 改动全回退，只留三项）：
// 一行浮层，左页面名大字、中间屏宽 38%×44
// 居中胶囊（首页/RSS 下划线分段跟手、
// 话题/我的/搜索等尺寸搜索栏）、右圆形
// 胶囊圆钮，胶囊与圆钮同玻璃壳（regular
// 玻璃 + 0.45 半透衬底），控件下系统
// scrollEdge soft 模糊，无自绘底带。
// 只留三项：①搜索页左上返回改汉字
// 「搜索」（HomePage）；②五模块汉字
// 24→32 粗，与 44 高搜索框/胶囊/圆钮
// 等高观感；③三个搜索栏同一组件
// TopBarSearchFieldCapsule 同一调起方式
// （整胶囊点按即聚焦、键盘弹出、return
// 搜索键提交收键盘），修点一次没反应：
// 整行不包 GlassEffectContainer（玻璃容器
// 吞容器内控件首点，batch29 同因），
// 胶囊全域 contentShape + 点按转发聚焦。

enum ModuleTopBarMetrics {
    static let horizontalPadding: CGFloat = 16
    static let controlHeight: CGFloat = 44
    static let circleDiameter: CGFloat = 44
    static let capsuleWidthRatio: CGFloat = 0.38
    static let spring = Animation.spring(
        response: 0.42, dampingFraction: 0.86)
}

extension View {
    func moduleTopBar<CapsuleContent: View,
                      CircleButton: View>(
        title: String,
        onTitleDoubleTap: (() -> Void)? = nil,
        capsuleExpanded: Bool = false,
        @ViewBuilder capsule: @escaping () -> CapsuleContent,
        @ViewBuilder circleButton: @escaping () -> CircleButton
    ) -> some View {
        self
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaBar(edge: .top, spacing: 0) {
                FloatingModuleTopBar(
                    title: title,
                    onTitleDoubleTap: onTitleDoubleTap,
                    capsuleExpanded: capsuleExpanded,
                    capsule: capsule,
                    circleButton: circleButton)
            }
    }
}

struct FloatingModuleTopBar<CapsuleContent: View,
                            CircleButton: View>: View {
    let title: String
    var onTitleDoubleTap: (() -> Void)? = nil
    /// batch71 搜索展开：胶囊弹簧变宽至
    /// 左汉字与右圆钮之间，其余模块恒 false。
    var capsuleExpanded = false
    @ViewBuilder var capsule: () -> CapsuleContent
    @ViewBuilder var circleButton: () -> CircleButton

    var body: some View {
        // batch76：整行不包 GlassEffectContainer，
        // 防吞中间搜索栏/分段首点（点一次没反应）。
        GeometryReader { geo in
            let capsuleWidth = capsuleExpanded
                ? max(geo.size.width
                        * ModuleTopBarMetrics.capsuleWidthRatio,
                      geo.size.width - 180)
                : geo.size.width
                    * ModuleTopBarMetrics.capsuleWidthRatio
            ZStack {
                // batch76 只留项②：汉字 24→32 粗，
                // 与中间 44 高胶囊/搜索框、右圆钮
                // 等高观感。
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: ModuleTopBarMetrics
                        .controlHeight)
                    .accessibilityAddTraits(.isHeader)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        onTitleDoubleTap?()
                    }
                    .allowsHitTesting(
                        onTitleDoubleTap != nil)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                // 中间胶囊绝对居中（batch71 规格），
                // 玻璃壳 + 0.45 半透衬底。
                capsule()
                    .frame(width: capsuleWidth,
                           height: ModuleTopBarMetrics
                            .controlHeight)
                    .background {
                        Capsule()
                            .fill(Color(uiColor:
                                .systemBackground)
                                .opacity(0.45))
                    }
                    .glassEffect(.regular.interactive(),
                                 in: Capsule())
                    .clipShape(Capsule())
                circleButton()
                    .frame(width: ModuleTopBarMetrics
                            .circleDiameter,
                           height: ModuleTopBarMetrics
                            .circleDiameter)
                    .background {
                        Circle()
                            .fill(Color(uiColor:
                                .systemBackground)
                                .opacity(0.45))
                    }
                    .glassEffect(.regular.interactive(),
                                 in: Circle())
                    .contentShape(Circle())
                    .frame(maxWidth: .infinity,
                           alignment: .trailing)
            }
            .animation(ModuleTopBarMetrics.spring,
                       value: capsuleExpanded)
        }
        .frame(height: ModuleTopBarMetrics.controlHeight)
        .padding(.horizontal,
                 ModuleTopBarMetrics.horizontalPadding)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 中间胶囊：下划线分段（batch71）

/// 首页（推荐/关注）、RSS（全部/已读）、
/// 话题类页面（热门/最新）共用：文字按钮 +
/// 主题色短下划线随页面 paging progress
/// 1:1 跟手滑动，点按段弹簧滚页。选中
/// semibold 主字色、未选灰字，字号 16。
struct TopBarSegmentedCapsule: View {
    let labels: [String]
    let progress: CGFloat
    let onSelect: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let segmentWidth = geo.size.width
                / CGFloat(max(labels.count, 1))
            let selected = min(
                max(Int(progress.rounded()), 0),
                max(labels.count - 1, 0))
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(labels.enumerated()),
                            id: \.offset) { index, label in
                        Button {
                            onSelect(index)
                        } label: {
                            Text(label)
                                .font(.system(
                                    size: 16,
                                    weight: index == selected
                                        ? .semibold : .regular))
                                .foregroundStyle(
                                    index == selected
                                        ? Color.primary
                                        : Color.secondary)
                                .lineLimit(1)
                                .frame(width: segmentWidth,
                                       height: geo.size.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                // 短下划线在胶囊内、随 progress 跟手。
                Capsule()
                    .fill(Color.unifiedAccent)
                    .frame(width: 28, height: 3)
                    .offset(
                        x: segmentWidth
                            * (progress + 0.5) - 14,
                        y: -6)
            }
        }
        .frame(height: ModuleTopBarMetrics.controlHeight)
    }
}

// MARK: - 中间胶囊：等尺寸搜索栏（batch71+76）

/// 话题（搜索话题）、我的（搜索设置）、
/// 搜索（搜索用户和信息）三处同一组件、
/// 同一调起方式（batch76 只留项③）：
/// 整胶囊任意位置点按即聚焦弹键盘，
/// return 搜索键提交并收键盘，清除钮
/// 清词不丢焦；键盘类型/自动大写/纠错/
/// 拼写在此一处定死，页面只剩业务回调
/// （就地过滤/过滤设置/提交进结果 + 搜索页
/// 压暗变宽）。修点一次没反应：整行无
/// GlassEffectContainer 吞点，胶囊全域
/// contentShape，点按转发 FocusState，
/// 不靠 TextField 本体小热区。
struct TopBarSearchFieldCapsule: View {
    let placeholder: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .font(.system(size: 16))
                .focused(focused)
                .submitLabel(.search)
                .keyboardType(.default)
                .autocapitalization(.none)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .onSubmit {
                    focused.wrappedValue = false
                    onSubmit?()
                }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索词")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ModuleTopBarMetrics.controlHeight)
        .contentShape(Capsule())
        .onTapGesture {
            // 整胶囊点按转发聚焦，一点即调起，
            // 与点中 TextField 本体同效。
            if !focused.wrappedValue {
                focused.wrappedValue = true
            }
        }
    }
}

struct TopBarCircleIcon: View {
    let systemName: String
    var color: Color = .primary
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: ModuleTopBarMetrics.circleDiameter,
                   height: ModuleTopBarMetrics.circleDiameter)
            .contentShape(Circle())
    }
}
