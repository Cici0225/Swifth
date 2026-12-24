import SwiftUI

// 列表类唯一实现：聚合/关注/平台流同一容器。
// 对照 Swift/App/UnifiedFeed.swift；数据源接口注入，
// 分页/刷新/降级标注统一；batch16-c 详情改标准 push 转场（去 zoom）。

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
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 10)
        }
        // batch16-a：不 ignoresSafeArea(.top)。旧写法让主滚动
        // 视图脱离安全区、且首页/搜索外层还有横向 paging
        // ScrollView，系统认定的 tab contentScrollView 不是
        // 纵向流，tabBarMinimizeBehavior 始终不触发（反馈1）。
        // 现在纵向流是 tab 内唯一主滚动容器，底部延伸到浮动
        // 底栏下；顶/底占位由 moduleTopBar contentMargins 给
        // （顶=展开顶栏+间隙、底=底栏+间隙，反馈4 不重叠）。
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            onScrollOffset?(offset)
        }
        .refreshable { await model.refresh() }
        .task { if model.posts.isEmpty { await model.refresh() } }
        .navigationDestination(for: UnifiedPost.self) { post in
            UnifiedDetailView(post: post)
        }
    }
}
