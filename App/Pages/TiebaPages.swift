import SwiftUI
import TiebaModule

// 贴吧统一页（批次2收编）：吧列表 / 进吧帖子列表 / 搜索结果
// 全部走统一层（UnifiedFeedView/UnifiedCard/UnifiedDetailView），
// 不再宿主 TiebaPure 原生页（ForumThreadsView/ThreadDetailView/
// SearchResultsView 绕过点注销，见 MIGRATION-2）。
// 原生液态玻璃：系统 List/toolbar/searchable/glassEffect，无自绘模拟。
// 无发布入口（+ 号与发帖/回帖已砍）。

struct TiebaForumListPage: View {
    var provider = TiebaProvider()
    @State private var forums: [TiebaForumSummary] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if forums.isEmpty {
                UnifiedEmptyState(title: "暂无关注的吧",
                                  systemImage: "person.2",
                                  message: errorMessage ?? "登录后显示关注的吧")
            }
            ForEach(forums) { forum in
                NavigationLink(value: forum) {
                    // 统一行组件，贴吧只做字段映射（批次6收编）
                    UnifiedListRow(
                        author: UnifiedAuthor(
                            id: String(forum.id), name: forum.name,
                            avatarURL: forum.avatarURL),
                        title: forum.name,
                        subtitle: forum.memberCount.map { "\($0) 关注" },
                        badge: forum.levelName.isEmpty ? nil : forum.levelName)
                }
            }
        }
        .navigationTitle("贴吧")
        .navigationDestination(for: TiebaForumSummary.self) { forum in
            TiebaForumThreadsPage(forum: forum, provider: provider)
        }
        // 本页作栈根时详情目的地在此注册一份（嵌套 feed 不重复注册）。
        .modifier(UnifiedDetailDestinations(enabled: true))
        .task {
            do { forums = try await provider.followedForums() }
            catch { errorMessage = "吧列表加载失败" }
        }
        .refreshable {
            forums = (try? await provider.followedForums()) ?? forums
        }
    }
}

struct TiebaForumThreadsPage: View {
    let forum: TiebaForumSummary
    var provider = TiebaProvider()
    // batch26（反馈7）：模型 @State 稳定持有。此前 body
    // 每帧新建 UnifiedFeedModel，源页一更新目的地就重建
    // 模型、信息流清空重拉，看起来点哪都重新进入一遍。
    @State private var model: UnifiedFeedModel

    init(forum: TiebaForumSummary,
         provider: TiebaProvider = TiebaProvider()) {
        self.forum = forum
        self.provider = provider
        _model = State(initialValue: UnifiedFeedModel {
            (try? await provider.forumFeed(
                forumID: forum.id, forumName: forum.name, cursor: nil))
                ?? FeedPage(degradedNote: "帖子列表加载失败")
        })
    }

    var body: some View {
        UnifiedFeedView(model: model, registerDestinations: false)
        .navigationTitle(forum.name)
        .navigationBarTitleDisplayMode(.inline)
        // 详情藏底栏、回吧页恢复；原生侧滑返回兜底启用
        // （详情自绘顶栏的 pop delegate 清理可能影响本页）。
        .toolbar(.visible, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                TiebaForumFollowButton(forumID: forum.id,
                                       forumName: forum.name)
            }
        }
        // batch33（反馈10）：吧信息流底栏必须存在。
        .background(InteractivePopEnabler(hidesTabBar: false))
        .background(TabBarVisibilityRestorer())
    }
}

struct TiebaSearchResultsPage: View {
    let query: String
    var provider = TiebaProvider()
    @State private var model: UnifiedFeedModel

    init(query: String, provider: TiebaProvider = TiebaProvider()) {
        self.query = query
        self.provider = provider
        _model = State(initialValue: UnifiedFeedModel {
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "贴吧搜索失败")
        })
    }

    var body: some View {
        UnifiedFeedView(model: model, registerDestinations: false)
        .navigationTitle("贴吧搜索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
    }
}
