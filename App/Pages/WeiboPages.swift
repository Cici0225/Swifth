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
    var service: any WeiboCoreService = UnavailableWeiboCoreService()
    @State private var kind: WeiboNoticeKind = .comments
    @State private var items: [WeiboNoticeSummary] = []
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
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(notice.actorName)
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(notice.summary)
                                .font(.subheadline).lineLimit(3)
                        }
                        Spacer()
                        Text(kind.label)
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .glassEffect(.regular, in: .capsule)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("微博消息")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: kind) { await load() }
    }

    private func load() async {
        do {
            items = try await service.noticesPage(kind: kind, cursor: nil).items
            errorNote = nil
        } catch WeiboError.notLoggedIn {
            items = []
            errorNote = "未登录微博"
        } catch {
            items = []
            errorNote = "消息加载失败"
        }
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
