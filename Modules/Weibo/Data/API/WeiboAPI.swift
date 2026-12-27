import Foundation

// 批次10 Core 迁入：发布相关已剔除（发微博/发评论/回复/微博转发带评论/
// 图片上传/删帖删评论/评论带图检查），点赞与关注保留。内部错误类型
// WeiboError 改名 WeiboCoreError，避免与边界层公开 WeiboError 冲突。

/// A page of search results, with the topic if one was searched for.
struct SearchResults: Sendable {
    let statuses: Paged<Status>
    let topic: Topic?
}

/// Extracts the `window.$CONFIG = {...}` object that weibo.com embeds in its
/// pages, or returns nil if the page has none or it isn't valid JSON.
///
/// The web app reads the signed-in user from it; there is no JSON endpoint for
/// that (`/ajax/config` answers 404).
func extractPageConfig(_ html: String) -> JSON? {
    let s = Array(html.utf8)
    guard let marker = html.utf8.firstRange(of: "window.$CONFIG".utf8)?.lowerBound else { return nil }
    var i = html.utf8.distance(from: html.utf8.startIndex, to: marker)
    while i < s.count, s[i] != UInt8(ascii: "{") { i += 1 }
    guard i < s.count else { return nil }
    let start = i
    var depth = 0
    var inString = false
    while i < s.count {
        let c = s[i]
        if inString {
            if c == UInt8(ascii: "\\") { i += 1 } else if c == UInt8(ascii: "\"") { inString = false }
        } else if c == UInt8(ascii: "\"") {
            inString = true
        } else if c == UInt8(ascii: "{") {
            depth += 1
        } else if c == UInt8(ascii: "}") {
            depth -= 1
            if depth == 0 {
                let json = JSON.parse(Data(s[start...i]))
                return json?.isObject == true ? json : nil
            }
        }
        i += 1
    }
    return nil
}

/// Weibo's web endpoints, as used by weibo.com in a browser.
///
/// [onSessionExpired] is called whenever Weibo rejects the session of a request
/// sent at the given time; it returns whether the session has been renewed.
final class WeiboAPI: Sendable {
    static let web = "https://weibo.com"

    let http: WeiboHTTP
    private let onSessionExpired: (@Sendable (ContinuousClock.Instant) async -> Bool)?

    init(http: WeiboHTTP, onSessionExpired: (@Sendable (ContinuousClock.Instant) async -> Bool)? = nil) {
        self.http = http
        self.onSessionExpired = onSessionExpired
    }

    /// This API without renewal: a rejected session fails the request and
    /// nothing else, so an odd answer to a diagnostic request never signs the
    /// user out.
    func withoutRenewal() -> WeiboAPI { WeiboAPI(http: http) }

    /// The signed-in account; throws `sessionExpired` for visitors.
    ///
    /// weibo.com has no JSON endpoint for this; the web app reads the user from
    /// the `$CONFIG` object embedded in its home page, and so do we.
    func fetchCurrentAccount() async throws -> Account {
        let html = try await getPage("\(Self.web)/")
        guard let config = extractPageConfig(html) else {
            devLog("weibo.com page has no $CONFIG (\(html.count) chars)")
            throw WeiboCoreError.api("无法识别当前登录的账号")
        }
        guard let account = Account.from(pageConfig: config) else {
            devLog("no user in $CONFIG: \(config.shape(maxDepth: 1))")
            throw WeiboCoreError.sessionExpired
        }
        return account
    }

    /// A page of the "最新微博" timeline of [uid]: the newest page, or the one
    /// after [maxId] (a previous page's cursor).
    func fetchHomeTimeline(uid: String, maxId: String? = nil) async throws -> Paged<Status> {
        let json = try await getJSON(
            "\(Self.web)/ajax/feed/friendstimeline",
            [
                // The built-in "最新微博" group; see PLAN §8 item 3.
                ("list_id", "11000\(uid)"), ("refresh", 4), ("count", 20),
                maxId == nil ? ("since_id", 0) : ("max_id", maxId),
            ])
        let page = Paged<Status>.feed(json)
        devLog("timeline: \(page.items.count) statuses, more=\(page.nextCursor != nil)")
        return page
    }

    /// 个性化推荐流一页：`hottimeline` 即微博主页推荐时间轴
    /// （fetch_user_recommend_timeline），登录态按账号兴趣画像
    /// 算法推流，与关注流同域、同登录 jar、同 `statuses[]` 形状。
    /// 首屏 `refresh=1` 强制换一批画像切片，分页 `refresh=0`；
    /// `count=20` 给壳层过滤已关注留足候选。分页不可靠——匿名
    /// 实测 `max_id` 恒回假游标 1 且每次重掷（调研-推荐关注
    /// 双流-2026-12-22 §3），假游标截断：游标为空/"0"/"1" 或
    /// 与传入相同即无更多；登录态游标变化时正常续拉。个性化
    /// 程度真机未验（与官方 App 推荐对比为准）。
    func fetchHotTimeline(maxId: String? = nil) async throws -> Paged<Status> {
        // batch29（反馈3 微博触底不刷新）：hottimeline
        // 回假游标 "1"，此前截断为无更多，微博页触底
        // 永不续拉（其余平台正常）。改合成游标
        // hot:<页次>:<末帖id>：续拉以末帖 id 作 max_id，
        // 服务端若仍重掷新批，统一层去重后照常 append；
        // 页次递增保游标前进，触底哨兵不卡死。
        var attempt = 0
        var requestMaxId = maxId
        if let maxId, maxId.hasPrefix("hot:") {
            let parts = maxId.split(separator: ":", maxSplits: 2)
            attempt = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
            requestMaxId = parts.count > 2 ? String(parts[2]) : "1"
        }
        let json = try await getJSON(
            "\(Self.web)/ajax/feed/hottimeline",
            [
                ("since_id", 0), ("refresh", maxId == nil ? 1 : 0),
                ("group_id", 102803), ("containerid", 102803),
                ("extparam", "discover|new_feed"),
                ("max_id", requestMaxId ?? "0"), ("count", 20),
            ])
        var page = Paged<Status>.feed(json)
        if page.items.isEmpty {
            page.nextCursor = nil
        } else if let next = page.nextCursor,
                  !next.isEmpty, next != "0", next != "1",
                  next != requestMaxId {
            // 服务端给真游标时原样用。
        } else if attempt < 50, let last = page.items.last {
            page.nextCursor = "hot:\(attempt + 1):\(last.id)"
        } else {
            page.nextCursor = nil
        }
        devLog("hot timeline: \(page.items.count) statuses, more=\(page.nextCursor != nil)")
        return page
    }

    /// Status [id] with its full text (timelines truncate long posts), current
    /// counts and freshly signed video URLs.
    func fetchStatus(_ id: String) async throws -> Status {
        // With this flag `text` holds the whole post as HTML; the longtext
        // endpoint only has it as plain text (PLAN §8).
        let json = try await getJSON(
            "\(Self.web)/ajax/statuses/show", [("id", id), ("isGetLongText", "true")])
        guard let status = Status.from(json) else { throw WeiboCoreError.api("微博不存在或已被删除") }
        return status
    }

    /// The public video page's read-only component request (despite using POST).
    /// Resolve the linked object, not the status that happens to quote its URL.
    func fetchLinkedVideo(_ link: WeiboVideoLink) async throws -> VideoInfo {
        let url = URL.with("https://h5.video.weibo.com/api/component", query: [("page", "/show/\(link.objectID)")])
        let payload = JSON.object(["Component_Play_Playinfo": .object(["oid": .string(link.objectID)])])
        let json = try await postForm(url.absoluteString, [("data", payload.text)])
        guard json["code"]?.string == "100000",
            let info = json["data"]?["Component_Play_Playinfo"],
            info["oid"]?.string == link.objectID,
            info["object_type"]?.string == "video", info["live"]?.bool != true,
            (info["is_pay_audio"]?.int ?? 0) == 0
        else { throw WeiboCoreError.api("这段视频暂时无法播放") }
        let urls = info["urls"]
        let streams = ["高清 720P", "标清 480P", "流畅 360P"].compactMap { urls?[$0]?.url }
            + [info["stream_url"]?.url].compactMap { $0 }
        guard !streams.isEmpty else { throw WeiboCoreError.api("这段视频暂时无法播放") }
        return VideoInfo(
            coverURL: info["cover_image"]?.url,
            duration: info["duration_time"]?.int.map(Int.init), streamURLs: streams.map(https))
    }

    /// A page of the comments on status [statusId] by [authorId], continuing
    /// after [maxId] (a previous page's cursor).
    func fetchComments(statusId: String, authorId: String, order: CommentOrder, maxId: String? = nil)
        async throws -> Paged<Comment>
    {
        commentPage(
            try await getJSON(
                "\(Self.web)/ajax/statuses/buildComments",
                [
                    ("is_reload", 1), ("id", statusId), ("is_show_bulletin", 2), ("is_mix", 0),
                    ("count", 20), ("uid", authorId), ("fetch_level", 0),
                    ("flow", order == .hot ? 0 : 1), ("locale", "zh-CN"), ("max_id", maxId),
                ]))
    }

    /// A page of the replies in the thread of comment [commentId], on a status
    /// by [authorId].
    func fetchReplies(commentId: String, authorId: String, maxId: String? = nil) async throws
        -> Paged<Comment>
    {
        commentPage(
            try await getJSON(
                "\(Self.web)/ajax/statuses/buildComments",
                [
                    ("is_reload", 1), ("id", commentId), ("is_show_bulletin", 2), ("is_mix", 1),
                    ("fetch_level", 1), ("max_id", maxId ?? "0"), ("count", 20), ("uid", authorId),
                    ("locale", "zh-CN"),
                ]))
    }

    // Comment lists continue from `max_id`, which is 0 on the last page.
    private func commentPage(_ json: JSON) -> Paged<Comment> {
        let comments = (json["data"]?.objects ?? []).compactMap { Comment.from($0) }
        let maxId = json["max_id"]?.string
        devLog("comments: \(comments.count), more=\(maxId != "0")")
        return Paged(
            items: comments,
            nextCursor: comments.isEmpty || maxId == nil || maxId == "0" ? nil : maxId,
            total: json["total_number"]?.int.map { Int($0) })
    }

    /// Page [page] (from 1) of the reposts of status [statusId], newest first.
    func fetchReposts(statusId: String, page: Int = 1) async throws -> Paged<Status> {
        let json = try await getJSON(
            "\(Self.web)/ajax/statuses/repostTimeline",
            // Weibo sends 20 a page whatever `count` asks for.
            [("id", statusId), ("page", page), ("moduleID", "feed"), ("count", 20)])
        let reposts = (json["data"]?.objects ?? []).compactMap { Status.from($0) }
        let maxPage = json["max_page"]?.int.map { Int($0) } ?? page
        return Paged(
            items: reposts,
            nextCursor: reposts.isEmpty || page >= maxPage ? nil : "\(page + 1)",
            total: json["total_number"]?.int.map { Int($0) })
    }

    /// Sends a relationship change once, then reads the profile to confirm its result.
    func changeUserRelationship(
        uid: String, following: Bool? = nil, blocking: Bool? = nil,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws -> UserProfile {
        let endpoint: String
        let fields: [(String, Any?)]
        if let following {
            endpoint = following ? "friendships/create" : "friendships/destory"
            fields = [(following ? "friend_uid" : "uid", uid)]
        } else if let blocking {
            endpoint = blocking ? "statuses/filterUser" : "statuses/deleteFilters"
            fields =
                blocking ? [("uid", uid), ("status", 1), ("interact", 1), ("follow", 1)] : [("uid", uid)]
        } else {
            throw WeiboCoreError.api("无效的用户操作")
        }
        let ack = try await postForm("\(Self.web)/ajax/\(endpoint)", fields, isCurrent: isCurrent)
        guard ack["ok"]?.int == 1 else { throw WeiboCoreError.api("操作未确认，请刷新关系状态") }
        guard await isCurrent() else { throw WeiboCoreError.api("账号已变更，请刷新后检查操作结果") }
        let result = try await fetchProfile(uid: uid)
        guard result.user.id == uid, following.map({ result.following == $0 }) ?? true,
            blocking.map({ result.blocking == $0 }) ?? true
        else { throw WeiboCoreError.api("操作未确认，请刷新关系状态") }
        return result
    }

    /// The profile of the user with [uid], or else named [screenName] (all that
    /// mentions in a status carry).
    func fetchProfile(uid: String? = nil, screenName: String? = nil) async throws -> UserProfile {
        let json = try await getJSON(
            "\(Self.web)/ajax/profile/info",
            uid != nil ? [("uid", uid)] : [("screen_name", screenName)])
        // An unknown name still gets ok=1, with no `data` but an empty `user`.
        guard let profile = UserProfile.from(json["data"]) else { throw WeiboCoreError.api("找不到这个用户") }
        return profile
    }

    /// Page [page] (from 1) of the users [uid] follows （包 E 关注用户
    /// 聚合页；调研-关注用户与关注按钮-微博知乎-2026-12-22 §2 实证
    /// 端点，f2/药方/WeiboSpider 同通道）。不带 relate 即关注列表，
    /// `users[]` 与 profile/info 的 user 对象同形状，复用
    /// `UserProfile.from(userObject:)`。分页语义真机未验：page 递增
    /// 翻页，`next_cursor` 为 0/缺失或本页为空即到底（next_cursor
    /// 是偏移量语义，不写死页大小）；壳层另做去重与空页停，
    /// 防服务端重复回同一页时无限续拉。`total_number` 为关注总数。
    func fetchFollowing(uid: String, page: Int = 1) async throws -> Paged<UserProfile> {
        try await fetchRelationships(uid: uid, fans: false, page: page)
    }

    /// 任意用户关注/粉丝列表（用户页计数点开）：同端点，
    /// 粉丝带 relate=fans&type=fans（调研-关注用户与关注按钮-
    /// 微博知乎-2026-12-22 §2 实证，WeiboSpider fan.py 同参数）。
    func fetchRelationships(uid: String, fans: Bool, page: Int = 1)
        async throws -> Paged<UserProfile>
    {
        var fields: [(String, Any?)] = [("page", max(1, page)), ("uid", uid)]
        if fans {
            fields += [("relate", "fans"), ("type", "fans"), ("newFollowerCount", 0)]
        }
        let json = try await getJSON(
            "\(Self.web)/ajax/friendships/friends", fields)
        let users = (json["users"]?.objects ?? []).compactMap {
            UserProfile.from(userObject: $0)
        }
        let nextCursor = json["next_cursor"]?.int ?? 0
        let hasMore = !users.isEmpty && nextCursor > 0
        devLog("following p\(page): \(users.count), more=\(hasMore)")
        return Paged(
            items: users,
            nextCursor: hasMore ? "\(max(1, page) + 1)" : nil,
            total: json["total_number"]?.int.map { Int(clamping: $0) })
    }

    /// Page [page] (from 1) of the statuses of user [uid], newest first after
    /// any pinned ones.
    func fetchUserStatuses(uid: String, page: Int = 1) async throws -> Paged<Status> {
        let json = try await getJSON(
            "\(Self.web)/ajax/statuses/mymblog", [("uid", uid), ("page", page), ("feature", 0)])
        let data = json["data"]
        let statuses = (data?["list"]?.objects ?? []).compactMap { Status.from($0) }
        // The page number alone pages through; `since_id` is empty on the last
        // page (PLAN §8).
        let last = statuses.isEmpty || data?["since_id"]?.rawString == ""
        devLog("user statuses p\(page): \(statuses.count), more=\(!last)")
        return Paged(
            items: statuses, nextCursor: last ? nil : "\(page + 1)",
            total: data?["total"]?.int.map { Int($0) })
    }

    func fetchHotSearch() async throws -> HotSearch {
        HotSearch.from(try await getJSON("\(Self.web)/ajax/side/hotSearch")["data"] ?? .object([:]))
    }

    /// Page [page] (from 1) of the posts across Weibo that match [query], newest
    /// first. A `#话题#` finds the posts in that topic, and comes with the topic.
    ///
    /// This is weibo.com's search of the home feed, which sends `atten=1` to
    /// keep to followed users; without it, it searches everyone (PLAN §8).
    func searchStatuses(_ query: String, page: Int = 1) async throws -> SearchResults {
        let json = try await getJSON(
            "\(Self.web)/ajax/statuses/search", [("q", query), ("count", 20), ("page", page)])
        let statuses = (json["statuses"]?.objects ?? []).compactMap { Status.from($0) }
        // Results come in as they are posted, so the next page may repeat the
        // end of this one; only an empty page ends them.
        devLog("search p\(page): \(statuses.count)")
        return SearchResults(
            statuses: Paged(
                items: statuses, nextCursor: statuses.isEmpty ? nil : "\(page + 1)",
                total: json["total_number"]?.int.map { Int($0) }),
            topic: Topic.from(json["topicHeads"]))
    }

    /// Which kinds of notifications are unread.
    ///
    /// weibo.com polls these every 30 s, by JSONP and with its own `source`; we
    /// ask only when the user opens the app (PLAN §2), and plain JSON comes back
    /// without a callback. A failure here never ends the session: this host
    /// isn't the API the session is checked against.
    func fetchUnreadNotices() async throws -> UnreadNotices {
        let url = URL.with(
            "https://rm.api.weibo.com/2/remind/push_count.json",
            query: [
                ("trim_null", 1), ("with_dm_group", 1), ("with_reminding", 1), ("with_settings", 1),
                // weibo.com leaves likes out; we want them.
                ("exclude_attitude", 0), ("with_chat_group_notice", 1), ("source", 339_644_097),
                ("with_chat_group", 1), ("with_dm_unread", 1),
            ])
        let reply = try await http.send(URLRequest(url: url))
        let data = reply.json
        log("GET", url, reply, data?.isObject == true ? "map" : "not an object")
        guard reply.status == 200, let data, data.isObject else {
            throw WeiboCoreError.api("未读消息获取失败（\(reply.status)）", status: reply.status)
        }
        return UnreadNotices.from(data)
    }

    /// A page of the comments on the user's posts and replies to them.
    func fetchCommentNotices(maxId: String? = nil) async throws -> Paged<CommentNotice> {
        try await noticePage("message/cmt", "comments", CommentNotice.from, maxId)
    }

    /// A page of the comments that mention the user.
    func fetchMentionComments(maxId: String? = nil) async throws -> Paged<CommentNotice> {
        try await noticePage("comments/mentions", "comments", CommentNotice.from, maxId)
    }

    /// A page of the posts that mention the user.
    func fetchMentionStatuses(maxId: String? = nil) async throws -> Paged<Status> {
        try await noticePage("statuses/mentions", "statuses", { Status.from($0) }, maxId)
    }

    /// A page of the likes of the user's posts and comments.
    func fetchLikeNotices(maxId: String? = nil) async throws -> Paged<LikeNotice> {
        try await noticePage("message/attitudes", "attitudes", LikeNotice.from, maxId)
    }

    // The 消息 lists: items under `data.<key>`, newest first, continuing from
    // `next_cursor`, which is 0 on the last page (PLAN §8). Fetching one marks
    // its kind read on Weibo's side.
    private func noticePage<T: Sendable>(
        _ path: String, _ key: String, _ parse: (JSON?) -> T?, _ maxId: String?
    ) async throws -> Paged<T> {
        let json = try await getJSON("\(Self.web)/ajax/\(path)", [("max_id", maxId ?? "0")])
        let data = json["data"]
        let items = (data?[key]?.objects ?? []).compactMap(parse)
        let next = data?["next_cursor"]?.string
        let more = !items.isEmpty && next != nil && next != "0"
        devLog("\(path): \(items.count), more=\(more)")
        return Paged(
            items: items, nextCursor: more ? next : nil, total: data?["total_number"]?.int.map { Int($0) })
    }

    /// batch37：发私信（m.weibo.cn 网页端点，表单
    /// uid+content+st；st 先从 /api/config 取，缺 st
    /// 服务端回 errno 100006。ok!=1 如实抛错）。
    func sendDirectMessage(uid: String, text: String) async throws {
        var st: String?
        if let config = try? await getJSON(
            "https://m.weibo.cn/api/config") {
            st = config["data"]?["st"]?.string
                ?? config["st"]?.string
        }
        var fields: [(String, Any?)] = [("uid", uid), ("content", text)]
        if let st, !st.isEmpty { fields.append(("st", st)) }
        let json = try await postForm(
            "https://m.weibo.cn/api/chat/send", fields)
        if let ok = json["ok"]?.int, ok != 1 {
            let message = json["msg"]?.rawString
                ?? json["message"]?.rawString
                ?? "私信发送失败"
            throw WeiboCoreError.api(message)
        }
    }

    /// batch59（反馈7）：账号收藏列表。m.weibo.cn 收藏
    /// 容器 id 无公开文档、形状多变，防御式多候选：
    /// 230283<uid>_-_FAVORITE / 100505<uid>_FAVORITE
    /// 容器与 weibo.com ajax favorites 依次尝试，响应
    /// 递归收集 mblog/status 对象（跳过转发源嵌套），
    /// 按 id 去重。候选回 ok 但为空时继续试下一个；
    /// 全部为空且至少一个 ok 才回空页（真无收藏），
    /// 全部失败抛最后一个错误如实标注，不编造。
    func fetchFavorites(uid: String, page: Int = 1)
        async throws -> Paged<Status>
    {
        let requestedPage = max(1, page)
        let candidates: [(String, [(String, Any?)])] = [
            ("https://m.weibo.cn/api/container/getIndex", [
                ("containerid", "230283\(uid)_-_FAVORITE"),
                ("page", requestedPage),
            ]),
            ("https://m.weibo.cn/api/container/getIndex", [
                ("type", "uid"), ("value", uid),
                ("containerid", "100505\(uid)_FAVORITE"),
                ("page", requestedPage),
            ]),
            ("\(Self.web)/ajax/favorites/all_fav", [
                ("uid", uid), ("page", requestedPage),
            ]),
        ]
        var lastError: Error?
        var sawOKEmpty = false
        for (url, query) in candidates {
            do {
                let json = try await getJSON(url, query)
                let statuses = Self.collectFavoriteStatuses(json)
                if statuses.isEmpty {
                    sawOKEmpty = true
                    continue
                }
                // 分页：有 total 按 total 判，缺失时本页
                // 条数达到常见页大小才给下一页游标；
                // 壳层另做去重/无新增即停，防重复页死循环。
                let total = Self.favoriteTotal(json)
                let hasMore = total.map {
                    requestedPage * statuses.count < $0
                } ?? (statuses.count >= 10)
                devLog("favorites p\(requestedPage): \(statuses.count), more=\(hasMore)")
                return Paged(
                    items: statuses,
                    nextCursor: hasMore ? "\(requestedPage + 1)" : nil,
                    total: total)
            } catch {
                if error is CancellationError { throw error }
                lastError = error
            }
        }
        if sawOKEmpty {
            return Paged(items: [], nextCursor: nil, total: 0)
        }
        throw lastError ?? WeiboCoreError.api("微博收藏列表加载失败")
    }

    /// 递归收集收藏响应里的微博对象：cards[].mblog、
    /// card_group[].mblog、statuses[]、favorites[].status、
    /// data.list[] 等形状统一处理。只认带 user 且有
    /// 正文/媒体字段的对象，转发源（retweeted_status）
    /// 不单独收，避免同一帖重复与串帖。
    private static func collectFavoriteStatuses(_ json: JSON) -> [Status] {
        var seen = Set<String>()
        var result: [Status] = []
        func walk(_ value: JSON?, depth: Int) {
            guard let value, depth < 8 else { return }
            switch value {
            case .array(let items):
                for item in items { walk(item, depth: depth + 1) }
            case .object(let object):
                if object["user"]?.isObject == true,
                   object["text"] != nil || object["text_raw"] != nil
                    || object["pics"] != nil
                    || object["page_info"] != nil,
                   let status = Status.from(value),
                   seen.insert(status.id).inserted {
                    result.append(status)
                    return
                }
                for (key, child) in object
                where key != "retweeted_status" && key != "user" {
                    walk(child, depth: depth + 1)
                }
            default:
                break
            }
        }
        walk(json, depth: 0)
        return result
    }

    private static func favoriteTotal(_ json: JSON) -> Int? {
        let candidates: [JSON?] = [
            json["data"]?["cardlistInfo"]?["total"],
            json["data"]?["total"],
            json["total_number"],
            json["data"]?["total_number"],
        ]
        for candidate in candidates {
            if let value = candidate?.int, value > 0 {
                return Int(clamping: value)
            }
        }
        return nil
    }

    /// batch60（反馈2）：收藏/取消收藏。真机报错
    /// favorites/create invalid——主通道此前误写
    /// addFavorites，公开实测（Hobo 1.12.0 更新日志
    /// 2026-11-27）正确端点为 weibo.com ajax
    /// statuses/createFavorites|destoryFavorites
    /// （destory 为上游拼写），X-XSRF-TOKEN 由
    /// WeiboHTTP 从 cookie jar 自动带。失败再试
    /// m.weibo.cn api/favorites/create|destroy
    /// （带 st）；两路都失败只抛人话提示，不把原始
    /// 链接/端点弹给用户（诊断日志保留形状）。
    func setCollected(id: String, collected: Bool) async throws {
        // batch61（反馈2）：取消收藏一直失败——主通道
        // 失败不再直接抛：先核验真状态（可能已取消
        // 成功只是响应 result 异常）、补 XSRF 令牌
        // 重试主通道（Hobo 公开实测：缺令牌先补再
        // 重试）、再走 m.weibo.cn 回退、最后核验。
        func primary() async throws {
            let json = try await postForm(
                "\(Self.web)/ajax/statuses/\(collected ? "createFavorites" : "destoryFavorites")",
                [("id", id)])
            if let ok = json["ok"]?.int, ok != 1 {
                throw WeiboCoreError.api(
                    Self.favoriteMessage(
                        json["message"]?.rawString
                            ?? json["msg"]?.rawString,
                        collected: collected))
            }
        }
        do { try await primary(); return }
        catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.favorited == collected { return }
        await refreshXSRFToken()
        do { try await primary(); return }
        catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.favorited == collected { return }
        do {
            var fields: [(String, Any?)] = [("id", id)]
            if let st = await mobileST() {
                fields.append(("st", st))
            }
            let json = try await postForm(
                "https://m.weibo.cn/api/favorites/\(collected ? "create" : "destroy")",
                fields)
            if let ok = json["ok"]?.int, ok != 1 {
                throw WeiboCoreError.api(
                    Self.favoriteMessage(
                        json["msg"]?.rawString
                            ?? json["message"]?.rawString,
                        collected: collected))
            }
            return
        } catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.favorited == collected { return }
        throw WeiboCoreError.api(collected
            ? "收藏没有成功，请稍后再试"
            : "取消收藏没有成功，请稍后再试")
    }

    /// batch61：帖真状态核验（attitudes_status /
    /// favorited），写操作响应异常时以真状态为准，
    /// 已达目标态即成功不回滚误报。
    private func statusState(_ id: String)
        async -> (liked: Bool, favorited: Bool)?
    {
        guard let json = try? await getJSON(
            "\(Self.web)/ajax/statuses/show",
            [("id", id)])
        else { return nil }
        return (
            liked: json["attitudes_status"]?.int == 1,
            favorited: json["favorited"]?.bool == true)
    }

    /// batch61：访问首页轮换 XSRF-TOKEN cookie，
    /// 写操作令牌失效时补令牌再重试。
    private func refreshXSRFToken() async {
        _ = try? await getPage("\(Self.web)/")
    }

    private func mobileST() async -> String? {
        guard let config = try? await getJSON(
            "https://m.weibo.cn/api/config")
        else { return nil }
        let st = config["data"]?["st"]?.string
            ?? config["st"]?.string
        return (st?.isEmpty == false) ? st : nil
    }

    /// 收藏失败人话化：含链接/端点/invalid 等原始
    /// 报错不直出，换可理解提示。
    private static func favoriteMessage(
        _ raw: String?, collected: Bool) -> String {
        let text = (raw ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines)
        if text.isEmpty || text.contains("http")
            || text.contains("/") || text.count > 40 {
            return collected
                ? "收藏没有成功，请稍后再试"
                : "取消收藏没有成功，请稍后再试"
        }
        return text
    }

    /// Likes status [id], or takes the like back when [liked] is false.
    /// batch61（反馈2）：取消点赞一直失败——cancelLike
    /// 响应 result:false 此前直接当失败回滚。改：
    /// 主通道失败先核验 attitudes_status 真状态，
    /// 已达目标即成功；补 XSRF 令牌重试；再走
    /// m.weibo.cn api/attitudes/create|destroy（带
    /// st）回退；最后核验，仍未达才抛人话提示。
    func likeStatus(_ id: String, liked: Bool = true) async throws {
        func primary() async throws {
            try checkLike(
                try await postForm(
                    "\(Self.web)/ajax/statuses/\(liked ? "setLike" : "cancelLike")",
                    [("id", id)]),
                liked: liked)
        }
        do { try await primary(); return }
        catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.liked == liked { return }
        await refreshXSRFToken()
        do { try await primary(); return }
        catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.liked == liked { return }
        do {
            var fields: [(String, Any?)] = [("id", id)]
            if let st = await mobileST() {
                fields.append(("st", st))
            }
            let json = try await postForm(
                "https://m.weibo.cn/api/attitudes/\(liked ? "create" : "destroy")",
                fields)
            if let ok = json["ok"]?.int, ok != 1 {
                throw WeiboCoreError.api(
                    liked ? "点赞没有成功，请稍后再试"
                        : "取消赞没有成功，请稍后再试")
            }
            return
        } catch {
            if error is CancellationError { throw error }
        }
        if await statusState(id)?.liked == liked { return }
        throw WeiboCoreError.api(
            liked ? "点赞没有成功，请稍后再试"
                : "取消赞没有成功，请稍后再试")
    }

    /// Likes comment [id], or takes the like back when [liked] is false.
    func likeComment(_ id: String, liked: Bool = true) async throws {
        try checkLike(
            try await postForm(
                "\(Self.web)/ajax/statuses/\(liked ? "updateLike" : "destroyLike")",
                [("object_id", id), ("object_type", "comment")]),
            liked: liked)
    }

    // Some answers carry a `result`, and say ok even when it is false: taking a
    // like back right after giving it does nothing, for one (PLAN §8).
    private func checkLike(_ json: JSON, liked: Bool) throws {
        if json["result"]?.bool == false {
            throw WeiboCoreError.api(liked ? "点赞没有成功，请稍后再试" : "取消赞没有成功，请稍后再试")
        }
    }

    /// Reads a JSON endpoint; [query] values that are nil are left out.
    func getJSON(_ url: String, _ query: [(String, Any?)] = []) async throws -> JSON {
        let url = URL.with(url, query: query)
        return try await guarded(resend: true) {
            let reply = try await self.http.send(URLRequest(url: url))
            let json = reply.json
            self.log("GET", url, reply, "ok=\(json?["ok"]?.text ?? (json == nil ? "text" : "json"))")
            return try unwrapResponse(reply, json: json)
        }
    }

    /// Posts [body] as a form, as weibo.com does for everything that changes
    /// something. Fields that are nil aren't sent.
    func postForm(
        _ url: String, _ body: [(String, Any?)], isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws -> JSON {
        let form = formBody(body)
        return try await guarded {
            var request = URLRequest(url: URL(string: url)!)
            request.httpMethod = "POST"
            request.setValue(
                "application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = form
            let reply = try await self.http.send(request, isCurrent: isCurrent)
            let data = reply.json
            self.log(
                "POST", request.url!, reply,
                data?.isObject == true
                    ? "ok=\(data?["ok"]?.text ?? "-") \(data!.shape(maxDepth: 0))" : "not an object")
            let json = try unwrapResponse(reply, json: data)
            // An answer can say ok and still carry an error.
            if let error = json["error"]?.rawString, !error.isEmpty {
                throw WeiboCoreError.api(error, status: reply.status)
            }
            return json
        }
    }

    /// Fetches an HTML page as a signed-in browser would.
    func getPage(_ url: String) async throws -> String {
        try await guarded(resend: true) {
            var request = URLRequest(url: URL(string: url)!)
            request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let reply = try await self.http.send(request)
            self.log("GET", request.url!, reply, "\(reply.body.count) bytes")
            if isLoginHost(reply.url.host) { throw WeiboCoreError.sessionExpired }
            if isRateLimitStatus(reply.status) { throw WeiboCoreError.rateLimited(status: reply.status) }
            if reply.status != 200 {
                throw WeiboCoreError.api("请求失败（\(reply.status)）", status: reply.status)
            }
            return reply.text
        }
    }

    /// Runs [request]. When Weibo rejects the session and it gets renewed, a
    /// request that only reads is sent again, once; others fail asking the user
    /// to try again, as sending a change twice is theirs to decide.
    private func guarded<T: Sendable>(resend: Bool = false, _ request: @Sendable () async throws -> T)
        async throws -> T
    {
        let sentAt = ContinuousClock.now
        do {
            return try await request()
        } catch WeiboCoreError.sessionExpired {
            let renewed = await onSessionExpired?(sentAt) ?? false
            if !renewed { throw WeiboCoreError.sessionExpired }
            if resend { return try await guarded(request) }
            throw WeiboCoreError.api("登录状态已更新，请再试一次")
        }
    }

    private func log(_ method: String, _ url: URL, _ reply: HTTPReply, _ detail: String) {
        devLog(
            "\(method) \(url.path) -> \(reply.status) \(detail) final=\(reply.url.host ?? "")\(reply.url.path)"
        )
    }
}
