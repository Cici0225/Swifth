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
