import SwiftUI
import ZhihuModule

// 知乎统一页（批次3收编）：推荐/关注/发现/热榜/搜索走统一层，
// 不再宿主 MainTabView/FeedViews/ContentViews/CommentsView 原生页。
// 原生液态玻璃 glassEffect；无发布入口。

struct ZhihuSurfacePage: View {
    let surface: ZhihuFeedSurface
    var provider = ZhihuProvider()
    private var title: String {
        switch surface {
        case .home: return "知乎推荐"
        case .following: return "知乎关注"
        case .discover: return "发现精选"
        case .hot: return "知乎热榜"
        }
    }
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, surface] in
            (try? await provider.surfaceFeed(surface, cursor: nil))
                ?? FeedPage(degradedNote: surface == .following
                    ? "关注流需登录知乎" : "知乎加载失败")
        })
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ZhihuSearchResultsPage: View {
    let query: String
    var provider = ZhihuProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, query] in
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "知乎搜索失败")
        })
        .navigationTitle("知乎搜索")
        .navigationBarTitleDisplayMode(.inline)
    }
}
