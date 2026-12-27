import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
enum ZhihuContentKind: String, Hashable, Sendable {
    case answer
    case article
    case question
    case pin
    case zvideo
    case unknown

    var label: String {
        switch self {
        case .answer: return "回答"
        case .article: return "文章"
        case .question: return "问题"
        case .pin: return "想法"
        case .zvideo: return "视频"
        case .unknown: return "内容"
        }
    }

    /// comment_v5 接口中使用的资源复数名。
    var commentResource: String {
        switch self {
        case .answer: return "answers"
        case .article: return "articles"
        case .question: return "questions"
        case .pin: return "pins"
        case .zvideo: return "zvideos"
        case .unknown: return "answers"
        }
    }
}

struct ZhihuAuthorRecord: Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var headline: String
    var avatarURL: URL?
    var urlToken: String?
    var followerCount: Int
    var isFollowing: Bool
    /// 认证徽章（图标 + 说明，如“优秀答主”“北京大学 计算机科学博士”），规则同 Android 版 `officialBadge()`。
    var badgeIcon: URL?
    var badgeText: String?

    init?(json: ZhihuJSONValue) {
        guard json.object != nil else { return nil }
        id = json["id"].stringValue
        name = ZhihuHTML.plainText(json["name"].stringValue)
        headline = ZhihuHTML.plainText(json["headline"].stringValue)
        avatarURL = json["avatar_url"].nonEmptyString.flatMap(URL.init(string:))
        urlToken = json["url_token"].nonEmptyString
        followerCount = json["follower_count"].int ?? json["followers_count"].intValue
        isFollowing = json["is_following"].boolValue
        let badgeV2 = json["badge_v2"]
        let details = (badgeV2["detail_badges"].array.isEmpty ? badgeV2["merged_badges"] : badgeV2["detail_badges"]).array
            .filter { ($0["badge_status"].string ?? "passed") == "passed" && $0["title"].nonEmptyString != nil }
        let primary = details.first { $0["type"].string != "identity" && $0["icon"].nonEmptyString != nil }
            ?? details.first { $0["icon"].nonEmptyString != nil }
        if let primary {
            badgeIcon = (badgeV2["icon"].nonEmptyString ?? primary["icon"].nonEmptyString).flatMap(URL.init(string:))
            badgeText = primary["description"].nonEmptyString ?? primary["title"].nonEmptyString
        }
    }

    init(id: String, name: String, headline: String = "", avatarURL: URL? = nil, urlToken: String? = nil) {
        self.id = id
        self.name = name
        self.headline = headline
        self.avatarURL = avatarURL
        self.urlToken = urlToken
        followerCount = 0
        isFollowing = false
    }

    /// 匿名用户的 id 为 "0"，没有个人主页。
    var profileKey: String? {
        if let urlToken { return urlToken }
        return id.isEmpty || id == "0" ? nil : id
    }
}

/// 列表中的一条内容（回答 / 文章 / 问题 / 想法 / 视频），对应 Android 版 `Feed.Target`。
struct ZhihuFeedTarget: Hashable, Identifiable, Sendable {
    var kind: ZhihuContentKind
    var id: String
    var title: String
    var excerpt: String
    var author: ZhihuAuthorRecord?
    var voteupCount: Int
    var commentCount: Int
    var answerCount: Int
    var followerCount: Int
    var questionID: String?
    var questionAuthorID: String?
    var thumbnail: URL?
    var isPaid: Bool
    var createdTime: Int
    var updatedTime: Int
    var url: String
    /// 新鲜度时间：取创建/更新较新者（老回答被编辑/顶起也算新动态）。
    var effectiveTime: Int { max(createdTime, updatedTime) }

    init?(json: ZhihuJSONValue) {
        guard let type = json["type"].string else { return nil }
        let kind = ZhihuContentKind(rawValue: type) ?? .unknown
        guard kind != .unknown, let id = json["id"].nonEmptyString else { return nil }
        self.kind = kind
        self.id = id
        author = ZhihuAuthorRecord(json: json["author"])
        voteupCount = json["voteup_count"].int ?? json["vote_count"].int ?? json["like_count"].intValue
        commentCount = json["comment_count"].intValue
        // run47 第12项：回答类 target 的问题计数在 question
        // 下（与详情 ZhihuContentDetail 同口径），旧代码只取
        // target 顶层恒为 0、话题卡计数被 >0 守卫转 nil 隐藏。
        // question 类 target 无嵌套 question，回退顶层。
        answerCount = json["question"]["answer_count"].int
            ?? json["answer_count"].intValue
        followerCount = json["question"]["follower_count"].int
            ?? json["follower_count"].intValue
        // batch55（反馈1）：问题回答流 target 常无
        // thumbnail，图只在 content HTML 里，首图
        // 图标与卡片图都取不到。thumbnail 缺失时
        // 从 content 首张 img 兜底（data-original 优先）。
        thumbnail = (json["thumbnail"].nonEmptyString
            ?? json["thumbnails"][0].nonEmptyString
            ?? Self.firstImageURL(inHTML: json["content"].stringValue))
            .flatMap(URL.init(string:))
        createdTime = json["created_time"].int ?? json["created"].intValue
        updatedTime = json["updated_time"].int ?? json["updated"].intValue
        url = json["url"].stringValue

        let excerptSource = json["excerpt"].nonEmptyString
            ?? json["excerpt_new"].nonEmptyString
            ?? json["description"].nonEmptyString
            ?? json["excerpt_title"].nonEmptyString
            ?? ""

        switch kind {
        case .answer:
            let question = json["question"]
            title = question["title"].nonEmptyString ?? question["name"].nonEmptyString ?? ""
            questionID = question["id"].nonEmptyString
            questionAuthorID = question["author"]["id"].nonEmptyString
        case .question:
            title = json["title"].nonEmptyString ?? json["name"].nonEmptyString ?? ""
            questionID = id
            questionAuthorID = json["author"]["id"].nonEmptyString
        case .pin:
            let text = json["content"].array.first { $0["type"].string == "text" }
            title = text?["title"].nonEmptyString ?? ""
        default:
            title = json["title"].stringValue
        }
        title = ZhihuHTML.plainText(title)

        var summary = ZhihuHTML.plainText(excerptSource)
        if kind == .pin, summary.isEmpty {
            let text = json["content"].array.first { $0["type"].string == "text" }
            summary = ZhihuHTML.plainText(text?["content"].stringValue ?? json["content_html"].stringValue)
        }
        excerpt = summary == title ? "" : summary

        isPaid = json["paid_info"].object != nil
            || json["answer_type"].string == "paid"
            || json["is_paid"].boolValue
    }

    /// content HTML 首图（batch55 反馈1）。
    static func firstImageURL(inHTML html: String) -> String? {
        guard html.contains("<img") else { return nil }
        for attr in ["data-original", "data-actualsrc", "src"] {
            let pattern = "<img[^>]+\\b" + attr + "=[\"']([^\"']+)[\"']"
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(
                    in: html,
                    range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html)
            else { continue }
            let value = String(html[range])
            if value.hasPrefix("http") { return value }
        }
        return nil
    }

    init(kind: ZhihuContentKind, id: String, title: String) {
        self.kind = kind
        self.id = id
        self.title = title
        excerpt = ""
        voteupCount = 0
        commentCount = 0
        answerCount = 0
        followerCount = 0
        isPaid = false
        createdTime = 0
        updatedTime = 0
        url = ""
    }

    var route: ZhihuRoute? {
        switch kind {
        case .answer: return .answer(id)
        case .article: return .article(id)
        case .question: return .question(id)
        case .pin: return .pin(id)
        case .zvideo: return .zvideo(id)  // batch14：不再降级网页死条目
        case .unknown: return nil
        }
    }

    var statsText: String {
        switch kind {
        case .answer, .article, .zvideo:
            return "\(ZhihuFormat.count(voteupCount)) 赞同 · \(ZhihuFormat.count(commentCount)) 评论"
        case .pin:
            return "\(ZhihuFormat.count(voteupCount)) 赞 · \(ZhihuFormat.count(commentCount)) 评论"
        case .question:
            return "\(ZhihuFormat.count(followerCount)) 关注 · \(ZhihuFormat.count(answerCount)) 回答"
        case .unknown:
            return ""
        }
    }

    var shareURL: URL? {
        switch kind {
        case .answer:
            if let questionID { return URL(string: "https://www.zhihu.com/question/\(questionID)/answer/\(id)") }
            return URL(string: "https://www.zhihu.com/answer/\(id)")
        case .article: return URL(string: "https://zhuanlan.zhihu.com/p/\(id)")
        case .question: return URL(string: "https://www.zhihu.com/question/\(id)")
        case .pin: return URL(string: "https://www.zhihu.com/pin/\(id)")
        case .zvideo: return URL(string: "https://www.zhihu.com/zvideo/\(id)")
        case .unknown: return nil
        }
    }
}

struct ZhihuFeedItem: Hashable, Identifiable, Sendable {
    var target: ZhihuFeedTarget
    /// 来源说明，例如“XXX 赞同了回答”。
    var actionText: String?
    /// 热榜的热度文本。
    var metricText: String?
    var filterReason: String?

    var id: String { "\(target.kind.rawValue):\(target.id)" }
}

enum ZhihuFeedParser {
    /// 解析推荐、关注、热榜、问题回答列表、个人主页等接口返回的 `data` 数组。
    static func items(from data: [ZhihuJSONValue]) -> [ZhihuFeedItem] {
        var result: [ZhihuFeedItem] = []
        for entry in data {
            result.append(contentsOf: items(fromEntry: entry))
        }
        return result
    }

    private static func items(fromEntry entry: ZhihuJSONValue) -> [ZhihuFeedItem] {
        let type = entry["type"].stringValue
        switch type {
        case "feed_advert":
            return []
        case "feed_group":
            return entry["list"].array.flatMap(items(fromEntry:))
        case "hot_list_feed":
            guard var target = ZhihuFeedTarget(json: entry["target"]) else { return [] }
            if target.thumbnail == nil {
                target.thumbnail = entry["children"].array.first?["thumbnail"].nonEmptyString.flatMap(URL.init(string:))
            }
            return [ZhihuFeedItem(target: target, metricText: entry["detail_text"].nonEmptyString)]
        case "ComponentCard":
            return componentCard(entry).map { [$0] } ?? []
        case "feed", "moments_feed", "topic_feed", "feed_item_index_group", "question_feed_card", "search_result":
            let targetJSON = entry["target"].exists ? entry["target"] : entry["object"]
            // 推广内容（软文）带有 promotion_extra，与 Android 版一致直接过滤。
            if entry["promotion_extra"].nonEmptyString != nil { return [] }
            guard let target = ZhihuFeedTarget(json: targetJSON) else { return [] }
            let action = entry["action_text"].nonEmptyString
                ?? entry["moment_desc"].nonEmptyString
                ?? entry["target_description"].nonEmptyString
            return [ZhihuFeedItem(target: target, actionText: action.map(ZhihuHTML.plainText))]
        default:
            // 个人主页、收藏夹等接口直接返回内容对象。
            if let target = ZhihuFeedTarget(json: entry) {
                return [ZhihuFeedItem(target: target)]
            }
            if let target = ZhihuFeedTarget(json: entry["content"]) {
                return [ZhihuFeedItem(target: target)]
            }
            return []
        }
    }
}

extension ZhihuFeedParser {
    /// 安卓端推荐（官方安卓 App 身份）返回的 `ComponentCard` 卡片，对应 Android 版 `parseMobileHomeFeedDisplayItem`。
    static func componentCard(_ card: ZhihuJSONValue) -> ZhihuFeedItem? {
        guard let parameter = card["action"]["parameter"].string,
              let range = parameter.range(of: "route_url=") else { return nil }
        let routeString = String(parameter[range.upperBound...]).removingPercentEncoding ?? ""
        guard let url = URL(string: routeString), let route = ZhihuLinkResolver.route(for: url) else { return nil }
        let kind: ZhihuContentKind
        let id: String
        switch route {
        case .answer(let value): (kind, id) = (.answer, value)
        case .article(let value): (kind, id) = (.article, value)
        case .question(let value): (kind, id) = (.question, value)
        case .pin(let value): (kind, id) = (.pin, value)
        case .zvideo(let value): (kind, id) = (.zvideo, value)
        default: return nil
        }
        let children = card["children"].array
        let title = children.first { $0["id"].string == "Text" }?["text"].stringValue ?? ""
        let summary = children.first { $0["id"].string == "text_pin_summary" }?["text"].stringValue ?? ""
        let lines = children.filter { $0["type"].string == "Line" }
        let authorLine = lines.first {
            let style = $0["style"].stringValue
            return style.hasPrefix("RecommendAuthorLine") || style.hasPrefix("LineAuthor_default")
        }?["elements"].array ?? []
        let authorName = authorLine.first { $0["type"].string == "Text" }?["text"].string
        let avatar = authorLine.first { $0["style"].string == "Avatar_default" }?["image"]["url"].nonEmptyString
        let footer = lines.count > 1 ? lines[1]["elements"].array : []
        let reactionCount = { (reaction: String) in footer.first { $0["reaction"].string == reaction }?["count"].int }

        var target = ZhihuFeedTarget(kind: kind, id: id, title: ZhihuHTML.plainText(title))
        target.excerpt = ZhihuHTML.plainText(summary)
        if let authorName {
            target.author = ZhihuAuthorRecord(id: "", name: authorName, avatarURL: avatar.flatMap(URL.init(string:)))
        }
        var item = ZhihuFeedItem(target: target)
        if let votes = reactionCount("Vote"), let comments = reactionCount("ZhihuCommentRecord") {
            item.target.voteupCount = votes
            item.target.commentCount = comments
        } else {
            // 现在的卡片底栏多为一段现成文字（“2026 赞同 · 55 评论”），没有分项计数，直接展示。
            item.metricText = footer.first { $0["type"].string == "Text" }?["text"].nonEmptyString
        }
        return item
    }
}

enum ZhihuVoteState: Hashable, Sendable {
    case up
    case neutral
    case down
}

/// 回答 / 文章正文详情。
struct ZhihuContentDetail: Hashable, Identifiable, Sendable {
    var kind: ZhihuContentKind
    var id: String
    var title: String
    var html: String
    var author: ZhihuAuthorRecord?
    var voteupCount: Int
    var commentCount: Int
    var favoriteCount: Int
    var createdTime: Int
    var updatedTime: Int
    var questionID: String?
    /// 回答所属问题的回答数与关注数，用于正文标题下的问题入口。
    var questionAnswerCount: Int?
    var questionFollowerCount: Int?
    var voteState: ZhihuVoteState
    /// 是否已收藏到任一收藏夹；接口没返回时为 nil，打开收藏面板后会更新。
    var isFavorited: Bool?
    var ipInfo: String?
    var isPaid: Bool
    var titleImage: URL?

    init(kind: ZhihuContentKind, json: ZhihuJSONValue) {
        self.kind = kind
        id = json["id"].stringValue
        author = ZhihuAuthorRecord(json: json["author"])
        voteupCount = json["voteup_count"].intValue
        commentCount = json["comment_count"].intValue
        favoriteCount = json["favlists_count"].int ?? json["favorite_count"].intValue
        createdTime = json["created_time"].int ?? json["created"].intValue
        updatedTime = json["updated_time"].int ?? json["updated"].intValue
        ipInfo = json["ip_info"].nonEmptyString
        isPaid = json["paid_info"].object != nil
        html = json["content"].stringValue
        titleImage = json["title_image"].nonEmptyString.flatMap(URL.init(string:))
        if kind == .answer {
            title = ZhihuHTML.plainText(json["question"]["title"].stringValue)
            questionID = json["question"]["id"].nonEmptyString
            questionAnswerCount = json["question"]["answer_count"].int
            questionFollowerCount = json["question"]["follower_count"].int
        } else {
            title = ZhihuHTML.plainText(json["title"].stringValue)
            questionID = nil
            questionAnswerCount = nil
            questionFollowerCount = nil
        }
        let voting = json["relationship"]["voting"].int
            ?? json["reaction"]["relation"]["vote"].string.map { $0.uppercased() == "UP" ? 1 : ($0.uppercased() == "DOWN" ? -1 : 0) }
            ?? 0
        voteState = voting > 0 ? .up : (voting < 0 ? .down : .neutral)
        isFavorited = json["relationship"]["is_favorited"].bool
    }

    var shareURL: URL? {
        switch kind {
        case .answer:
            if let questionID { return URL(string: "https://www.zhihu.com/question/\(questionID)/answer/\(id)") }
            return URL(string: "https://www.zhihu.com/answer/\(id)")
        case .article:
            return URL(string: "https://zhuanlan.zhihu.com/p/\(id)")
        default:
            return nil
        }
    }
}

struct ZhihuQuestionDetail: Hashable, Sendable {
    var id: String
    var title: String
    var detailHTML: String
    var answerCount: Int
    var followerCount: Int
    var visitCount: Int
    var commentCount: Int
    var isFollowing: Bool
    var topics: [String]
    var author: ZhihuAuthorRecord?

    init(json: ZhihuJSONValue) {
        id = json["id"].stringValue
        title = ZhihuHTML.plainText(json["title"].stringValue)
        detailHTML = json["detail"].stringValue
        answerCount = json["answer_count"].intValue
        followerCount = json["follower_count"].intValue
        visitCount = json["visit_count"].int ?? json["read_count"].intValue
        commentCount = json["comment_count"].intValue
        isFollowing = json["relationship"]["is_following"].boolValue
        topics = json["topics"].array.compactMap { $0["name"].nonEmptyString }
        author = ZhihuAuthorRecord(json: json["author"])
    }
}

struct ZhihuPinDetail: Hashable, Sendable {
    var id: String
    var html: String
    var author: ZhihuAuthorRecord?
    var likeCount: Int
    var commentCount: Int
    var createdTime: Int

    init(json: ZhihuJSONValue) {
        id = json["id"].stringValue
        author = ZhihuAuthorRecord(json: json["author"])
        likeCount = json["like_count"].int ?? json["reaction_count"].intValue
        commentCount = json["comment_count"].intValue
        createdTime = json["created"].int ?? json["created_time"].intValue

        // content 数组比 content_html 更完整（含图片原图地址），优先用它拼出正文。
        var parts: [String] = []
        for item in json["content"].array {
            switch item["type"].stringValue {
            case "text":
                parts.append(item["content"].stringValue)
            case "image":
                let src = item["url"].stringValue
                let original = item["original_url"].nonEmptyString ?? src
                parts.append("<figure><img src=\"\(ZhihuHTML.escape(src))\" data-original=\"\(ZhihuHTML.escape(original))\"></figure>")
            case "link_card":
                let url = item["url"].stringValue
                let title = item["title"].nonEmptyString ?? url
                parts.append("<p><a href=\"\(ZhihuHTML.escape(url))\">🔗 \(ZhihuHTML.escape(title))</a></p>")
            case "video":
                let video = ZhihuVideoTarget(videoID: item["video_id"].stringValue, contentID: id, contentType: "pin")
                let cover = item["thumbnail"].nonEmptyString.map { "<img src=\"\(ZhihuHTML.escape($0))\">" } ?? ""
                parts.append("<a class=\"video-box\" href=\"\(ZhihuHTML.escape(video.internalURL))\">\(cover)</a>")
            default:
                break
            }
        }
        html = parts.isEmpty ? json["content_html"].stringValue : parts.joined(separator: "\n")
        if let origin = json["origin_pin"].object {
            let originPin = ZhihuPinDetail(json: ZhihuJSONValue(origin))
            html += "<blockquote><p><b>\(ZhihuHTML.escape(originPin.author?.name ?? "")):</b></p>\(originPin.html)</blockquote>"
        }
    }
}

struct ZhihuCommentRecord: Hashable, Identifiable, Sendable {
    var id: String
    var text: String
    var author: ZhihuAuthorRecord?
    var replyToName: String?
    var likeCount: Int
    var liked: Bool
    var createdTime: Int
    var childCommentCount: Int
    var childComments: [ZhihuCommentRecord]
    var isAuthor: Bool
    /// 评论者 / 被回复者的身份标签（如“作者”），取自 author_tag / reply_author_tag，同 Android 版。
    var authorTag: String?
    var replyToTag: String?
    var ipText: String?
    /// 评论附带的图片、动图或表情包，知乎以 `<a class="comment_img|comment_gif|comment_sticker" href>` 放在正文里。
    var imageURL: URL?

    init?(json: ZhihuJSONValue) {
        guard let id = json["id"].nonEmptyString else { return nil }
        self.id = id
        var content = json["content"].stringValue
        let imageAnchor = try! NSRegularExpression(
            pattern: "<a\\b[^>]*class=\"[^\"]*\\bcomment_(?:img|gif|sticker)\\b[^\"]*\"[^>]*>.*?</a>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        if let match = imageAnchor.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
           let anchorRange = Range(match.range, in: content),
           let hrefRange = content[anchorRange].range(of: "href=\"[^\"]+\"", options: .regularExpression) {
            let href = content[hrefRange].dropFirst("href=\"".count).dropLast()
            imageURL = URL(string: ZhihuHTML.decodeEntities(String(href)))
        }
        // 图片链接的文字只是“[图片]”“[表情]”占位，图片单独展示后从正文里去掉。
        content = imageAnchor.stringByReplacingMatches(in: content, range: NSRange(content.startIndex..., in: content), withTemplate: "")
        text = ZhihuHTML.plainText(content)
        author = ZhihuAuthorRecord(json: json["author"])
        replyToName = json["reply_to_author"]["name"].nonEmptyString
        likeCount = json["like_count"].intValue
        liked = json["liked"].boolValue
        createdTime = json["created_time"].intValue
        childCommentCount = json["child_comment_count"].intValue
        childComments = json["child_comments"].array.compactMap(ZhihuCommentRecord.init(json:))
        isAuthor = json["is_author"].boolValue
        authorTag = json["author_tag"][0]["text"].nonEmptyString ?? (isAuthor ? "作者" : nil)
        replyToTag = json["reply_author_tag"][0]["text"].nonEmptyString
        ipText = json["comment_tag"].array.first { $0["type"].string == "ip_info" }?["text"].nonEmptyString
    }
}

struct ZhihuPeopleProfile: Hashable, Sendable {
    var id: String
    var urlToken: String
    var name: String
    var headline: String
    var description: String
    var avatarURL: URL?
    var coverURL: URL?
    var followerCount: Int
    var followingCount: Int
    var answerCount: Int
    var articleCount: Int
    var voteupCount: Int
    var isFollowing: Bool
    var ipInfo: String?

    init(json: ZhihuJSONValue) {
        id = json["id"].stringValue
        urlToken = json["url_token"].stringValue
        name = json["name"].stringValue
        headline = ZhihuHTML.plainText(json["headline"].stringValue)
        description = ZhihuHTML.plainText(json["description"].stringValue)
        avatarURL = (json["avatar_url_template"].nonEmptyString?.replacingOccurrences(of: "{size}", with: "xl")
            ?? json["avatar_url"].nonEmptyString).flatMap(URL.init(string:))
        coverURL = json["cover_url"].nonEmptyString.flatMap(URL.init(string:))
        followerCount = json["follower_count"].intValue
        followingCount = json["following_count"].intValue
        answerCount = json["answer_count"].intValue
        articleCount = json["articles_count"].intValue
        voteupCount = json["voteup_count"].intValue
        isFollowing = json["is_following"].boolValue
        ipInfo = json["ip_info"].nonEmptyString
    }
}

/// 收藏面板里的收藏夹，`isFavorited` 表示当前内容是否在这个收藏夹里。
struct ZhihuFavoriteFolderRecord: Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var isPublic: Bool
    var itemCount: Int
    var isFavorited: Bool

    init?(json: ZhihuJSONValue) {
        guard let id = json["id"].nonEmptyString else { return nil }
        self.id = id
        title = json["title"].stringValue
        isPublic = json["is_public"].boolValue
        itemCount = json["item_count"].int ?? json["answer_count"].intValue
        isFavorited = json["is_favorited"].boolValue
    }
}

/// batch14 收藏夹浏览的夹元信息（旧 Models.CollectionInfo 原样迁入；
/// batch10 以「不在接口面」剔除，REVIEW-XIAOBAI 判定独有保留后补回）。
struct ZhihuCollectionInfoRecord: Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var description: String
    var itemCount: Int
    var followerCount: Int
    var isPublic: Bool

    init?(json: ZhihuJSONValue) {
        guard let id = json["id"].nonEmptyString else { return nil }
        self.id = id
        title = json["title"].stringValue
        description = ZhihuHTML.plainText(json["description"].stringValue)
        itemCount = json["item_count"].int ?? json["answer_count"].intValue
        followerCount = json["follower_count"].intValue
        isPublic = json["is_public"].bool ?? true
    }
}

/// batch14 在线浏览历史一条（旧 ReadingHistory.OnlineHistoryEntry
/// 解析原样迁入；删除写操作在 ZhihuAPI.deleteOnlineHistory）。
struct ZhihuOnlineHistoryRecord: Hashable, Identifiable, Sendable {
    var contentToken: String
    var contentType: String
    var title: String
    var summary: String
    var authorName: String?
    var detail: String
    var url: URL?
    var readTime: Int

    var id: String { "\(contentType):\(contentToken)" }

    init?(json: ZhihuJSONValue) {
        let data = json["data"]
        guard let token = data["extra"]["content_token"].nonEmptyString else { return nil }
        contentToken = token
        contentType = data["extra"]["content_type"].stringValue
        title = ZhihuHTML.plainText(data["header"]["title"].stringValue)
        summary = ZhihuHTML.plainText(data["content"]["summary"].stringValue)
        authorName = data["content"]["author_name"].nonEmptyString
        detail = data["matrix"][0]["data"]["text"].nonEmptyString ?? contentType
        // 修：只保留知乎域链接，站外 action.url 不透传给 UI 打开。
        url = data["action"]["url"].nonEmptyString
            .flatMap(URL.init(string:))
            .flatMap { ZhihuClient.isZhihuHost($0.host) ? $0 : nil }
        readTime = data["extra"]["read_time"].intValue
    }
}

// DailyStory 不迁：日报不在接口面（与本批独有清单无关，未删判定见 NOTES）。
enum ZhihuSearchResultRecord: Hashable, Identifiable, Sendable {
    case content(ZhihuFeedItem)
    case people(ZhihuAuthorRecord)

    var id: String {
        switch self {
        case .content(let item): return item.id
        case .people(let author): return "people:\(author.id)"
        }
    }

    static func parse(_ data: [ZhihuJSONValue]) -> [ZhihuSearchResultRecord] {
        data.compactMap { entry in
            guard entry["type"].string == "search_result" else { return nil }
            let object = entry["object"]
            if object["type"].string == "people" {
                return ZhihuAuthorRecord(json: object).map(ZhihuSearchResultRecord.people)
            }
            guard var target = ZhihuFeedTarget(json: object) else { return nil }
            // 搜索结果的标题和摘要带 <em> 高亮标签，ZhihuFeedTarget 已去除 ZhihuHTML；
            // 部分回答没有 question.name，则使用高亮标题。
            if target.title.isEmpty {
                target.title = ZhihuHTML.plainText(entry["highlight"]["title"].stringValue)
            }
            if target.excerpt.isEmpty {
                target.excerpt = ZhihuHTML.plainText(entry["highlight"]["description"].stringValue)
            }
            return .content(ZhihuFeedItem(target: target))
        }
    }
}
