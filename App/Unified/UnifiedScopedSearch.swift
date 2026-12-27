import Foundation
import Synchronization

// batch59 补充14：个人主页/话题主页下拉抽屉式限定搜索
// （MeloX 歌单「在歌单中搜索」式）。宿主页挂原生
// .searchable(text:placement:.navigationBarDrawer(
// displayMode:.automatic))：平时隐藏、微微下拉露出，
// 不是全站搜索——只搜该作者/该主题的帖子。
// 输入先即时过滤已加载帖子（本地匹配同帧上屏），
// 防抖后向平台带作者/主题限定补拉一页，合并去重
// 后走统一信息流 UnifiedFeedView/UnifiedCard；
// 清空（删空或系统取消）恢复原列表模型，原模型
// 帖子/排序/分页状态不被搜索污染。

/// 本地匹配：多词空格分词 AND，大小写/音标不敏感；
/// 标题/正文/正文块/作者/来源/话题/引用/转发语/
/// 文章/投票/热评都算命中面（已加载帖子能看到的
/// 文字基本都在内）。词首 @/# 剥掉再比（handle 存
/// 裸名、话题名存裸名，带符号输入也能中）。
enum UnifiedScopedSearchMatcher {
    static func tokens(_ query: String) -> [String] {
        query.split(whereSeparator: { $0.isWhitespace })
            .map { token in
                var text = String(token)
                while text.hasPrefix("@") || text.hasPrefix("#") {
                    text.removeFirst()
                }
                return normalized(text)
            }
            .filter { !$0.isEmpty }
    }

    static func filter(_ posts: [UnifiedPost],
                       query: String) -> [UnifiedPost] {
        let tokens = tokens(query)
        guard !tokens.isEmpty else { return posts }
        return posts.filter { post in
            let haystack = normalized(searchableText(post))
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive,
                               .diacriticInsensitive],
                     locale: nil)
    }

    private static func searchableText(_ post: UnifiedPost) -> String {
        var parts: [String] = [
            post.title ?? "",
            post.body.plainText,
            post.author.name,
            post.author.handle ?? "",
            post.source?.name ?? "",
            post.kindLabel ?? "",
            post.metaText ?? "",
            post.hotComment?.text ?? "",
            post.hotComment?.authorName ?? "",
            post.article?.title ?? "",
            post.article?.summary ?? "",
            post.poll?.title ?? "",
        ]
        parts += (post.bodyBlocks ?? []).compactMap(\.text)
        parts += post.topics.flatMap { [$0.name, $0.subtitle ?? ""] }
        parts += (post.poll?.options ?? []).map(\.text)
        if let quoted = post.quoted?.post {
            parts += [quoted.title ?? "", quoted.body.plainText,
                      quoted.author.name, quoted.author.handle ?? ""]
        }
        if let repost = post.repostContext {
            parts += [repost.text?.plainText ?? "",
                      repost.author.name, repost.author.handle ?? ""]
        }
        return parts.joined(separator: "\n")
    }
}

/// 限定搜索控制器：query 非空时 resultModel 非空，
/// 宿主页把信息流模型切到它；清空置 nil 切回原模型。
/// 结果模型的数据源闭包 = 防抖等待 → 平台限定补拉
/// → 与本地已加载匹配合并（本地在前不跳位、远程
/// 新帖补后、feedIdentity 去重、屏蔽规则再过一遍）。
/// 补拉只取一页（provider.search 无游标暴露），
/// nextCursor 恒 nil，不假装可分页。
@MainActor
@Observable
final class UnifiedScopedSearchController {
    private(set) var resultModel: UnifiedFeedModel?

    /// 代次/已发起标记盒（线程安全）：数据源闭包是
    /// @Sendable，靠它判定自己是否已被新输入取代——
    /// 逐字输入时只有最后一词在防抖后真发补拉，
    /// 中间词的闭包醒来发现代次过期直接回取消页，
    /// 不扇出请求、不打平台限流。
    private final class Gate: @unchecked Sendable {
        private struct State {
            var generation = 0
            var startedGeneration = -1
        }
        private let state = Mutex(State())

        func nextGeneration() -> Int {
            state.withLock { s in
                s.generation += 1
                return s.generation
            }
        }

        var currentGeneration: Int {
            state.withLock { $0.generation }
        }

        func isCurrent(_ generation: Int) -> Bool {
            state.withLock { $0.generation == generation }
        }

        func hasStarted(_ generation: Int) -> Bool {
            state.withLock { $0.startedGeneration == generation }
        }

        func markStarted(_ generation: Int) {
            state.withLock { $0.startedGeneration = generation }
        }
    }

    private let gate = Gate()
    /// 最近一次 update 的词（submit 去重用）。
    private var lastQuery = ""

    /// 输入变化入口：本地匹配即时种子上屏，补拉在
    /// 结果模型首载刷新里防抖后发起。remote 回 nil
    /// 表示该平台/范围暂无带限定补拉，如实标注只搜
    /// 已加载；remote 失败由其回 degradedNote 说明。
    func update(query: String, localPosts: [UnifiedPost],
                debounceMilliseconds: Int = 600,
                remote: @escaping @Sendable (String) async
                    -> FeedPage?) {
        let keyword = query.trimmingCharacters(
            in: .whitespacesAndNewlines)
        lastQuery = keyword
        let generation = gate.nextGeneration()
        guard !keyword.isEmpty else {
            resultModel = nil
            return
        }
        var seen = Set<String>()
        let localMatches = UnifiedScopedSearchMatcher
            .filter(localPosts, query: keyword)
            .filter { seen.insert($0.feedIdentity).inserted }
        let gate = gate
        let model = UnifiedFeedModel {
            // 同代次重跑（下拉刷新结果页）不重复防抖；
            // 新代次先等防抖，期间被更新输入取代则取消。
            if !gate.hasStarted(generation),
               debounceMilliseconds > 0 {
                try? await Task.sleep(
                    for: .milliseconds(debounceMilliseconds))
            }
            guard gate.isCurrent(generation) else {
                return FeedPage(isCancelled: true)
            }
            gate.markStarted(generation)
            let remotePage = await remote(keyword)
            guard gate.isCurrent(generation) else {
                return FeedPage(isCancelled: true)
            }
            var known = Set(localMatches.map(\.feedIdentity))
            var merged = localMatches
            for post in remotePage?.posts ?? []
            where known.insert(post.feedIdentity).inserted {
                merged.append(post)
            }
            merged = UnifiedFilterStore.load().apply(to: merged)
            let note = remotePage?.degradedNote
                ?? (remotePage == nil
                    ? "仅搜索已加载帖子，该平台暂无带限定补拉"
                    : nil)
            return FeedPage(posts: merged, degradedNote: note)
        }
        // 本地匹配先种子上屏（needsInitialRefresh 让
        // 首载随即走数据源补拉合并）；无本地匹配时
        // 空模型首载同样触发补拉，期间走 feed 加载态。
        model.seedIfEmpty(localMatches)
        resultModel = model
    }

    /// 键盘搜索键：不等防抖立即补拉；本词已发起过
    /// （防抖已到或已提交）不重复发请求。
    func submit(query: String, localPosts: [UnifiedPost],
                remote: @escaping @Sendable (String) async
                    -> FeedPage?) {
        let keyword = query.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        if keyword == lastQuery, resultModel != nil,
           gate.hasStarted(gate.currentGeneration) {
            return
        }
        update(query: query, localPosts: localPosts,
               debounceMilliseconds: 0, remote: remote)
    }
}

// MARK: - 平台限定补拉（只搜该作者/该主题）

/// 补拉口径：能带真限定的带真限定（X from:、微博/
/// X 话题词、贴吧吧内 fname），无真限定参数的
/// 平台用关键词搜索后按作者/主题身份严格过滤，
/// 绝不把全站结果原样冒充限定结果。失败回
/// degradedNote 说明、只留本地匹配，不编造。
enum UnifiedScopedSearchRemote {
    /// 作者主页补拉：只回该作者帖子。
    static func authorPage(platform: UnifiedPlatform,
                           author: UnifiedAuthor,
                           keyword: String) async -> FeedPage? {
        do {
            let page: FeedPage
            switch platform {
            case .x:
                // from:<handle> 是 X 真作者限定语法。
                if let handle = bareHandle(author.handle),
                   !handle.isEmpty {
                    page = try await XProvider().search(
                        query: "from:\(handle) \(keyword)")
                } else {
                    page = try await XProvider().search(
                        query: keyword)
                }
            case .weibo:
                // 微博搜索无作者参数：作者名+词缩小召回，
                // 再按 uid/昵称严格过滤保范围。
                page = try await WeiboProvider().search(
                    query: "\(author.name) \(keyword)")
            case .tieba:
                // 贴吧搜索无作者参数（加作者名反而杀
                // 标题/正文召回）：词搜索后按作者过滤。
                page = try await TiebaProvider().search(
                    query: keyword)
            case .zhihu:
                page = try await ZhihuProvider().search(
                    query: "\(author.name) \(keyword)")
            case .rss:
                // RSS 作者页已加载该订阅全部文章，
                // 本地过滤即全量，无远程补拉。
                return nil
            }
            var result = page
            result.posts = page.posts.filter {
                isAuthor($0, author: author)
            }
            result.nextCursor = nil
            return result
        } catch {
            return FeedPage(degradedNote:
                "平台限定补拉失败，仅显示已加载匹配："
                + UnifiedErrorMessage.text(
                    for: error, platform: platform))
        }
    }

    /// 话题主页补拉：只回该主题帖子。name 为裸名
    /// （微博/X 已剥 #）；questionID/forumID 有则
    /// 作身份过滤锚点。
    static func topicPage(platform: UnifiedPlatform,
                          name: String,
                          questionID: String?,
                          forumID: Int64?,
                          keyword: String) async -> FeedPage? {
        do {
            let page: FeedPage
            switch platform {
            case .weibo:
                // #话题# 词：话题词本身即限定。
                page = try await WeiboProvider().search(
                    query: "#\(name)# \(keyword)")
                var result = page
                result.nextCursor = nil
                return result
            case .x:
                page = try await XProvider().search(
                    query: "#\(name) \(keyword)")
                var result = page
                result.nextCursor = nil
                return result
            case .tieba:
                // 吧内搜索真限定（fname 参数，见
                // TiebaSearchAPI）；再按吧名过滤兜底，
                // 服务端混入其他吧不进结果。
                page = try await TiebaProvider().searchInForum(
                    keyword: keyword, forumName: name)
            case .zhihu:
                // 问题页：问题标题+词缩小召回，再按
                // questionID/标题严格过滤保范围。
                page = try await ZhihuProvider().search(
                    query: "\(name) \(keyword)")
            case .rss:
                return nil
            }
            var result = page
            result.posts = page.posts.filter {
                isTopic($0, name: name,
                        questionID: questionID, forumID: forumID)
            }
            result.nextCursor = nil
            return result
        } catch {
            return FeedPage(degradedNote:
                "平台限定补拉失败，仅显示已加载匹配："
                + UnifiedErrorMessage.text(
                    for: error, platform: platform))
        }
    }

    private static func bareHandle(_ handle: String?) -> String? {
        handle?.trimmingCharacters(
            in: CharacterSet(charactersIn: "@ "))
    }

    /// 作者身份判定：id 优先、handle 次之，两者都
    /// 缺时才退昵称精确匹配（同名风险只在无标识
    /// 时承担，注释明示）。
    private static func isAuthor(_ post: UnifiedPost,
                                 author: UnifiedAuthor) -> Bool {
        if !author.id.isEmpty, author.id != "0",
           !post.author.id.isEmpty, post.author.id != "0" {
            return post.author.id == author.id
        }
        if let target = bareHandle(author.handle), !target.isEmpty,
           let actual = bareHandle(post.author.handle),
           !actual.isEmpty {
            return actual.lowercased() == target.lowercased()
        }
        return !author.name.isEmpty
            && post.author.name == author.name
    }

    private static func isTopic(_ post: UnifiedPost,
                                name: String,
                                questionID: String?,
                                forumID: Int64?) -> Bool {
        if let questionID, !questionID.isEmpty,
           post.questionID == questionID {
            return true
        }
        if let forumID, forumID != 0,
           post.source?.rawID == String(forumID)
            || post.topics.contains(where: {
                $0.rawID == String(forumID)
            }) {
            // forumID 命中即该吧帖子。
            return true
        }
        if post.source?.name == name || post.title == name {
            return true
        }
        return post.topics.contains {
            $0.name.trimmingCharacters(
                in: CharacterSet(charactersIn: "#")) == name
        }
    }
}
