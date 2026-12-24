import SwiftUI

// 首页顶栏三段式（2026-12-24 排版）：左文字「首页」、中间搜索框、
// 右聚合切换按钮。首页无搜索栏收缩动效（不应用 PiliPlus 动效），
// 无发布 + 号。原生 toolbar 承载，玻璃材质系统提供。

struct ShellTopBar: ViewModifier {
    @Binding var query: String
    @Binding var selectedTab: PlatformTab
    var onSearchSubmit: () -> Void = {}

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text("首页").font(.title3.weight(.bold))
            }
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索", text: $query)
                        .textFieldStyle(.plain)
                        .submitLabel(.search)
                        .onSubmit(onSearchSubmit)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular, in: Capsule())
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(PlatformTab.allCases, id: \.self) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            Label(tab.rawValue,
                                  systemImage: selectedTab == tab ? "checkmark" : "circle")
                        }
                    }
                } label: {
                    Label(selectedTab.rawValue, systemImage: "square.grid.2x2")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glass)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}


// MARK: - 我的/关注页居中搜索框（对照旧 Swift ShellTopBar.swift）
// 旧实现证据：四页统一三段式，左无胶囊粗体页名（20pt bold）/
// 中搜索框填满剩余空间（centerAbsolutely=false，HStack spacing 12，
// 左右 fixedSize）/ 右 40pt 玻璃圆钮；顶栏高 48、控件高 40、
// 水平边距 16。搜索框统一形态 ShellTopBarSearchField：未聚焦扁平灰
// 胶囊（secondarySystemBackground）+ magnifyingglass + 占位词，
// 聚焦切原生 glassEffect(.regular.interactive())，GlassEffectContainer
// 内 glassEffectID("searchField"/"searchClose") morph 出右侧独立圆形
// ×（清空+收键盘），spring(response:0.38,dampingFraction:0.82)；
// 有文字时框内 xmark.circle.fill 清空。关注页用假入口
// ShellTopBarSearchEntry（.glass 胶囊按钮）点开弹框，不跳搜索 tab。
// Swifth 适配：首页三段式不变（上方 ShellTopBar）；我的页保留原生
// 大标题（navigationTitle + .large），居中搜索框放 toolbar
// .principal、右齿轮圆钮 .topBarTrailing，与大标题上下共存；
// 关注页同理左标题由 navigationTitle 承载、中假搜索入口、右私信圆钮。

enum ShellTopBarMetrics {
    static let height: CGFloat = 48
    static let controlHeight: CGFloat = 40
    static let horizontalPadding: CGFloat = 16
    static let titleFont = Font.system(size: 20, weight: .bold)
}

struct ShellTopBarCircleIcon: View {
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: ShellTopBarMetrics.controlHeight,
                   height: ShellTopBarMetrics.controlHeight)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
    }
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

struct ShellTopBarSearchEntry: View {
    let placeholder: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(placeholder)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 180, maxWidth: 320)
            .frame(height: ShellTopBarMetrics.controlHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
    }
}
