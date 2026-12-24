import SwiftUI

// 列表类唯一实现：聚合/关注/平台流同一容器。
// 对照 Swift/App/UnifiedFeed.swift；数据源接口注入，
// 分页/刷新/降级标注统一；详情 push 走系统 zoom 转场。

@MainActor
@Observable
final class UnifiedFeedModel {
    var posts: [UnifiedPost] = []
    var degradedNote: String? = nil
    var isLoading = false
    var errorMessage: String? = nil
    private let loadPage: @Sendable () async -> FeedPage

    init(loadPage: @escaping @Sendable () async -> FeedPage) {
        self.loadPage = loadPage
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let page = await loadPage()
        posts = page.posts
        degradedNote = page.degradedNote
    }
}

struct UnifiedFeedView: View {
    @State var model: UnifiedFeedModel
    /// 纵向滚动归一 offset 回调（0=顶部），供顶栏 compact 方向累计；
    /// 统一层 UI 不变，仅透出滚动量。
    var onScrollOffset: ((CGFloat) -> Void)? = nil
    @Namespace private var transitionNamespace

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let note = model.degradedNote {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if model.posts.isEmpty && !model.isLoading {
                    UnifiedEmptyState(title: "暂无内容", message: model.degradedNote)
                        .padding(.top, 60)
                }
                ForEach(model.posts) { post in
                    NavigationLink(value: post.freshPushCopy()) {
                        UnifiedCard(post: post)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: post.id.key, in: transitionNamespace)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            onScrollOffset?(offset)
        }
        .refreshable { await model.refresh() }
        .task { if model.posts.isEmpty { await model.refresh() } }
        .navigationDestination(for: UnifiedPost.self) { post in
            UnifiedDetailView(post: post)
                .navigationTransition(.zoom(sourceID: post.id.key, in: transitionNamespace))
        }
    }
}
