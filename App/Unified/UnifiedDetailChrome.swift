import SwiftUI

// 详情顶栏/底栏 chrome：原生 toolbar + 玻璃操作组，
// 对照 Swift/App/UnifiedDetailChrome.swift，删除自绘模拟部分。

struct UnifiedDetailChrome: ViewModifier {
    let post: UnifiedPost
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("评论", systemImage: "bubble.right") {}
                Spacer()
                Button("收藏", systemImage: post.viewerState.isCollected ? "star.fill" : "star") {}
                Button("分享", systemImage: "square.and.arrow.up") {}
            }
        }
    }
}

extension View {
    func unifiedDetailChrome(post: UnifiedPost) -> some View {
        modifier(UnifiedDetailChrome(post: post))
    }
}
