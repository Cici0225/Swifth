import SwiftUI

/// 批次0占位页：验证 NavigationStack + 原生 toolbar + 玻璃按钮基线。
/// 批次1统一层落地后由 Pages/ 下四平台统一页替代，不在此堆功能。
struct PlaceholderPage: View {
    let title: String
    var searchable: Bool = false

    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        title,
                        systemImage: "hammer",
                        description: Text("Swifth 批次0骨架，功能按批次迁入。")
                    )
                    Button("原生玻璃按钮") {}
                        .buttonStyle(.glass)
                }
                .padding()
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("更多", systemImage: "ellipsis.circle") {}
                }
            }
            .modifier(SearchableModifier(enabled: searchable, query: $query))
        }
    }
}

/// 仅搜索页启用系统 .searchable，其余页不挂搜索框。
private struct SearchableModifier: ViewModifier {
    let enabled: Bool
    @Binding var query: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $query, prompt: "搜索")
        } else {
            content
        }
    }
}
