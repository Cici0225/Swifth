import SwiftUI
import WeiboModule

// 微博/X 统一页（批次4收编）：推荐/关注/搜索/通知走统一层，
// 不再宿主 Tidemeld UI 原生页（UI 73 文件不迁移，见台账）。
// 原生液态玻璃：系统控件 + glassEffect；无发布入口、无 + 号。
// X 独立入口，不进聚合；通知/私信无接口如实占位。

struct WeiboFeedPage: View {
    let mode: FeedMode
    var provider = WeiboProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, mode] in
            (try? await provider.feed(mode: mode, cursor: nil))
                ?? FeedPage(degradedNote: mode == .following
                    ? "关注流需登录微博" : "微博加载失败")
        })
        .navigationTitle(mode == .following ? "微博关注" : "微博推荐")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WeiboSearchResultsPage: View {
    let query: String
    var provider = WeiboProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, query] in
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "微博搜索失败")
        })
        .navigationTitle("微博搜索")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WeiboNoticesPage: View {
    // batch11：通知页默认换真实现（此前恒 Unavailable，登录了也看不到消息）。
    // batch12 H9：四 tab 与内部四路对齐（@我的微博/@我的评论
    // 拆分、无接口的 followers tab 移除），接 nextCursor 分页。
    var service: any WeiboCoreService = LiveWeiboCoreService()
    @State private var kind: WeiboNoticeKind = .comments
    @State private var items: [WeiboNoticeSummary] = []
    @State private var nextCursor: String?
    @State private var isLoadingMore = false
    @State private var errorNote: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("消息", selection: $kind) {
                ForEach(WeiboNoticeKind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if let errorNote {
                UnifiedEmptyState(title: errorNote, systemImage: "bell.slash",
                                  message: "登录后可查看评论、@ 与赞。")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                UnifiedEmptyState(title: "暂无\(kind.label)", systemImage: "bell",
                                  message: nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items) { notice in
                    // 统一行组件，微博只做字段映射（批次6收编）
                    UnifiedListRow(
                        author: UnifiedAuthor(
                            id: notice.actorID, name: notice.actorName,
                            avatarURL: notice.actorAvatarURL),
                        title: notice.actorName,
                        subtitle: notice.summary,
                        // 用条目自身 kind 标注，切 tab 旧条目不串标签。
                        badge: notice.kind.label,
                        subtitleLineLimit: 3)
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .bottom) {
                    if nextCursor != nil {
                        Button(isLoadingMore ? "加载中…" : "加载更多") {
                            Task { await loadMore() }
                        }
                        .disabled(isLoadingMore)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .navigationTitle("微博消息")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: kind) { await load() }
    }

    private func load() async {
        // 捕获 kind 做代次守卫：慢响应不得覆盖新 tab。
        let requestedKind = kind
        do {
            let page = try await service.noticesPage(kind: requestedKind, cursor: nil)
            guard requestedKind == kind, !Task.isCancelled else { return }
            items = page.items
            nextCursor = page.nextCursor
            errorNote = nil
        } catch WeiboError.notLoggedIn {
            guard requestedKind == kind else { return }
            items = []
            nextCursor = nil
            errorNote = "未登录微博"
        } catch is CancellationError {
            return
        } catch {
            guard requestedKind == kind else { return }
            items = []
            nextCursor = nil
            errorNote = "消息加载失败"
        }
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        let requestedKind = kind
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await service.noticesPage(kind: requestedKind, cursor: cursor)
            guard requestedKind == kind else { return }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            // 分页失败保留已加载条目，下次点按可重试同一 cursor。
            if requestedKind == kind { errorNote = nil }
        }
    }
}

// MARK: - batch12 H17 入口页（热搜/作者帖/X 趋势旧无 UI 入口）

struct WeiboHotSearchPage: View {
    var provider = WeiboProvider()
    @State private var items: [WeiboHotItem] = []
    @State private var errorNote: String?

    var body: some View {
        Group {
            if let errorNote {
                UnifiedEmptyState(title: errorNote, systemImage: "flame",
                                  message: nil)
            } else {
                List(items) { item in
                    UnifiedListRow(
                        title: item.word,
                        subtitle: item.heat.map { "热度 \($0)" },
                        badge: item.badge ?? item.rank.map { "#\($0)" })
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("微博热搜")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                items = try await provider.hotSearch()
                errorNote = nil
            } catch is CancellationError {
            } catch {
                errorNote = "热搜加载失败"
            }
        }
    }
}

struct WeiboAuthorPage: View {
    let uid: String
    var provider = WeiboProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, uid] in
            (try? await provider.authorFeed(uid: uid, cursor: nil))
                ?? FeedPage(degradedNote: "作者微博加载失败")
        })
        .navigationTitle("作者微博")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct XTrendsPage: View {
    var provider = XProvider()
    @State private var words: [String] = []
    @State private var errorNote: String?

    var body: some View {
        Group {
            if let errorNote {
                UnifiedEmptyState(title: errorNote, systemImage: "chart.line.uptrend.xyaxis",
                                  message: "X 需梯子，登录后可看趋势。")
            } else {
                List(words, id: \.self) { word in
                    UnifiedListRow(title: word)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("X 趋势")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                words = try await provider.trendWords()
                errorNote = nil
            } catch is CancellationError {
            } catch {
                errorNote = "趋势加载失败"
            }
        }
    }
}

struct XAuthorPage: View {
    let authorID: String
    var routeOwner: String = ""
    var provider = XProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, authorID, routeOwner] in
            (try? await provider.authorFeed(
                authorID: authorID, routeOwner: routeOwner, cursor: nil))
                ?? FeedPage(degradedNote: "作者帖子加载失败")
        })
        .navigationTitle("作者帖子")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - X 独立页（不进聚合，需梯子如实标注）

struct XFeedPage: View {
    let mode: FeedMode
    var provider = XProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, mode] in
            (try? await provider.feed(mode: mode, cursor: nil))
                ?? FeedPage(degradedNote: "X 加载失败（需梯子，登录后可看为你与关注时间线）")
        })
        .navigationTitle(mode == .following ? "X 关注" : "X 为你")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct XSearchResultsPage: View {
    let query: String
    var provider = XProvider()
    var body: some View {
        UnifiedFeedView(model: UnifiedFeedModel { [provider, query] in
            (try? await provider.search(query: query))
                ?? FeedPage(degradedNote: "X 搜索失败（需梯子）")
        })
        .navigationTitle("X 搜索")
        .navigationBarTitleDisplayMode(.inline)
    }
}
