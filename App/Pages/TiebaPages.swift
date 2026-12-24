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
                    HStack(spacing: 12) {
                        UnifiedAvatarView(author: UnifiedAuthor(
                            id: String(forum.id), name: forum.name,
                            avatarURL: forum.avatarURL), size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(forum.name).font(.body.weight(.medium))
                            if let members = forum.memberCount {
                                Text("\(members) 关注").font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !forum.levelName.isEmpty {
                            Text(forum.levelName).font(.caption)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .glassEffect(.regular, in: .capsule)
                        }
                    }
                }
            }
        }
        .navigationTitle("贴吧")
        .navigationDestination(for: TiebaForumSummary.self) { forum in
            TiebaForumThreadsPage(forum: forum, provider: provider)
        }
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

    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, forum] in
            (try? await provider.forumFeed(forumID: forum.id, forumName: forum.name, cursor: nil))
                ?? FeedPage(degradedNote: "帖子列表加载失败")
        })
        .navigationTitle(forum.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TiebaSearchResultsPage: View {
    let query: String
    var provider = TiebaProvider()

    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, query] in
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "贴吧搜索失败")
        })
        .navigationTitle("贴吧搜索")
        .navigationBarTitleDisplayMode(.inline)
    }
}
